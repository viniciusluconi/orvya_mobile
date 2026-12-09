import OrvyaKit
import SwiftUI

// ODSign › Assinaturas eletrônicas: lista de envelopes (pesquisa, ações de cada envelope e puxar para sincronizar).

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
    @State private var loader: PagedLoader<OdsignEnvelope>?
    /// Começa no padrão a cada abertura (todas as situações, alterados mais recentes); só a pesquisa a muda.
    @State private var query = OdsignListQuery()
    @State private var search = ""
    @State private var center = OdsignActionCenter()
    @State private var opened: String?
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var bulkVoid = false
    @State private var bulkLink = false
    @State private var bulkDelete = false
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
        }
        .task(id: search) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            let term = search.trimmingCharacters(in: .whitespaces)
            if (query.q ?? "") != term { query.q = term.isEmpty ? nil : term }
        }
        .sheet(item: $center.compose) { seed in
            OdsignComposeView(seed: seed) { id in
                Task { await reloadAll() }
                opened = id
            }
        }
    }

    private func reloadAll() async {
        await connection?.load()
        await loader?.reload()
    }

    @ViewBuilder
    private func list(_ c: OdsignConnection) -> some View {
        let writable = center.writable(connected: c.connected, readOnly: readOnly)
        List(selection: $selection) {
            Group {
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
                            EmptyStateView(title: filtered ? "Nenhum envelope encontrado" : "Nenhum envelope ainda",
                                           message: filtered ? "Limpe a pesquisa para ver todos os envelopes." : nil, systemImage: "signature")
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
                }
                // Sem cabeçalho: a contagem de envelopes e o "Atualizado há…" saíram a pedido do dono do produto (30/11/2026).
            }
            .orvyaRowDividers()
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
            // À direita, só o "Novo" (enviar para assinatura), em azul com o texto branco: no iOS 26, a cápsula de vidro
            // azul; antes, a cápsula azul do sistema. O "…" (filtros, Selecionar, Atualizar com o ODSign, Exportar CSV e
            // Configurações do ODSign) saiu a pedido do dono do produto (30/11/2026); sincronizar é puxar a lista.
            ToolbarItem(placement: .topBarTrailing) {
                Button("Novo") { center.compose = OdsignComposeSeed() }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .tint(Color.buttonPrimary)
                    .disabled(!writable)
                    .accessibilityLabel("Enviar para assinatura")
                    .accessibilityIdentifier("platform.novo")
            }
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
                                presets: OdsignCatalog.voidReasons, confirmLabel: center.voidAndDelete ? "Anular e excluir envelope" : "Anular envelope",
                                destructive: true, maxLength: 200) { reason in
                await voidEnvelope(e, reason: reason, remove: center.voidAndDelete)
            }
        }
        .sheet(isPresented: $bulkVoid) {
            PlatformReasonSheet(title: selection.count == 1 ? "Anular 1 envelope" : "Anular \(selection.count) envelopes", message: "Os links de assinatura deixam de funcionar e quem já recebeu o convite é avisado, com o motivo. Não dá para desfazer.",
                                presets: OdsignCatalog.voidReasons, confirmLabel: selection.count == 1 ? "Anular envelope" : "Anular envelopes",
                                destructive: true, maxLength: 200) { reason in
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
            Text("Os envelopes vão para os Excluídos, de onde podem voltar pelo Orvya na web; na conta ODSign, continuam como estão. Os em curso ficam de fora: anule antes.")
        }
        .filePreview(center.previewer)
    }

    /// Sem o menu de filtros, só a pesquisa filtra a lista (e se limpa no X de limpar ou no fechar da pesquisa).
    private var filtered: Bool { query.q != nil }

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
        let base = "“\(e.subject)” sai da lista, do contato e do processo vinculados e vai para os Excluídos, de onde pode voltar pelo Orvya na web."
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
        // Sem o filtro de situação na lista do app, o aviso não manda mais filtrar pelos Excluídos.
        if await center.run(toasts, "Envelope excluído do Orvya.", { _ = try await service.delete(id: id); return nil }) {
            await reloadAll()
        }
    }
}

/// Linha do envelope: assunto, destinatários, vínculos, o selo da situação e, nos em curso, quem falta.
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
            // O selo da situação em todos os estados, como o de "Concluído"; nos pendentes, a barra de progresso saiu a
            // pedido do dono do produto (30/11/2026) e embaixo do selo fica quem falta (o VoiceOver lê os dois).
            StatusBadge(text: envelope.label, tone: PlatformTone.envelope(envelope.status))
            if envelope.inProgress {
                Text(envelope.waitingText).font(.orvya(.caption)).foregroundStyle(.secondary)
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
                           + (connection.canManage ? "Reconecte pelo Orvya na web, em Configurações do ODSign. Os envelopes e os vínculos continuam aqui." : "Peça a um administrador do escritório para reconectar o ODSign."),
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
                        .multilineTextAlignment(.center)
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
                Group {
                    Section {
                        EntityPicker(title: "Contato", type: .contact, selection: $contact)
                        EntityPicker(title: "Processo ou caso", type: .matter, selection: $matter)
                    } footer: {
                        Text("O campo em branco mantém o vínculo atual de cada envelope.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(count == 1 ? "Vincular 1 envelope" : "Vincular \(count) envelopes")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .orvyaBottomAction("Salvar vínculos", isEnabled: !(contact == nil && matter == nil), isLoading: saving, identifier: "platform.salvar") {
                saving = true
                Task {
                    await onSave(contact?.id, matter?.id)
                    saving = false
                    dismiss()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(saving) }.orvyaHeaderTint() }
            }
        }
    }
}
