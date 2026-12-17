import OrvyaKit
import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// Arquivo escolhido para envio (multipart).
struct PickedFile: Identifiable, Equatable, Sendable {
    let id = UUID()
    var name: String
    var data: Data
    var mimeType: String

    var size: Int { data.count }

    init(name: String, data: Data, mimeType: String? = nil) {
        self.name = name
        self.data = data
        self.mimeType = mimeType ?? MultipartForm.mimeType(forExtension: (name as NSString).pathExtension)
    }
}

extension MultipartForm {
    mutating func addFiles(_ name: String, _ files: [PickedFile]) {
        for f in files { addFile(name, data: f.data, fileName: f.name, mimeType: f.mimeType) }
    }
}

/// Grava o arquivo baixado num diretório temporário próprio da sessão (limpo ao sair da conta).
enum TemporaryFiles {
    static var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("orvya-downloads", isDirectory: true)
    }

    static func write(_ file: DownloadedFile) throws -> URL {
        let dir = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = file.fileName.replacingOccurrences(of: "/", with: "-")
        let url = dir.appendingPathComponent(safe.isEmpty ? "arquivo" : safe)
        try file.data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    /// Chamado no logout e na troca de escritório: nada do contexto anterior fica no aparelho.
    static func purge() {
        try? FileManager.default.removeItem(at: directory)
    }
}

/// Baixa um arquivo da API e abre a visualização nativa (Quick Look), com compartilhar e salvar em Arquivos.
@MainActor
@Observable
final class FilePreviewer {
    var previewURL: URL?
    private(set) var downloading = false

    func open(_ fetch: () async throws -> DownloadedFile, toasts: ToastCenter) async {
        guard !downloading else { return }
        downloading = true
        defer { downloading = false }
        do {
            let file = try await fetch()
            previewURL = try TemporaryFiles.write(file)
        } catch {
            toasts.error(error)
        }
    }
}

extension View {
    /// Quick Look do arquivo baixado (`FilePreviewer.previewURL`).
    func filePreview(_ previewer: FilePreviewer) -> some View {
        modifier(FilePreviewModifier(previewer: previewer))
    }
}

private struct FilePreviewModifier: ViewModifier {
    @Bindable var previewer: FilePreviewer

    func body(content: Content) -> some View {
        content
            .quickLookPreview($previewer.previewURL)
            .overlay {
                if previewer.downloading {
                    VStack(spacing: OSpace.sm) {
                        ProgressView().tint(Color.oPrimary)
                        Text("Baixando…").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    }
                    .padding(OSpace.xl)
                    .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface))
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                }
            }
    }
}

/// Botão "Anexar" com as origens nativas: Arquivos, Fotos e câmera (digitalização de documentos).
struct AttachmentPicker: View {
    @Binding var files: [PickedFile]
    var maxFiles = MultipartForm.maxFiles
    var allowedTypes: [UTType] = [.item]
    var label = "Anexar"

    @Environment(ToastCenter.self) private var toasts
    @State private var showImporter = false
    @State private var showPhotos = false
    @State private var showScanner = false
    @State private var photoItems: [PhotosPickerItem] = []

    var body: some View {
        Menu {
            Button { showImporter = true } label: { Label("Escolher arquivo", icon: .folderOpen) }
            Button { showPhotos = true } label: { Label("Fotos", icon: .fileImage) }
            if VNDocumentCameraViewController.isSupported {
                Button { showScanner = true } label: { Label("Digitalizar documento", icon: .camera) }
            }
        } label: {
            HStack(spacing: 8) {
                IconView(.paperclip, size: 16)
                Text(label).font(.oCalloutMedium)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.oPrimaryText)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Color.oPrimarySoft, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: ORadius.control, style: .continuous).strokeBorder(Color.oPrimary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        }
        .accessibilityIdentifier("attachment.add")
        .fileImporter(isPresented: $showImporter, allowedContentTypes: allowedTypes, allowsMultipleSelection: true) { result in
            switch result {
            case let .success(urls):
                for url in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) { add(PickedFile(name: url.lastPathComponent, data: data)) }
                }
            case let .failure(error):
                toasts.error(error)
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: max(1, maxFiles - files.count), matching: .any(of: [.images, .videos]))
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for (i, item) in items.enumerated() {
                    guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                    let type = item.supportedContentTypes.first
                    let ext = type?.preferredFilenameExtension ?? "jpg"
                    add(PickedFile(name: "foto-\(i + 1).\(ext)", data: data, mimeType: type?.preferredMIMEType))
                }
                photoItems = []
            }
        }
        .fullScreenCover(isPresented: $showScanner) {
            DocumentScanner { data in
                if let data { add(PickedFile(name: "documento-digitalizado.pdf", data: data, mimeType: "application/pdf")) }
                showScanner = false
            }
            .ignoresSafeArea()
        }
    }

    private func add(_ file: PickedFile) {
        guard files.count < maxFiles else {
            toasts.error("Envie até \(maxFiles) arquivos por vez.")
            return
        }
        guard file.size <= MultipartForm.maxFileBytes else {
            toasts.error("\(file.name) passa de 25 MB.")
            return
        }
        files.append(file)
    }
}

/// Lista dos arquivos escolhidos, com remover.
struct PickedFilesList: View {
    @Binding var files: [PickedFile]

    var body: some View {
        ForEach(files) { f in
            HStack(spacing: OSpace.md) {
                IconView(.fileAlt, size: 16).foregroundStyle(Color.oTextMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.name).font(.oCallout).foregroundStyle(Color.oText).lineLimit(1).truncationMode(.middle)
                    Text(BR.fileSize(f.size)).font(.oCaption).foregroundStyle(Color.oTextMuted)
                }
                Spacer()
                Button { files.removeAll { $0.id == f.id } } label: {
                    IconView(.times, size: 16).foregroundStyle(Color.oTextMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remover \(f.name)")
            }
        }
    }
}

/// Digitalização de documentos (VisionKit) → PDF com todas as páginas.
struct DocumentScanner: UIViewControllerRepresentable {
    let completion: (Data?) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        let completion: (Data?) -> Void
        init(completion: @escaping (Data?) -> Void) { self.completion = completion }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let data = NSMutableData()
            let first = scan.pageCount > 0 ? scan.imageOfPage(at: 0) : UIImage()
            let bounds = CGRect(origin: .zero, size: first.size)
            UIGraphicsBeginPDFContextToData(data, bounds, nil)
            for i in 0..<scan.pageCount {
                let image = scan.imageOfPage(at: i)
                UIGraphicsBeginPDFPageWithInfo(CGRect(origin: .zero, size: image.size), nil)
                image.draw(in: CGRect(origin: .zero, size: image.size))
            }
            UIGraphicsEndPDFContext()
            completion(data as Data)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { completion(nil) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { completion(nil) }
    }
}
