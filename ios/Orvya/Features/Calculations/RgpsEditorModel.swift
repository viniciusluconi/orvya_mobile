import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

// Estado e ações comuns às calculadoras da Fábrica (RGPS Benefícios e RGPS Atrasados): carregar, salvar rascunho,
// salvar e calcular (fila da Fábrica acompanhada a cada 3 s), duplicar e excluir, com vínculos e aviso de edição em
// outra sessão. A entrada segue o contrato da Fábrica (JSON livre), editada por caminhos ("dadosSegurado.sexo").

/// Leitura e escrita por caminho num JSON ("a.b.0.c").
enum RgpsJSON {
    static func get(_ root: JSONValue?, _ path: [String]) -> JSONValue? {
        guard let first = path.first else { return root }
        let rest = Array(path.dropFirst())
        switch root {
        case let .object(o): return get(o[first], rest)
        case let .array(a):
            guard let i = Int(first), a.indices.contains(i) else { return nil }
            return get(a[i], rest)
        default: return nil
        }
    }

    static func set(_ root: JSONValue?, _ path: [String], _ value: JSONValue) -> JSONValue {
        guard let first = path.first else { return value }
        let rest = Array(path.dropFirst())
        if case var .array(a) = root, let i = Int(first) {
            while a.count <= i { a.append(.object([:])) }
            a[i] = set(a[i], rest, value)
            return .array(a)
        }
        var o = root?.objectValue ?? [:]
        o[first] = set(o[first], rest, value)
        return .object(o)
    }

    static func split(_ path: String) -> [String] { path.split(separator: ".").map(String.init) }
}

struct RgpsEditorSnapshot: Equatable {
    let input: [String: JSONValue]
    let description: String
    let options: RgpsOptions
    let matterId: String?
    let contactId: String?
}

@MainActor
@Observable
final class RgpsEditorModel {
    var kind: String
    private(set) var id: String?
    private(set) var detail: RgpsDetail?
    private(set) var loadError: Error?
    private(set) var integration: RgpsIntegrationStatus?
    var input: [String: JSONValue]
    var description = ""
    var options = RgpsOptions()
    var matter: SuggestOption?
    var contact: SuggestOption?
    var remoteChanged = false
    private(set) var pollTick = 0
    let runner = ActionRunner()
    private var baseline: RgpsEditorSnapshot?
    private var client: APIClient?
    private let defaults: () -> [String: JSONValue]

    init(kind: String, id: String?, defaults: @escaping () -> [String: JSONValue]) {
        self.kind = kind
        self.id = id
        self.defaults = defaults
        input = defaults()
    }

    var service: CalculationsService? { client.map { CalculationsService(client: $0) } }
    var isRunning: Bool { detail?.isRunning == true }
    var snapshot: RgpsEditorSnapshot { RgpsEditorSnapshot(input: input, description: description, options: options, matterId: matter?.id, contactId: contact?.id) }
    var dirty: Bool { baseline.map { $0 != snapshot } ?? false }
    var currentKind: String { detail?.kind ?? kind }

    func editable(readOnly: Bool) -> Bool { !readOnly && (id == nil || detail?.canManage == true) }

    func canRun(readOnly: Bool) -> Bool { editable(readOnly: readOnly) && !runner.isRunning && !isRunning && integration?.active == true }

    /// Erros de campo do envelope (`fieldErrors`), como o banner "Confira os dados do cálculo".
    var errors: [String] { (runner.error?.fieldMessages ?? [:]).sorted { $0.key < $1.key }.map(\.value) }

    // MARK: Entrada por caminho

    func value(_ path: String) -> JSONValue? { RgpsJSON.get(.object(input), RgpsJSON.split(path)) }

    func set(_ path: String, _ value: JSONValue?) {
        let parts = RgpsJSON.split(path)
        input = RgpsJSON.set(.object(input), parts, value ?? .null).objectValue ?? input
    }

    func text(_ path: String, max: Int = 400) -> Binding<String> {
        Binding(get: { self.value(path)?.stringValue ?? "" }, set: { self.set(path, .string(String($0.prefix(max)))) })
    }

    func optionalText(_ path: String) -> Binding<String?> {
        Binding(get: { self.value(path)?.stringValue }, set: { self.set(path, $0.map(JSONValue.string)) })
    }

    func date(_ path: String) -> Binding<LocalDate?> {
        Binding(get: { self.value(path)?.stringValue.flatMap(LocalDate.init(iso:)) }, set: { self.set(path, $0.map { .string($0.iso) }) })
    }

    /// Data obrigatória como texto ("" quando vazia, como o web).
    func requiredDate(_ path: String) -> Binding<LocalDate?> {
        Binding(get: { self.value(path)?.stringValue.flatMap(LocalDate.init(iso:)) }, set: { self.set(path, .string($0?.iso ?? "")) })
    }

    func bool(_ path: String) -> Binding<Bool> {
        Binding(get: { self.value(path)?.boolValue == true }, set: { self.set(path, .bool($0)) })
    }

    func int(_ path: String) -> Binding<Int?> {
        Binding(get: { self.value(path)?.intValue }, set: { self.set(path, $0.map { .number(Double($0)) }) })
    }

    func choice(_ path: String, default fallback: String) -> Binding<String> {
        Binding(get: { self.value(path)?.stringValue ?? fallback }, set: { self.set(path, .string($0)) })
    }

    /// Valor em reais guardado como número JSON (a Fábrica usa números).
    func money(_ path: String) -> Binding<String?> {
        Binding(get: { self.value(path)?.doubleValue.map(CalcDecimal.fromDouble) },
                set: { self.set(path, $0.flatMap(Double.init).map(JSONValue.number)) })
    }

    /// Fração da API (0,1) ↔ percentual digitado ("10").
    func percent(_ path: String) -> Binding<String?> {
        Binding(get: {
            guard let f = self.value(path)?.doubleValue else { return nil }
            return CalcDecimal.fromDouble((f * 1_000_000).rounded() / 10_000)
        }, set: { pct in
            self.set(path, pct.flatMap(Double.init).map { .number(($0 * 10_000).rounded() / 1_000_000) })
        })
    }

    func array(_ path: String) -> [JSONValue] { value(path)?.arrayValue ?? [] }

    func setArray(_ path: String, _ items: [JSONValue]) { set(path, .array(items)) }

    // MARK: Carregar e salvar

    func start(client: APIClient, prefillMatterId: String? = nil, prefillContactId: String? = nil) async {
        if self.client == nil { self.client = client }
        if integration == nil { integration = try? await CalculationsService(client: client).rgpsStatus() }
        if id != nil {
            if detail == nil { await load() }
        } else if baseline == nil {
            if let mid = prefillMatterId, let m = try? await client.send(.get("/matters/\(mid)"), as: JSONValue.self) {
                matter = SuggestOption(id: mid, label: m["title"]?.stringValue ?? "Processo")
            }
            if let cid = prefillContactId, let c = try? await client.send(.get("/contacts/\(cid)"), as: JSONValue.self) {
                contact = SuggestOption(id: cid, label: c["name"]?.stringValue ?? "Pessoa")
            }
            baseline = snapshot
        }
    }

    private func hydrate(_ d: RgpsDetail) {
        detail = d
        var merged = defaults()
        for (k, v) in d.input { merged[k] = v }
        input = merged
        description = d.description
        options = d.options
        matter = d.matter.map { SuggestOption(id: $0.id, label: $0.title) }
        contact = d.contact.map { SuggestOption(id: $0.id, label: $0.name) }
        baseline = snapshot
        remoteChanged = false
    }

    func load() async {
        guard let id, let service else { return }
        do {
            hydrate(try await service.rgpsGet(id))
            loadError = nil
        } catch APIError.cancelled {
        } catch {
            if detail == nil { loadError = error }
        }
    }

    /// Consulta da fila (a cada 3 s): avisa quando a Fábrica conclui ou falha; não sobrescreve edição pendente.
    func poll(toasts: ToastCenter) async {
        guard let id, let service, isRunning else { return }
        guard let fresh = try? await service.rgpsGet(id) else { pollTick += 1; return }
        let wasRunning = isRunning
        if dirty {
            detail = fresh
        } else {
            hydrate(fresh)
        }
        if wasRunning && fresh.status == "COMPUTED" { toasts.success("Cálculo concluído pela Fábrica de Cálculos.") }
        if wasRunning && fresh.status == "FAILED" { toasts.error("A Fábrica de Cálculos não concluiu o cálculo. Veja o motivo na tela.") }
        pollTick += 1
    }

    private func body() -> RgpsSaveBody {
        RgpsSaveBody(kind: currentKind, description: description, input: input, options: options, matterId: matter?.id, contactId: contact?.id,
                     expectedUpdatedAt: id == nil ? nil : detail?.updatedAt)
    }

    private func save() async throws -> String {
        guard let service else { throw APIError.cancelled }
        if let id { return try await service.rgpsUpdate(id, body()) }
        return try await service.rgpsCreate(body())
    }

    private func report(_ toasts: ToastCenter) {
        guard let e = runner.error else { return }
        if e.code == "CALCULATION_CHANGED" { remoteChanged = true }
        toasts.error(e)
    }

    func saveDraft(toasts: ToastCenter) async {
        var saved: String?
        let ok = await runner.run { _ in saved = try await save() }
        guard ok, let saved else { return report(toasts) }
        id = saved
        baseline = snapshot
        await load()
        toasts.success("Cálculo salvo.")
    }

    func saveAndRun(toasts: ToastCenter) async {
        guard let service else { return }
        var saved: String?
        let ok = await runner.run { _ in
            let newId = try await save()
            saved = newId
            _ = try await service.rgpsRun(newId)
        }
        if let saved { id = saved }
        if saved != nil { baseline = snapshot; await load() }
        guard ok else { return report(toasts) }
        toasts.success("Cálculo enviado. O resultado aparece aqui assim que a Fábrica responder.")
    }

    func duplicate(toasts: ToastCenter) async -> String? {
        guard let id, let service else { return nil }
        var newId: String?
        let ok = await runner.run { _ in newId = try await service.rgpsDuplicate(id) }
        guard ok else { report(toasts); return nil }
        toasts.success("Cálculo duplicado.")
        return newId
    }

    func remove(toasts: ToastCenter) async -> Bool {
        guard let id, let service else { return false }
        let ok = await runner.run { _ in try await service.rgpsDelete(id) }
        guard ok else { report(toasts); return false }
        baseline = snapshot
        toasts.success("Cálculo excluído.")
        return true
    }

    /// Aplica um arquivo .calc lido pela Fábrica (só as chaves de entrada da calculadora).
    func applyCalcFile(_ result: JSONValue?, keys: [String]) {
        guard let result else { return }
        let source = result["dados"]?.objectValue ?? result.objectValue ?? [:]
        var merged = defaults()
        var any = false
        for key in keys {
            if let v = source[key] { merged[key] = v; any = true }
        }
        if any { input = merged }
    }
}

// MARK: - Leitura de documentos pela Fábrica

@MainActor
@Observable
final class RgpsReadingModel {
    enum State: Equatable {
        case idle
        case running(String)
        case done(String)
        case failed(String, String)
    }

    var state: State = .idle

    func read(_ type: RgpsReadingType, fileName: String, data: Data, client: APIClient) async -> JSONValue? {
        state = .running(fileName)
        let service = CalculationsService(client: client)
        do {
            let mime = MultipartForm.mimeType(forExtension: (fileName as NSString).pathExtension)
            let id = try await service.startReading(type, fileName: fileName, data: data, mimeType: mime == "application/octet-stream" ? "application/json" : mime)
            for attempt in 0...150 {
                try await Task.sleep(nanoseconds: attempt < 5 ? 1_500_000_000 : 3_000_000_000)
                let r = try await service.reading(id)
                switch r.state {
                case "done":
                    state = .done(fileName)
                    return r.result ?? .null
                case "failed":
                    state = .failed(fileName, r.error ?? "A leitura não foi concluída.")
                    return nil
                default:
                    continue
                }
            }
            state = .failed(fileName, "A leitura demorou mais que o esperado. Envie o arquivo de novo.")
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .failed(fileName, (error as? APIError)?.userMessage ?? APIError.genericMessage)
        }
        return nil
    }
}

/// Botão que envia o documento para leitura pela Fábrica e devolve o resultado para a tela usar.
struct RgpsReadingButton: View {
    let type: RgpsReadingType
    let label: String
    let allowed: [UTType]
    var disabled = false
    let onResult: (JSONValue) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var model = RgpsReadingModel()
    @State private var importing = false

    init(type: RgpsReadingType, label: String, allowed: [UTType], disabled: Bool = false, onResult: @escaping (JSONValue) -> Void) {
        self.type = type
        self.label = label
        self.allowed = allowed
        self.disabled = disabled
        self.onResult = onResult
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                importing = true
            } label: {
                HStack {
                    Label(label, systemImage: "doc.badge.arrow.up")
                    if case .running = model.state { Spacer(); ProgressView() }
                }
            }
            .disabled(disabled || model.state.isRunning)
            .accessibilityIdentifier("calculations.leitura.\(type.rawValue)")
            switch model.state {
            case let .running(name): Text("Lendo \(name) na Fábrica…").font(.orvya(.footnote)).foregroundStyle(.secondary)
            case let .failed(_, message): Text(message).font(.orvya(.footnote)).foregroundStyle(Color.statusDanger)
            default: EmptyView()
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: allowed, allowsMultipleSelection: false) { result in
            guard case let .success(urls) = result, let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return toasts.error("Não foi possível abrir o arquivo.") }
            guard data.count <= 20 * 1024 * 1024 else { return toasts.error("O arquivo passa de 20 MB, o limite da leitura.") }
            let name = url.lastPathComponent
            Task {
                if let r = await model.read(type, fileName: name, data: data, client: session.client) {
                    onResult(r)
                    toasts.success("Arquivo lido e dados importados.")
                }
            }
        }
    }
}

extension RgpsReadingModel.State {
    var isRunning: Bool { if case .running = self { return true }; return false }
}

// MARK: - Partes comuns das telas

/// Avisos do topo: integração indisponível, edição em outra sessão, fila, falha e erros de validação.
struct RgpsNoticesSection: View {
    let model: RgpsEditorModel

    var body: some View {
        if let i = model.integration, !i.active, let message = i.message {
            Section { BannerView(text: message, tone: .warning) }
        }
        if model.remoteChanged {
            Section { BannerView(text: "O cálculo mudou em outra sessão. Reabra antes de salvar.", tone: .warning) }
        }
        if let d = model.detail, d.isRunning {
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    VStack(alignment: .leading) {
                        Text(d.statusLabel).font(.orvya(.subheadline, weight: .semibold))
                        Text(d.error?.message ?? "Pode sair desta tela: o resultado fica salvo aqui.").font(.orvya(.footnote)).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("calculations.rgps.fila")
            }
        }
        if let d = model.detail, d.status == "FAILED", let e = d.error {
            Section { BannerView(text: "A Fábrica de Cálculos não concluiu o cálculo. \(e.message)", tone: .danger, systemImage: "xmark.octagon") }
        }
        if model.runner.error?.status == 422 {
            Section { CalcErrorsBanner(error: model.runner.error) }
        }
    }
}

/// Descrição, processo e pessoa.
struct RgpsLinksSection: View {
    @Bindable var model: RgpsEditorModel
    var calcType: RgpsReadingType?
    var calcKeys: [String] = []
    var editable: Bool

    var body: some View {
        Section("Dados do cálculo") {
            TextField("Descrição", text: Binding(get: { model.description }, set: { model.description = String($0.prefix(400)) }), axis: .vertical)
                .lineLimit(1...3)
                .accessibilityIdentifier("calculations.rgps.descricao")
            EntityPicker(title: "Processo", type: .matter, selection: $model.matter, placeholder: "Vincular processo")
            EntityPicker(title: "Pessoa", type: .contact, selection: $model.contact, placeholder: "Vincular pessoa")
            if let calcType {
                RgpsReadingButton(type: calcType, label: "Abrir arquivo .calc", allowed: [.data, .json], disabled: !editable || model.integration?.active != true) { r in
                    model.applyCalcFile(r, keys: calcKeys)
                }
            }
        }
        .disabled(!editable)
    }
}

/// Demonstrativos em PDF, permalinks da Fábrica e mensagens.
struct RgpsOutputsSection: View {
    let model: RgpsEditorModel
    let previewer: FilePreviewer

    @Environment(ToastCenter.self) private var toasts
    @State private var saving: String?

    init(model: RgpsEditorModel, previewer: FilePreviewer) {
        self.model = model
        self.previewer = previewer
    }

    var body: some View {
        if let d = model.detail, d.status == "COMPUTED" {
            Section {
                if d.pdfs.isEmpty { Text("Este cálculo não gera demonstrativo em PDF.").foregroundStyle(.secondary) }
                ForEach(d.pdfs) { pdf in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(pdf.label)\(pdf.pages.map { " · \($0) \($0 == 1 ? "página" : "páginas")" } ?? "")")
                        HStack(spacing: 20) {
                            Button {
                                Task { await previewer.open({ try await model.service!.rgpsPdf(d.id, part: pdf.part, fallbackName: pdf.name) }, toasts: toasts) }
                            } label: { Label("Baixar", systemImage: "arrow.down.doc") }
                                .buttonStyle(.borderless)
                            Button {
                                Task { await saveToDocuments(d, pdf) }
                            } label: {
                                if saving == pdf.part { ProgressView() } else { Label("Salvar em Documentos", systemImage: "folder.badge.plus") }
                            }
                            .buttonStyle(.borderless)
                            .disabled(saving != nil)
                        }
                        .font(.orvya(.subheadline))
                    }
                    .accessibilityIdentifier("calculations.rgps.pdf.\(pdf.part)")
                }
                ForEach(d.permalinks.keys.sorted(), id: \.self) { part in
                    if let url = d.permalinks[part], let link = URL(string: url) {
                        Link(destination: link) {
                            Label("Reabrir \(part == "rmi" ? "a RMI" : part == "tempo" ? "o tempo" : "os atrasados") na Fábrica de Cálculos", systemImage: "arrow.up.right.square")
                        }
                    }
                }
                ForEach(Array(d.messages.prefix(20).enumerated()), id: \.offset) { _, m in
                    Text(m).font(.orvya(.footnote)).foregroundStyle(.secondary)
                }
            } header: {
                Text("Demonstrativos")
            } footer: {
                if let at = d.computedAt {
                    Text("Calculado pela Fábrica de Cálculos em \(BR.dateTime(at, timeZone: .saoPaulo)). Ferramenta de apoio: o resultado não é oficial.")
                }
            }
        }
    }

    private func saveToDocuments(_ d: RgpsDetail, _ pdf: RgpsPdf) async {
        guard let service = model.service else { return }
        saving = pdf.part
        defer { saving = nil }
        do {
            _ = try await service.rgpsSavePdf(d.id, part: pdf.part)
            toasts.success("\(pdf.label) salvo em Documentos\(d.matter != nil ? ", no processo vinculado" : "").")
        } catch {
            toasts.error(error)
        }
    }
}

/// Barra de ações dos editores RGPS (Salvar rascunho, Salvar e calcular, Duplicar, Excluir).
struct RgpsEditorChrome: ViewModifier {
    @Bindable var model: RgpsEditorModel
    let title: String
    let previewer: FilePreviewer
    var runLabel = "Salvar e calcular"

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var duplicatedId: String?
    @State private var confirmDelete = false
    @State private var confirmLeave = false
    /// Botão de baixo que está salvando (o indicador vai só nele).
    @State private var saving: Saving?

    private enum Saving { case draft, run }

    init(model: RgpsEditorModel, title: String, previewer: FilePreviewer, runLabel: String = "Salvar e calcular") {
        _model = Bindable(model)
        self.title = title
        self.previewer = previewer
        self.runLabel = runLabel
    }

    private var readOnly: Bool { session.me?.isReadOnly == true }

    /// A barra de baixo aparece com o formulário na tela (com o plano e o cálculo salvo já carregado) e para quem pode
    /// alterar o cálculo (sem permissão, os dois botões ficariam sempre desabilitados).
    private var showsActions: Bool {
        session.me?.flag("rgpsCalculations") == true && (model.id == nil || model.detail != nil) && model.editable(readOnly: readOnly)
    }

    func body(content: Content) -> some View {
        content
            // Os botões de salvar ficam embaixo: a barra de abas flutuante os cobriria.
            .hidesTabBar(true)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(model.dirty && model.editable(readOnly: readOnly))
            // Com alterações pendentes, a folha não fecha arrastando para baixo (sairia sem a confirmação do "Cancelar").
            .interactiveDismissDisabled(model.dirty && model.editable(readOnly: readOnly))
            .disabled(model.runner.isRunning)
            // "Salvar rascunho" e o cálculo fixos embaixo, como no rodapé do web.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showsActions { actionBar }
            }
            .toolbar {
                if model.dirty && model.editable(readOnly: readOnly) {
                    ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { confirmLeave = true } }.orvyaHeaderTint() }
                }
                if model.id != nil {
                    ToolbarItem(placement: .topBarTrailing) { Group {
                        Menu {
                            if !readOnly {
                                Button {
                                    Task { duplicatedId = await model.duplicate(toasts: toasts) }
                                } label: { Label("Duplicar", systemImage: OrvyaIcon.duplicate) }
                            }
                            if model.editable(readOnly: readOnly) {
                                Button(role: .destructive) { confirmDelete = true } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                                    .disabled(model.isRunning)
                            }
                        } label: {
                            Label("Mais ações", systemImage: "ellipsis")
                        }
                    }.orvyaHeaderTint() }
                }
            }
            .task(id: "\(model.detail?.status ?? "")-\(model.pollTick)") {
                guard model.isRunning else { return }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                await model.poll(toasts: toasts)
            }
            .filePreview(previewer)
            .navigationDestination(item: $duplicatedId) { id in
                if model.currentKind == "BENEFICIOS" { RgpsBenefitsView(id: id) } else { RgpsArrearsView(id: id) }
            }
            .confirmDelete("Excluir cálculo?", message: "A entrada, o resultado e os demonstrativos salvos serão excluídos.", isPresented: $confirmDelete) {
                Task { if await model.remove(toasts: toasts) { dismiss() } }
            }
            .confirmationDialog("Sair sem salvar?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Sair sem salvar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            } message: {
                Text("As alterações feitas nesta tela não foram salvas.")
            }
    }

    private var actionBar: some View {
        BottomActionBar {
            Button {
                saving = .draft
                Task {
                    await model.saveDraft(toasts: toasts)
                    saving = nil
                }
            } label: {
                if saving == .draft { ProgressView().accessibilityLabel("Salvar rascunho") } else { Text("Salvar rascunho") }
            }
            .buttonStyle(.orvyaSecondary)
            // Também enquanto salva: o segundo toque não fazia nada (o `ActionRunner` ignora) e tirava o indicador.
            .disabled(!model.editable(readOnly: readOnly) || model.isRunning || model.runner.isRunning)
            .accessibilityIdentifier("calculations.salvar")
            Button {
                saving = .run
                Task {
                    await model.saveAndRun(toasts: toasts)
                    saving = nil
                }
            } label: {
                if saving == .run { ProgressView().accessibilityLabel(runLabel) } else { Text(runLabel) }
            }
            .buttonStyle(.orvyaPrimary)
            .disabled(!model.canRun(readOnly: readOnly))
            .accessibilityIdentifier("calculations.calcular")
        }
    }
}
