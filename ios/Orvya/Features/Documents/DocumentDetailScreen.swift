import OrvyaKit
import SwiftUI

/// Detalhe do documento: visualizar (Quick Look), abrir o link, baixar PDF/DOCX do documento padrão, compartilhar,
/// vínculos (processo, atendimento e pessoa), editar, mover, substituir arquivo, compartilhar com o cliente, enviar para
/// assinatura (ODSign), perguntar ao Assistente e excluir.
struct DocumentDetailScreen: View {
    let id: String

    init(id: String) { self.id = id }

    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<DocumentRecord>?

    var body: some View {
        // Links do web que caem aqui sem ser um documento (`/app/documents/templates`, `/new`, `/generate`).
        switch id {
        case "templates":
            DocLibTemplatesScreen()
        case "new", "generate":
            DocumentsScreen()
                .navigationTitle("Documentos")
                .navigationBarTitleDisplayMode(.inline)
        default:
            detail
        }
    }

    private var detail: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { d in
                    DocLibDetailContent(document: d, loader: loader)
                }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .navigationTitle("Documento")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let service = DocumentsService(client: session.client)
                let id = id
                loader = Loader { try await service.get(id) }
            }
        }
    }
}

private struct DocLibDetailContent: View {
    let document: DocumentRecord
    let loader: Loader<DocumentRecord>

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @State private var members: [MemberLookup] = []
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var shareFiles: DocLibShareFiles?
    @State private var signing: SigComposeSeed?
    @State private var busy = false
    @State private var previewer = FilePreviewer()

    private var d: DocumentRecord { document }
    private var service: DocumentsService { DocumentsService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var canEdit: Bool { !readOnly && d.canEdit }
    private var canSign: Bool { !readOnly && !d.isLink && session.me?.flag("odsign") == true }
    private var timeZone: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                header
                info
                linksCard
                content
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await loader.load() }
        .accessibilityIdentifier("document.detail")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .task { await MembersCache.shared.load(client: session.client) { members = $0 } }
        .sheet(isPresented: $editing) {
            DocLibFormSheet(mode: .edit(id: d.id)) { updated in
                if let updated { loader.set(updated) } else { Task { await loader.load() } }
            }
        }
        .sheet(item: $shareFiles) { files in DocLibShareSheet(files: files) }
        .sheet(item: $signing) { seed in
            EnvelopeComposeSheet(seed: seed) { id in router.push(.envelope(id: id)) }
        }
        .confirmationDialog("Deseja excluir este documento?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { Task { await delete() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(d.description)
        }
        .filePreview(previewer)
    }

    // MARK: Cabeçalho e ações

    /// Cabeçalho num cartão: tipo, título, arquivo, selos e as ações rápidas em círculos com o rótulo embaixo.
    private var header: some View {
        VStack(alignment: .leading, spacing: OSpace.lg) {
            HStack(alignment: .top, spacing: OSpace.md) {
                DocLibFileIcon(icon: DocLibFileType.icon(for: d), size: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(d.description.isEmpty ? "Sem descrição" : d.description)
                        .font(.oTitle)
                        .foregroundStyle(Color.oText)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if !d.subtitle.isEmpty {
                        Text(d.subtitle).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(2).truncationMode(.middle)
                    }
                    HStack(spacing: 6) {
                        OBadge(d.kindLabel, tone: .neutral)
                        if d.shareWithClient { OBadge("Compartilhado com o cliente", tone: .success, icon: .shareAlt) }
                    }
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            actions
            if !d.isLink {
                Text("No visualizador, você pode compartilhar, salvar em Arquivos ou imprimir.")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
            }
        }
        .oCard()
        .accessibilityIdentifier("document.header")
    }

    private var actions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: OSpace.sm) {
                if d.isLink {
                    DocLibCircleAction("Abrir link", icon: .externalLink) {
                        if let url = d.linkURL { openURL(url) } else { toasts.error("Link inválido.") }
                    }
                    .accessibilityIdentifier("document.open")
                } else {
                    DocLibCircleAction(d.isStandardHTML ? "Ver PDF" : "Visualizar", icon: .eye) {
                        Task { await DocLibOpener.open(d, service: service, previewer: previewer, toasts: toasts, openURL: openURL) }
                    }
                    .accessibilityIdentifier("document.open")
                    DocLibCircleAction("Compartilhar", icon: .shareAlt, isLoading: busy) { Task { await share() } }
                        .accessibilityIdentifier("document.share")
                }
                if d.isStandardHTML {
                    DocLibCircleAction("DOCX", icon: .fileWord) {
                        Task { await DocLibOpener.exportDocx(d, service: service, previewer: previewer, toasts: toasts) }
                    }
                    .accessibilityLabel("Baixar DOCX")
                }
                if canSign {
                    DocLibCircleAction("Assinatura", icon: .signature) { signing = SigComposeSeed(document: d) }
                        .accessibilityLabel("Enviar para assinatura")
                        .accessibilityIdentifier("document.sign")
                }
                if canEdit {
                    DocLibCircleAction("Editar", icon: .edit) { editing = true }
                        .accessibilityIdentifier("document.header.edit")
                }
                if Badges.shared.assistantVisible {
                    DocLibCircleAction("Assistente", icon: .captain) { askAssistant() }
                        .accessibilityLabel("Perguntar ao Assistente")
                        .accessibilityIdentifier("document.assistant")
                }
            }
        }
    }

    private var menu: some View {
        Menu {
            if canEdit {
                Button { editing = true } label: { Label("Editar", icon: .edit) }
                    .accessibilityIdentifier("document.edit")
                Button { editing = true } label: { Label(d.isLink || d.isStandardHTML ? "Mover (vínculos)" : "Mover ou substituir arquivo", icon: .folderOpen) }
                Button { Task { await setShared(!d.shareWithClient) } } label: {
                    Label(d.shareWithClient ? "Ocultar do cliente" : "Compartilhar com o cliente", icon: d.shareWithClient ? .eyeSlash : .userCheck)
                }
            }
            if !d.isLink {
                Button { Task { await share() } } label: { Label("Compartilhar arquivo", icon: .shareAlt) }
            } else if let url = d.linkURL {
                Button {
                    UIPasteboard.general.url = url
                    toasts.success("Link copiado.")
                } label: { Label("Copiar link", icon: .copy) }
            }
            if canSign {
                Button { signing = SigComposeSeed(document: d) } label: { Label("Enviar para assinatura", icon: .signature) }
            }
            if Badges.shared.assistantVisible {
                Button { askAssistant() } label: { Label("Perguntar ao Assistente", icon: .captain) }
            }
            if canEdit {
                Divider()
                Button(role: .destructive) { confirmDelete = true } label: { Label("Excluir", icon: .trashAlt) }
                    .accessibilityIdentifier("document.delete")
            }
        } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 36, height: 36).contentShape(Rectangle())
        }
        .accessibilityLabel("Mais ações")
        .accessibilityIdentifier("document.menu")
    }

    // MARK: Cartões

    private var info: some View {
        OSectionCard("Informações", icon: .infoCircle) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                if d.isLink {
                    OInfoRow("Link", d.url, icon: .link, copyable: true)
                } else if let name = d.fileName {
                    OInfoRow("Arquivo", name, icon: .paperclip)
                    if let size = d.sizeBytes { OInfoRow("Tamanho", BR.fileSize(size), icon: .hdd) }
                }
                if let t = d.template { OInfoRow("Modelo", t.title, icon: .th) }
                OInfoRow("Responsável", responsibleName, icon: .user)
                OInfoRow("Criado em", d.createdAt.map { BR.dateTime($0, timeZone: timeZone) }, icon: .calendar)
                OInfoRow("Última edição", d.updatedAt.map { BR.dateTime($0, timeZone: timeZone) }, icon: .history)
                OInfoRow("Portal do cliente", d.shareWithClient ? "Compartilhado com o cliente" : "Não compartilhado", icon: .shareAlt)
            }
        }
    }

    private var responsibleName: String? {
        guard let id = d.responsibleId else { return nil }
        return members.first { $0.userId == id }?.name ?? MembersCache.shared.name(for: id)
    }

    private var linksCard: some View {
        OSectionCard("Vínculos", icon: .link, trailing: {
            if canEdit {
                OTextLink("Alterar", icon: .edit) { editing = true }
                    .font(.oFootnoteMedium)
            }
        }) {
            if d.matter == nil && d.consultation == nil && d.contact == nil {
                Text("Sem vínculos com processo, atendimento ou pessoa.")
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oTextMuted)
            } else {
                VStack(spacing: 0) {
                    if let m = d.matter {
                        DocLibLinkRow(route: .matter(id: m.id), icon: .folder, label: "Processo", value: m.title)
                    }
                    if let c = d.consultation {
                        if d.matter != nil { ODivider() }
                        DocLibLinkRow(route: .consultation(id: c.id), icon: .userSound, label: "Atendimento", value: c.subject)
                    }
                    if let p = d.contact {
                        if d.matter != nil || d.consultation != nil { ODivider() }
                        DocLibLinkRow(route: .contact(id: p.id), icon: .user, label: "Pessoa", value: p.name)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if d.isStandardHTML, let html = d.contentHtml, !html.isEmpty {
            OSectionCard("Conteúdo", icon: .fileEdit) {
                Text(DocLibHTML.plainText(html))
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Ações

    private func askAssistant() {
        router.push(.assistantChat(id: nil, draft: .document(id: d.id, name: d.description)))
    }

    private func share() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let url = try await DocLibOpener.download(d, service: service)
            shareFiles = DocLibShareFiles(urls: [url])
        } catch {
            toasts.error(error)
        }
    }

    private func setShared(_ shared: Bool) async {
        do {
            loader.set(try await service.update(d.id, DocumentUpdate(shareWithClient: shared)))
            toasts.success(shared ? "Documento compartilhado com o cliente." : "Documento ocultado do cliente.")
            ChangeFeed.shared.bump(.documents)
        } catch {
            toasts.error(error)
        }
    }

    private func delete() async {
        do {
            try await service.delete(d.id)
            toasts.success("O documento foi excluído.")
            ChangeFeed.shared.bump(.documents)
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}

/// Linha de vínculo que abre o registro (processo, atendimento ou pessoa).
private struct DocLibLinkRow: View {
    let route: AppRoute
    let icon: OIcon
    let label: String
    let value: String

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: OSpace.md) {
                IconView(icon, size: 16).foregroundStyle(Color.oTextMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    Text(value).font(.oCalloutMedium).foregroundStyle(Color.oPrimaryText).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                OChevron()
            }
            .padding(.vertical, OSpace.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label): \(value)")
    }
}
