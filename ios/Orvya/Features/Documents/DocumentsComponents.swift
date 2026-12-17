import OrvyaKit
import SwiftUI

// Peças comuns da seção Documentos: ícone por tipo de arquivo, linha da lista, abrir/baixar e textos no plural.

/// Ícone do documento pela extensão do arquivo (o `FileTypeIcon` do web): PDF, Word, Excel, imagem, compactado e
/// demais arquivos; links e documentos padrão sem arquivo têm o próprio ícone.
enum DocLibFileType {
    static func icon(for d: DocumentRecord) -> OIcon {
        if d.isLink { return .link }
        if let name = d.fileName, !name.isEmpty { return icon(fileName: name, mimeType: d.mimeType) }
        // Documento padrão em HTML: o download gera um PDF.
        if d.kind == "STANDARD" { return .filePdf }
        return icon(fileName: "", mimeType: d.mimeType)
    }

    static func icon(fileName: String, mimeType: String? = nil) -> OIcon {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "pdf": return .filePdf
        case "doc", "docx", "odt", "rtf", "pages": return .fileWord
        case "xls", "xlsx", "ods", "numbers": return .fileExcel
        case "csv": return .fileCsv
        case "png", "jpg", "jpeg", "webp", "gif", "heic", "heif", "tif", "tiff", "bmp": return .fileImage
        case "zip", "rar", "7z", "gz", "tar": return .fileZipper
        default:
            if let mimeType {
                if mimeType.hasPrefix("image/") { return .fileImage }
                if mimeType == "application/pdf" { return .filePdf }
            }
            return .fileAlt
        }
    }

    /// Cor do ícone como o `FileTypeIcon` do web: PDF e Word com as cores próprias (vermelho e azul); os demais tipos,
    /// links incluídos, no cinza das linhas.
    static func tint(_ icon: OIcon) -> Color {
        switch icon {
        case .filePdf: .oDanger
        case .fileWord: .oPrimary
        default: .oTextMuted
        }
    }
}

/// Ícone do tipo de arquivo solto (sem fundo, como no web), na cor do tipo, centrado numa caixa de `size`.
struct DocLibFileIcon: View {
    let icon: OIcon
    var size: CGFloat = 32

    var body: some View {
        IconView(icon, size: size >= 28 ? 20 : 16)
            .foregroundStyle(DocLibFileType.tint(icon))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Linha da lista de documentos: tipo, descrição, arquivo/link/modelo, vínculos, responsável e última edição.
struct DocLibRow: View {
    let document: DocumentRecord
    let responsible: String?
    let timeZone: TimeZone

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            DocLibFileIcon(icon: DocLibFileType.icon(for: document), size: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(document.description.isEmpty ? "Sem descrição" : document.description)
                    .font(.oHeadline)
                    .foregroundStyle(Color.oText)
                    .lineLimit(2)
                if !document.subtitle.isEmpty {
                    Text(document.subtitle)
                        .font(.oSubheadline)
                        .foregroundStyle(Color.oTextMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                links
                footer
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder
    private var links: some View {
        let record = document.matter?.title ?? document.consultation?.subject
        if record != nil || document.contact != nil {
            HStack(spacing: OSpace.sm) {
                if let record {
                    DocLibInlineLabel(icon: document.matter != nil ? .folder : .userSound, text: record)
                }
                if let person = document.contact?.name {
                    DocLibInlineLabel(icon: .user, text: person)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            let meta = [responsible, document.updatedAt.map { BR.date($0, timeZone: timeZone) }].compactMap { $0 }
            if !meta.isEmpty {
                Text(meta.joined(separator: " · "))
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextSubtle)
                    .lineLimit(1)
            }
            if document.shareWithClient {
                OBadge("Compartilhado", tone: .success, icon: .shareAlt)
            }
        }
    }

    private var accessibilityText: String {
        var parts = [document.kindLabel, document.description]
        if !document.subtitle.isEmpty { parts.append(document.subtitle) }
        if let m = document.matter?.title { parts.append("Processo \(m)") }
        if let c = document.consultation?.subject { parts.append("Atendimento \(c)") }
        if let p = document.contact?.name { parts.append("Pessoa \(p)") }
        if document.shareWithClient { parts.append("Compartilhado com o cliente") }
        return parts.joined(separator: ", ")
    }
}

/// Ícone pequeno e texto numa linha (vínculos das linhas).
struct DocLibInlineLabel: View {
    let icon: OIcon
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            IconView(icon, size: 12)
            Text(text).lineLimit(1)
        }
        .font(.oFootnote)
        .foregroundStyle(Color.oTextMuted)
    }
}

/// Abrir um documento: link no navegador; arquivo ou documento padrão (PDF gerado) no Quick Look, com compartilhar,
/// salvar em Arquivos e imprimir.
@MainActor
enum DocLibOpener {
    static func open(_ d: DocumentRecord, service: DocumentsService, previewer: FilePreviewer, toasts: ToastCenter, openURL: OpenURLAction) async {
        if d.isLink {
            if let url = d.linkURL { openURL(url) } else { toasts.error("Link inválido.") }
            return
        }
        await previewer.open({ try await service.file(for: d) }, toasts: toasts)
    }

    /// DOCX do documento padrão em HTML.
    static func exportDocx(_ d: DocumentRecord, service: DocumentsService, previewer: FilePreviewer, toasts: ToastCenter) async {
        let id = d.id
        let name = d.description
        await previewer.open({ try await service.export(id, format: "docx", fallbackName: name) }, toasts: toasts)
    }

    /// Baixa o arquivo para a folha de compartilhar do iOS.
    static func download(_ d: DocumentRecord, service: DocumentsService) async throws -> URL {
        let file = try await service.file(for: d)
        return try TemporaryFiles.write(file)
    }
}

/// Textos com número ("1 documento", "3 documentos").
enum DocLibText {
    static func documents(_ n: Int) -> String { "\(n) \(n == 1 ? "documento" : "documentos")" }
    static func selected(_ n: Int) -> String { "\(documents(n)) \(n == 1 ? "selecionado" : "selecionados")" }
}

/// Arquivos baixados para compartilhar (um ou vários).
struct DocLibShareFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// Folha com os arquivos baixados: compartilhar, salvar em Arquivos ou enviar por outro app.
struct DocLibShareSheet: View {
    let files: DocLibShareFiles
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    ShareLink(items: files.urls) {
                        HStack(spacing: OSpace.sm) {
                            IconView(.shareAlt, size: 16)
                            Text(files.urls.count == 1 ? "Compartilhar ou salvar" : "Compartilhar ou salvar os \(files.urls.count) arquivos")
                        }
                        .oButtonText()
                        .foregroundStyle(Color.oOnPrimary)
                        .frame(maxWidth: .infinity, minHeight: OSize.control)
                        .background(Capsule().fill(Color.oPrimary))
                    }
                    .accessibilityIdentifier("documents.share.all")
                    ORowGroup {
                        ForEach(Array(files.urls.enumerated()), id: \.offset) { index, url in
                            if index > 0 { ODivider() }
                            HStack(spacing: OSpace.md) {
                                DocLibFileIcon(icon: DocLibFileType.icon(fileName: url.lastPathComponent), size: 32)
                                Text(url.lastPathComponent)
                                    .font(.oCallout)
                                    .foregroundStyle(Color.oText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, OSpace.sm)
                        }
                    }
                }
                .padding(OSpace.page)
            }
            .oScreenBackground()
            .navigationTitle(files.urls.count == 1 ? "Arquivo baixado" : "Arquivos baixados")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton { dismiss() }.accessibilityIdentifier("documents.share.close")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Conteúdo HTML do documento padrão como texto simples (sem WebKit).
enum DocLibHTML {
    static func plainText(_ html: String) -> String {
        var s = html
        for tag in ["<br>", "<br/>", "<br />", "</p>", "</div>", "</li>", "</h1>", "</h2>", "</h3>", "</h4>", "</tr>"] {
            s = s.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        s = s.replacingOccurrences(of: "<li>", with: "• ", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
                        "&ordm;": "º", "&ordf;": "ª", "&sect;": "§", "&ndash;": "–", "&mdash;": "—"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        s = s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Ação rápida dos cabeçalhos de detalhe (visualizar, compartilhar, assinar...): círculo branco de 44 pt com contorno
/// fino, ícone de 20 no centro e o rótulo embaixo, como os apps nativos de referência.
struct DocLibCircleAction: View {
    let title: String
    let icon: OIcon
    var isLoading = false
    let action: () -> Void

    init(_ title: String, icon: OIcon, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isLoading = isLoading
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(Color.oSurface)
                    Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1)
                    if isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        IconView(icon, size: 20).foregroundStyle(Color.oText)
                    }
                }
                .frame(width: 44, height: 44)
                Text(title)
                    .font(.oCaption)
                    .foregroundStyle(Color.oText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(minWidth: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
        .accessibilityLabel(title)
    }
}
