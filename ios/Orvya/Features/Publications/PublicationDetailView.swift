import OrvyaKit
import SwiftUI

/// Tipo de atividade escolhido no "+" da página (sheet por item).
struct PubActivityTypeItem: Identifiable, Hashable {
    let type: ActivityType
    var id: String { type.rawValue }
}

/// Página da publicação: texto completo com prazos e datas em destaque, processo (vincular sem concluir), atividades
/// sugeridas e criadas, tratamento (concluir, dispensar, restaurar, não é do escritório) e anterior/próxima da lista.
struct PublicationDetailView: View {
    private let initialId: String
    private let context: PublicationListContext?

    init(id: String) {
        initialId = id
        context = nil
    }

    init(id: String, context: PublicationListContext?) {
        initialId = id
        self.context = context
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router

    @State private var currentId: String?
    @State private var captainActivity: ActivityFormRequest?
    @State private var publication: Publication?
    @State private var loadError: Error?
    @State private var neighbors: PublicationNeighbors?
    @State private var suggestions: [PublicationSuggestion]?
    @State private var suggestionsLoading = false
    @State private var treated: PublicationBulkAction?
    @State private var busy: PublicationBulkAction?
    @State private var showAssign = false
    @State private var addType: PubActivityTypeItem?
    @State private var confirmComplete = false
    @State var confirmDiscard = false
    @State private var confirmExclude = false
    @State private var highlight = true
    @State private var changingMatter = false
    @State private var matterChoice: SuggestOption?
    @State private var linking = false
    @State private var matterError: String?
    @State private var appeared = false

    private var id: String { currentId ?? initialId }
    private var service: PublicationsService { PublicationsService(client: session.client) }
    private var tz: TimeZone { session.me?.timeZone ?? .saoPaulo }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var canAccess: Bool { session.member?.can(.publicationsAccess) == true && session.me?.feature("publications") != false }

    var body: some View {
        Group {
            if !canAccess {
                PubLockedView(title: "Você não tem acesso às publicações", message: "Seu perfil ou o plano do escritório não permite ver publicações.")
            } else if let p = publication {
                detail(p)
            } else if let loadError {
                if (loadError as? APIError)?.isNotFound == true || (loadError as? APIError)?.isForbidden == true {
                    OrvyaUnavailableView {
                        Label("Publicação não encontrada", systemImage: "questionmark.folder")
                    } description: {
                        Text("Ela pode ter sido excluída do aplicativo ou você não tem acesso a ela.")
                    }
                } else {
                    ErrorStateView(error: loadError) { await load() }
                }
            } else {
                LoadingStateView(message: "Carregando publicação…")
            }
        }
        .navigationTitle(publication.map { "Publicação de \(BR.date($0.publishedAt, timeZone: tz))" } ?? "Publicação")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task(id: id) {
            guard canAccess else { return }
            await load()
        }
        .onAppear {
            // De volta de uma atividade (concluída ou cancelada lá): a lista de atividades da página se atualiza.
            if appeared { Task { await refreshQuietly() } } else { appeared = true }
        }
        .sheet(isPresented: $showAssign) {
            if let p = publication {
                PublicationAssignSheet(publication: p, title: "Criar atividades") { _ in
                    treated = .complete
                    Task { await refreshQuietly() }
                }
            }
        }
        .sheet(item: $captainActivity, onDismiss: { Task { await refreshQuietly() } }) { request in
            ActivityFormView(request: request)
        }
        .sheet(item: $addType) { item in
            if let p = publication {
                PublicationActivitySheet(publication: p, type: item.type) {
                    Task { await refreshQuietly() }
                }
            }
        }
        .confirmationDialog("Concluir sem criar atividades?", isPresented: $confirmComplete, titleVisibility: .visible) {
            Button("Concluir sem atividades") { Task { await act(.complete) } }
            Button("Voltar", role: .cancel) {}
        } message: {
            Text(pendingMessage)
        }
        .confirmationDialog("Dispensar publicação?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Dispensar") { Task { await act(.discard) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Ela ficará na aba Dispensadas e poderá ser restaurada.")
        }
        .confirmationDialog("Esta publicação não é do escritório?", isPresented: $confirmExclude, titleVisibility: .visible) {
            Button("Excluir do aplicativo", role: .destructive) { Task { await act(.exclude) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Use quando ela chegou por engano (homônimo ou outro advogado). A publicação será excluída do aplicativo e não voltará nas próximas capturas. Esta ação não pode ser desfeita.")
        }
    }

    // MARK: - Página

    private func detail(_ p: Publication) -> some View {
        List {
            Group {
                headerSection(p)
                if let treated { treatedSection(treated) }
                PublicationCaptainSection(publication: p, addActivity: { captainActivity = $0 }, ask: { router.push(.captain($0)) })
                matterSection(p)
                activitiesSection(p)
                textSection(p)
                actionsSection(p)
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .refreshable { await refreshQuietly() }
        .modifier(PublicationBottomActions(enabled: hasBottomActions) { bottomActions })
        .accessibilityIdentifier("publications.detalhe")
    }

    @ViewBuilder private func headerSection(_ p: Publication) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if let j = p.journal, !j.isEmpty { Text(j).font(.orvya(.subheadline)).foregroundStyle(Color.graphite) }
                    Spacer(minLength: 0)
                    if let s = p.statusValue, s != .received { StatusBadge(text: s.label, tone: s.tone) }
                }
                if let number = p.processNumber {
                    Text(number).font(.orvya(.body).monospacedDigit()).textSelection(.enabled)
                }
            }
        } footer: {
            if let n = neighbors, let position = n.position, n.total > 0 {
                Text("\(position) de \(n.total) na lista de \(listStatus(p).tabLabel.lowercased())")
            }
        }
    }

    @ViewBuilder private func treatedSection(_ action: PublicationBulkAction) -> some View {
        Section {
            BannerView(text: treatedText(action), tone: .success, systemImage: "checkmark")
                .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                .listRowBackground(Color.clear)
            if let next = neighbors?.nextId {
                Button("Ir para a próxima") { go(next) }
                    .accessibilityIdentifier("publications.detalhe.proxima")
            } else {
                Button("Voltar para a lista") { dismiss() }
            }
        }
    }

    private func treatedText(_ action: PublicationBulkAction) -> String {
        switch action {
        case .complete: "Publicação concluída."
        case .discard: "Publicação dispensada. Ela fica na aba Dispensadas e pode ser restaurada."
        case .restore: "A publicação voltou para Recebidas."
        case .exclude: "A publicação foi excluída do aplicativo."
        }
    }

    // MARK: Processo

    @ViewBuilder private func matterSection(_ p: Publication) -> some View {
        let open = p.statusValue != .assigned
        let canLink = open && !readOnly
        let suggestion = p.matter == nil && open ? p.matterSuggestion : nil
        let choosing = canLink && (changingMatter || (p.matter == nil && suggestion == nil))
        Section {
            if let m = p.matter, !changingMatter {
                RouteLink(AppRoute.matter(id: m.id)) {
                    Text(m.fullTitle(processNumber: p.processNumber)).foregroundStyle(Color.brandPrimary)
                }
                .accessibilityIdentifier("publications.detalhe.processo")
                if p.statusValue == .received {
                    Text("Ao concluir, a publicação entra nos andamentos deste processo.").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                } else if p.statusValue == .assigned {
                    RouteLink(AppRoute.matter(id: m.id, tab: "events")) {
                        Text("A publicação está nos andamentos do processo. Ver andamentos").font(.orvya(.footnote))
                    }
                }
                if canLink {
                    Button("Trocar processo") { changingMatter = true; matterChoice = nil; matterError = nil }
                        .disabled(linking)
                }
            }
            if let s = suggestion, !changingMatter {
                Text(s.fullTitle(processNumber: p.processNumber)).foregroundStyle(Color.brandPrimary)
                if canLink {
                    Button {
                        Task { await link(s.id) }
                    } label: {
                        HStack { Text("Vincular a este processo"); if linking { Spacer(); ProgressView() } }
                    }
                    .disabled(linking)
                    .accessibilityIdentifier("publications.vincularSugerido")
                    Button("Escolher outro") { changingMatter = true }
                        .disabled(linking)
                }
            }
            if p.matter == nil, suggestion == nil, !choosing {
                Text(p.statusValue == .assigned ? "Concluída sem processo vinculado." : "Esta publicação não está vinculada a um processo.")
                    .foregroundStyle(Color.graphite)
            }
            if choosing {
                if p.matter == nil, suggestion == nil {
                    Text("Vincule a publicação ao processo dela: ao concluir, ela entra nos andamentos do processo.")
                        .font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                }
                EntityPicker(title: p.matter == nil ? "Processo" : "Novo processo", type: .matter, selection: $matterChoice, placeholder: "Título ou número")
                FieldErrorText(message: matterError)
                Button {
                    if let c = matterChoice { Task { await link(c.id) } }
                } label: {
                    HStack { Text("Vincular"); if linking { Spacer(); ProgressView() } }
                }
                .disabled(matterChoice == nil || linking)
                .accessibilityIdentifier("publications.vincular")
                if p.matter != nil || suggestion != nil {
                    Button("Cancelar", role: .cancel) { changingMatter = false; matterChoice = nil; matterError = nil }
                        .disabled(linking)
                }
                if let number = p.processNumber, p.matter == nil, suggestion == nil {
                    Text("Nenhum processo cadastrado com o número \(number).").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                }
            }
        } header: {
            Text("Processo")
        }
    }

    // MARK: Atividades

    @ViewBuilder private func activitiesSection(_ p: Publication) -> some View {
        let received = p.statusValue == .received
        let types = readOnly || p.statusValue == .rejected ? [] : ActivityType.scheduled.filter { session.member?.canCreateActivity($0) == true }
        let visible = p.activities ?? []
        let hidden = max(0, p.activitiesCount - visible.count)
        Section {
            if received {
                if suggestionsLoading {
                    HStack { ProgressView(); Text("Lendo prazos e datas do texto…").font(.orvya(.footnote)).foregroundStyle(Color.graphite) }
                } else if let list = suggestions, !list.isEmpty {
                    ForEach(Array(list.enumerated()), id: \.offset) { _, s in
                        HStack(alignment: .top, spacing: 10) {
                            PubActivityTypeIcon(type: s.activityType)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).font(.orvya(.subheadline))
                                Text("\(s.activityType?.label ?? s.type) · \(PubDates.when(type: s.type, dueDate: s.dueDate, startAt: s.startAt, allDay: false, tz: tz))")
                                    .font(.orvya(.caption).monospacedDigit())
                                    .foregroundStyle(s.type == ActivityType.deadline.rawValue ? Color.statusDanger : Color.graphite)
                                if let r = s.reason, !r.isEmpty { Text(r).font(.orvya(.caption)).foregroundStyle(Color.graphite).lineLimit(3) }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if !readOnly {
                    Button {
                        showAssign = true
                    } label: {
                        let n = suggestions?.count ?? 0
                        Text(n == 0 ? "Criar atividades e concluir" : n == 1 ? "Revisar e criar a atividade" : "Revisar e criar as \(n) atividades")
                            .fontWeight(.semibold)
                    }
                    .disabled(suggestionsLoading)
                    .accessibilityIdentifier("publications.criarAtividades")
                }
            }
            ForEach(visible) { a in
                RouteLink(AppRoute.activity(id: a.id)) {
                    HStack(alignment: .top, spacing: 10) {
                        PubActivityTypeIcon(type: a.activityType)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.title).font(.orvya(.subheadline)).strikethrough(a.status != "OPEN")
                            Text([PubDates.when(type: a.type, dueDate: a.dueDate, startAt: a.startAt, allDay: a.allDay, tz: tz), a.responsibleName].compactMap { $0 }.joined(separator: " · "))
                                .font(.orvya(.caption).monospacedDigit()).foregroundStyle(Color.graphite)
                        }
                        Spacer(minLength: 0)
                        if a.status == "DONE" { StatusBadge(text: "Concluída", tone: .success) }
                        if a.status == "CANCELED" { StatusBadge(text: "Cancelada", tone: .danger) }
                    }
                }
                .accessibilityLabel("\(a.activityType?.label ?? a.type): \(a.title)")
            }
            if !received, visible.isEmpty, hidden == 0 {
                Text("Nenhuma atividade criada a partir desta publicação.").foregroundStyle(Color.graphite)
            }
            if hidden > 0 {
                Text(hidden == 1 ? "Mais 1 atividade que você não tem acesso para ver." : "Mais \(hidden) atividades que você não tem acesso para ver.")
                    .font(.orvya(.caption)).foregroundStyle(Color.graphite)
            }
            if !types.isEmpty {
                Menu {
                    ForEach(types, id: \.self) { t in
                        Button(t.label) { addType = PubActivityTypeItem(type: t) }
                    }
                } label: {
                    Label(received ? "Adicionar sem concluir" : "Adicionar atividade", systemImage: "plus")
                }
                // Campo cinza de adicionar, sem o texto azul de link.
                .orvyaAddField()
                .accessibilityLabel(received ? "Adicionar atividade sem concluir a publicação" : "Adicionar atividade")
                .accessibilityIdentifier("publications.adicionarAtividade")
            }
        } header: {
            Text(received && !(suggestions ?? []).isEmpty ? "Sugestões a partir do texto" : "Atividades")
        } footer: {
            if received, !visible.isEmpty { Text("As atividades já criadas aparecem acima; concluir registra a publicação no processo.") }
        }
    }

    // MARK: Texto

    @ViewBuilder private func textSection(_ p: Publication) -> some View {
        let text = PubText.plain(p.content)
        let hasRules = !PubText.marks(in: text, query: nil, rules: true).isEmpty
        Section {
            InfoRow(label: p.source == "DJEN" ? "Disponibilizada em" : "Data da publicação", value: BR.date(p.publishedAt, timeZone: tz))
            InfoRow(label: "Diário", value: p.journal)
            InfoRow(label: "Origem", value: p.sourceLabel)
            if let s = p.search {
                InfoRow(label: "Pesquisa", value: [s.name, s.oabNumber.map { "OAB/\(s.oabUf ?? "") \($0)" }].compactMap { $0 }.joined(separator: " · "))
            }
            InfoRow(label: "Recebida em", value: p.createdAt.map { BR.dateTime($0, timeZone: tz) })
            if let who = p.treatedByName, let at = p.treatedAt, p.statusValue != .received {
                InfoRow(label: p.statusValue == .assigned ? "Concluída por" : "Dispensada por", value: "\(who) em \(BR.dateTime(at, timeZone: tz))")
            }
            if text.isEmpty {
                Text("Conteúdo da publicação não informado.").foregroundStyle(Color.graphite)
            } else {
                if hasRules {
                    Toggle("Destacar prazos e datas", isOn: $highlight)
                        .accessibilityIdentifier("publications.destacar")
                }
                Text(PubText.highlighted(text, query: context?.query, rules: highlight))
                    .font(.orvya(.body))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("publications.texto")
            }
        } header: {
            Text("Texto da publicação")
        }
    }

    // MARK: Tratamento

    /// Concluída: o atalho para o processo, no fim da página. Recebida ou dispensada, as ações ficam nas pílulas fixas
    /// do rodapé (`bottomActions`) e "Não é do escritório" no menu de mais ações do topo.
    @ViewBuilder private func actionsSection(_ p: Publication) -> some View {
        if p.statusValue == .assigned || p.statusValue == nil {
            if let m = p.matter {
                Section { RouteLink(AppRoute.matter(id: m.id, tab: "events")) { Text("Ver no processo") } }
            } else if !readOnly {
                Section { Text("Concluída sem processo vinculado.").foregroundStyle(Color.graphite) }
            }
        }
    }

    /// Ações da publicação fixas no rodapé, em pílula, no padrão dos botões do app (pedido do dono do produto em
    /// 03/12/2026): recebida, "Dispensar" e "Concluir"; dispensada, "Restaurar".
    private var hasBottomActions: Bool {
        guard !readOnly, let s = publication?.statusValue else { return false }
        return s == .received || s == .rejected
    }

    @ViewBuilder private var bottomActions: some View {
        if let p = publication {
            switch p.statusValue {
            case .received:
                pill("Dispensar", action: .discard, style: .secondary) { confirmDiscard = true }
                    .accessibilityIdentifier("publications.dispensar")
                pill("Concluir", action: .complete, style: .primary) { requestComplete(p) }
                    .accessibilityIdentifier("publications.concluir")
            case .rejected:
                pill("Restaurar", action: .restore, style: .primary) { Task { await act(.restore) } }
                    .accessibilityIdentifier("publications.restaurar")
            default:
                EmptyView()
            }
        }
    }

    private enum PillStyle { case primary, secondary }

    @ViewBuilder private func pill(_ title: String, action: PublicationBulkAction, style: PillStyle, perform: @escaping () -> Void) -> some View {
        let button = Button(action: perform) {
            if busy == action { ProgressView().accessibilityLabel(title) } else { Text(title) }
        }
        .disabled(busy != nil)
        switch style {
        case .primary: button.buttonStyle(.orvyaPrimary)
        case .secondary: button.buttonStyle(.orvyaSecondary)
        }
    }

    /// "Não é do escritório" (excluir do aplicativo), no menu de mais ações: recebida ou dispensada, fora da leitura.
    private var canExclude: Bool {
        guard !readOnly, let s = publication?.statusValue else { return false }
        return s == .received || s == .rejected
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if let p = publication {
            ToolbarItemGroup(placement: .topBarTrailing) { Group {
                Button { if let prev = neighbors?.previousId { go(prev) } } label: { Image(systemName: "chevron.up") }
                    .disabled(neighbors?.previousId == nil)
                    .accessibilityLabel("Publicação anterior")
                    .accessibilityIdentifier("publications.anterior")
                Button { if let next = neighbors?.nextId { go(next) } } label: { Image(systemName: "chevron.down") }
                    .disabled(neighbors?.nextId == nil)
                    .accessibilityLabel("Próxima publicação")
                    .accessibilityIdentifier("publications.proxima")
                copyMenu(p)
            }.orvyaHeaderTint() }
        }
    }

    /// Mais ações: copiar o número do processo e o texto (antes eram ícones pequenos nos cabeçalhos das seções) e, por
    /// último, "Não é do escritório" (antes um botão no fim da página). O compartilhar do texto saiu a pedido do dono do
    /// produto (30/11/2026): o app não tem botões de encaminhar conteúdo.
    @ViewBuilder private func copyMenu(_ p: Publication) -> some View {
        let text = PubText.plain(p.content)
        if p.processNumber != nil || !text.isEmpty || canExclude {
            Menu {
                if let number = p.processNumber {
                    Button { pubCopy(number, message: "Número do processo copiado.", toasts: toasts) } label: {
                        Label("Copiar número do processo", systemImage: OrvyaIcon.copy)
                    }
                }
                if !text.isEmpty {
                    Button { pubCopy(text, message: "Texto da publicação copiado.", toasts: toasts) } label: {
                        Label("Copiar texto", systemImage: OrvyaIcon.copy)
                    }
                }
                if canExclude {
                    Section {
                        Button(role: .destructive) { confirmExclude = true } label: {
                            Label("Não é do escritório", systemImage: "xmark.bin")
                        }
                        .disabled(busy != nil)
                        .accessibilityIdentifier("publications.naoEDoEscritorio")
                    }
                }
            } label: {
                Label("Mais ações", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("publications.detalhe.mais")
        }
    }

    private var pendingSuggestions: [PublicationSuggestion] {
        (suggestions ?? []).filter { $0.type == ActivityType.deadline.rawValue || $0.type == ActivityType.hearing.rawValue }
    }

    private var pendingMessage: String {
        let pending = pendingSuggestions
        guard let first = pending.first else { return "" }
        let what: String
        if pending.count == 1 {
            if first.type == ActivityType.deadline.rawValue {
                what = "um prazo (\(first.dueDate.map { "vence em \(BR.date($0))" } ?? first.title))"
            } else {
                what = "uma audiência"
            }
        } else {
            what = "\(pending.count) prazos ou audiências"
        }
        return "O texto indica \(what). Concluir agora não cria nenhuma atividade na agenda."
    }

    private func requestComplete(_ p: Publication) {
        // O texto indica prazo ou audiência e nada foi criado: conclui só depois de confirmar.
        if !pendingSuggestions.isEmpty, (p.activities ?? []).isEmpty, p.activitiesCount == 0 {
            confirmComplete = true
        } else {
            Task { await act(.complete) }
        }
    }

    private func listStatus(_ p: Publication) -> PublicationStatus {
        context?.status ?? p.statusValue ?? .received
    }

    // MARK: Dados

    private func go(_ target: String) {
        treated = nil
        changingMatter = false
        matterChoice = nil
        matterError = nil
        suggestions = nil
        neighbors = nil
        publication = nil
        loadError = nil
        currentId = target
    }

    private func load() async {
        do {
            let p = try await service.detail(id: id)
            publication = p
            loadError = nil
            await loadExtras(p)
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if publication == nil { loadError = error } else { toasts.error(error) }
        }
    }

    private func refreshQuietly() async {
        do {
            let p = try await service.detail(id: id)
            publication = p
            await loadNeighbors(p)
        } catch APIError.cancelled {
        } catch {
            toasts.error(error)
        }
    }

    private func loadExtras(_ p: Publication) async {
        await loadNeighbors(p)
        if p.statusValue == .received, suggestions == nil {
            suggestionsLoading = true
            defer { suggestionsLoading = false }
            do {
                suggestions = try await service.suggestions(id: p.id)
            } catch APIError.cancelled {
                // A tarefa da carga é cancelada quando a tela sai de "Carregando…" (a da página recomeça): sem resposta,
                // a próxima carga tenta de novo. Antes ficava a lista vazia e as sugestões do texto não apareciam.
            } catch is CancellationError {
            } catch {
                suggestions = []
            }
        }
    }

    private func loadNeighbors(_ p: Publication) async {
        let status = listStatus(p)
        neighbors = try? await service.neighbors(id: p.id, status: status, query: context?.query, period: context?.period ?? .all)
    }

    private func link(_ matterId: String) async {
        guard !linking else { return }
        linking = true
        defer { linking = false }
        do {
            let updated = try await service.link(id: id, matterId: matterId)
            publication = updated
            changingMatter = false
            matterChoice = nil
            matterError = nil
            toasts.success(updated.matter.map { "Publicação vinculada ao processo \($0.label)." } ?? "Publicação vinculada ao processo.")
        } catch let e as APIError {
            matterError = e.fieldMessages["matterId"]
            toasts.error(e)
        } catch {
            toasts.error(error)
        }
    }

    private func act(_ action: PublicationBulkAction) async {
        guard busy == nil, let p = publication else { return }
        busy = action
        defer { busy = nil }
        do {
            switch action {
            case .complete: publication = try await service.complete(id: p.id)
            case .discard: publication = try await service.discard(id: p.id)
            case .restore: publication = try await service.restore(id: p.id)
            case .exclude:
                _ = try await service.exclude(id: p.id)
                toasts.success("A publicação foi excluída do aplicativo.")
                if let next = neighbors?.nextId ?? neighbors?.previousId { go(next) } else { dismiss() }
                return
            }
            switch action {
            case .complete: toasts.success("A publicação foi concluída.")
            case .discard: toasts.success("A publicação foi dispensada.")
            default: toasts.success("A publicação voltou para Recebidas.")
            }
            treated = action
            if let updated = publication { await loadNeighbors(updated) }
        } catch {
            toasts.error(error)
        }
    }
}

/// Pílulas fixas no rodapé da página só quando há ação (recebida ou dispensada, fora da leitura).
private struct PublicationBottomActions<Bar: View>: ViewModifier {
    let enabled: Bool
    @ViewBuilder var bar: () -> Bar

    func body(content: Content) -> some View {
        if enabled {
            content.orvyaBottomBar(bar)
        } else {
            content
        }
    }
}
