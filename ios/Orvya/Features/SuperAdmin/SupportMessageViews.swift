import AVFoundation
import Observation
import OrvyaKit
import SwiftUI
import UIKit

/// Balão do WhatsApp: cantos de 8 pt e, no primeiro balão do grupo, a ponta no canto de cima (à esquerda no recebido,
/// à direita no enviado).
struct ChatBubbleShape: Shape {
    let outgoing: Bool
    let tail: Bool

    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 8
        let t: CGFloat = 7
        var p = Path()
        let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
        p.addRoundedRect(in: body, cornerSize: CGSize(width: r, height: r), style: .continuous)
        guard tail else { return p }
        if outgoing {
            p.move(to: CGPoint(x: body.maxX - r, y: body.minY))
            p.addLine(to: CGPoint(x: body.maxX + t, y: body.minY))
            p.addQuadCurve(to: CGPoint(x: body.maxX, y: body.minY + t + 3), control: CGPoint(x: body.maxX + 1, y: body.minY + 1))
            p.addLine(to: CGPoint(x: body.maxX, y: body.minY + r))
            p.closeSubpath()
        } else {
            p.move(to: CGPoint(x: body.minX + r, y: body.minY))
            p.addLine(to: CGPoint(x: body.minX - t, y: body.minY))
            p.addQuadCurve(to: CGPoint(x: body.minX, y: body.minY + t + 3), control: CGPoint(x: body.minX - 1, y: body.minY + 1))
            p.addLine(to: CGPoint(x: body.minX, y: body.minY + r))
            p.closeSubpath()
        }
        return p
    }
}

/// ✓ (enviada), ✓✓ (entregue) e ✓✓ no azul do app (lida); relógio na fila e alerta vermelho na falha.
struct ChatTicks: View {
    let status: String?

    var body: some View {
        Group {
            switch status {
            case "queued":
                Image(systemName: "clock").font(.system(size: 10, weight: .medium)).foregroundStyle(ChatPalette.meta)
            case "failed":
                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 12)).foregroundStyle(Color.statusDanger)
            case "delivered", "read":
                ZStack(alignment: .leading) {
                    Image(systemName: "checkmark")
                    Image(systemName: "checkmark").offset(x: 5)
                }
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(status == "read" ? ChatPalette.read : ChatPalette.meta)
                .frame(width: 18, alignment: .leading)
            default:
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(ChatPalette.meta)
            }
        }
        .accessibilityLabel(label)
    }

    private var label: String {
        switch status {
        case "queued": "Na fila"
        case "failed": "Falhou"
        case "delivered": "Entregue"
        case "read": "Lida"
        default: "Enviada"
        }
    }
}

/// Um item da linha do tempo: evento em pílula central ou balão de mensagem.
struct SupportItemView: View {
    let item: SupportItem
    let firstInGroup: Bool
    let myName: String?
    let open: (SupportItemMedia) -> Void
    let load: (SupportItemMedia) async throws -> DownloadedFile

    var body: some View {
        switch item.kind {
        case .event:
            ChatSystemPill(text: item.text ?? item.action ?? "")
                .padding(.vertical, 4)
        case .incoming, .outgoing:
            SupportBubble(item: item, firstInGroup: firstInGroup, myName: myName, open: open, load: load)
                .padding(.top, firstInGroup ? 6 : 0)
        }
    }
}

/// Balão de mensagem: quem enviou (equipe, resposta automática), o arquivo, o texto, a hora e os ✓✓ no canto de baixo e,
/// embaixo do balão, os botões do modelo ou da mensagem interativa.
struct SupportBubble: View {
    let item: SupportItem
    let firstInGroup: Bool
    let myName: String?
    let open: (SupportItemMedia) -> Void
    let load: (SupportItemMedia) async throws -> DownloadedFile

    private var outgoing: Bool { item.kind == .outgoing }
    private var caption: String? { item.text?.nilIfBlank }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if outgoing { Spacer(minLength: 48) }
            VStack(alignment: outgoing ? .trailing : .leading, spacing: 3) {
                bubble
                buttons
            }
            if !outgoing { Spacer(minLength: 48) }
        }
        .padding(outgoing ? .trailing : .leading, 7)
        .accessibilityElement(children: .contain)
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let sender = senderLabel {
                Text(sender)
                    .font(.orvya(.caption, weight: .semibold))
                    .foregroundStyle(ChatPalette.accent)
            }
            if let header = item.interactive?.media, item.media == nil {
                Label(Self.headerLabel(header), systemImage: "paperclip")
                    .font(.orvya(.footnote))
                    .foregroundStyle(ChatPalette.meta)
            }
            if let media = item.media {
                SupportMediaView(media: media, outgoing: outgoing, open: open, load: load)
            }
            if let unsupported = item.unsupported {
                VStack(alignment: .leading, spacing: 2) {
                    Label(unsupported.label, systemImage: "nosign").font(.orvya(.subheadline, weight: .semibold))
                    Text(unsupported.text).font(.orvya(.footnote)).foregroundStyle(ChatPalette.meta)
                }
                .foregroundStyle(Color.orvyaInk)
            }
            if let reply = item.interactive?.title, !outgoing {
                Label(reply, systemImage: "arrowshape.turn.up.left")
                    .font(.orvya(.footnote, weight: .medium))
                    .foregroundStyle(ChatPalette.accent)
            }
            textAndMeta
            if let footer = item.interactive?.footer?.nilIfBlank {
                Text(footer).font(.orvya(.caption)).foregroundStyle(ChatPalette.meta)
            }
            if item.status == "failed", let error = item.error?.nilIfBlank {
                Text(error).font(.orvya(.caption)).foregroundStyle(Color.statusDanger)
            }
            if let intent = item.intent {
                Text(intent).font(.orvya(.caption2, weight: .semibold)).foregroundStyle(Color.statusWarning)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 5)
        .background(ChatBubbleShape(outgoing: outgoing, tail: firstInGroup).fill(outgoing ? ChatPalette.bubbleOut : ChatPalette.bubbleIn))
        .shadow(color: .black.opacity(0.06), radius: 0.5, x: 0, y: 1)
        .contextMenu {
            if let text = caption {
                Button { UIPasteboard.general.string = text } label: { Label("Copiar", systemImage: "doc.on.doc") }
            }
            if let label = item.statusLabel { Text(label) }
            Text(BR.dateTime(item.at, timeZone: SupportText.timeZone))
        }
    }

    /// Texto e, no canto de baixo à direita, a hora e os ✓✓ (como o WhatsApp, sem quebrar a última linha à toa).
    @ViewBuilder private var textAndMeta: some View {
        let meta = HStack(spacing: 3) {
            if item.template != nil {
                Image(systemName: "text.bubble").font(.system(size: 9)).foregroundStyle(ChatPalette.meta)
            }
            Text(SupportText.time(item.at))
                .font(.orvya(.caption2))
                .foregroundStyle(ChatPalette.meta)
                .monospacedDigit()
            if outgoing { ChatTicks(status: item.status) }
        }
        .fixedSize()
        if let text = caption {
            ZStack(alignment: .bottomTrailing) {
                (Text(Self.attributed(text)) + Text(outgoing ? "\u{2003}\u{2003}\u{2003}\u{2002}" : "\u{2003}\u{2003}\u{2002}"))
                    .font(.orvya(.body))
                    .foregroundStyle(Color.orvyaInk)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                meta.offset(y: 2)
            }
        } else {
            meta.frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// Nome de quem enviou: nas enviadas, o nome da pessoa da equipe (menos você), "Resposta automática" ou "Pedido de nota".
    private var senderLabel: String? {
        guard outgoing, firstInGroup, let label = item.label?.nilIfBlank else { return nil }
        if item.author == "TEAM", label == myName { return nil }
        return label
    }

    @ViewBuilder private var buttons: some View {
        let list = item.interactive?.buttons ?? []
        let rows = item.interactive?.rows ?? []
        if !list.isEmpty || !rows.isEmpty || item.interactive?.button != nil {
            VStack(spacing: 2) {
                ForEach(Array(list.enumerated()), id: \.offset) { _, b in
                    buttonRow(b.title, systemImage: Self.icon(b.kind), url: b.url.flatMap(URL.init(string:)))
                }
                if let open = item.interactive?.button {
                    buttonRow(open, systemImage: "list.bullet", url: nil)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    buttonRow(r.title, systemImage: "circle", url: nil)
                }
            }
            .frame(maxWidth: 300)
        }
    }

    private func buttonRow(_ title: String, systemImage: String, url: URL?) -> some View {
        Group {
            if let url {
                Link(destination: url) { buttonLabel(title, systemImage: systemImage) }
            } else {
                buttonLabel(title, systemImage: systemImage)
            }
        }
    }

    private func buttonLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.orvya(.subheadline, weight: .medium))
            .foregroundStyle(ChatPalette.accent)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(outgoing ? ChatPalette.bubbleOut : ChatPalette.bubbleIn, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 0.5, x: 0, y: 1)
    }

    static func icon(_ kind: String?) -> String {
        switch kind {
        case "url": "arrow.up.right.square"
        case "phone": "phone"
        case "copy": "doc.on.doc"
        default: "arrowshape.turn.up.left"
        }
    }

    static func headerLabel(_ kind: String) -> String {
        switch kind {
        case "image": "Imagem do modelo"
        case "video": "Vídeo do modelo"
        case "document": "Documento do modelo"
        case "location": "Localização do modelo"
        default: "Anexo do modelo"
        }
    }

    /// Negrito, itálico e tachado do WhatsApp (*negrito*, _itálico_, ~tachado~) e links tocáveis.
    static func attributed(_ text: String) -> AttributedString {
        var markdown = text
        markdown = markdown.replacingOccurrences(of: #"(?<![\w*])\*(?!\s)([^*\n]+?)(?<!\s)\*(?![\w*])"#, with: "**$1**", options: .regularExpression)
        markdown = markdown.replacingOccurrences(of: #"(?<![\w~])~(?!\s)([^~\n]+?)(?<!\s)~(?![\w~])"#, with: "~~$1~~", options: .regularExpression)
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var out = (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(text)
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let plain = String(out.characters)
            var from = out.startIndex
            for m in detector.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
                guard let url = m.url, let r = Range(m.range, in: plain),
                      let found = out[from...].range(of: String(plain[r])) else { continue }
                out[found].link = url
                out[found].foregroundColor = ChatPalette.accent
                from = found.upperBound
            }
        }
        return out
    }
}

// MARK: - Arquivos

/// Arquivo da mensagem: foto (miniatura), vídeo (miniatura com o play), áudio (tocador do WhatsApp), documento (ícone,
/// nome e tamanho) e localização. O toque abre a visualização do iOS.
struct SupportMediaView: View {
    let media: SupportItemMedia
    let outgoing: Bool
    let open: (SupportItemMedia) -> Void
    let load: (SupportItemMedia) async throws -> DownloadedFile

    var body: some View {
        if media.url == nil, media.type != "location" {
            Label(media.error ?? "Arquivo indisponível.", systemImage: "exclamationmark.triangle")
                .font(.orvya(.footnote))
                .foregroundStyle(ChatPalette.meta)
                .frame(maxWidth: 240, alignment: .leading)
        } else {
            switch media.type {
            case "image", "sticker":
                SupportImageThumb(media: media, load: load)
                    .onTapGesture { open(media) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Foto")
            case "audio":
                SupportAudioPlayer(media: media, outgoing: outgoing, load: load)
            case "location":
                if let url = media.url.flatMap(URL.init(string:)) {
                    Link(destination: url) {
                        Label(media.name ?? "Localização", systemImage: "mappin.and.ellipse")
                            .font(.orvya(.subheadline, weight: .medium))
                            .foregroundStyle(ChatPalette.accent)
                            .frame(width: 220, height: 64)
                            .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            case "video":
                Button { open(media) } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.85))
                        Image(systemName: "play.circle.fill").font(.system(size: 44)).foregroundStyle(.white)
                    }
                    .frame(width: 240, height: 150)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Vídeo")
            default:
                Button { open(media) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: Self.documentIcon(media))
                            .font(.system(size: 26))
                            .foregroundStyle(ChatPalette.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(media.name ?? "Documento")
                                .font(.orvya(.subheadline, weight: .medium))
                                .foregroundStyle(Color.orvyaInk)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text([media.size.map { BR.fileSize(Int($0)) }, Self.ext(media)].compactMap { $0 }.joined(separator: " · "))
                                .font(.orvya(.caption))
                                .foregroundStyle(ChatPalette.meta)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .frame(width: 240)
                    .background(Color.black.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
    }

    static func ext(_ m: SupportItemMedia) -> String? {
        let e = ((m.name ?? "") as NSString).pathExtension.uppercased()
        return e.isEmpty ? nil : e
    }

    static func documentIcon(_ m: SupportItemMedia) -> String {
        switch ((m.name ?? "") as NSString).pathExtension.lowercased() {
        case "pdf": "doc.richtext.fill"
        case "xls", "xlsx", "csv": "tablecells.fill"
        case "ppt", "pptx": "rectangle.on.rectangle.angled.fill"
        default: "doc.fill"
        }
    }
}

/// Miniatura da foto, baixada com a sessão do painel.
struct SupportImageThumb: View {
    let media: SupportItemMedia
    let load: (SupportItemMedia) async throws -> DownloadedFile
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.black.opacity(0.06)
                    if failed {
                        Image(systemName: "photo").font(.system(size: 30)).foregroundStyle(ChatPalette.meta)
                    } else {
                        ProgressView()
                    }
                }
            }
        }
        .frame(width: 240, height: media.type == "sticker" ? 140 : 240)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .task(id: media.url) {
            guard image == nil else { return }
            do {
                let file = try await load(media)
                image = UIImage(data: file.data)
                failed = image == nil
            } catch {
                failed = true
            }
        }
    }
}

/// Tocador de áudio no desenho do WhatsApp: play/pausa, a barra de progresso que se arrasta, a duração e, no áudio de
/// voz, o microfone no lugar do avatar.
@MainActor
@Observable
final class ChatAudioPlayer: NSObject, AVAudioPlayerDelegate {
    /// Só um áudio toca por vez.
    static weak var current: ChatAudioPlayer?

    private(set) var playing = false
    private(set) var duration: TimeInterval = 0
    var progress: Double = 0
    private var player: AVAudioPlayer?
    private var timer: Timer?

    func prepare(_ data: Data) {
        guard player == nil else { return }
        player = try? AVAudioPlayer(data: data)
        player?.delegate = self
        player?.prepareToPlay()
        duration = player?.duration ?? 0
    }

    var ready: Bool { player != nil }

    func toggle() {
        guard let player else { return }
        if playing {
            pause()
        } else {
            if let other = Self.current, other !== self { other.pause() }
            Self.current = self
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try? AVAudioSession.sharedInstance().setActive(true)
            if progress >= 0.999 { player.currentTime = 0 }
            player.play()
            playing = true
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        }
    }

    func pause() {
        player?.pause()
        playing = false
        timer?.invalidate()
        timer = nil
    }

    func seek(_ fraction: Double) {
        guard let player else { return }
        player.currentTime = max(0, min(1, fraction)) * player.duration
        progress = fraction
    }

    private func tick() {
        guard let player, player.duration > 0 else { return }
        progress = player.currentTime / player.duration
    }

    var elapsedText: String {
        let t = playing || progress > 0 ? progress * duration : duration
        let s = Int(t.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.pause()
            self.progress = 1
        }
    }
}

struct SupportAudioPlayer: View {
    let media: SupportItemMedia
    let outgoing: Bool
    let load: (SupportItemMedia) async throws -> DownloadedFile
    @State private var player = ChatAudioPlayer()
    @State private var loading = false
    @State private var failed = false

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Color.buttonPrimary).frame(width: 40, height: 40)
                Image(systemName: media.voice ? "mic.fill" : "music.note").font(.system(size: 17)).foregroundStyle(.white)
            }
            .accessibilityHidden(true)
            Button {
                Task { await play() }
            } label: {
                Group {
                    if loading { ProgressView() } else {
                        Image(systemName: failed ? "exclamationmark.triangle" : (player.playing ? "pause.fill" : "play.fill"))
                            .font(.system(size: 22))
                    }
                }
                .foregroundStyle(ChatPalette.meta)
                .frame(width: 28, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.playing ? "Pausar áudio" : "Tocar áudio")
            VStack(alignment: .leading, spacing: 4) {
                Slider(value: Binding(get: { player.progress }, set: { player.seek($0) }), in: 0...1)
                    .tint(ChatPalette.accent)
                    .disabled(!player.ready)
                    .controlSize(.mini)
                Text(player.ready ? player.elapsedText : (media.voice ? "Mensagem de voz" : (media.name ?? "Áudio")))
                    .font(.orvya(.caption2))
                    .foregroundStyle(ChatPalette.meta)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .frame(width: 250)
        .onDisappear { player.pause() }
    }

    private func play() async {
        if player.ready { player.toggle(); return }
        loading = true
        defer { loading = false }
        do {
            let file = try await load(media)
            player.prepare(file.data)
            failed = !player.ready
            if player.ready { player.toggle() }
        } catch {
            failed = true
        }
    }
}
