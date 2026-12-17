import OrvyaKit
import SwiftUI

/// Assinatura digital (`/app/odsign`): o espelho da conta ODSign do escritório. Situações com contadores (ação
/// necessária, rascunhos, em curso, concluídos, expirando, encerrados e excluídos), pesquisa, enviados por mim e
/// processo, atualizar com o ODSign, exportar CSV, ações de cada envelope e em lote, novo envelope e configurações.
struct SignaturesScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: SigListModel?

    var body: some View {
        Group {
            if let model {
                SigHomeView(model: model)
            } else {
                OLoadingView()
            }
        }
        .task { if model == nil { model = SigListModel(client: session.client) } }
    }
}

@MainActor
@Observable
final class SigListModel {
    let service: OdsignService
    let connection: Loader<OdsignConnection>
    var query = OdsignListQuery()
    var search = ""
    var matterFilter: PickedEntity?
    var counts: OdsignCounts?
    @ObservationIgnored private(set) var loader: PagedLoader<OdsignEnvelope>!

    init(client: APIClient) {
        let service = OdsignService(client: client)
        self.service = service
        connection = Loader { try await service.connection() }
        loader = PagedLoader { [weak self] cursor in
            guard let self else { throw APIError.cancelled }
            return try await self.service.envelopes(self.query, cursor: cursor)
        }
    }

    func refreshCounts() async {
        if let c = try? await service.counts() { counts = c }
    }

    func reloadAll() async {
        await connection.load()
        await refreshCounts()
        await loader.reload()
    }

    var narrowed: Bool { query.q != nil || query.sender != "all" || query.matterId != nil }
    var filtered: Bool { narrowed || query.folder != "all" }

    func clearFilters() {
        search = ""
        matterFilter = nil
        var q = OdsignListQuery()
        q.sort = query.sort
        q.dir = query.dir
        query = q
    }
}

private struct SigHomeView: View {
    let model: SigListModel

    var body: some View {
        OAsyncContent(model.connection) { c in
            if c.hasMirror {
                SigEnvelopesList(model: model, connection: c)
            } else {
                SigNotConnectedView(connection: c) { await model.connection.load() }
            }
        }
        .oScreenBackground()
    }
}

private struct SigEnvelopesList: View {
    @Bindable var model: SigListModel
    let connection: OdsignConnection

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router

    @State private var center = SigActionCenter()
    @State private var selecting = false
    @State private var selection = Set<String>()
    @State private var bulkVoid = false
    @State private var bulkLink = false
    @State private var bulkDelete = false
    @State private var bulkRunning = false
    @State private var showMatterFilter = false
    @State private var showSettings = false
    @State private var syncing = false

    private static let folders: [(value: String, label: String)] = [
        ("all", "Todos"), ("action", "Ação necessária"), ("drafts", "Rascunhos"), ("progress", "Em curso"),
        ("completed", "Concluídos"), ("expiring", "Expiram em breve"), ("closed", "Encerrados"), ("deleted", "Excluídos"),
    ]

    private var loader: PagedLoader<OdsignEnvelope> { model.loader }
    private var service: OdsignService { model.service }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var connected: Bool { connection.connected }
    private var writable: Bool { center.writable(connected: connected, readOnly: readOnly) }
    private var timeZone: TimeZone { session.me?.timeZone ?? .current }
    private var importing: Bool { connected && connection.lastSyncAt == nil }

    var body: some View {
        base
            .sheet(item: $center.compose) { seed in
                EnvelopeComposeSheet(seed: seed) { id in router.push(.envelope(id: id)) }
            }
            .sheet(item: $center.voiding) { e in
                SigReasonSheet(title: center.voidAndDelete ? "Anular e excluir envelope" : "Anular envelope",
                               message: SigActionCenter.voidMessage(e, remove: center.voidAndDelete),
                               confirmTitle: center.voidAndDelete ? "Anular e excluir" : "Anular") { reason in
                    await voidEnvelope(e, reason: reason, remove: center.voidAndDelete)
                }
            }
            .sheet(item: $center.linking) { detail in
                SigLinkSheet(detail: detail) { _ in }
            }
            .sheet(isPresented: $bulkVoid) { bulkVoidSheet }
            .sheet(isPresented: $bulkLink) { bulkLinkSheet }
            .sheet(isPresented: $showMatterFilter) {
                SigMatterFilterSheet(current: model.matterFilter) { matter in
                    model.matterFilter = matter
                    model.query.matterId = matter?.id
                }
            }
            .navigationDestination(isPresented: $showSettings) { SigSettingsScreen() }
            .filePreview(center.previewer)
    }

    private var bulkVoidSheet: some View {
        SigReasonSheet(title: selection.count == 1 ? "Anular 1 envelope" : "Anular \(selection.count) envelopes",
                       message: "Os links de assinatura deixam de funcionar e quem já recebeu o convite é avisado, com o motivo. Não dá para desfazer.",
                       confirmTitle: "Anular") { reason in
            let service = service
            await bulk("Envelopes anulados", when: { $0.isActive && $0.voidable }) { e in
                _ = try await service.void(id: e.id, reason: reason)
            }
            return true
        }
    }

    private var bulkLinkSheet: some View {
        SigBulkLinkSheet(count: selection.count) { contactId, matterId in
            let service = service
            await bulk("Vínculos salvos", when: { $0.isActive }) { e in
                _ = try await service.link(id: e.id, contactId: contactId.map { PlatformNullable($0) },
                                           matterId: matterId.map { PlatformNullable($0) }, autoArchive: nil)
            }
        }
    }

    private var base: some View {
        list
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) {
                if selecting { selectionBar }
            }
            .task(id: model.query) {
                selection = []
                await loader.reload()
                await model.refreshCounts()
            }
            .task(id: model.search) {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                let term = model.search.trimmingCharacters(in: .whitespaces)
                if (model.query.q ?? "") != term { model.query.q = term.isEmpty ? nil : term }
            }
            .task(id: importing) {
                // Primeira abertura depois de conectar: a importação roda no servidor; a lista se atualiza por um tempo.
                guard importing else { return }
                for _ in 0..<24 {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    guard !Task.isCancelled else { return }
                    await model.reloadAll()
                    if model.connection.value?.lastSyncAt != nil { return }
                }
            }
            .task { await Badges.shared.refreshEnvelopes() }
            .onChange(of: ChangeFeed.shared.version(for: .envelopes)) { _, _ in
                Task {
                    await loader.reload()
                    await model.refreshCounts()
                    await Badges.shared.refreshEnvelopes()
                }
            }
            .confirmationDialog(SigActionCenter.deleteTitle(center.deleting), isPresented: isPresent($center.deleting),
                                titleVisibility: .visible, presenting: center.deleting) { e in
                Button("Excluir", role: .destructive) { Task { await deleteEnvelope(e) } }
                Button("Cancelar", role: .cancel) {}
            } message: { e in
                Text(SigActionCenter.deleteMessage(e))
            }
            .confirmationDialog(selection.count == 1 ? "Excluir 1 envelope?" : "Excluir \(selection.count) envelopes?",
                                isPresented: $bulkDelete, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) { Task { await bulkDeleteSelected() } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Os envelopes vão para os Excluídos, de onde podem voltar; na conta ODSign, continuam como estão. Os em curso ficam de fora: anule antes.")
            }
    }

    // MARK: Lista

    private var list: some View {
        List(selection: $selection) {
            Section {
                // Avisos, busca e filtros na largura toda, sobre o fundo cinza (fora dos cartões).
                header
                    .padding(.horizontal, -OSpace.page)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .selectionDisabled()
            }
            states
            if !loader.items.isEmpty {
                // Linhas num cartão branco arredondado, com divisórias finas.
                Section {
                    ForEach(loader.items) { e in row(e) }
                }
            }
            if loader.isLoadingMore {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .selectionDisabled()
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OSpace.md)
        .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .environment(\.editMode, .constant(selecting ? .active : .inactive))
        .environment(\.defaultMinListRowHeight, 1)
        .scrollDismissesKeyboard(.immediately)
        .refreshable {
            if connected { _ = try? await service.sync() }
            await model.reloadAll()
        }
        .accessibilityIdentifier("odsign.list")
    }

    @ViewBuilder
    private var states: some View {
        if !loader.loadedOnce && loader.isLoading {
            Section {
                OSkeletonList()
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.oSurface)
                    .selectionDisabled()
            }
        } else if let error = loader.error, loader.items.isEmpty {
            OErrorState(error: error) { await loader.reload() }
                .frame(minHeight: 320)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .selectionDisabled()
        } else if loader.loadedOnce && loader.items.isEmpty {
            emptyState
                .frame(minHeight: 320)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .selectionDisabled()
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !model.filtered {
            OEmptyState(icon: .fileSignature, title: "Nenhum envelope ainda",
                        message: writable ? "Envie um documento para os destinatários assinarem." : nil,
                        actionTitle: writable ? "Enviar para assinatura" : nil,
                        action: writable ? { center.compose = SigComposeSeed() } : nil)
        } else if model.query.folder == "deleted" && !model.narrowed {
            OEmptyState(icon: .trashAlt, title: "Nenhum envelope excluído", actionTitle: "Ver todos os envelopes",
                        action: { model.clearFilters() })
        } else {
            OEmptyState(icon: .search, title: "Nenhum envelope encontrado", actionTitle: "Limpar filtros",
                        action: { model.clearFilters() })
        }
    }

    private func row(_ e: OdsignEnvelope) -> some View {
        NavigationLink(value: AppRoute.envelope(id: e.id)) {
            SigEnvelopeRow(envelope: e, timeZone: timeZone)
        }
        .tag(e.id)
        .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
        .listRowSeparatorTint(Color.oBorderSubtle)
        .listRowBackground(Color.oSurface)
        .accessibilityIdentifier("odsign.envelope.\(e.id)")
        .task { await loader.loadMoreIfNeeded(current: e) }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if let p = center.primary(e, connected: connected, readOnly: readOnly) {
                Button { Task { await runPrimary(p.key, e) } } label: { Label(p.label, icon: p.icon) }
                    .tint(Color.oPrimary)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if center.canDelete(e, connected: connected, readOnly: readOnly) {
                Button(role: .destructive) { center.askDelete(e) } label: {
                    Label(e.voidable ? "Anular e excluir" : "Excluir", icon: .trashAlt)
                }
            }
        }
        .contextMenu { rowMenu(e) }
    }

    // MARK: Cabeçalho

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: OSpace.sm) {
                SigConnectionBanner(connection: connection)
                if importing {
                    OBanner("Os envelopes aparecem aqui conforme chegam. A lista se atualiza sozinha.",
                            title: "Importando os envelopes da conta ODSign", tone: .primary, icon: .syncAlt)
                }
                OSearchField(text: $model.search, placeholder: "Pesquisar envelopes", identifier: "odsign.search")
            }
            .padding(.horizontal, OSpace.page)
            .padding(.top, OSpace.sm)
            folderChips
            activeChips
            statusLine
        }
    }

    private var folderChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                ForEach(Self.folders, id: \.value) { folder in
                    SigFolderChip(title: folder.label, count: model.counts?.count(for: folder.value),
                                  isSelected: model.query.folder == folder.value,
                                  highlight: folder.value == "action") {
                        model.query.folder = folder.value
                    }
                    .accessibilityIdentifier("odsign.folder.\(folder.value)")
                }
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
    }

    /// Filtros como fichas: "Enviados por mim" liga e desliga; "Processo" (com a seta) abre a escolha do processo.
    private var activeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                let mine = model.query.sender == "mine"
                OChip(title: "Enviados por mim", icon: mine ? .check : nil, isSelected: mine) {
                    model.query.sender = mine ? "all" : "mine"
                }
                .accessibilityIdentifier("odsign.filter.mine")
                OChip(title: model.matterFilter.map { "Processo: \($0.label)" } ?? "Processo", icon: .folder,
                      isSelected: model.matterFilter != nil, showsChevron: true) { showMatterFilter = true }
                    .accessibilityIdentifier("odsign.filter.matter")
                if model.matterFilter != nil {
                    OChip(title: "Limpar", icon: .times) {
                        model.matterFilter = nil
                        model.query.matterId = nil
                    }
                    .accessibilityLabel("Remover filtro de processo")
                }
            }
            .padding(.horizontal, OSpace.page)
            .padding(.bottom, OSpace.sm)
        }
    }

    private var statusLine: some View {
        HStack(spacing: OSpace.sm) {
            Text(countText).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            Spacer()
            if syncing {
                Text("Atualizando…").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            } else if let last = connection.lastSyncAt {
                Text("Atualizado \(BR.relative(last))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            if connected {
                Button { Task { await sync() } } label: {
                    IconView(.syncAlt, size: 16).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(syncing)
                .accessibilityLabel("Atualizar com o ODSign")
                .accessibilityIdentifier("odsign.sync")
            }
        }
        .padding(.horizontal, OSpace.page)
        .padding(.bottom, OSpace.xs)
    }

    private var countText: String {
        if selecting {
            if selection.isEmpty { return "Toque para selecionar" }
            return selection.count == 1 ? "1 envelope selecionado" : "\(selection.count) envelopes selecionados"
        }
        let total = loader.total ?? loader.items.count
        return total == 1 ? "1 envelope" : "\(total) envelopes"
    }

    // MARK: Barra e menus

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if selecting {
                Button("OK") {
                    selecting = false
                    selection = []
                }
                .font(.inter(16, .semibold))
            } else {
                optionsMenu
            }
        }
    }

    private var optionsMenu: some View {
        Menu {
            if writable {
                Button { center.compose = SigComposeSeed() } label: { Label("Enviar para assinatura", icon: .fileSignature) }
                    .accessibilityIdentifier("odsign.new")
            }
            Section("Filtros") {
                Toggle(isOn: Binding(get: { model.query.sender == "mine" }, set: { model.query.sender = $0 ? "mine" : "all" })) {
                    Label("Enviados por mim", icon: .paperPlane)
                }
                Button { showMatterFilter = true } label: {
                    Label(model.matterFilter == nil ? "Filtrar por processo" : "Processo: \(model.matterFilter?.label ?? "")", icon: .folder)
                }
                if model.filtered {
                    Button { model.clearFilters() } label: { Label("Limpar filtros", icon: .funnelX) }
                }
            }
            Section("Ordenar") {
                Picker("Ordenar", selection: sortBinding) {
                    Text("Última alteração: mais recentes").tag("updated-desc")
                    Text("Última alteração: mais antigos").tag("updated-asc")
                    Text("Nome: A a Z").tag("subject-asc")
                    Text("Nome: Z a A").tag("subject-desc")
                    Text("Situação").tag("status-asc")
                }
            }
            Section {
                if connected {
                    Button { Task { await sync() } } label: { Label("Atualizar com o ODSign", icon: .syncAlt) }
                }
                Button { Task { await exportCSV() } } label: { Label("Exportar CSV", icon: .fileCsv) }
                if !readOnly && !loader.items.isEmpty {
                    Button { selecting = true } label: { Label("Selecionar", icon: .checkSquare) }
                }
                if connection.canManage {
                    Button { showSettings = true } label: { Label("Configurações do ODSign", icon: .cog) }
                        .accessibilityIdentifier("odsign.settings")
                }
            }
        } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 36, height: 36).contentShape(Rectangle())
        }
        .accessibilityLabel("Opções da assinatura digital")
        .accessibilityIdentifier("odsign.options")
    }

    private var sortBinding: Binding<String> {
        Binding(get: { "\(model.query.sort)-\(model.query.dir)" }, set: { value in
            let parts = value.split(separator: "-").map(String.init)
            guard parts.count == 2 else { return }
            model.query.sort = parts[0]
            model.query.dir = parts[1]
        })
    }

    @ViewBuilder
    private func rowMenu(_ e: OdsignEnvelope) -> some View {
        Button { router.push(.envelope(id: e.id)) } label: { Label("Abrir detalhes", icon: .externalLink) }
        if e.isActive {
            if writable && e.status == "created" {
                Button { Task { await runPrimary("send", e) } } label: { Label("Enviar", icon: .paperPlane) }
            }
            if writable && e.inProgress {
                Button { Task { await runPrimary("resend", e) } } label: { Label("Reenviar", icon: .`repeat`) }
            }
        }
        if connected && e.status == "completed" {
            Button { Task { await center.download(e, service: service, toasts: toasts) } } label: { Label("Baixar documento", icon: .download) }
        }
        if e.isActive {
            if writable && e.status == "completed" && e.signedDocumentId == nil {
                Button { Task { await archive(e) } } label: { Label("Salvar nos documentos do Orvya", icon: .archive) }
            }
            if !readOnly {
                Button { center.compose = SigComposeSeed(copyFrom: e.id) } label: { Label("Copiar", icon: .copy) }
                Button { Task { await openLink(e) } } label: { Label("Vincular contato ou processo", icon: .link) }
            }
            if writable && e.voidable || center.canDelete(e, connected: connected, readOnly: readOnly) {
                Divider()
            }
            if writable && e.voidable {
                Button(role: .destructive) { center.askVoid(e) } label: { Label("Anular", icon: .ban) }
            }
            if center.canDelete(e, connected: connected, readOnly: readOnly) {
                Button(role: .destructive) { center.askDelete(e) } label: { Label(e.voidable ? "Anular e excluir" : "Excluir", icon: .trashAlt) }
            }
        } else if !readOnly {
            Button { Task { await runPrimary("restore", e) } } label: { Label("Restaurar", icon: .undoAlt) }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: OSpace.md) {
            Text(countText).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            Spacer()
            Menu {
                Button { Task { await bulkSend() } } label: { Label("Enviar rascunhos", icon: .paperPlane) }
                Button { Task { await bulkResend() } } label: { Label("Reenviar convites", icon: .`repeat`) }
                Button { Task { await bulkArchive() } } label: { Label("Salvar nos documentos do Orvya", icon: .archive) }
                Button { bulkLink = true } label: { Label("Vincular contato ou processo", icon: .link) }
                Button { Task { await bulkRestore() } } label: { Label("Restaurar envelopes", icon: .undoAlt) }
                Divider()
                if writable {
                    Button(role: .destructive) { bulkVoid = true } label: { Label("Anular envelopes", icon: .ban) }
                }
                Button(role: .destructive) { bulkDelete = true } label: { Label("Excluir envelopes", icon: .trashAlt) }
            } label: {
                HStack(spacing: 6) {
                    if bulkRunning { ProgressView().controlSize(.small).tint(Color.oOnPrimary) }
                    Text(bulkRunning ? "Processando" : "Ações (\(selection.count))")
                }
                .oButtonText()
                .foregroundStyle(Color.oOnPrimary)
                .padding(.horizontal, 20)
                .frame(minHeight: OSize.control)
                .background(Capsule().fill(Color.oPrimary))
            }
            .disabled(selection.isEmpty || bulkRunning)
            .accessibilityIdentifier("odsign.batch")
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.sm)
        .background {
            Color.oSurface.ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) { ODivider() }
    }

    // MARK: Ações

    private func runPrimary(_ key: String, _ e: OdsignEnvelope) async {
        let service = service
        let id = e.id
        switch key {
        case "send":
            _ = await center.run(toasts, "Envelope enviado para assinatura.") { _ = try await service.send(id: id); return nil }
        case "resend":
            _ = await center.run(toasts, "Envelope reenviado aos destinatários.") { try await service.resend(id: id).notice }
        case "restore":
            _ = await center.run(toasts, "Envelope restaurado.") { _ = try await service.restore(id: id); return nil }
        case "download":
            await center.download(e, service: service, toasts: toasts)
        case "copy":
            center.compose = SigComposeSeed(copyFrom: id)
        default:
            break
        }
    }

    private func archive(_ e: OdsignEnvelope) async {
        let service = service
        let id = e.id
        let ok = await center.run(toasts, "Documento assinado guardado nos documentos do Orvya.") {
            _ = try await service.archive(id: id)
            return nil
        }
        if ok { ChangeFeed.shared.bump(.documents) }
    }

    private func openLink(_ e: OdsignEnvelope) async {
        do {
            center.linking = try await service.envelope(id: e.id)
        } catch {
            toasts.error(error)
        }
    }

    private func voidEnvelope(_ e: OdsignEnvelope, reason: String, remove: Bool) async -> Bool {
        let service = service
        let id = e.id
        if remove {
            return await center.run(toasts, "Envelope anulado e excluído do Orvya.") {
                let r = try await service.delete(id: id, reason: reason)
                return r.notice
            }
        }
        return await center.run(toasts, "Envelope anulado. Os destinatários já avisados recebem a notificação com o motivo.") {
            _ = try await service.void(id: id, reason: reason)
            return nil
        }
    }

    private func deleteEnvelope(_ e: OdsignEnvelope) async {
        let service = service
        let id = e.id
        center.deleting = nil
        _ = await center.run(toasts, "Envelope excluído do Orvya. Para vê-lo de novo, abra a situação Excluídos.") {
            _ = try await service.delete(id: id)
            return nil
        }
    }

    private func sync() async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        do {
            let r = try await service.sync()
            let changed = r.imported + r.updated
            toasts.success(changed > 0 ? "Lista atualizada: \(r.imported) novo(s) e \(r.updated) alterado(s)." : "A lista já estava em dia com o ODSign.")
            await model.reloadAll()
        } catch {
            toasts.error(error)
        }
    }

    private func exportCSV() async {
        let service = service
        let query = model.query
        await center.previewer.open({ try await service.exportCSV(query) }, toasts: toasts)
    }

    // MARK: Lote

    /// Lote item a item: o envelope que não se aplica fica de fora; o aviso diz quantos deram certo.
    private func bulk(_ success: String, when: (OdsignEnvelope) -> Bool, run: (OdsignEnvelope) async throws -> Void) async {
        let rows = loader.items.filter { selection.contains($0.id) && when($0) }
        guard !rows.isEmpty else {
            toasts.info("Nenhum envelope selecionado se aplica a esta ação.")
            return
        }
        bulkRunning = true
        defer { bulkRunning = false }
        var ok = 0
        var failures: [String] = []
        for e in rows {
            do {
                try await run(e)
                ok += 1
            } catch {
                failures.append("\(e.subject): \((error as? APIError)?.userMessage ?? APIError.genericMessage)")
            }
        }
        if failures.isEmpty {
            toasts.success("\(success): \(ok).")
        } else {
            toasts.error("\(ok) concluído(s), \(failures.count) com falha. \(failures.first ?? "")")
        }
        selection = []
        selecting = false
        ChangeFeed.shared.bump(.envelopes)
    }

    private func bulkSend() async {
        let service = service
        let ok = writable
        await bulk("Rascunhos enviados", when: { ok && $0.isActive && $0.status == "created" }) { e in _ = try await service.send(id: e.id) }
    }

    private func bulkResend() async {
        let service = service
        let ok = writable
        await bulk("Convites reenviados", when: { ok && $0.isActive && $0.inProgress }) { e in _ = try await service.resend(id: e.id) }
    }

    private func bulkArchive() async {
        let service = service
        let ok = writable
        await bulk("Documentos guardados no Orvya", when: { ok && $0.isActive && $0.status == "completed" && $0.signedDocumentId == nil }) { e in
            _ = try await service.archive(id: e.id)
        }
        ChangeFeed.shared.bump(.documents)
    }

    private func bulkRestore() async {
        let service = service
        await bulk("Envelopes restaurados", when: { !$0.isActive }) { e in _ = try await service.restore(id: e.id) }
    }

    private func bulkDeleteSelected() async {
        let service = service
        let connected = connected
        let readOnly = readOnly
        let center = center
        await bulk("Envelopes excluídos do Orvya", when: { center.canDelete($0, connected: connected, readOnly: readOnly) && !$0.voidable }) { e in
            _ = try await service.delete(id: e.id)
        }
    }
}

/// Ficha de situação com o contador (as pastas do app do ODSign), no desenho do `OChip`: branca com contorno.
private struct SigFolderChip: View {
    let title: String
    let count: Int?
    let isSelected: Bool
    var highlight = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.oSubheadline).lineLimit(1)
                if let count, count > 0 {
                    OCounter(value: count, tone: highlight ? .danger : .neutral, solid: highlight)
                }
            }
            .foregroundStyle(isSelected ? Color.oPrimaryText : Color.oText)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Capsule().fill(isSelected ? Color.oPrimarySoft : Color.oSurface))
            .overlay(Capsule().strokeBorder(isSelected ? Color.oPrimary.opacity(0.6) : Color.oBorder, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
