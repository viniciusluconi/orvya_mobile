import AVFoundation
import Observation
import OrvyaKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Barra de mensagens no padrão do WhatsApp, com as cores do app: a caixa arredondada com o emoji à esquerda, o texto
/// (até 6 linhas), o clipe dos anexos e a câmera à direita, e fora dela o botão redondo azul que é o microfone (toque
/// para gravar um áudio) e vira o enviar quando há texto. "/" abre as respostas rápidas ({nome} vira o primeiro nome).
/// O painel de emojis troca o teclado. Antes de enviar um arquivo, a prévia com a legenda.
struct SupportComposer: View {
    @Binding var text: String
    let capabilities: SupportCapabilities
    let replies: [SupportQuickReply]
    let firstName: String?
    let busy: SupportChatModel.Busy?
    let onSend: (String) async -> Bool
    let onFile: (PickedFile, String?) async -> String?
    let onTemplate: () -> Void
    let onReplies: () -> Void
    let onTyping: () -> Void

    @Environment(ToastCenter.self) private var toasts
    @FocusState private var focused: Bool
    @State private var showEmoji = false
    @State private var attachMenu = false
    @State private var photoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var fileImporter = false
    @State private var importTypes: [UTType] = [.item]
    @State private var camera = false
    @State private var pending: PickedFile?
    @State private var recorder = ChatVoiceRecorder()
    @State private var problem: String?

    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var acceptsFiles: Bool { !capabilities.media.isEmpty }

    /// Sugestões das respostas rápidas enquanto o texto é "/atalho".
    private var suggestions: [SupportQuickReply] {
        guard text.hasPrefix("/"), !text.contains(" "), !text.contains("\n") else { return [] }
        let term = text.dropFirst().lowercased()
        return Array(replies.filter { term.isEmpty || $0.shortcut.lowercased().contains(term) }.prefix(8))
    }

    var body: some View {
        VStack(spacing: 0) {
            if !suggestions.isEmpty { suggestionsPanel }
            if let problem {
                Text(problem)
                    .font(.orvya(.caption))
                    .foregroundStyle(Color.statusDanger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
            }
            Group {
                if recorder.isRecording {
                    recordingBar
                } else {
                    inputBar
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            if showEmoji {
                ChatEmojiPanel { insert($0) }
                    .frame(height: 260)
                    .transition(.move(edge: .bottom))
            }
        }
        .background(Color.orvyaCanvas.opacity(0.98))
        .overlay(alignment: .top) { OrvyaDivider() }
        .orvyaActionSheet(isPresented: $attachMenu) { attachActions }
        .photosPicker(isPresented: $photoPicker, selection: $photoItem, matching: photoFilter)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await loadPhoto(item) }
        }
        // Um seletor de arquivos só (dois na mesma tela não abrem): o tipo muda entre documento e áudio.
        .fileImporter(isPresented: $fileImporter, allowedContentTypes: importTypes) { result in importFile(result) }
        .fullScreenCover(isPresented: $camera) {
            ChatCameraPicker { image in
                camera = false
                guard let image, let data = image.jpegData(compressionQuality: 0.85) else { return }
                stage(PickedFile(name: "foto-\(Self.stamp()).jpg", data: data, mimeType: "image/jpeg"))
            }
            .ignoresSafeArea()
        }
        .sheet(item: $pending) { file in
            SupportMediaPreviewSheet(file: file, initialCaption: text.trimmingCharacters(in: .whitespacesAndNewlines),
                                     ruleLabel: capabilities.mediaType(fileName: file.name, mimeType: file.mimeType).flatMap { capabilities.media[$0]?.label }) { caption in
                let error = await onFile(file, caption)
                if error == nil, caption?.trimmingCharacters(in: .whitespacesAndNewlines) == text.trimmingCharacters(in: .whitespacesAndNewlines) { text = "" }
                return error
            }
        }
        .onChange(of: text) { _, value in
            problem = nil
            if !value.trimmingCharacters(in: .whitespaces).isEmpty { onTyping() }
        }
        .animation(.easeOut(duration: 0.2), value: showEmoji)
        .animation(.easeOut(duration: 0.15), value: recorder.isRecording)
    }

    // MARK: Caixa de texto

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 6) {
            HStack(alignment: .bottom, spacing: 2) {
                Button {
                    showEmoji.toggle()
                    focused = !showEmoji
                } label: {
                    Image(systemName: showEmoji ? "keyboard" : "face.smiling")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.orvyaIcon)
                        .frame(width: 38, height: 40)
                }
                .accessibilityLabel(showEmoji ? "Teclado" : "Emojis")
                .accessibilityIdentifier("support.composer.emoji")
                TextField("Mensagem", text: $text, axis: .vertical)
                    .font(.orvya(.body))
                    .lineLimit(1...6)
                    .focused($focused)
                    .padding(.vertical, 10)
                    .onChange(of: focused) { _, f in if f { showEmoji = false } }
                    .onChange(of: text) { _, v in if v.count > capabilities.maxText { text = String(v.prefix(capabilities.maxText)) } }
                    .accessibilityIdentifier("support.composer.texto")
                Button { attachMenu = true } label: {
                    Image(systemName: "paperclip")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.orvyaIcon)
                        .frame(width: 36, height: 40)
                }
                .accessibilityLabel("Anexar")
                .accessibilityIdentifier("support.composer.anexar")
                if !hasText, capabilities.media["image"] != nil, UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: {
                        Image(systemName: "camera")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.orvyaIcon)
                            .frame(width: 36, height: 40)
                    }
                    .accessibilityLabel("Câmera")
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, 6)
            .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            roundButton
        }
    }

    /// Microfone sem texto; enviar com texto (ou enquanto envia, o indicador).
    private var roundButton: some View {
        Button {
            if hasText {
                Task {
                    let sent = text
                    if await onSend(sent) { if text == sent { text = "" } }
                }
            } else if capabilities.media["audio"] != nil {
                Task { await startRecording() }
            } else {
                problem = "Este canal não aceita áudio."
            }
        } label: {
            ZStack {
                Circle().fill(ChatPalette.action)
                if busy == .send {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: hasText ? "paperplane.fill" : "mic.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 44, height: 44)
        }
        .disabled(busy != nil)
        .accessibilityLabel(hasText ? "Enviar" : "Gravar áudio")
        .accessibilityIdentifier(hasText ? "support.composer.enviar" : "support.composer.microfone")
    }

    // MARK: Gravação

    /// Gravando: a lixeira cancela, o tempo corre ao lado do ponto vermelho pulsando e o botão azul envia o áudio.
    private var recordingBar: some View {
        HStack(spacing: 12) {
            Button { recorder.cancel() } label: {
                Image(systemName: "trash")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.statusDanger)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Descartar áudio")
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.statusDanger)
                    .frame(width: 10, height: 10)
                    .opacity(recorder.pulse ? 1 : 0.3)
                Text(recorder.elapsedText)
                    .font(.orvya(.body))
                    .monospacedDigit()
                    .foregroundStyle(Color.orvyaInk)
                ChatLevelMeter(levels: recorder.levels)
                    .frame(height: 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Gravando áudio, \(recorder.elapsedText)")
            Button { Task { await finishRecording() } } label: {
                ZStack {
                    Circle().fill(ChatPalette.action)
                    if busy == .media { ProgressView().tint(.white) } else {
                        Image(systemName: "paperplane.fill").font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                    }
                }
                .frame(width: 44, height: 44)
            }
            .disabled(busy != nil)
            .accessibilityLabel("Enviar áudio")
        }
    }

    private func startRecording() async {
        focused = false
        showEmoji = false
        guard await ChatVoiceRecorder.requestPermission() else {
            problem = "Permita o microfone em Ajustes › Orvya para gravar áudios."
            return
        }
        if !recorder.start() { problem = "Não foi possível começar a gravação." }
    }

    private func finishRecording() async {
        guard let file = recorder.stop() else { return }
        if let error = validate(file) { problem = error; return }
        if let error = await onFile(file, nil) { problem = error }
    }

    // MARK: Anexos

    private var photoFilter: PHPickerFilter {
        var kinds: [PHPickerFilter] = []
        if capabilities.media["image"] != nil { kinds.append(.images) }
        if capabilities.media["video"] != nil { kinds.append(.videos) }
        return kinds.isEmpty ? .images : .any(of: kinds)
    }

    private var attachActions: [SheetAction] {
        var out: [SheetAction] = []
        if capabilities.media["document"] != nil {
            out.append(SheetAction(title: "Documento", systemImage: "doc", identifier: "support.anexo.documento") { importTypes = [.item]; fileImporter = true })
        }
        if capabilities.media["image"] != nil || capabilities.media["video"] != nil {
            out.append(SheetAction(title: "Fotos e vídeos", systemImage: "photo.on.rectangle", identifier: "support.anexo.fotos") { photoPicker = true })
        }
        if capabilities.media["image"] != nil, UIImagePickerController.isSourceTypeAvailable(.camera) {
            out.append(SheetAction(title: "Câmera", systemImage: "camera", identifier: "support.anexo.camera") { camera = true })
        }
        if capabilities.media["audio"] != nil {
            out.append(SheetAction(title: "Arquivo de áudio", systemImage: "waveform", identifier: "support.anexo.audio") { importTypes = [.audio]; fileImporter = true })
        }
        if capabilities.templates {
            out.append(SheetAction(title: "Modelo de mensagem", systemImage: "text.bubble", identifier: "support.anexo.modelo") { onTemplate() })
        }
        out.append(SheetAction(title: "Respostas rápidas", systemImage: "bolt", identifier: "support.anexo.respostas") { onReplies() })
        return out
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            problem = "Não foi possível abrir o arquivo escolhido."
            return
        }
        if isVideo {
            stage(PickedFile(name: "video-\(Self.stamp()).mp4", data: data, mimeType: "video/mp4"))
        } else if let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.85) {
            // HEIC e outros formatos viram JPEG (o WhatsApp aceita JPG, PNG e WEBP).
            stage(PickedFile(name: "foto-\(Self.stamp()).jpg", data: jpeg, mimeType: "image/jpeg"))
        } else {
            problem = "Formato de imagem não suportado."
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        guard case let .success(url) = result else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            problem = "Não foi possível abrir o arquivo escolhido."
            return
        }
        stage(PickedFile(name: url.lastPathComponent, data: data))
    }

    /// Confere o formato e o tamanho pelas regras do canal antes de mostrar a prévia.
    private func validate(_ file: PickedFile) -> String? {
        guard acceptsFiles else { return "Este canal só aceita texto: o arquivo não foi enviado." }
        guard let type = capabilities.mediaType(fileName: file.name, mimeType: file.mimeType), let rule = capabilities.media[type] else {
            return "Formato que o WhatsApp não aceita. Envie JPG, PNG ou WEBP (imagem), MP4 ou 3GP (vídeo), MP3, M4A, OGG, AAC ou AMR (áudio), ou PDF, Word, Excel, PowerPoint ou TXT (documento)."
        }
        if Double(file.size) > rule.maxMb * 1_048_576 {
            return "\(rule.label) de até \(Int(rule.maxMb)) MB: o arquivo tem \(BR.fileSize(file.size))."
        }
        return nil
    }

    private func stage(_ file: PickedFile) {
        if let error = validate(file) { problem = error; return }
        pending = file
    }

    private func insert(_ emoji: String) {
        text += emoji
    }

    private var suggestionsPanel: some View {
        VStack(spacing: 0) {
            ForEach(suggestions) { r in
                Button {
                    text = r.filled(firstName: firstName)
                    focused = true
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("/\(r.shortcut)").font(.orvya(.subheadline, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                        Text(r.text).font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) { OrvyaDivider() }
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowPressStyle())
            }
        }
        .frame(maxHeight: 260)
        .background(Color.orvyaCard)
    }

    static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }
}

/// Barras do nível do microfone durante a gravação.
struct ChatLevelMeter: View {
    let levels: [Float]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(Color.orvyaIcon)
                    .frame(width: 2.5, height: max(3, CGFloat(level) * 24))
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Gravador de áudio da barra de mensagens: AAC em M4A, mono, que o WhatsApp aceita como áudio.
@MainActor
@Observable
final class ChatVoiceRecorder {
    private(set) var isRecording = false
    private(set) var elapsed: TimeInterval = 0
    private(set) var levels: [Float] = []
    private(set) var pulse = true
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var url: URL?

    static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    var elapsedText: String {
        let s = Int(elapsed)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    func start() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("audio-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
            ]
            let r = try AVAudioRecorder(url: file, settings: settings)
            r.isMeteringEnabled = true
            guard r.record() else { return false }
            recorder = r
            url = file
            elapsed = 0
            levels = []
            isRecording = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            return true
        } catch {
            return false
        }
    }

    private func tick() {
        guard let recorder else { return }
        elapsed = recorder.currentTime
        recorder.updateMeters()
        let db = recorder.averagePower(forChannel: 0)
        let level = max(0, min(1, (db + 50) / 50))
        levels.append(level)
        if levels.count > 40 { levels.removeFirst(levels.count - 40) }
        if Int(elapsed * 10) % 5 == 0 { pulse.toggle() }
        // O WhatsApp aceita áudios de até 16 MB: 15 minutos ficam bem abaixo disso nesta qualidade.
        if elapsed >= 15 * 60 { recorder.pause() }
    }

    /// Para e devolve o arquivo (nil se tiver menos de 1 s).
    func stop() -> PickedFile? {
        guard let recorder, let url else { return nil }
        let duration = recorder.currentTime
        recorder.stop()
        reset()
        defer { try? FileManager.default.removeItem(at: url) }
        guard duration >= 1, let data = try? Data(contentsOf: url) else { return nil }
        return PickedFile(name: "audio-\(SupportComposer.stamp()).m4a", data: data, mimeType: "audio/mp4")
    }

    func cancel() {
        recorder?.stop()
        recorder?.deleteRecording()
        reset()
    }

    private func reset() {
        timer?.invalidate()
        timer = nil
        recorder = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Painel de emojis no lugar do teclado, por categoria, como o do WhatsApp.
struct ChatEmojiPanel: View {
    let onPick: (String) -> Void
    @State private var category = 0

    private static let categories: [(icon: String, label: String, emojis: String)] = [
        ("face.smiling", "Carinhas", "😀😃😄😁😆😅😂🤣🥲😊😇🙂🙃😉😌😍🥰😘😗😙😚😋😛😝😜🤪🤨🧐🤓😎🥸🤩🥳😏😒😞😔😟😕🙁☹️😣😖😫😩🥺😢😭😤😠😡🤬🤯😳🥵🥶😱😨😰😥😓🤗🤔🫡🤭🫢🤫🤥😶😐😑😬🙄😯😦😧😮😲🥱😴🤤😪😵🤐🥴🤢🤮🤧😷🤒🤕"),
        ("hand.wave", "Gestos", "👋🤚🖐️✋🖖👌🤌🤏✌️🤞🫰🤟🤘🤙👈👉👆👇☝️👍👎✊👊🤛🤜👏🙌🫶👐🤲🤝🙏✍️💪🦾"),
        ("heart", "Símbolos", "❤️🧡💛💚💙💜🖤🤍🤎💔❣️💕💞💓💗💖💘💝✅☑️✔️❌❎⚠️❗❓‼️⁉️💯🔥✨⭐🌟💫🎉🎊🎁🏆🥇📌📍"),
        ("briefcase", "Trabalho", "💼📁📂🗂️📅📆🗓️📇📈📉📊📋📎🖇️📏📐✂️🗃️🗄️🗑️🔒🔓🔏🔐🔑🗝️⚖️🏛️📝✏️🖊️🖋️📄📃📑🧾📰💻🖥️⌨️🖱️📱☎️📞📠📧📨📩📤📥📦"),
        ("cup.and.saucer", "Objetos", "☕🍵🥤🍰🎂🍫🍪🍕🍔🌮🍣🍎🍌🍇🍉🍓🥑🥗🌞🌙⭐☁️🌧️⛈️❄️🌈🌻🌹🌷🌸🍀🌳🚗✈️🏠🏢⏰⌛⏳💡🔔📣🎵🎶"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                let emojis = Array(Self.categories[category].emojis).map(String.init)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 6) {
                    ForEach(Array(emojis.enumerated()), id: \.offset) { _, e in
                        Button { onPick(e) } label: {
                            Text(e).font(.system(size: 30)).frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(PressDimStyle())
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 8)
            }
            OrvyaDivider()
            HStack {
                ForEach(Self.categories.indices, id: \.self) { i in
                    Button { category = i } label: {
                        Image(systemName: Self.categories[i].icon)
                            .font(.system(size: 18))
                            .foregroundStyle(category == i ? Color.brandPrimary : Color.orvyaIcon)
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .accessibilityLabel(Self.categories[i].label)
                    .accessibilityAddTraits(category == i ? .isSelected : [])
                }
            }
            .padding(.horizontal, 8)
        }
        .background(Color.orvyaCanvas)
    }
}

/// Câmera do iPhone para a foto do anexo.
struct ChatCameraPicker: UIViewControllerRepresentable {
    let completion: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let completion: (UIImage?) -> Void
        init(completion: @escaping (UIImage?) -> Void) { self.completion = completion }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            completion(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(nil) }
    }
}
