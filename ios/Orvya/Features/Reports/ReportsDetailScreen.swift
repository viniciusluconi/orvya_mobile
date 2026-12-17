import OrvyaKit
import SwiftUI

// Um relatório da central (web: ReportsPage + ReportFilters): filtros em rascunho até "Aplicar filtros", a quantidade de
// registros e os arquivos (PDF e planilha/CSV), abertos na visualização nativa com compartilhar e salvar.

/// Listas de apoio dos filtros.
private struct ReportsLookups {
    var members: [MemberLookup] = []
    var teams: [TeamLookup] = []
    var accounts: [ReportLookup] = []
    var costCenters: [ReportLookup] = []
    var accountsError: Error?
}

struct ReportsDetailScreen: View {
    let type: ReportType
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var draft: ReportFilters
    @State private var applied: ReportFilters
    @State private var labels: [String: String] = [:]
    @State private var count: ReportCount?
    @State private var countError: Error?
    @State private var counting = false
    @State private var previewer = FilePreviewer()
    @State private var busy = false
    @State private var lookups = ReportsLookups()

    init(type: ReportType) {
        self.type = type
        let initial = ReportFilters.defaults(type)
        _draft = State(initialValue: initial)
        _applied = State(initialValue: initial)
    }

    private var service: ReportsService { ReportsService(client: session.client) }
    private var effectiveApplied: ReportFilters { applied.effective(for: type) }
    private var dirty: Bool { draft.effective(for: type) != effectiveApplied }
    private var selection: String? { effectiveApplied.missingSelection(for: type) }
    private var draftSelection: String? { draft.missingSelection(for: type) }
    private var badRange: Bool { draft.hasInvertedPeriod(for: type) }
    private var target: ReportExportTarget? { ReportExportTarget.target(type, effectiveApplied) }
    private var filesDisabled: Bool {
        busy || dirty || badRange || selection != nil || counting || countError != nil || (count?.count ?? 0) == 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                ReportsFiltersForm(type: type, draft: $draft, labels: $labels, lookups: lookups, retryLookups: { await loadLookups() })
                if badRange {
                    OBanner("A data inicial deve ser anterior ou igual à data final.", tone: .danger)
                }
                filterButtons
                resultCard
            }
            .padding(OSpace.page)
            .oReadableWidth(680)
        }
        .scrollDismissesKeyboard(.interactively)
        .oScreenBackground(.oCanvas)
        .navigationTitle(type.label)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(busy)
        .task { await loadLookups() }
        .task(id: effectiveApplied) { await loadCount() }
        .refreshable { await loadCount() }
        .filePreview(previewer)
        .accessibilityIdentifier("reports.detalhe")
    }

    private var filterButtons: some View {
        HStack(spacing: OSpace.sm) {
            OButton("Aplicar filtros", icon: .filter, size: .small) { applied = draft }
                .disabled(busy || badRange || draftSelection != nil || !dirty)
                .accessibilityIdentifier("reports.aplicar")
            OButton("Restaurar padrão", variant: .ghost, size: .small) {
                draft = .defaults(type)
                applied = draft
            }
            .disabled(busy || (!dirty && draft == .defaults(type)))
            Spacer(minLength: 0)
        }
    }

    private var resultCard: some View {
        OSectionCard("Resultado", icon: .analytics) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                resultStatus
                HStack(spacing: OSpace.sm) {
                    OButton("Gerar PDF", icon: .filePdf, size: .small) { Task { await generatePdf() } }
                        .disabled(filesDisabled)
                        .accessibilityIdentifier("reports.pdf")
                    if let target {
                        OButton(target.isCSV ? "Exportar CSV" : "Exportar planilha", icon: target.isCSV ? OIcon.fileCsv : OIcon.fileExcel,
                                variant: .secondary, size: .small) { Task { await export(target) } }
                            .disabled(filesDisabled)
                            .accessibilityIdentifier("reports.exportar")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var resultStatus: some View {
        if dirty {
            OBanner(draftSelection ?? (badRange ? "Revise as datas antes de aplicar os filtros." : "Aplique os filtros para atualizar o resultado."),
                    title: "Alterações pendentes", tone: .primary)
        } else if let selection {
            OBanner(selection, tone: .neutral)
        } else if counting {
            HStack(spacing: OSpace.sm) {
                ProgressView().tint(Color.oPrimary)
                Text("Consultando…").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            }
        } else if let countError {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OBanner((countError as? APIError)?.userMessage ?? APIError.genericMessage, tone: .danger)
                OButton("Tentar novamente", variant: .ghost, size: .small) { Task { await loadCount() } }
            }
        } else if let count {
            if count.count == 0 {
                Text("Nenhum registro encontrado").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                    .accessibilityIdentifier("reports.contagem")
            } else {
                HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
                    Text(BR.integer(count.count)).font(.inter(32, .bold, relativeTo: .largeTitle)).monospacedDigit().foregroundStyle(Color.oText)
                    Text(count.text).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("reports.contagem")
            }
        }
    }

    // MARK: Ações

    private func loadLookups() async {
        let lookup = LookupService(client: session.client)
        switch type {
        case .activities:
            lookups.members = (try? await lookup.members()) ?? []
        case .matters:
            lookups.members = (try? await lookup.members()) ?? []
            lookups.teams = (try? await lookup.teams()) ?? []
        case .cashFlow, .charges, .statement:
            do {
                lookups.accounts = try await service.accounts()
                lookups.accountsError = nil
            } catch {
                lookups.accountsError = error
            }
            if type == .cashFlow { lookups.costCenters = (try? await service.costCenters()) ?? [] }
        default:
            break
        }
    }

    private func loadCount() async {
        let filters = effectiveApplied
        guard filters.missingSelection(for: type) == nil else {
            count = nil
            countError = nil
            return
        }
        counting = true
        defer { counting = false }
        do {
            count = try await service.count(type, filters: filters)
            countError = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            countError = error
            count = nil
        }
    }

    private func generatePdf() async {
        guard !filesDisabled else { return }
        busy = true
        defer { busy = false }
        let svc = service
        let t = type
        let f = effectiveApplied
        await previewer.open({ try await svc.pdf(t, filters: f) }, toasts: toasts)
    }

    private func export(_ target: ReportExportTarget) async {
        guard !filesDisabled else { return }
        busy = true
        defer { busy = false }
        let svc = service
        await previewer.open({ try await svc.export(target) }, toasts: toasts)
    }
}

// MARK: - Filtros

private struct ReportsFiltersForm: View {
    let type: ReportType
    @Binding var draft: ReportFilters
    @Binding var labels: [String: String]
    let lookups: ReportsLookups
    let retryLookups: () async -> Void
    @State private var showMore = false
    @State private var customPeriod: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            OSectionCard("Filtros", icon: .filter) {
                VStack(alignment: .leading, spacing: OSpace.md) { mainFilters }
            }
            if hasMore {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    Button { withAnimation(.easeOut(duration: 0.2)) { showMore.toggle() } } label: {
                        HStack(spacing: OSpace.sm) {
                            IconView(.slidersH, size: 16).foregroundStyle(Color.oTextMuted)
                            Text("Mais filtros").font(.oHeadline).foregroundStyle(Color.oText)
                            Spacer()
                            IconView(showMore ? .angleUp : .angleDown, size: 16).foregroundStyle(Color.oTextMuted)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if showMore { moreFilters }
                }
                .oCard()
            }
            extraFilters
        }
    }

    private var hasMore: Bool {
        switch type {
        case .parties, .values, .cashFlow: false
        case .matters: draft.string("model") != "DETAIL"
        default: true
        }
    }

    @ViewBuilder
    private var mainFilters: some View {
        switch type {
        case .activities:
            search
            select("status", "Situação", ReportCatalog.activityStatus, allowAll: false)
            CalcsMultiSelectField("Tipos de atividade", options: options(ReportCatalog.activityTypes), selection: strings("types"))
            CalcsMultiSelectField("Pessoas", options: memberOptions, selection: strings("people"))
            period("Período das atividades", key: nil)
        case .matters:
            matterMain
        case .contacts:
            search
            select("isClient", "Perfil", ReportCatalog.contactProfile)
        case .consultations:
            search
            select("status", "Situação", ReportCatalog.matterStatus, allowAll: false)
            lookup("clientId", "Cliente", .contact)
            period("Período de criação", key: nil)
        case .parties, .values:
            lookup("matterId", "Processo", .matter)
        case .cashFlow:
            CalcsIntegerField("Ano", value: Binding(get: { draft.string("year").flatMap { Int($0) } }, set: { draft["year"] = $0.map { .number(Double($0)) } }))
            CalcsMultiSelectField("Contas", options: lookups.accounts.map { RgpsOption($0.id, $0.name) }, selection: strings("accountIds"), allLabel: "Todas")
            CalcsMultiSelectField("Centros de custo", options: lookups.costCenters.map { RgpsOption($0.id, $0.name) }, selection: strings("costCenterIds"), allLabel: "Todos")
        case .charges, .statement:
            chargeMain
        }
    }

    @ViewBuilder
    private var moreFilters: some View {
        switch type {
        case .activities:
            CalcsMultiSelectField("Atribuições das pessoas", options: options(ReportCatalog.activityRoles), selection: strings("roles"))
            lookup("matterId", "Processo ou caso", .matter)
            lookup("consultationId", "Atendimento", .consultation)
            select("priority", "Prioridade", ReportCatalog.activityPriority)
            select("sort", "Ordenação", ReportCatalog.activitySort, allowAll: false)
            OToggleRow("Incluir atrasadas anteriores ao período",
                       isOn: Binding(get: { draft.bool("includeOverdue") }, set: { draft.set("includeOverdue", bool: $0 ? true : nil) }))
        case .matters:
            select("teamId", "Equipe", lookups.teams.map { ($0.id, $0.name) })
            OSelectField("Importância", selection: Binding(get: { draft.string("important") ?? "" },
                                                          set: { draft.set("important", bool: $0.isEmpty ? nil : $0 == "true") }),
                         options: [("", "Todos"), ("true", "Importantes"), ("false", "Sem marcação de importante")])
            CalcsMultiSelectField("Vínculo com o tribunal", options: options(ReportCatalog.monitorStatus), selection: strings("monitorStatus"))
            CalcsMultiSelectField("Grau do processo", options: options(ReportCatalog.instances), selection: strings("instances"))
            select("sort", "Ordenação", ReportCatalog.matterSort, allowAll: false)
        case .contacts:
            select("letter", "Inicial do nome", "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { (String($0), String($0)) })
            select("notifications", "Notificações", ReportCatalog.contactNotifications)
            select("notificationType", "Tipo de notificação", ReportCatalog.contactNotificationTypes)
        case .consultations:
            lookup("matterId", "Processo ou caso", .matter)
        case .charges, .statement:
            search
            if type == .charges {
                select("billingType", "Forma de pagamento", ReportCatalog.chargeBillingTypes)
                select("source", "Origem", ReportCatalog.chargeSources)
                HStack(alignment: .top, spacing: OSpace.md) {
                    select("sort", "Ordenar por", ReportCatalog.chargeSort, allowAll: false)
                    select("dir", "Ordem", ReportCatalog.sortDir, allowAll: false)
                }
            }
        case .parties, .values, .cashFlow:
            EmptyView()
        }
    }

    @ViewBuilder
    private var extraFilters: some View {
        if type == .matters && draft.string("model") != "DETAIL" {
            ReportsEntityList(title: "Clientes", type: .client, ids: strings("clientIds"), labels: $labels)
        }
        if type == .contacts {
            ReportsEntityList(title: "Contatos específicos", type: .contact, ids: strings("ids"), labels: $labels)
        }
    }

    @ViewBuilder
    private var matterMain: some View {
        let lastMovement = draft["lastMovement"]?["kind"]?.stringValue
        select("model", "Modelo do relatório", ReportCatalog.matterModels, allowAll: false)
        if draft.string("model") == "DETAIL" {
            lookup("matterId", "Processo", .matter)
        } else {
            search
            HStack(alignment: .top, spacing: OSpace.md) {
                select("status", "Situação", ReportCatalog.matterStatus, allowAll: false)
                select("type", "Tipo", ReportCatalog.matterTypes, allowAll: false)
            }
            CalcsMultiSelectField("Responsáveis", options: memberOptions, selection: strings("responsibleIds"))
            OSelectField("Filtrar por data de", selection: Binding(get: { lastMovement ?? "" }, set: { setLastMovementKind($0) }),
                         options: [("", "Sem filtro de data")] + ReportCatalog.lastMovementKinds)
            if lastMovement != nil { period("Período dos processos", key: "lastMovement") }
        }
    }

    @ViewBuilder
    private var chargeMain: some View {
        let credentialed = lookups.accounts.filter { $0.chargeEnabled && (type != .statement || $0.chargeProvider == "EFI") }
        OSelectField(type == .statement ? "Conta Efí" : "Conta de cobrança", selection: str("accountId"),
                     options: [("", "Selecione a conta")] + credentialed.map { ($0.id, $0.name) }, required: true)
            .accessibilityIdentifier("reports.conta")
        if let error = lookups.accountsError {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OBanner((error as? APIError)?.userMessage ?? APIError.genericMessage, tone: .danger)
                OButton("Tentar novamente", variant: .ghost, size: .small) { Task { await retryLookups() } }
            }
        } else if credentialed.isEmpty {
            Text(type == .statement ? "Nenhuma conta Efí habilitada. Configure uma conta no Financeiro." : "Nenhuma conta habilitada para cobranças. Configure uma conta no Financeiro.")
                .font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        if type == .charges {
            select("status", "Situação", ReportCatalog.chargeGroups)
        } else {
            select("direction", "Tipo de movimentação", ReportCatalog.statementDirection)
        }
        period(type == .charges ? "Período de vencimento" : "Período do extrato", key: nil)
    }

    // MARK: Peças

    private var search: some View {
        OTextField("Pesquisar", text: str("q"), placeholder: "Palavras do registro", leadingIcon: .search)
            .accessibilityIdentifier("reports.pesquisa")
    }

    private var memberOptions: [RgpsOption] {
        lookups.members.filter { $0.status == nil || $0.status == "ACTIVE" }.map { RgpsOption($0.userId, $0.name) }
    }

    private func options(_ list: [(String, String)]) -> [RgpsOption] { list.map { RgpsOption($0.0, $0.1) } }

    private func str(_ key: String) -> Binding<String> {
        Binding(get: { draft.string(key) ?? "" }, set: { draft.set(key, $0.isEmpty ? nil : $0) })
    }

    private func strings(_ key: String) -> Binding<[String]> {
        Binding(get: { draft.strings(key) }, set: { draft.set(key, $0) })
    }

    private func select(_ key: String, _ label: String, _ options: [(String, String)], allowAll: Bool = true) -> some View {
        OSelectField(label, selection: str(key), options: (allowAll ? [("", "Todos")] : []) + options)
    }

    private func lookup(_ key: String, _ label: String, _ suggest: SuggestType) -> some View {
        OEntityField(label, type: suggest, selection: Binding(
            get: { draft.string(key).map { PickedEntity(id: $0, label: labels["\(suggest.rawValue):\($0)"] ?? "Selecionado") } },
            set: { picked in
                if let picked { labels["\(suggest.rawValue):\(picked.id)"] = picked.label }
                draft.set(key, picked?.id)
            }), placeholder: "Buscar para filtrar")
    }

    private func setLastMovementKind(_ kind: String) {
        if kind.isEmpty {
            draft["lastMovement"] = nil
        } else {
            var obj = draft["lastMovement"]?.objectValue ?? [:]
            obj["kind"] = .string(kind)
            draft["lastMovement"] = .object(obj)
        }
    }

    // MARK: Período

    @ViewBuilder
    private func period(_ label: String, key: String?) -> some View {
        let current = periodValues(key)
        let preset = ReportCatalog.matchingPreset(from: current.from, to: current.to)
        let custom = preset == .custom || customPeriod.contains(key ?? "")
        OSelectField(label, selection: Binding(get: { custom ? ReportCatalog.Preset.custom : preset }, set: { p in
            if p == .custom {
                customPeriod.insert(key ?? "")
            } else {
                customPeriod.remove(key ?? "")
                let r = ReportCatalog.range(p)
                setPeriod(key, r.from, r.to)
            }
        }), options: ReportCatalog.Preset.allCases.map { ($0, $0.label) })
        if custom {
            CalcsAdaptiveRow {
                CalcsOptionalDateField("Data inicial", date: Binding(get: { periodValues(key).from }, set: { setPeriod(key, $0, periodValues(key).to) }))
                CalcsOptionalDateField("Data final", date: Binding(get: { periodValues(key).to }, set: { setPeriod(key, periodValues(key).from, $0) }))
            }
        } else if let f = current.from, let t = current.to {
            Text("\(BR.date(f)) a \(BR.date(t))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
    }

    private func periodValues(_ key: String?) -> (from: LocalDate?, to: LocalDate?) {
        let holder: [String: JSONValue]
        if let key {
            holder = draft[key]?.objectValue ?? [:]
        } else {
            holder = draft.values
        }
        return (holder["from"]?.stringValue.flatMap(LocalDate.init(iso:)), holder["to"]?.stringValue.flatMap(LocalDate.init(iso:)))
    }

    private func setPeriod(_ key: String?, _ from: LocalDate?, _ to: LocalDate?) {
        if let key {
            var obj = draft[key]?.objectValue ?? [:]
            obj["from"] = from.map { .string($0.iso) } ?? .null
            obj["to"] = to.map { .string($0.iso) } ?? .null
            obj = obj.filter { $0.value != .null }
            draft[key] = .object(obj)
        } else {
            draft.set("from", from?.iso)
            draft.set("to", to?.iso)
        }
    }
}

/// Vários registros escolhidos pela busca (`/suggest`), como fichas removíveis.
private struct ReportsEntityList: View {
    let title: String
    let type: SuggestType
    @Binding var ids: [String]
    @Binding var labels: [String: String]
    @State private var adding = false

    var body: some View {
        OSectionCard(title, icon: type == .client ? OIcon.users : OIcon.addressBook) {
            OButton("Adicionar", icon: .plus, variant: .ghost, size: .small) { adding = true }
        } content: {
            if ids.isEmpty {
                Text("Todos").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(ids.enumerated()), id: \.offset) { index, id in
                        if index > 0 { ODivider() }
                        HStack {
                            Text(labels["\(type.rawValue):\(id)"] ?? "Selecionado").font(.oCallout).foregroundStyle(Color.oText).lineLimit(1)
                            Spacer()
                            OIconButton(.times, label: "Remover", size: 15, tint: .oTextMuted) { ids.removeAll { $0 == id } }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $adding) {
            SuggestPickerSheet(title: title, type: type) { picked in
                labels["\(type.rawValue):\(picked.id)"] = picked.label
                if !ids.contains(picked.id) { ids.append(picked.id) }
            }
        }
    }
}
