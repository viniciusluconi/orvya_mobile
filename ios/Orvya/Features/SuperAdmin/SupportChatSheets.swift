import AVKit
import OrvyaKit
import SwiftUI
import UIKit

/// Enviar modelo aprovado pela Meta: começa a conversa e retoma o atendimento depois da janela de 24 h. Os campos já
/// vêm com o que se sabe da pessoa, a informação repetida (o cupom no texto e no botão) é digitada uma vez e a prévia
/// mostra o balão como ele vai chegar. A escolha inicial é o primeiro de Utilidade que pode sair.
struct SupportTemplateSheet: View {
    let conversation: SupportConversationDetail
    let onSend: (SupportTemplate, [String: String]) async -> Bool

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var state: LoadState<[SupportTemplate]> = .idle
    @State private var chosen: String?
    @State private var values: [String: String] = [:]
    @State private var sending = false

    private var template: SupportTemplate? { state.value?.first { $0.id == chosen } }

    var body: some View {
        NavigationStack {
            Group {
                switch state {
                case .idle, .loading:
                    LoadingStateView(message: "Carregando os modelos…")
                case let .failed(error):
                    ErrorStateView(error: error) { await load() }
                case let .loaded(list):
                    if list.isEmpty {
                        EmptyStateView(title: "Nenhum modelo aprovado", message: "Crie um modelo no Atendimento › WhatsApp pelo navegador e aguarde a aprovação da Meta.", systemImage: "text.bubble")
                    } else {
                        form(list)
                    }
                }
            }
            .navigationTitle("Enviar modelo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton("Cancelar") { dismiss() } }
            }
            .orvyaBottomBar {
                if let template {
                    let missing = template.shownFields.contains { (values[$0.key] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
                    Button(sending ? "Enviando…" : "Enviar modelo") {
                        Task {
                            sending = true
                            defer { sending = false }
                            if await onSend(template, values) { dismiss() }
                        }
                    }
                    .buttonStyle(.orvyaPrimary)
                    .disabled(sending || template.blocked != nil || missing)
                    .accessibilityIdentifier("support.modelo.enviar")
                }
            }
            .task { if state.value == nil { state = .loading; await load() } }
        }
    }

    private func form(_ list: [SupportTemplate]) -> some View {
        Form {
            Group {
                Section {
                    Picker("Modelo", selection: Binding(get: { chosen ?? "" }, set: { choose($0, in: list) })) {
                        ForEach(list) { t in Text("\(t.name) · \(t.categoryLabel)").tag(t.id) }
                    }
                } footer: {
                    Text("Para \(conversation.row.title)\(conversation.contact?.phone.map { " (\($0))" } ?? ""). Cada envio é cobrado pela Meta, e Marketing custa mais que Utilidade.")
                }
                if let t = template {
                    if let blocked = t.blocked {
                        BannerView(text: blocked, tone: .warning).listRowBackground(Color.clear)
                    }
                    if !t.shownFields.isEmpty {
                        Section("Campos") {
                            ForEach(t.shownFields) { f in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(f.label).font(.orvya(.subheadline)).foregroundStyle(Color.graphite)
                                    FilledTextField(placeholder: f.label, text: Binding(get: { values[f.key] ?? "" }, set: { values[f.key] = $0 }))
                                    if f.component == "button", let hint = f.hint?.nilIfBlank {
                                        Text(hint).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                    Section("Prévia") {
                        templatePreview(t)
                            .listRowBackground(ChatPalette.wallpaper)
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
    }

    /// O balão enviado como vai chegar, com o cabeçalho, o rodapé e os botões do modelo.
    private func templatePreview(_ t: SupportTemplate) -> some View {
        HStack {
            Spacer(minLength: 24)
            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 6) {
                    if let media = t.preview.media {
                        Label(SupportBubble.headerLabel(media), systemImage: "paperclip").font(.orvya(.footnote)).foregroundStyle(ChatPalette.meta)
                    }
                    if let header = t.filled(t.preview.header, component: "header", values: values)?.nilIfBlank {
                        Text(header).font(.orvya(.body, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                    }
                    Text(SupportBubble.attributed(t.filled(t.preview.body, component: "body", values: values) ?? ""))
                        .font(.orvya(.body))
                        .foregroundStyle(Color.orvyaInk)
                    if let footer = t.preview.footer?.nilIfBlank {
                        Text(footer).font(.orvya(.caption)).foregroundStyle(ChatPalette.meta)
                    }
                }
                .padding(8)
                .background(ChatBubbleShape(outgoing: true, tail: true).fill(ChatPalette.bubbleOut))
                ForEach(Array(t.preview.buttons.enumerated()), id: \.offset) { _, b in
                    Text(b.text)
                        .font(.orvya(.subheadline, weight: .medium))
                        .foregroundStyle(ChatPalette.accent)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(ChatPalette.bubbleOut, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.trailing, 7)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Prévia do modelo")
    }

    private func choose(_ id: String, in list: [SupportTemplate]) {
        chosen = id
        let t = list.first { $0.id == id }
        values = Dictionary((t?.fields ?? []).map { ($0.key, $0.value) }, uniquingKeysWith: { a, _ in a })
    }

    private func load() async {
        let svc = SupportInboxService(client: session.client)
        let id = conversation.id
        state = await accountFetch(state) { try await svc.templates(id: id) }
        if chosen == nil, let list = state.value, !list.isEmpty {
            let first = list.first { $0.blocked == nil && $0.category != "MARKETING" } ?? list.first { $0.blocked == nil } ?? list[0]
            choose(first.id, in: list)
        }
    }
}

/// Respostas rápidas da equipe: o toque põe o texto na caixa de mensagem ({nome} vira o primeiro nome da pessoa).
struct SupportQuickRepliesSheet: View {
    let replies: [SupportQuickReply]
    let onPick: (SupportQuickReply) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if replies.isEmpty {
                    EmptyStateView(title: "Nenhuma resposta rápida", message: "As respostas rápidas são cadastradas no Atendimento pelo navegador.", systemImage: "bolt")
                } else {
                    List {
                        Group {
                            ForEach(replies) { r in
                                Button {
                                    onPick(r)
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("/\(r.shortcut)").font(.orvya(.subheadline, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                                        Text(r.text).font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(3)
                                    }
                                }
                            }
                        }
                        .orvyaRowDividers()
                    }
                    .orvyaCanvas()
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Respostas rápidas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { SheetCloseButton("Fechar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Prévia do arquivo antes de enviar, com a legenda (o áudio vai sem legenda, regra do WhatsApp).
struct SupportMediaPreviewSheet: View {
    let file: PickedFile
    let initialCaption: String
    let ruleLabel: String?
    let onSend: (String?) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var caption = ""
    @State private var sending = false
    @State private var error: String?
    @State private var videoURL: URL?

    private var isImage: Bool { file.mimeType.hasPrefix("image/") }
    private var isVideo: Bool { file.mimeType.hasPrefix("video/") }
    private var isAudio: Bool { file.mimeType.hasPrefix("audio/") }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Group {
                    if isImage, let image = UIImage(data: file.data) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else if isVideo, let videoURL {
                        VideoPlayer(player: AVPlayer(url: videoURL))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else {
                        HStack(spacing: 12) {
                            Image(systemName: isAudio ? "waveform" : "doc.fill").font(.system(size: 30)).foregroundStyle(ChatPalette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.name).font(.orvya(.body, weight: .medium)).foregroundStyle(Color.orvyaInk).lineLimit(2)
                                Text(BR.fileSize(file.size)).font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                            }
                            Spacer()
                        }
                        .padding(16)
                        .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .frame(maxHeight: .infinity)
                if isAudio {
                    Text("Áudio vai sem legenda (regra do WhatsApp).").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                } else {
                    FilledTextField(placeholder: "Legenda (opcional)", text: $caption, axis: .vertical)
                        .onChange(of: caption) { _, v in if v.count > 1024 { caption = String(v.prefix(1024)) } }
                }
                if let error {
                    Text(error).font(.orvya(.footnote)).foregroundStyle(Color.statusDanger)
                }
            }
            .padding(OrvyaLayout.margin)
            .background(Color.orvyaCanvas)
            .navigationTitle("Enviar \((ruleLabel ?? "arquivo").lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton("Cancelar") { dismiss() }.disabled(sending) }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            sending = true
                            defer { sending = false }
                            error = await onSend(isAudio ? nil : caption)
                            if error == nil { dismiss() }
                        }
                    } label: {
                        if sending { ProgressView() } else { Image(systemName: "paperplane.fill") }
                    }
                    .disabled(sending)
                    .accessibilityLabel("Enviar")
                    .accessibilityIdentifier("support.arquivo.enviar")
                }
            }
            .interactiveDismissDisabled(sending)
            .onAppear {
                caption = initialCaption
                if isVideo {
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("previa-\(file.id.uuidString).mp4")
                    try? file.data.write(to: url)
                    videoURL = url
                }
            }
            .onDisappear { if let videoURL { try? FileManager.default.removeItem(at: videoURL) } }
        }
    }
}

/// Dados do contato, como a tela de informações do WhatsApp: avatar grande, nome e celular, e o que o Orvya sabe da
/// pessoa (usuário, escritórios, janela de atendimento, nota). Só consulta.
struct SupportContactInfoView: View {
    let detail: SupportConversationDetail
    @Environment(SessionStore.self) private var session

    var body: some View {
        let tz = session.me?.timeZone ?? SupportText.timeZone
        List {
            Group {
                Section {
                    VStack(spacing: 8) {
                        ChatAvatar(title: detail.row.title, size: 96)
                        Text(detail.row.title).font(.orvya(.title3, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                        if let phone = detail.contact?.phone ?? detail.row.phone {
                            Text(phone).font(.orvya(.body)).foregroundStyle(Color.graphite).textSelection(.enabled)
                        }
                        Text(detail.row.modeLabel(me: session.me?.user.id)).font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                Section("Contato") {
                    InfoRow(label: "Nome salvo", value: detail.contact?.saved)
                    InfoRow(label: "Nome no WhatsApp", value: detail.contact?.profileName)
                    InfoRow(label: "Usuário", value: detail.contact?.username.map { "@\($0)" })
                    InfoRow(label: "E-mail", value: detail.contact?.email)
                }
                Section("Atendimento") {
                    InfoRow(label: "Janela de 24 h", value: detail.windowEndsAt.map { $0 > Date() ? "Aberta até \(BR.dateTime($0, timeZone: tz))" : "Fechada" } ?? "Fechada")
                    InfoRow(label: "Aberto em", value: detail.openedAt.map { BR.dateTime($0, timeZone: tz) })
                    InfoRow(label: "Encerrado em", value: detail.closedAt.map { BR.dateTime($0, timeZone: tz) })
                    InfoRow(label: "Motivo do pedido", value: detail.handoffReason)
                    InfoRow(label: "Nota", value: detail.row.rating.map { "\($0) de 5" })
                    InfoRow(label: "Comentário da nota", value: detail.ratingComment)
                }
                if let user = detail.user {
                    Section {
                        InfoRow(label: "Nome", value: user.name)
                        InfoRow(label: "E-mail", value: user.email)
                        InfoRow(label: "Situação", value: user.active == false ? "Inativo" : "Ativo")
                        InfoRow(label: "Celular", value: user.phoneVerified == true ? "Confirmado" : "Não confirmado")
                        ForEach(user.tenants ?? []) { t in
                            InfoRow(label: t.portal == true ? "Cliente do portal" : (t.isAdmin == true ? "Escritório (administrador)" : "Escritório"), value: t.name)
                        }
                    } header: {
                        Text("Usuário do Orvya")
                    } footer: {
                        if user.link != "VERIFIED" { Text("Ligado pelo celular: a identidade não foi confirmada.") }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .navigationTitle("Dados do contato")
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBar(true)
    }
}
