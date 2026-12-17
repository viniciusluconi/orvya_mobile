import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

/// Importar publicações (ImportModal do web): arquivo `.csv`/`.json` ou conteúdo colado. As válidas são gravadas; as
/// recusadas voltam ao campo para correção ("Reimportar rejeitadas").
struct PubImportSheet: View {
    let onDone: () -> Void

    private enum Mode: Hashable { case file, paste }

    static let example = "data;diario;conteudo;cnj\n20/10/2026;DJE-SP;\"Intimação: manifeste-se a parte no prazo de 15 dias.\";1000123-45.2026.8.26.0100"

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .file
    @State private var fileName: String?
    @State private var fileText: String?
    @State private var text = ""
    @State private var errors: [PublicationImportLineError] = []
    @State private var saved = false
    @State private var running = false
    @State private var showImporter = false
    @State private var showExample = false
    @State private var formError: String?

    var body: some View {
        OFormSheet("Importar publicações", confirmTitle: saved ? "Reimportar" : "Importar", isSaving: running, error: formError) {
            Task { await run() }
        } content: {
            Text("CSV com as colunas data; diário; conteúdo; número CNJ ou JSON com a lista de publicações.")
                .font(.oFootnote).foregroundStyle(Color.oTextMuted)
            OTabs(selection: $mode, tabs: [(Mode.file, "Arquivo"), (Mode.paste, "Colar conteúdo")])
                .padding(.horizontal, -OSpace.page)
            if mode == .file {
                fileField
            } else {
                OTextArea("Conteúdo (CSV ou JSON)", text: $text, placeholder: Self.example, minHeight: 180,
                          identifier: "publications.import.text")
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            DisclosureGroup(isExpanded: $showExample) {
                Text(Self.example)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color.oText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, OSpace.sm)
            } label: {
                Text("Ver exemplo de CSV").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
            }
            .tint(Color.oTextMuted)
            .oCard(padding: OSpace.md)
            if !errors.isEmpty { errorList }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .json, .plainText, .text],
                      allowsMultipleSelection: false) { result in
            handleFile(result)
        }
        .onDisappear { if saved { onDone() } }
    }

    private var fileField: some View {
        OFieldFrame(label: "Arquivo") {
            HStack(spacing: OSpace.sm) {
                Button { showImporter = true } label: {
                    HStack(spacing: OSpace.sm) {
                        IconView(.fileUpload, size: 16).foregroundStyle(Color.oTextMuted)
                        Text(fileName ?? "Escolher arquivo .csv ou .json")
                            .font(.oCallout)
                            .foregroundStyle(fileName == nil ? Color.oTextSubtle : Color.oText)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("publications.import.file")
                if fileName != nil {
                    Button {
                        fileName = nil
                        fileText = nil
                    } label: {
                        IconView(.timesCircle, size: 16).foregroundStyle(Color.oTextSubtle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remover arquivo")
                }
            }
        }
    }

    private var errorList: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text("Linhas não importadas").oOverlineText()
            Text(saved ? "As demais já foram salvas. Corrija o conteúdo acima e reimporte." : "Nenhuma publicação foi importada. Corrija as linhas indicadas e importe de novo.")
                .font(.oFootnote).foregroundStyle(Color.oText)
            ForEach(errors, id: \.line) { e in
                Text("Linha \(e.line): \(e.message)").font(.oFootnote).foregroundStyle(Color.oDangerText)
            }
        }
        .oCard(padding: OSpace.md)
        .accessibilityIdentifier("publications.import.errors")
    }

    private func handleFile(_ result: Result<[URL], Error>) {
        switch result {
        case let .success(urls):
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                fileText = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
                fileName = url.lastPathComponent
            } else {
                toasts.error("Não foi possível ler o arquivo.")
            }
        case let .failure(error):
            toasts.error(error)
        }
    }

    private func run() async {
        let raw: String
        if mode == .file {
            guard let fileText else {
                formError = "Selecione um arquivo .csv ou .json."
                return
            }
            raw = fileText
        } else {
            raw = text
        }
        let payload: PublicationImportPayload
        do {
            payload = try PublicationImportPayload.parse(raw)
        } catch PublicationImportPayload.ParseError.invalidJSON {
            formError = "JSON inválido."
            return
        } catch {
            formError = "Informe o conteúdo a importar."
            return
        }
        formError = nil
        running = true
        defer { running = false }
        do {
            let r = try await PublicationsService(client: session.client).importPublications(payload)
            let imported = PubText.count(r.imported, "publicação importada", "publicações importadas")
            let ignored = PubText.count(r.rejected, "linha ignorada", "linhas ignoradas")
            if r.imported > 0 {
                ChangeFeed.shared.bump(.publications)
                await Badges.shared.refreshPublications()
            }
            if r.rejected == 0 {
                toasts.success("\(imported).")
                onDone()
                saved = false
                dismiss()
                return
            }
            formError = r.imported > 0
                ? "\(imported); \(ignored). Corrija as linhas rejeitadas e reimporte."
                : "Nenhuma publicação foi importada; \(ignored). Corrija as linhas rejeitadas e reimporte."
            errors = r.errors
            saved = saved || r.imported > 0
            mode = .paste
            fileName = nil
            fileText = nil
            text = Self.prettyJSON(r.rejectedItems)
        } catch let e as APIError {
            let lines = PublicationImportPayload.lineErrors(from: e)
            if !lines.isEmpty {
                errors = lines
                formError = "Nenhuma publicação foi importada; \(PubText.count(lines.count, "linha", "linhas")) com erro. Corrija as linhas indicadas e importe de novo."
            } else {
                formError = e.userMessage
            }
        } catch {
            formError = pubErrorText(error)
        }
    }

    static func prettyJSON(_ items: [JSONValue]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(items) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
