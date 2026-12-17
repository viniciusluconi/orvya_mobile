import OrvyaKit
import SwiftUI

/// Página da publicação (web: PublicationDetailPage): texto completo selecionável com prazos e datas em destaque,
/// dados, processo (vincular, sugestão pelo número, buscar e vincular nos tribunais), atividades sugeridas e criadas,
/// triagem do Assistente, tratamento (concluir, dispensar, restaurar, não é do escritório) e anterior/próxima da lista.
struct PublicationDetailScreen: View {
    private let initialId: String
    private let context: PubListContext?

    init(id: String) {
        initialId = id
        context = nil
    }

    init(id: String, context: PubListContext?) {
        initialId = id
        self.context = context
    }

    @Environment(SessionStore.self) private var session

    var body: some View {
        if session.me?.feature("publications") == false || session.member?.can(.publicationsAccess) != true {
            PubLockedState(title: "Você não tem acesso às publicações",
                           message: "Seu perfil ou o plano do escritório não permite ver publicações.")
                .navigationTitle("Publicação")
                .navigationBarTitleDisplayMode(.inline)
        } else {
            PubDetailHost(initialId: initialId, context: context)
        }
    }
}

/// Estado da página (a publicação atual muda ao navegar pela anterior/próxima).
@MainActor
@Observable
final class PubDetailModel {
    let service: PublicationsService
    let lawsuits: LawsuitSearchService
    let context: PubListContext?
    private(set) var currentId: String
    private(set) var publication: Publication?
    private(set) var loadError: Error?
    private(set) var neighbors: PublicationNeighbors?
    private(set) var suggestions: [PublicationSuggestion]?
    private(set) var suggestionsLoading = false
    var treated: PubAction?
    private(set) var busy: PubAction?
    private(set) var autoLinking = false

    init(client: APIClient, id: String, context: PubListContext?) {
        service = PublicationsService(client: client)
        lawsuits = LawsuitSearchService(client: client)
        currentId = id
        self.context = context
    }

    var listStatus: PublicationStatus { context?.status ?? publication?.statusValue ?? .received }

    func go(_ id: String) {
        treated = nil
        suggestions = nil
        neighbors = nil
        publication = nil
        loadError = nil
        currentId = id
    }

    func load() async {
        do {
            let p = try await service.detail(id: currentId)
            publication = p
            loadError = nil
            await loadNeighbors()
            await loadSuggestions()
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if publication == nil { loadError = error }
        }
    }

    func refresh() async throws {
        publication = try await service.detail(id: currentId)
        await loadNeighbors()
    }

    func loadNeighbors() async {
        guard let p = publication else { return }
        neighbors = try? await service.neighbors(id: p.id, status: listStatus, query: context?.query, period: context?.period ?? .all)
    }

    private func loadSuggestions() async {
        guard let p = publication, p.statusValue == .received, suggestions == nil else { return }
        suggestionsLoading = true
        defer { suggestionsLoading = false }
        do {
            suggestions = try await service.suggestions(id: p.id)
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            suggestions = []
        }
    }

    /// Prazos e audiências indicados pelo texto (a conclusão sem atividades pede confirmação).
    var pendingSuggestions: [PublicationSuggestion] {
        (suggestions ?? []).filter { $0.type == ActivityType.deadline.rawValue || $0.type == ActivityType.hearing.rawValue }
    }

    var needsCompleteConfirmation: Bool {
        guard let p = publication else { return false }
        return !pendingSuggestions.isEmpty && (p.activities ?? []).isEmpty && p.activitiesCount == 0
    }

    var pendingMessage: String {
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

    func link(matterId: String) async throws -> Publication {
        let updated = try await service.link(id: currentId, matterId: matterId)
        publication = updated
        return updated
    }

    func setPublication(_ p: Publication) { publication = p }

    /// Conclui, dispensa ou restaura (a exclusão é tratada por quem chama).
    func act(_ action: PubAction) async throws {
        guard busy == nil, let p = publication else { return }
        busy = action
        defer { busy = nil }
        switch action {
        case .complete: publication = try await service.complete(id: p.id)
        case .discard: publication = try await service.discard(id: p.id)
        case .restore: publication = try await service.restore(id: p.id)
        case .exclude: _ = try await service.exclude(id: p.id)
        }
        if action != .exclude {
            treated = action
            await loadNeighbors()
        }
    }

    enum AutoLinkOutcome {
        case linked(String)
        case pending
        case notFound(String)
    }

    /// "Buscar e vincular processo" (autoLinkMatter do web): busca o número nos tribunais, cadastra o processo encontrado
    /// (sem monitorar) e vincula a publicação.
    func autoLink() async throws -> AutoLinkOutcome {
        guard let p = publication, let raw = p.cnjNumber, !autoLinking else { return .notFound("Publicação sem número de processo.") }
        autoLinking = true
        defer { autoLinking = false }
        let cnj = LawsuitSearchCNJ.digits(raw)
        let created = try await lawsuits.create(.cnj([cnj]), idempotencyKey: UUID().uuidString)
        guard let searchId = created.items.first?.id else { return .notFound("A busca não foi iniciada.") }
        var search: LawsuitSearch?
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline {
            let current = try await lawsuits.detail(id: searchId)
            search = current
            if !LawsuitSearchLimits.pendingStatuses.contains(current.status) { break }
            try await Task.sleep(nanoseconds: 3_000_000_000)
        }
        guard let search, !LawsuitSearchLimits.pendingStatuses.contains(search.status) else { return .pending }
        let result = search.result.first { LawsuitSearchCNJ.digits($0.cnjNumber ?? "") == cnj } ?? search.result.first
        var matterId = search.matterId ?? result?.importedMatterId
        if matterId == nil, let result {
            let imported = try await lawsuits.importResult(id: searchId, resultIndex: result.resultIndex, monitor: false)
            matterId = imported.id
        }
        guard let matterId else {
            let message = search.status == "FAILED"
                ? (search.errorMessage ?? "Não foi possível consultar os tribunais agora.")
                : "Processo não encontrado nos tribunais."
            return .notFound(message)
        }
        publication = try await service.link(id: currentId, matterId: matterId)
        return .linked(matterId)
    }
}

/// Itens de folha da página.
private enum PubDetailSheet: Identifiable {
    case assign
    case activity(PubSuggested?, ActivityType)

    var id: String {
        switch self {
        case .assign: "assign"
        case let .activity(s, t): "activity.\(t.rawValue).\(s?.title ?? "")"
        }
    }
}

private struct PubDetailHost: View {
    let initialId: String
    let context: PubListContext?
    @Environment(SessionStore.self) private var session
    @State private var model: PubDetailModel?

    var body: some View {
        Group {
            if let model {
                PubDetailView(model: model)
            } else {
                OLoadingView(message: "Carregando publicação…")
            }
        }
        .task {
            if model == nil { model = PubDetailModel(client: session.client, id: initialId, context: context) }
        }
    }
}

private struct PubDetailView: View {
    @Bindable var model: PubDetailModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: PubDetailSheet?
    @State private var confirmComplete = false
    @State private var confirmDiscard = false
    @State private var confirmExclude = false
    @State private var appeared = false
    @State private var badges = Badges.shared

    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        Group {
            if let p = model.publication {
                page(p)
            } else if let error = model.loadError {
                errorState(error)
            } else {
                OLoadingView(message: "Carregando publicação…")
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle(model.publication.map { "Publicação de \(BR.date($0.publishedAt, timeZone: tz))" } ?? "Publicação")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task(id: model.currentId) { await model.load() }
        .onAppear {
            // De volta de uma atividade aberta daqui: a lista de atividades se atualiza.
            if appeared { Task { await refreshQuietly() } } else { appeared = true }
        }
        .sheet(item: $sheet, onDismiss: { Task { await refreshQuietly() } }) { item in
            sheetView(item)
        }
        .confirmationDialog("Concluir sem criar atividades?", isPresented: $confirmComplete, titleVisibility: .visible) {
            Button("Concluir sem atividades") { Task { await act(.complete) } }
            Button("Voltar", role: .cancel) {}
        } message: {
            Text(model.pendingMessage)
        }
        .confirmationDialog(PubAction.confirmTitle(.discard, count: 1), isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Dispensar") { Task { await act(.discard) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(PubAction.confirmMessage(.discard, count: 1))
        }
        .confirmationDialog(PubAction.confirmTitle(.exclude, count: 1), isPresented: $confirmExclude, titleVisibility: .visible) {
            Button("Excluir do aplicativo", role: .destructive) { Task { await act(.exclude) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(PubAction.confirmMessage(.exclude, count: 1))
        }
    }

    @ViewBuilder private func errorState(_ error: Error) -> some View {
        if let e = error as? APIError, e.isNotFound || e.isForbidden {
            OEmptyState(icon: .fileSlash, title: "Publicação não encontrada",
                        message: "Ela pode ter sido excluída do aplicativo ou você não tem acesso a ela.")
        } else {
            OErrorState(error: error) { await model.load() }
        }
    }

    @ViewBuilder private func sheetView(_ item: PubDetailSheet) -> some View {
        if let p = model.publication {
            switch item {
            case .assign:
                PubAssignSheet(publication: p, title: "Criar atividades e concluir") { _ in
                    model.treated = .complete
                    afterChange()
                }
            case let .activity(preset, type):
                PubActivitySheet(publication: p, type: type, presetTitle: preset?.title, presetDue: preset?.dueDate,
                                 presetStart: preset?.startAt, presetNote: preset?.note) {
                    ChangeFeed.shared.bump(.activities)
                }
            }
        }
    }

    // MARK: Página

    private func page(_ p: Publication) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                PubDetailHeader(publication: p, tz: tz, neighbors: model.neighbors, listStatus: model.listStatus,
                                onOpenMatter: openMatterAction(p), onAsk: askAction(p))
                if let treated = model.treated { treatedBanner(treated) }
                if badges.assistantVisible, let status = badges.assistantStatus {
                    PubCaptainCard(publication: p, status: status, readOnly: readOnly) { suggestion in
                        sheet = .activity(suggestion, suggestion.type)
                    }
                    .id(p.id)
                }
                PubMatterCard(model: model, readOnly: readOnly)
                PubActivitiesCard(publication: p, model: model, readOnly: readOnly,
                                  onAssign: { sheet = .assign },
                                  onAdd: { type in sheet = .activity(nil, type) })
                PubTextCard(publication: p, tz: tz, query: model.context?.query)
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await refreshQuietly() }
        .safeAreaInset(edge: .bottom) { bottomBar(p) }
        .accessibilityIdentifier("publication.detail")
    }

    private func treatedBanner(_ action: PubAction) -> some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            OBanner(treatedText(action), tone: .success)
            HStack {
                if let next = model.neighbors?.nextId {
                    OButton("Ir para a próxima", icon: .arrowRight, variant: .outline, size: .small) { model.go(next) }
                        .accessibilityIdentifier("publication.next.after")
                } else {
                    OButton("Voltar para a lista", icon: .arrowLeft, variant: .outline, size: .small) { dismiss() }
                }
                Spacer()
            }
        }
    }

    private func treatedText(_ action: PubAction) -> String {
        switch action {
        case .complete: "Publicação concluída."
        case .discard: "Publicação dispensada. Ela fica na aba Dispensadas e pode ser restaurada."
        case .restore: "A publicação voltou para Recebidas."
        case .exclude: "A publicação foi excluída do aplicativo."
        }
    }

    @ViewBuilder private func bottomBar(_ p: Publication) -> some View {
        if !readOnly, p.statusValue == .received || p.statusValue == .rejected {
            HStack(spacing: OSpace.sm) {
                if p.statusValue == .received {
                    OButton("Dispensar", icon: .archive, variant: .secondary, fullWidth: true, isLoading: model.busy == .discard) {
                        confirmDiscard = true
                    }
                    .accessibilityIdentifier("publication.discard")
                    OButton("Concluir", icon: .check, fullWidth: true, isLoading: model.busy == .complete) {
                        if model.needsCompleteConfirmation { confirmComplete = true } else { Task { await act(.complete) } }
                    }
                    .accessibilityIdentifier("publication.complete")
                } else {
                    OButton("Restaurar", icon: .undo, fullWidth: true, isLoading: model.busy == .restore) {
                        Task { await act(.restore) }
                    }
                    .accessibilityIdentifier("publication.restore")
                }
            }
            .disabled(model.busy != nil)
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.md)
            .background(Color.oSurface)
            .overlay(alignment: .top) { ODivider() }
        }
    }

    // MARK: Barra

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if let p = model.publication {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { if let prev = model.neighbors?.previousId { model.go(prev) } } label: {
                    IconView(.angleUp, size: 20)
                }
                .disabled(model.neighbors?.previousId == nil)
                .accessibilityLabel("Publicação anterior")
                .accessibilityIdentifier("publication.previous")
                Button { if let next = model.neighbors?.nextId { model.go(next) } } label: {
                    IconView(.angleDown, size: 20)
                }
                .disabled(model.neighbors?.nextId == nil)
                .accessibilityLabel("Próxima publicação")
                .accessibilityIdentifier("publication.next")
                moreMenu(p)
            }
        }
    }

    private func moreMenu(_ p: Publication) -> some View {
        let text = PubText.plain(p.content)
        let canExclude = !readOnly && (p.statusValue == .received || p.statusValue == .rejected)
        return Menu {
            if let number = p.processNumber {
                Button { pubCopy(number, message: "Número do processo copiado.", toasts: toasts) } label: {
                    pubLabel("Copiar número do processo", .copy)
                }
            }
            if !text.isEmpty {
                Button { pubCopy(text, message: "Texto da publicação copiado.", toasts: toasts) } label: {
                    pubLabel("Copiar texto", .copy)
                }
            }
            if badges.assistantVisible {
                Button { askAssistant(p) } label: { pubLabel("Perguntar ao Assistente", .captain) }
                    .accessibilityIdentifier("publication.ask")
            }
            if canExclude {
                Section {
                    Button(role: .destructive) { confirmExclude = true } label: { pubLabel("Não é do escritório", .trashAlt) }
                        .disabled(model.busy != nil)
                        .accessibilityIdentifier("publication.exclude")
                }
            }
        } label: {
            IconView(.ellipsisV, size: 20)
        }
        .accessibilityLabel("Mais ações")
        .accessibilityIdentifier("publication.more")
    }

    private func openMatterAction(_ p: Publication) -> (() -> Void)? {
        guard let id = p.matter?.id else { return nil }
        return { router.push(.matter(id: id)) }
    }

    private func askAction(_ p: Publication) -> (() -> Void)? {
        guard badges.assistantVisible else { return nil }
        return { askAssistant(p) }
    }

    private func askAssistant(_ p: Publication) {
        router.push(.assistantChat(id: nil, draft: .publication(id: p.id, label: "Publicação de \(BR.date(p.publishedAt, timeZone: tz))")))
    }

    // MARK: Dados

    private func refreshQuietly() async {
        do {
            try await model.refresh()
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            toasts.error(error)
        }
    }

    private func afterChange() {
        ChangeFeed.shared.bump(.publications)
        ChangeFeed.shared.bump(.matters)
        Task { await Badges.shared.refreshPublications() }
    }

    private func act(_ action: PubAction) async {
        do {
            try await model.act(action)
            toasts.success(action.singleSuccess)
            afterChange()
            if action == .exclude {
                if let next = model.neighbors?.nextId ?? model.neighbors?.previousId { model.go(next) } else { dismiss() }
            }
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Cabeçalho

/// Cabeçalho da publicação num cartão: título, diário, número do processo, posição na lista e as ações rápidas em
/// círculos (copiar o número, abrir o processo, perguntar ao Assistente).
private struct PubDetailHeader: View {
    let publication: Publication
    let tz: TimeZone
    let neighbors: PublicationNeighbors?
    let listStatus: PublicationStatus
    var onOpenMatter: (() -> Void)?
    var onAsk: (() -> Void)?
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        let p = publication
        VStack(alignment: .leading, spacing: OSpace.sm) {
            if let s = p.statusValue {
                OBadge(s.label, tone: PubStyle.tone(s))
            }
            Text("Publicação de \(BR.date(p.publishedAt, timeZone: tz))")
                .font(.oTitle)
                .foregroundStyle(Color.oText)
                .accessibilityAddTraits(.isHeader)
            if let j = p.journal, !j.isEmpty {
                Text(j).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            }
            if let number = p.processNumber {
                Text(number).font(.oCalloutMedium).monospacedDigit().foregroundStyle(Color.oText).textSelection(.enabled)
            }
            if let n = neighbors, let position = n.position, n.total > 0 {
                Text("\(position) de \(n.total) na lista de \(listStatus.tabLabel.lowercased())")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
            }
            if p.processNumber != nil || onOpenMatter != nil || onAsk != nil {
                HStack(alignment: .top, spacing: OSpace.lg) {
                    if let number = p.processNumber {
                        Button { pubCopy(number, message: "Número do processo copiado.", toasts: toasts) } label: {
                            PubHeaderActionLabel(title: "Copiar nº", icon: .copy)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Copiar número do processo")
                    }
                    if let onOpenMatter {
                        Button(action: onOpenMatter) { PubHeaderActionLabel(title: "Processo", icon: .folder) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Abrir processo")
                    }
                    if let onAsk {
                        Button(action: onAsk) { PubHeaderActionLabel(title: "Assistente", icon: .captain) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Perguntar ao Assistente")
                    }
                }
                .padding(.top, OSpace.xs)
            }
        }
        .oCard()
    }
}

/// Ação rápida do cabeçalho: círculo branco de 44 pt com contorno fino, ícone 20 e o rótulo embaixo.
private struct PubHeaderActionLabel: View {
    let title: String
    let icon: OIcon

    var body: some View {
        VStack(spacing: 6) {
            IconView(icon, size: 20)
                .foregroundStyle(Color.oText)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.oSurface))
                .overlay(Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            Text(title).font(.oCaption).foregroundStyle(Color.oText).lineLimit(1)
        }
        .frame(minWidth: 56)
        .contentShape(Rectangle())
    }
}
