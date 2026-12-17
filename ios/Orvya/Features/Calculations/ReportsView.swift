import OrvyaKit
import SwiftUI

/// Central de relatórios: os relatórios por grupo (rotina, processos, financeiro), conforme o plano e o acesso.
struct ReportsView: View {
    @Environment(SessionStore.self) private var session

    init() {}

    private var available: [ReportType] {
        ReportType.allCases.filter { type in
            (!type.isFinancial || session.member?.can(.financialAccess) == true) && (type != .cashFlow || session.me?.feature("financial") == true)
        }
    }

    var body: some View {
        Group {
            if session.me?.feature("reports") == false {
                CalcPlanUnavailable()
            } else {
                List {
                    Group {
                        ForEach(ReportGroup.allCases) { group in
                            let types = group.types.filter { available.contains($0) }
                            if !types.isEmpty {
                                Section(group.label) {
                                    ForEach(types) { type in
                                        NavigationLink {
                                            ReportDetailView(type: type)
                                        } label: {
                                            Label(type.label, systemImage: type.systemImage)
                                        }
                                        .accessibilityIdentifier("reports.\(type.rawValue)")
                                    }
                                }
                            }
                        }
                    }
                    .orvyaRowDividers()
                }
                .orvyaCanvas()
                .accessibilityIdentifier("reports.lista")
            }
        }
        .navigationTitle("Relatórios")
    }
}

/// Um relatório: filtros (rascunho até "Aplicar filtros"), a quantidade e os arquivos (PDF e planilha/CSV).
struct ReportDetailView: View {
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
    @State private var members: [MemberLookup] = []
    @State private var teams: [TeamLookup] = []
    @State private var taskLists: [ReportLookup] = []
    @State private var accounts: [ReportLookup] = []
    @State private var costCenters: [ReportLookup] = []
    @State private var accountsError: Error?
    @State private var showMore = false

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
    private var disabled: Bool { busy || dirty || badRange || selection != nil || counting || countError != nil || (count?.count ?? 0) == 0 }

    var body: some View {
        Form {
            Group {
                filters
                if badRange {
                    Section { FieldErrorText(message: "A data inicial deve ser anterior ou igual à data final.") }
                }
                Section {
                    Button {
                        applied = draft
                    } label: {
                        Label("Aplicar filtros", systemImage: OrvyaIcon.filter)
                    }
                    .disabled(busy || badRange || draftSelection != nil || !dirty)
                    .accessibilityIdentifier("reports.aplicar")
                    Button("Restaurar padrão") {
                        draft = .defaults(type)
                        applied = draft
                    }
                    .disabled(busy || (!dirty && draft == .defaults(type)))
                }
                resultSection
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(type.label)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(busy)
        .task { await loadLookups() }
        .task(id: effectiveApplied) { await loadCount() }
        .refreshable { await loadCount() }
        .filePreview(previewer)
        .accessibilityIdentifier("reports.detalhe")
    }

    @ViewBuilder
    private var resultSection: some View {
        Section {
            if dirty {
                Label {
                    VStack(alignment: .leading) {
                        Text("Alterações pendentes")
                        Text(draftSelection ?? (badRange ? "Revise as datas antes de aplicar os filtros." : "Aplique os filtros para atualizar o resultado.")).font(.orvya(.footnote)).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "info") }
            } else if let selection {
                Label(selection, systemImage: "info").foregroundStyle(.secondary)
            } else if counting {
                HStack { ProgressView(); Text("Consultando…").foregroundStyle(.secondary) }
            } else if let countError {
                ErrorStateView(error: countError) { await loadCount() }
            } else if let count {
                if count.count == 0 {
                    Text("Nenhum registro encontrado").accessibilityIdentifier("reports.contagem")
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text(BR.integer(count.count)).font(.orvya(.title2, weight: .semibold).monospacedDigit())
                        Text(count.text).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("reports.contagem")
                }
            }
            Button {
                Task { await generatePdf() }
            } label: {
                Label("Gerar PDF", systemImage: "doc.richtext")
            }
            .disabled(disabled)
            .accessibilityIdentifier("reports.pdf")
            if let target {
                Button {
                    Task { await export(target) }
                } label: {
                    Label(target.isCSV ? "Exportar CSV" : "Exportar planilha", systemImage: "tablecells")
                }
                .disabled(disabled)
                .accessibilityIdentifier("reports.exportar")
            }
        } header: {
            Text("Resultado")
        }
    }

    // MARK: Filtros por relatório

    @ViewBuilder
    private var filters: some View {
        switch type {
        case .activities: activityFilters
        case .matters: matterFilters
        case .contacts: contactFilters
        case .consultations: consultationFilters
        case .parties, .values:
            Section("Filtros") { lookup("matterId", "Processo", .matter) }
        case .cashFlow: cashFlowFilters
        case .charges, .statement: chargeFilters
        }
    }

    private func str(_ key: String) -> Binding<String> {
        Binding(get: { draft.string(key) ?? "" }, set: { draft.set(key, $0.isEmpty ? nil : $0) })
    }

    private func strings(_ key: String) -> Binding<[String]> {
        Binding(get: { draft.strings(key) }, set: { draft.set(key, $0) })
    }

    private func picker(_ key: String, _ label: String, _ options: [(String, String)], allowAll: Bool = true) -> some View {
        Picker(label, selection: str(key)) {
            if allowAll { Text("Todos").tag("") }
            ForEach(options, id: \.0) { o in Text(o.1).tag(o.0) }
        }
    }

    private func options(_ list: [(String, String)]) -> [RgpsOption] { list.map { RgpsOption($0.0, $0.1) } }

    private func lookup(_ key: String, _ label: String, _ type: SuggestType) -> some View {
        EntityPicker(title: label, type: type, selection: Binding(
            get: { draft.string(key).map { SuggestOption(id: $0, label: labels["\(type.rawValue):\($0)"] ?? "Selecionado") } },
            set: { option in
                if let option { labels["\(type.rawValue):\(option.id)"] = option.label }
                draft.set(key, option?.id)
            }), placeholder: "Buscar para filtrar")
    }

    private var memberOptions: [RgpsOption] { members.filter { $0.status == nil || $0.status == "ACTIVE" }.map { RgpsOption($0.userId, $0.name) } }

    private var searchField: some View {
        TextField("Pesquisar", text: str("q")).accessibilityIdentifier("reports.pesquisa")
    }

    @ViewBuilder
    private func period(_ label: String, key: String? = nil) -> some View {
        let current = periodValues(key)
        let preset = ReportCatalog.matchingPreset(from: current.from, to: current.to)
        let custom = preset == .custom || customPeriod.contains(key ?? "")
        Picker(label, selection: Binding(get: { custom ? ReportCatalog.Preset.custom : preset }, set: { p in
            if p == .custom {
                customPeriod.insert(key ?? "")
            } else {
                customPeriod.remove(key ?? "")
                let r = ReportCatalog.range(p)
                setPeriod(key, r.from, r.to)
            }
        })) {
            ForEach(ReportCatalog.Preset.allCases) { p in Text(p.label).tag(p) }
        }
        if custom {
            CalcDateField(title: "Data inicial", date: Binding(get: { current.from }, set: { setPeriod(key, $0, periodValues(key).to) }))
            CalcDateField(title: "Data final", date: Binding(get: { current.to }, set: { setPeriod(key, periodValues(key).from, $0) }))
        } else if let f = current.from, let t = current.to {
            Text("\(BR.date(f)) a \(BR.date(t))").font(.orvya(.footnote)).foregroundStyle(.secondary)
        }
    }

    @State private var customPeriod: Set<String> = []

    private func periodValues(_ key: String?) -> (from: LocalDate?, to: LocalDate?) {
        let holder = key.flatMap { draft[$0]?.objectValue } ?? (key == nil ? draft.values : [:])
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

    private var activityFilters: some View {
        Group {
            Section("Filtros") {
                searchField
                picker("status", "Situação", ReportCatalog.activityStatus, allowAll: false)
                CalcMultiSelect(title: "Tipos de atividade", options: options(ReportCatalog.activityTypes), selection: strings("types"))
                CalcMultiSelect(title: "Pessoas", options: memberOptions, selection: strings("people"))
                period("Período das atividades")
            }
            Section {
                DisclosureGroup("Mais filtros", isExpanded: $showMore) {
                    CalcMultiSelect(title: "Atribuições das pessoas", options: options(ReportCatalog.activityRoles), selection: strings("roles"))
                    lookup("matterId", "Processo ou caso", .matter)
                    lookup("consultationId", "Atendimento", .consultation)
                    picker("priority", "Prioridade", ReportCatalog.activityPriority)
                    picker("sort", "Ordenação", ReportCatalog.activitySort, allowAll: false)
                    Toggle("Incluir atrasadas anteriores ao período", isOn: Binding(get: { draft.bool("includeOverdue") }, set: { draft.set("includeOverdue", bool: $0 ? true : nil) }))
                }
            }
        }
    }

    private var matterFilters: some View {
        let detail = draft.string("model") == "DETAIL"
        let lastMovement = draft["lastMovement"]?["kind"]?.stringValue
        return Group {
            Section("Filtros") {
                picker("model", "Modelo do relatório", ReportCatalog.matterModels, allowAll: false)
                if detail {
                    lookup("matterId", "Processo", .matter)
                } else {
                    searchField
                    picker("status", "Situação", ReportCatalog.matterStatus, allowAll: false)
                    picker("type", "Tipo de processo", ReportCatalog.matterTypes, allowAll: false)
                    CalcMultiSelect(title: "Responsáveis", options: memberOptions, selection: strings("responsibleIds"))
                    Picker("Filtrar por data de", selection: Binding(get: { lastMovement ?? "" }, set: { kind in
                        if kind.isEmpty {
                            draft["lastMovement"] = nil
                        } else {
                            var obj = draft["lastMovement"]?.objectValue ?? [:]
                            obj["kind"] = .string(kind)
                            draft["lastMovement"] = .object(obj)
                        }
                    })) {
                        Text("Sem filtro de data").tag("")
                        ForEach(ReportCatalog.lastMovementKinds, id: \.0) { o in Text(o.1).tag(o.0) }
                    }
                    if lastMovement != nil { period("Período dos processos", key: "lastMovement") }
                }
            }
            if !detail {
                CalcMultiEntityPicker("Clientes", type: .client, ids: strings("clientIds"), labels: $labels)
                Section {
                    DisclosureGroup("Mais filtros", isExpanded: $showMore) {
                        picker("teamId", "Equipe", teams.map { ($0.id, $0.name) })
                        Picker("Importância", selection: Binding(get: { draft.string("important") ?? "" }, set: { draft.set("important", bool: $0.isEmpty ? nil : $0 == "true") })) {
                            Text("Todos").tag("")
                            Text("Importantes").tag("true")
                            Text("Sem marcação de importante").tag("false")
                        }
                        CalcMultiSelect(title: "Vínculo com o tribunal", options: options(ReportCatalog.monitorStatus), selection: strings("monitorStatus"))
                        CalcMultiSelect(title: "Grau do processo", options: options(ReportCatalog.instances), selection: strings("instances"))
                        picker("sort", "Ordenação", ReportCatalog.matterSort, allowAll: false)
                    }
                }
            }
        }
    }

    private var contactFilters: some View {
        Group {
            Section("Filtros") {
                searchField
                picker("isClient", "Perfil", ReportCatalog.contactProfile)
            }
            Section {
                DisclosureGroup("Mais filtros", isExpanded: $showMore) {
                    picker("letter", "Inicial do nome", "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { (String($0), String($0)) })
                    picker("notifications", "Notificações", ReportCatalog.contactNotifications)
                    picker("notificationType", "Tipo de notificação", ReportCatalog.contactNotificationTypes)
                }
            }
            CalcMultiEntityPicker("Contatos específicos", type: .contact, ids: strings("ids"), labels: $labels)
        }
    }

    private var consultationFilters: some View {
        Group {
            Section("Filtros") {
                searchField
                picker("status", "Situação", ReportCatalog.matterStatus, allowAll: false)
                lookup("clientId", "Cliente", .contact)
                period("Período de criação")
            }
            Section {
                DisclosureGroup("Mais filtros", isExpanded: $showMore) {
                    lookup("matterId", "Processo ou caso", .matter)
                }
            }
        }
    }

    private var cashFlowFilters: some View {
        Section("Filtros") {
            CalcIntegerField("Ano", value: Binding(get: { draft.string("year").flatMap { Int($0) } }, set: { draft["year"] = $0.map { .number(Double($0)) } }))
            CalcMultiSelect(title: "Contas", options: accounts.map { RgpsOption($0.id, $0.name) }, selection: strings("accountIds"))
            CalcMultiSelect(title: "Centros de custo", options: costCenters.map { RgpsOption($0.id, $0.name) }, selection: strings("costCenterIds"))
        }
    }

    private var chargeFilters: some View {
        let credentialed = accounts.filter { $0.chargeEnabled && (type != .statement || $0.chargeProvider == "EFI") }
        return Group {
            Section {
                Picker(type == .statement ? "Conta Efí" : "Conta de cobrança", selection: str("accountId")) {
                    Text("Selecione a conta").tag("")
                    ForEach(credentialed) { a in Text(a.name).tag(a.id) }
                }
                .accessibilityIdentifier("reports.conta")
                if let accountsError {
                    ErrorStateView(error: accountsError) { await loadLookups() }
                } else if credentialed.isEmpty {
                    Text(type == .statement ? "Nenhuma conta Efí habilitada. Configure uma conta no Financeiro." : "Nenhuma conta habilitada para cobranças. Configure uma conta no Financeiro.")
                        .font(.orvya(.footnote)).foregroundStyle(.secondary)
                }
                if type == .charges {
                    picker("status", "Situação", ReportCatalog.chargeGroups)
                } else {
                    picker("direction", "Tipo de movimentação", ReportCatalog.statementDirection)
                }
                period(type == .charges ? "Período de vencimento" : "Período do extrato")
            } header: {
                Text("Filtros")
            }
            Section {
                DisclosureGroup("Mais filtros", isExpanded: $showMore) {
                    searchField
                    if type == .charges {
                        picker("billingType", "Forma de pagamento", ReportCatalog.chargeBillingTypes)
                        picker("source", "Origem", ReportCatalog.chargeSources)
                        picker("sort", "Ordenar por", ReportCatalog.chargeSort, allowAll: false)
                        picker("dir", "Ordem", ReportCatalog.sortDir, allowAll: false)
                    }
                }
            }
        }
    }

    // MARK: Ações

    private func loadLookups() async {
        let lookup = LookupService(client: session.client)
        switch type {
        case .activities:
            members = (try? await lookup.members()) ?? []
            taskLists = (try? await service.taskLists()) ?? []
        case .matters:
            members = (try? await lookup.members()) ?? []
            teams = (try? await lookup.teams()) ?? []
        case .cashFlow, .charges, .statement:
            do {
                accounts = try await service.accounts()
                accountsError = nil
            } catch {
                accountsError = error
            }
            if type == .cashFlow { costCenters = (try? await service.costCenters()) ?? [] }
        default:
            break
        }
    }

    private func loadCount() async {
        let filters = effectiveApplied
        guard filters.missingSelection(for: type) == nil else { count = nil; countError = nil; return }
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
        guard !disabled else { return }
        busy = true
        defer { busy = false }
        let svc = service
        let t = type
        let f = effectiveApplied
        await previewer.open({ try await svc.pdf(t, filters: f) }, toasts: toasts)
    }

    private func export(_ target: ReportExportTarget) async {
        guard !disabled else { return }
        busy = true
        defer { busy = false }
        let svc = service
        await previewer.open({ try await svc.export(target) }, toasts: toasts)
    }
}
