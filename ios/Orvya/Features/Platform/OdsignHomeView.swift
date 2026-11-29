import OrvyaKit
import SwiftUI

// ODSign › Assinaturas eletrônicas: lista de envelopes (busca, situação, remetente, processo, ordenação, lote).

/// Pedido para abrir o Configurar envelope (novo, cópia de outro envelope ou já com um contato).
struct OdsignComposeSeed: Identifiable, Hashable {
    let id = UUID()
    var copyFrom: String?
    var contactId: String?
}

/// Ações de envelope compartilhadas pela lista e pelos detalhes (as mesmas regras de `useEnvelopeActions` do web).
@MainActor
@Observable
final class OdsignActionCenter {
    var voiding: OdsignEnvelope?
    var voidAndDelete = false
    var linking: OdsignEnvelopeDetail?
    var deleting: OdsignEnvelope?
    var compose: OdsignComposeSeed?
    var busy = false
    let previewer = FilePreviewer()

    /// Escrita: conta conectada e escritório fora do modo somente leitura.
    func writable(connected: Bool, readOnly: Bool) -> Bool { connected && !readOnly }

    func canDelete(_ e: OdsignEnvelope, connected: Bool, readOnly: Bool) -> Bool {
        e.isActive && !readOnly && (connected || !e.voidable)
    }

    /// Rótulo do botão principal conforme a situação (Restaurar, Enviar, Reenviar, Baixar ou Copiar).
    func primary(_ e: OdsignEnvelope, connected: Bool, readOnly: Bool) -> (label: String, icon: String, key: String)? {
        if !e.isActive { return readOnly ? nil : ("Restaurar", OrvyaIcon.reopen, "restore") }
        if e.status == "created" { return writable(connected: connected, readOnly: readOnly) ? ("Enviar", "paperplane", "send") : nil }
        if e.inProgress { return writable(connected: connected, readOnly: readOnly) ? ("Reenviar", "paperplane", "resend") : nil }
        if e.status == "completed" { return connected ? ("Baixar", "arrow.down.doc", "download") : nil }
        return readOnly ? nil : ("Copiar", OrvyaIcon.duplicate, "copy")
    }

    func run(_ toasts: ToastCenter, _ success: String, _ op: () async throws -> String?) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let notice = try await op()
            toasts.success(notice ?? success)
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    func download(_ e: OdsignEnvelope, kind: String = "signed", suffix: String = "-assinado.pdf", service: OdsignService, toasts: ToastCenter) async {
        let id = e.id
        let name = "\(e.subject)\(suffix)"
        await previewer.open({ try await service.download(id: id, kind: kind, fallbackName: name) }, toasts: toasts)
    }
}

/// Assinaturas eletrônicas ODSign do escritório.
struct OdsignHomeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var connection: Loader<OdsignConnection>?
    @State private var counts: OdsignCounts?
    @State private var loader: PagedLoader<OdsignEnvelope>?
    @State private var query = OdsignListQuery()
    @State private var search = ""
    @State private var matter: SuggestOption?
    @State private var center = OdsignActionCenter()
    @State private var opened: String?
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var bulkVoid = false
    @State private var bulkLink = false
    @State private var bulkDelete = false
    @State private var exporting = FilePreviewer()
    @State private var showSettings = false
    @State private var pickingMatter = false
    /// Consulta do carregador atual: na volta do detalhe, a mesma lista é relida sem trocar de carregador.
    @State private var loadedQuery: OdsignListQuery?

    init() {}

    private var service: OdsignService { OdsignService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        PlatformLoadView(loader: connection) { c in
            if !c.hasMirror {
                OdsignNotConnectedView(connection: c)
            } else {
                list(c)
            }
        }
        .navigationTitle("Assinaturas eletrônicas")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $opened) { id in OdsignEnvelopeDetailView(id: id) }
        .task {
            if connection == nil {
                let service = service
                connection = Loader { try await service.connection() }
            }
            await connection?.load()
        }
        .task(id: query) {
            guard connection?.value?.hasMirror == true || connection?.value == nil else { return }
            let service = service
            let q = query
            if let loader, loadedQuery == q {
                // Mesma consulta (a tarefa roda de novo quando a tela reaparece, na volta do detalhe): relê sem esvaziar
                // a lista, que mantém a rolagem; um carregador novo mostraria o indicador e voltaria ao topo.
                await loader.reload()
            } else {
                let l = PagedLoader<OdsignEnvelope> { cursor in try await service.envelopes(q, cursor: cursor) }
                loader = l
                loadedQuery = q
                await l.reload()
            }
            counts = try? await service.counts()
        }
        .task(id: search) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            let term = search.trimmingCharacters(in: .whitespaces)
            if (query.q ?? "") != term { query.q = term.isEmpty ? nil : term }
        }
        .onChange(of: matter) { _, m in query.matterId = m?.id }
        .sheet(item: $center.compose) { seed in
            OdsignComposeView(seed: seed) { id in
                Task { await reloadAll() }
                opened = id
            }
        }
        .filePreview(exporting)
        .navigationDestination(isPresented: $showSettings) { OdsignSettingsView() }
        .sheet(isPresented: $pickingMatter) {
            NavigationStack {
                SuggestSearchList(type: .matter, title: "Processo") { option in
                    matter = option
                    pickingMatter = false
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { pickingMatter = false } }.orvyaHeaderTint() } }
            }
        }
    }

    private func reloadAll() async {
        await connection?.load()
        await loader?.reload()
        counts = try? await service.counts()
    }

    @ViewBuilder
    private func list(_ c: OdsignConnection) -> some View {
        let writable = center.writable(connected: c.connected, readOnly: readOnly)
        List(selection: $selection) {
            OdsignConnectionBanner(connection: c)
            if c.connected && c.lastSyncAt == nil {
                BannerView(text: "Importando os envelopes da conta ODSign", tone: .info, systemImage: "arrow.triangle.2.circlepath")
                    .listRowSeparator(.hidden)
            }
            Section {
                if let loader {
                    if !loader.loadedOnce && loader.isLoading {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if let error = loader.error, loader.items.isEmpty {
                        ErrorStateView(error: error) { await loader.reload() }
                    } else if loader.items.isEmpty {
                        EmptyStateView(title: query.folder == "deleted" ? "Nenhum envelope excluído" : (filtered ? "Nenhum envelope encontrado" : "Nenhum envelope ainda"),
                                       message: filtered ? "Limpe os filtros para ver todos os envelopes." : nil, systemImage: "signature")
                    }
                    ForEach(loader.items) { e in
                        Button { if editMode == .inactive { opened = e.id } } label: { OdsignEnvelopeRow(envelope: e) }
                            .foregroundStyle(Color.orvyaInk)
                            .tag(e.id)
                            .task { await loader.loadMoreIfNeeded(current: e) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if center.canDelete(e, connected: c.connected, readOnly: readOnly) {
                                    Button(role: .destructive) { askDelete(e) } label: { Label(e.voidable ? "Anular e excluir" : "Excluir", systemImage: OrvyaIcon.delete) }
                                }
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                if let p = center.primary(e, connected: c.connected, readOnly: readOnly) {
                                    Button { Task { await runPrimary(p.key, e) } } label: { Label(p.label, systemImage: p.icon) }
                                        .tint(Color.brandPrimary)
                                }
                            }
                            .contextMenu { menu(e, c) }
                            .accessibilityIdentifier("odsign.envelope.\(e.id)")
                    }
                    if loader.isLoadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
                }
            } header: {
                HStack {
                    // Enquanto a lista carrega, sem o "0 envelopes".
                    if let total = loader?.total { Text("\(total) \(total == 1 ? "envelope" : "envelopes")") }
                    Spacer()
                    if let at = c.lastSyncAt { Text("Atualizado \(BR.relative(at))") }
                }
            }
        }
        .orvyaCanvas()
        .listStyle(.plain)
        // A pesquisa do cabeçalho abre o teclado; rolar os resultados o fecha.
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("platform.lista")
        .environment(\.editMode, $editMode)
        .orvyaSearch(text: $search, prompt: "Pesquisar envelopes")
        .refreshable {
            if c.connected { _ = try? await service.sync() }
            await reloadAll()
        }
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Group {
                Button { center.compose = OdsignComposeSeed() } label: { Label("Enviar para assinatura", systemImage: OrvyaIcon.signature) }
                    .disabled(!writable)
                    .accessibilityIdentifier("platform.novo")
            }.orvyaHeaderTint() }
            ToolbarItem(placement: .topBarTrailing) { Group {
                Menu {
                    filterMenu
                    Divider()
                    if editMode == .inactive {
                        Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                    }
                    Button { Task { await syncNow() } } label: { Label("Atualizar com o ODSign", systemImage: "arrow.triangle.2.circlepath") }
                        .disabled(!c.connected)
                    Button { Task { await exportCSV() } } label: { Label("Exportar CSV", systemImage: "square.and.arrow.down") }
                    if c.canManage {
                        Button { showSettings = true } label: { Label("Configurações do ODSign", systemImage: "gearshape") }
                    }
                } label: {
                    Label("Mais", systemImage: filtered ? OrvyaIcon.filter : "ellipsis")
                }
                .accessibilityIdentifier("odsign.menu")
            }.orvyaHeaderTint() }
            if editMode == .active {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Concluir") { editMode = .inactive; selection = [] }
                    Spacer()
                    bulkMenu(c)
                }
            }
        }
        .sheet(item: $center.voiding) { e in
            PlatformReasonSheet(title: center.voidAndDelete ? "Anular e excluir envelope" : "Anular envelope",
                                message: center.voidAndDelete
                                    ? "“\(e.subject)” está em curso: para sair do Orvya, ele é anulado antes no ODSign. Os links de assinatura deixam de funcionar e quem já recebeu o convite é avisado, com o motivo."
                                    : "“\(e.subject)” passa a Anulado e todos os links de assinatura deixam de funcionar. A anulação não pode ser desfeita.",
                                presets: OdsignCatalog.voidReasons, confirmLabel: center.voidAndDelete ? "Anular e excluir" : "Anular",
                                destructive: true, maxLength: 200) { reason in
                await voidEnvelope(e, reason: reason, remove: center.voidAndDelete)
            }
        }
        .sheet(isPresented: $bulkVoid) {
            PlatformReasonSheet(title: selection.count == 1 ? "Anular 1 envelope" : "Anular \(selection.count) envelopes", message: "Os links de assinatura deixam de funcionar e quem já recebeu o convite é avisado, com o motivo. Não dá para desfazer.",
                                presets: OdsignCatalog.voidReasons, confirmLabel: "Anular", destructive: true, maxLength: 200) { reason in
                await bulk("Envelopes anulados") { e in e.isActive && e.voidable } run: { e in _ = try await service.void(id: e.id, reason: reason) }
                return true
            }
        }
        .sheet(isPresented: $bulkLink) {
            OdsignBulkLinkSheet(count: selection.count) { contactId, matterId in
                await bulk("Vínculos salvos") { $0.isActive } run: { e in
                    _ = try await service.link(id: e.id, contactId: contactId.map { PlatformNullable($0) }, matterId: matterId.map { PlatformNullable($0) }, autoArchive: nil)
                }
            }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { center.deleting != nil }, set: { if !$0 { center.deleting = nil } }), titleVisibility: .visible, presenting: center.deleting) { e in
            Button("Excluir", role: .destructive) { Task { await deleteEnvelope(e) } }
            Button("Cancelar", role: .cancel) {}
        } message: { e in
            Text(deleteMessage(e))
        }
        .confirmationDialog(selection.count == 1 ? "Excluir 1 envelope?" : "Excluir \(selection.count) envelopes?", isPresented: $bulkDelete, titleVisibility: .visible) {
            Button("Excluir", role: .destructive) {
                Task { await bulk("Envelopes excluídos do Orvya") { center.canDelete($0, connected: c.connected, readOnly: readOnly) && !$0.voidable } run: { e in _ = try await service.delete(id: e.id) } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os envelopes vão para os Excluídos, de onde podem voltar; na conta ODSign, continuam como estão. Os em curso ficam de fora: anule antes.")
        }
        .filePreview(center.previewer)
    }

    private var filtered: Bool { query.folder != "all" || query.sender != "all" || query.matterId != nil || query.q != nil }

    @ViewBuilder private var filterMenu: some View {
        Picker("Situação", selection: $query.folder) {
            Text("Todas\(counts.map { " (\($0.all))" } ?? "")").tag("all")
            ForEach(OdsignCatalog.situations, id: \.value) { s in
                Text("\(s.label)\(counts.map { " (\($0.count(for: s.value)))" } ?? "")").tag(s.value)
            }
        }
        Toggle("Enviados por mim", isOn: Binding(get: { query.sender == "mine" }, set: { query.sender = $0 ? "mine" : "all" }))
        Picker("Ordenar", selection: Binding(get: { "\(query.sort):\(query.dir)" }, set: { v in
            let parts = v.split(separator: ":").map(String.init)
            query.sort = parts.first ?? "updated"
            query.dir = parts.last ?? "desc"
        })) {
            Text(query.folder == "deleted" ? "Excluídos mais recentes" : "Alterados mais recentes").tag("updated:desc")
            Text(query.folder == "deleted" ? "Excluídos mais antigos" : "Alterados mais antigos").tag("updated:asc")
            Text("Nome (A–Z)").tag("subject:asc")
            Text("Nome (Z–A)").tag("subject:desc")
            Text("Estado").tag("status:asc")
        }
        Button { pickingMatter = true } label: {
            Label(matter.map { "Processo: \($0.label)" } ?? "Filtrar por processo", systemImage: "folder")
        }
        if matter != nil { Button("Todos os processos") { matter = nil } }
        if filtered {
            // Não apaga nada: sem o vermelho de ação destrutiva.
            Button {
                search = ""
                matter = nil
                query = OdsignListQuery()
            } label: {
                Label("Limpar filtros", systemImage: "xmark.circle")
            }
        }
    }

    private func bulkMenu(_ c: OdsignConnection) -> some View {
        let writable = center.writable(connected: c.connected, readOnly: readOnly)
        return Menu("Ações (\(selection.count))") {
            // Os mesmos ícones das ações de cada envelope (menu da linha e detalhes).
            Button { Task { await bulk("Rascunhos enviados") { writable && $0.isActive && $0.status == "created" } run: { e in _ = try await service.send(id: e.id) } } } label: {
                Label("Enviar rascunhos", systemImage: "paperplane")
            }
            Button { Task { await bulk("Convites reenviados") { writable && $0.isActive && $0.inProgress } run: { e in _ = try await service.resend(id: e.id) } } } label: {
                Label("Reenviar convites", systemImage: "paperplane")
            }
            Button {
                Task { await bulk("Documentos guardados no Orvya") { writable && $0.isActive && $0.status == "completed" && $0.signedDocumentId == nil } run: { e in _ = try await service.archive(id: e.id) } }
            } label: {
                Label("Salvar nos documentos do Orvya", systemImage: "archivebox")
            }
            if !readOnly { Button { bulkLink = true } label: { Label("Vincular contato ou processo", systemImage: "link") } }
            if !readOnly {
                Button { Task { await bulk("Envelopes restaurados") { !$0.isActive } run: { e in _ = try await service.restore(id: e.id) } } } label: {
                    Label("Restaurar envelopes", systemImage: OrvyaIcon.reopen)
                }
            }
            if !readOnly { Divider() }
            if writable { Button(role: .destructive) { bulkVoid = true } label: { DestructiveLabel("Anular envelopes", systemImage: "nosign") } }
            if !readOnly { Button(role: .destructive) { bulkDelete = true } label: { DestructiveLabel("Excluir envelopes", systemImage: OrvyaIcon.delete) } }
        }
        .disabled(selection.isEmpty)
        .accessibilityIdentifier("odsign.lote")
    }

    /// Lote item a item: o envelope que não se aplica fica de fora; o resultado diz quantos deram certo.
    private func bulk(_ success: String, when: (OdsignEnvelope) -> Bool, run: (OdsignEnvelope) async throws -> Void) async {
        let rows = (loader?.items ?? []).filter { selection.contains($0.id) && when($0) }
        guard !rows.isEmpty else {
            toasts.info("Nenhum envelope selecionado se aplica a esta ação.")
            return
        }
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
        if failures.isEmpty { toasts.success("\(success): \(ok).") } else { toasts.error("\(ok) concluído(s), \(failures.count) com falha. \(failures.first ?? "")") }
        selection = []
        editMode = .inactive
        await reloadAll()
    }

    @ViewBuilder
    private func menu(_ e: OdsignEnvelope, _ c: OdsignConnection) -> some View {
        let writable = center.writable(connected: c.connected, readOnly: readOnly)
        Button { opened = e.id } label: { Label("Abrir detalhes", systemImage: "doc.text.magnifyingglass") }
        if e.isActive {
            if writable && e.status == "created" { Button { Task { await runPrimary("send", e) } } label: { Label("Enviar", systemImage: "paperplane") } }
            if writable && e.inProgress { Button { Task { await runPrimary("resend", e) } } label: { Label("Reenviar", systemImage: "paperplane") } }
        }
        if c.connected && e.status == "completed" {
            Button { Task { await center.download(e, service: service, toasts: toasts) } } label: { Label("Baixar documento", systemImage: "arrow.down.doc") }
        }
        if e.isActive {
            if writable && e.status == "completed" && e.signedDocumentId == nil {
                Button { Task { await archive(e) } } label: { Label("Salvar nos documentos do Orvya", systemImage: "archivebox") }
            }
            if !readOnly { Button { center.compose = OdsignComposeSeed(copyFrom: e.id) } label: { Label("Copiar", systemImage: OrvyaIcon.duplicate) } }
            if writable && e.voidable {
                Button(role: .destructive) { center.voidAndDelete = false; center.voiding = e } label: { DestructiveLabel("Anular", systemImage: "nosign") }
            }
            if center.canDelete(e, connected: c.connected, readOnly: readOnly) {
                Button(role: .destructive) { askDelete(e) } label: { DestructiveLabel(e.voidable ? "Anular e excluir" : "Excluir", systemImage: OrvyaIcon.delete) }
            }
        } else if !readOnly {
            Button { Task { await runPrimary("restore", e) } } label: { Label("Restaurar", systemImage: OrvyaIcon.reopen) }
        }
    }

    private func askDelete(_ e: OdsignEnvelope) {
        if e.voidable {
            center.voidAndDelete = true
            center.voiding = e
        } else {
            center.deleting = e
        }
    }

    private var deleteTitle: String {
        switch center.deleting?.status {
        case "created": "Excluir o rascunho?"
        case "completed": "Excluir o envelope concluído?"
        default: "Excluir o envelope?"
        }
    }

    private func deleteMessage(_ e: OdsignEnvelope) -> String {
        let base = "“\(e.subject)” sai da lista, do contato e do processo vinculados e vai para os Excluídos, de onde pode voltar."
        switch e.status {
        case "created": return base + " Na conta ODSign, o rascunho continua em Rascunhos."
        case "completed": return base + " Na conta ODSign, o envelope e o documento assinado continuam guardados."
        default: return base + " Na conta ODSign, o envelope continua como está."
        }
    }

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
            return
        case "copy":
            center.compose = OdsignComposeSeed(copyFrom: id)
            return
        default: return
        }
        await reloadAll()
    }

    private func archive(_ e: OdsignEnvelope) async {
        let service = service
        let id = e.id
        if await center.run(toasts, "Documento assinado guardado nos documentos do Orvya.", { _ = try await service.archive(id: id); return nil }) {
            await reloadAll()
        }
    }

    private func voidEnvelope(_ e: OdsignEnvelope, reason: String, remove: Bool) async -> Bool {
        let service = service
        let id = e.id
        let ok: Bool
        if remove {
            ok = await center.run(toasts, "Envelope anulado e excluído do Orvya.") {
                let r = try await service.delete(id: id, reason: reason)
                return r.notice ?? (r.voided ? nil : "Envelope excluído do Orvya.")
            }
        } else {
            ok = await center.run(toasts, "Envelope anulado. Os destinatários já avisados recebem a notificação com o motivo.") {
                _ = try await service.void(id: id, reason: reason)
                return nil
            }
        }
        if ok { await reloadAll() }
        return ok
    }

    private func deleteEnvelope(_ e: OdsignEnvelope) async {
        let service = service
        let id = e.id
        center.deleting = nil
        if await center.run(toasts, "Envelope excluído do Orvya. Para vê-lo de novo, filtre pela situação Excluídos.", { _ = try await service.delete(id: id); return nil }) {
            await reloadAll()
        }
    }

    private func syncNow() async {
        let service = service
        _ = await center.run(toasts, "A lista já estava em dia com o ODSign.") {
            let r = try await service.sync()
            return r.imported + r.updated > 0 ? "Lista atualizada: \(r.imported) novo(s) e \(r.updated) alterado(s)." : nil
        }
        await reloadAll()
    }

    private func exportCSV() async {
        let service = service
        let q = query
        await exporting.open({ try await service.exportCSV(q) }, toasts: toasts)
    }
}

/// Linha do envelope: assunto, destinatários, vínculos e o estado (progresso em curso).
struct OdsignEnvelopeRow: View {
    let envelope: OdsignEnvelope

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(envelope.subject).font(.orvya(.headline)).lineLimit(2)
                Spacer(minLength: 8)
                if let date = envelope.deletedAt ?? envelope.updatedAt {
                    Text(BR.date(date, timeZone: .saoPaulo)).font(.orvya(.caption)).foregroundStyle(.secondary)
                }
            }
            Text(envelope.recipientsText.isEmpty ? "Sem destinatários" : "Para: \(envelope.recipientsText)")
                .font(.orvya(.subheadline)).foregroundStyle(.secondary).lineLimit(2)
            if envelope.inProgress {
                ProgressView(value: Double(max(4, envelope.progress)), total: 100)
                    .accessibilityLabel("Progresso das assinaturas: \(envelope.progress)%")
                Text(envelope.waitingText).font(.orvya(.caption)).foregroundStyle(.secondary)
            } else {
                StatusBadge(text: envelope.label, tone: PlatformTone.envelope(envelope.status))
            }
            let links = [envelope.contact?.name.map { "Contato: \($0)" }, envelope.matter.map { "Processo: \($0.title)" }, envelope.deletedBy?.name.map { "Excluído por \($0)" }].compactMap { $0 }
            if !links.isEmpty { Text(links.joined(separator: " · ")).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(2) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Aviso da conexão parada (reconectar, conta parada, desfeita no ODSign).
struct OdsignConnectionBanner: View {
    let connection: OdsignConnection

    var body: some View {
        if let status = connection.status, status != "ACTIVE" {
            if status == "ACCOUNT_INACTIVE" {
                BannerView(text: "A conta está parada no ODSign. \(connection.reason ?? "") \(connection.canManage ? "Envios e downloads voltam sozinhos quando a conta for reativada no ODSign." : "Fale com um administrador do escritório.")",
                           tone: .warning, systemImage: "pause")
                    .listRowSeparator(.hidden)
            } else {
                BannerView(text: (status == "REVOKED" ? "A conexão foi desfeita no ODSign. " : "A conexão com o ODSign está parada. ")
                           + (connection.canManage ? "Reconecte em Configurações do ODSign. Os envelopes e os vínculos continuam aqui." : "Peça a um administrador do escritório para reconectar o ODSign."),
                           tone: .danger, systemImage: "exclamationmark.triangle")
                    .listRowSeparator(.hidden)
            }
        }
    }
}

/// Sem conta conectada: o administrador conecta pela web (a volta do OAuth exige o cookie da sessão do navegador).
struct OdsignNotConnectedView: View {
    let connection: OdsignConnection
    @Environment(\.openURL) private var openURL

    var body: some View {
        OrvyaUnavailableView {
            Label("Conecte a conta ODSign do escritório", systemImage: "signature")
        } description: {
            Text(connection.canManage
                 ? "Envie documentos para assinatura pelo Orvya, acompanhe cada destinatário e guarde o documento assinado no contato e no processo. A conexão da conta ODSign é feita no Orvya pelo navegador."
                 : "Peça a um administrador do escritório para conectar a conta ODSign.")
        } actions: {
            if connection.canManage, let url = PlatformWeb.url("/app/odsign/settings") {
                Button("Conectar pelo navegador") { openURL(url) }
                    .buttonStyle(.orvyaPrimary)
                    .disabled(!connection.oauthAvailable)
                    .accessibilityIdentifier("odsign.conectarWeb")
                    .frame(maxWidth: 280)
                if !connection.oauthAvailable {
                    Text("A conexão com o ODSign não está disponível no momento. Fale com o suporte do Orvya.").font(.orvya(.footnote)).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("odsign.naoConectado")
    }
}

/// Contato e/ou processo para os envelopes selecionados; o campo em branco mantém o vínculo atual.
struct OdsignBulkLinkSheet: View {
    let count: Int
    let onSave: (String?, String?) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var contact: SuggestOption?
    @State private var matter: SuggestOption?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    EntityPicker(title: "Contato", type: .contact, selection: $contact)
                    EntityPicker(title: "Processo ou caso", type: .matter, selection: $matter)
                } footer: {
                    Text("O campo em branco mantém o vínculo atual de cada envelope.")
                }
            }
            .orvyaCanvas()
            .navigationTitle(count == 1 ? "Vincular 1 envelope" : "Vincular \(count) envelopes")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(saving) }.orvyaHeaderTint() }
                ToolbarItem(placement: .confirmationAction) { Group {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Salvar") {
                            saving = true
                            Task {
                                await onSave(contact?.id, matter?.id)
                                saving = false
                                dismiss()
                            }
                        }
                        .disabled(contact == nil && matter == nil)
                        .accessibilityIdentifier("platform.salvar")
                    }
                }.orvyaHeaderTint() }
            }
        }
    }
}
