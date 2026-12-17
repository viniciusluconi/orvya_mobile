import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

/// Importação manual de publicações: arquivo `.csv`/`.json` ou conteúdo colado. As válidas são gravadas; as recusadas
/// voltam ao campo para correção ("Reimportar somente rejeitadas").
struct PublicationImportSheet: View {
    let onDone: () -> Void

    init(onDone: @escaping () -> Void) {
        self.onDone = onDone
    }

    private enum Mode: String, CaseIterable, Identifiable {
        case file, paste
        var id: String { rawValue }
        var label: String { self == .file ? "Arquivo" : "Colar conteúdo" }
    }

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

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Text("CSV com as colunas data; diário; conteúdo; número CNJ ou JSON com a lista de publicações.")
                            .font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                        Picker("Forma de importação", selection: $mode) {
                            ForEach(Mode.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("publications.importar.forma")
                    }
                    if mode == .file {
                        Section {
                            Button {
                                showImporter = true
                            } label: {
                                Label(fileName ?? "Escolher arquivo .csv ou .json", systemImage: "doc")
                            }
                            // Campo cinza, como o "Anexar" (sem o texto azul de link); escolhido, mostra o nome do arquivo.
                            .orvyaAddField()
                            .accessibilityIdentifier("publications.importar.arquivo")
                            if fileName != nil {
                                Button("Remover arquivo", role: .destructive) { fileName = nil; fileText = nil }
                            }
                        }
                    } else {
                        Section("Conteúdo (CSV ou JSON)") {
                            TextField(Self.example, text: $text, axis: .vertical)
                                .lineLimit(6...16)
                                .font(.orvya(.callout).monospaced())
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .accessibilityIdentifier("publications.importar.texto")
                        }
                    }
                    Section {
                        DisclosureGroup("Ver exemplo de CSV", isExpanded: $showExample) {
                            Text(Self.example).font(.orvya(.caption).monospaced()).textSelection(.enabled)
                        }
                    }
                    if !errors.isEmpty {
                        Section {
                            Text(saved ? "As demais já foram salvas. Corrija o conteúdo acima e reimporte." : "Nenhuma publicação foi importada. Corrija as linhas indicadas e importe de novo.")
                                .font(.orvya(.footnote))
                            ForEach(errors, id: \.line) { e in
                                Text("Linha \(e.line): \(e.message)").font(.orvya(.footnote)).foregroundStyle(Color.statusDanger)
                            }
                        } header: {
                            Text("Linhas não importadas")
                        }
                        .accessibilityIdentifier("publications.importar.erros")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Importar publicações")
            .navigationBarTitleDisplayMode(.inline)
            // Importar (ou reimportar as rejeitadas) fixo embaixo; sobe com o teclado ao colar o conteúdo.
            .orvyaBottomAction(saved ? "Reimportar rejeitadas" : "Importar publicações", isLoading: running,
                               identifier: "publications.importar.enviar") {
                Task { await run() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    // O X das demais folhas, com o texto de antes como rótulo.
                    SheetCloseButton(errors.isEmpty ? "Cancelar" : "Fechar") {
                        if saved { onDone() }
                        dismiss()
                    }
                    .disabled(running)
                }.orvyaHeaderTint() }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .json, .plainText, .text], allowsMultipleSelection: false) { result in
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
            .interactiveDismissDisabled(running)
        }
    }

    private func run() async {
        let raw: String
        if mode == .file {
            guard let fileText else {
                toasts.error("Selecione um arquivo .csv ou .json.")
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
            toasts.error("JSON inválido.")
            return
        } catch {
            toasts.error("Informe o conteúdo a importar.")
            return
        }
        running = true
        defer { running = false }
        do {
            let r = try await PublicationsService(client: session.client).importPublications(payload)
            let imported = PubText.count(r.imported, "publicação importada", "publicações importadas")
            let ignored = PubText.count(r.rejected, "linha ignorada", "linhas ignoradas")
            if r.rejected == 0 {
                toasts.success("\(imported).")
                onDone()
                dismiss()
                return
            }
            if r.imported > 0 {
                toasts.error("\(imported); \(ignored). Corrija as linhas rejeitadas e reimporte.")
            } else {
                toasts.error("Nenhuma publicação foi importada; \(ignored). Corrija as linhas rejeitadas e reimporte.")
            }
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
                toasts.error("Nenhuma publicação foi importada; \(PubText.count(lines.count, "linha", "linhas")) com erro. Corrija as linhas indicadas e importe de novo.")
            } else {
                toasts.error(e)
            }
        } catch {
            toasts.error(error)
        }
    }

    static func prettyJSON(_ items: [JSONValue]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(items) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
