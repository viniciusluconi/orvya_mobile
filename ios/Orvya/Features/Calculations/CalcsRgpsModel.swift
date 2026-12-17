import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

// Estado e ações comuns às calculadoras da Fábrica (RGPS Benefícios e RGPS Atrasados): carregar, salvar rascunho,
// salvar e calcular (fila da Fábrica acompanhada a cada 3 s), duplicar e excluir, com vínculos e aviso de edição em
// outra sessão. A entrada segue o contrato da Fábrica (JSON livre), editada por caminhos ("dadosSegurado.sexo").

/// Leitura e escrita por caminho num JSON ("a.b.0.c").
enum CalcsRgpsJSON {
    static func get(_ root: JSONValue?, _ path: [String]) -> JSONValue? {
        guard let first = path.first else { return root }
        let rest = Array(path.dropFirst())
        switch root {
        case let .object(o)?:
            return get(o[first], rest)
        case let .array(a)?:
            guard let i = Int(first), a.indices.contains(i) else { return nil }
            return get(a[i], rest)
        default:
            return nil
        }
    }

    static func set(_ root: JSONValue?, _ path: [String], _ value: JSONValue) -> JSONValue {
        guard let first = path.first else { return value }
        let rest = Array(path.dropFirst())
        if case var .array(a)? = root, let i = Int(first) {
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

private struct CalcsRgpsSnapshot: Equatable {
    let input: [String: JSONValue]
    let description: String
    let options: RgpsOptions
    let matterId: String?
    let contactId: String?
}

@MainActor
@Observable
final class CalcsRgpsModel {
    var kind: String
    private(set) var id: String?
    private(set) var detail: RgpsDetail?
    private(set) var loadError: Error?
    private(set) var integration: RgpsIntegrationStatus?
    var input: [String: JSONValue]
    var description = ""
    var options = RgpsOptions()
    var matter: PickedEntity?
    var contact: PickedEntity?
    var remoteChanged = false
    private(set) var pollTick = 0
    let runner = ActionRunner()
    private var baseline: CalcsRgpsSnapshot?
    private(set) var service: CalculationsService?
    private let defaults: () -> [String: JSONValue]

    init(kind: String, id: String?, defaults: @escaping () -> [String: JSONValue]) {
        self.kind = kind
        self.id = id
        self.defaults = defaults
        input = defaults()
    }

    var isRunning: Bool { detail?.isRunning == true }
    private var snapshot: CalcsRgpsSnapshot {
        CalcsRgpsSnapshot(input: input, description: description, options: options, matterId: matter?.id, contactId: contact?.id)
    }
    var dirty: Bool { baseline.map { $0 != snapshot } ?? false }
    var currentKind: String { detail?.kind ?? kind }
    var isLoaded: Bool { id == nil || detail != nil }
    var integrationActive: Bool { integration?.active == true }

    func editable(readOnly: Bool) -> Bool { !readOnly && (id == nil || detail?.canManage == true) }
    func canRun(readOnly: Bool) -> Bool { editable(readOnly: readOnly) && !runner.isRunning && !isRunning && integrationActive }

    // MARK: Entrada por caminho

    func value(_ path: String) -> JSONValue? { CalcsRgpsJSON.get(.object(input), CalcsRgpsJSON.split(path)) }

    func set(_ path: String, _ value: JSONValue?) {
        input = CalcsRgpsJSON.set(.object(input), CalcsRgpsJSON.split(path), value ?? .null).objectValue ?? input
    }

    func array(_ path: String) -> [JSONValue] { value(path)?.arrayValue ?? [] }
    func setArray(_ path: String, _ items: [JSONValue]) { set(path, .array(items)) }

    func removeItem(_ path: String, at index: Int) {
        var list = array(path)
        guard list.indices.contains(index) else { return }
        list.remove(at: index)
        setArray(path, list)
    }

    func text(_ path: String, max: Int = 400) -> Binding<String> {
        Binding(get: { self.value(path)?.stringValue ?? "" }, set: { self.set(path, .string(String($0.prefix(max)))) })
    }

    func optionalText(_ path: String) -> Binding<String?> {
        Binding(get: { self.value(path)?.stringValue }, set: { self.set(path, $0.map(JSONValue.string)) })
    }

    /// Data opcional (nula quando vazia).
    func date(_ path: String) -> Binding<LocalDate?> {
        Binding(get: { self.value(path)?.stringValue.flatMap(LocalDate.init(iso:)) }, set: { self.set(path, $0.map { .string($0.iso) }) })
    }

    /// Data obrigatória guardada como texto ("" quando vazia, como o web).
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

    /// Espécie do benefício (0: nenhuma escolhida).
    func especie(_ path: String) -> Binding<Int> {
        Binding(get: { self.value(path)?.intValue ?? 0 }, set: { code in
            self.set(path, code == 0 ? JSONValue.null : JSONValue.number(Double(code)))
        })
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

    // MARK: Carregar e salvar

    func start(client: APIClient) async {
        if service == nil { service = CalculationsService(client: client) }
        if integration == nil { integration = try? await service?.rgpsStatus() }
        if id != nil {
            if detail == nil { await load() }
        } else if baseline == nil {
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
        matter = d.matter.map { PickedEntity(id: $0.id, label: $0.title) }
        contact = d.contact.map { PickedEntity(id: $0.id, label: $0.name) }
        baseline = snapshot
        remoteChanged = false
    }

    func load() async {
        guard let id, let service else { return }
        do {
            hydrate(try await service.rgpsGet(id))
            loadError = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if detail == nil { loadError = error }
        }
    }

    /// Consulta da fila (a cada 3 s): avisa quando a Fábrica conclui ou falha; não sobrescreve edição pendente.
    func poll(toasts: ToastCenter) async {
        guard let id, let service, isRunning else { return }
        guard let fresh = try? await service.rgpsGet(id) else {
            pollTick += 1
            return
        }
        if dirty { detail = fresh } else { hydrate(fresh) }
        if fresh.status == "COMPUTED" {
            toasts.success("Cálculo concluído pela Fábrica de Cálculos.")
            ChangeFeed.shared.bump(.calculations)
        }
        if fresh.status == "FAILED" { toasts.error("A Fábrica de Cálculos não concluiu o cálculo. Veja o motivo na tela.") }
        pollTick += 1
    }

    private func body() -> RgpsSaveBody {
        RgpsSaveBody(kind: currentKind, description: description, input: input, options: options, matterId: matter?.id,
                     contactId: contact?.id, expectedUpdatedAt: id == nil ? nil : detail?.updatedAt)
    }

    private func report(_ toasts: ToastCenter) {
        guard let e = runner.error else { return }
        if e.code == "CALCULATION_CHANGED" { remoteChanged = true }
        if e.status != 422 { toasts.error(e) }
    }

    func saveDraft(toasts: ToastCenter) async {
        guard let service else { return }
        let payload = body()
        let currentId = id
        var saved: String?
        let ok = await runner.run { _ in
            if let currentId { saved = try await service.rgpsUpdate(currentId, payload) } else { saved = try await service.rgpsCreate(payload) }
        }
        guard ok, let saved else { return report(toasts) }
        id = saved
        baseline = snapshot
        await load()
        ChangeFeed.shared.bump(.calculations)
        toasts.success("Cálculo salvo.")
    }

    func saveAndRun(toasts: ToastCenter) async {
        guard let service else { return }
        let payload = body()
        let currentId = id
        var saved: String?
        let ok = await runner.run { _ in
            let newId: String
            if let currentId { newId = try await service.rgpsUpdate(currentId, payload) } else { newId = try await service.rgpsCreate(payload) }
            saved = newId
            _ = try await service.rgpsRun(newId)
        }
        if let saved {
            id = saved
            baseline = snapshot
            await load()
            ChangeFeed.shared.bump(.calculations)
        }
        guard ok else { return report(toasts) }
        toasts.success("Cálculo enviado. O resultado aparece aqui assim que a Fábrica responder.")
    }

    /// Duplica e passa a editar a cópia nesta mesma tela.
    func duplicate(toasts: ToastCenter) async {
        guard let id, let service else { return }
        var newId: String?
        let ok = await runner.run { _ in newId = try await service.rgpsDuplicate(id) }
        guard ok, let newId else { return report(toasts) }
        self.id = newId
        detail = nil
        baseline = nil
        await load()
        ChangeFeed.shared.bump(.calculations)
        toasts.success("Cálculo duplicado. Você está editando a cópia.")
    }

    func remove(toasts: ToastCenter) async -> Bool {
        guard let id, let service else { return false }
        let ok = await runner.run { _ in try await service.rgpsDelete(id) }
        guard ok else {
            report(toasts)
            return false
        }
        baseline = snapshot
        ChangeFeed.shared.bump(.calculations)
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
            if let v = source[key] {
                merged[key] = v
                any = true
            }
        }
        if any { input = merged }
    }
}

// MARK: - Leitura de documentos pela Fábrica

@MainActor
@Observable
final class CalcsRgpsReadingModel {
    enum State: Equatable {
        case idle
        case running(String)
        case done(String)
        case failed(String, String)

        var isRunning: Bool {
            if case .running = self { return true }
            return false
        }
    }

    var state: State = .idle

    func read(_ type: RgpsReadingType, fileName: String, data: Data, client: APIClient) async -> JSONValue? {
        state = .running(fileName)
        let service = CalculationsService(client: client)
        do {
            let mime = MultipartForm.mimeType(forExtension: (fileName as NSString).pathExtension)
            let id = try await service.startReading(type, fileName: fileName, data: data,
                                                    mimeType: mime == "application/octet-stream" ? "application/json" : mime)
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
struct CalcsRgpsReadingButton: View {
    let type: RgpsReadingType
    let label: String
    let allowed: [UTType]
    var disabled = false
    let onResult: (JSONValue) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var model = CalcsRgpsReadingModel()
    @State private var importing = false

    init(type: RgpsReadingType, label: String, allowed: [UTType], disabled: Bool = false, onResult: @escaping (JSONValue) -> Void) {
        self.type = type
        self.label = label
        self.allowed = allowed
        self.disabled = disabled
        self.onResult = onResult
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            OButton(label, icon: .fileUpload, variant: .outline, size: .small, isLoading: model.state.isRunning) { importing = true }
                .disabled(disabled || model.state.isRunning)
                .accessibilityIdentifier("calculations.leitura.\(type.rawValue)")
            switch model.state {
            case let .running(name):
                Text("Lendo \(name) na Fábrica…").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            case let .failed(_, message):
                Text(message).font(.oFootnote).foregroundStyle(Color.oDanger)
            default:
                EmptyView()
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: allowed, allowsMultipleSelection: false) { result in
            guard case let .success(urls) = result, let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return toasts.error("Não foi possível abrir o arquivo.") }
            guard data.count <= 20 * 1024 * 1024 else { return toasts.error("O arquivo passa de 20 MB, o limite da leitura.") }
            let name = url.lastPathComponent
            let client = session.client
            Task {
                if let r = await model.read(type, fileName: name, data: data, client: client) {
                    onResult(r)
                    toasts.success("Arquivo lido e dados importados.")
                }
            }
        }
    }
}

// MARK: - Partes comuns das telas

/// Avisos do topo: integração indisponível, edição em outra sessão, fila, falha e erros de validação.
struct CalcsRgpsNotices: View {
    let model: CalcsRgpsModel

    var body: some View {
        if let i = model.integration, !i.active {
            OBanner(i.message ?? "A integração com a Fábrica de Cálculos está indisponível no momento.", tone: .warning)
        }
        if model.remoteChanged {
            OBanner("O cálculo mudou em outra sessão. Volte e abra de novo antes de salvar.", tone: .warning)
        }
        if let d = model.detail, d.isRunning {
            HStack(spacing: OSpace.md) {
                ProgressView().tint(Color.oPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.statusLabel).font(.oSubheadlineMedium).foregroundStyle(Color.oPrimaryText)
                    Text("Pode sair desta tela: o resultado fica salvo aqui.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                Spacer(minLength: 0)
            }
            .padding(OSpace.md)
            .background(Color.oPrimarySoft, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("calculations.rgps.fila")
        }
        if let d = model.detail, d.status == "FAILED", let e = d.error {
            OBanner(e.message, title: "A Fábrica de Cálculos não concluiu o cálculo", tone: .danger)
        }
        if model.runner.error?.status == 422 {
            CalcsErrorsBanner(error: model.runner.error)
        }
    }
}

/// Descrição, processo e pessoa, e o arquivo .calc da Fábrica.
struct CalcsRgpsLinksCard: View {
    @Bindable var model: CalcsRgpsModel
    var calcType: RgpsReadingType?
    var calcKeys: [String] = []
    let editable: Bool

    var body: some View {
        OSectionCard("Dados do cálculo", icon: .fileAlt) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OTextField("Descrição", text: Binding(get: { model.description }, set: { model.description = String($0.prefix(400)) }),
                           placeholder: "Ex.: Aposentadoria de Maria", identifier: "calculations.rgps.descricao")
                OEntityField("Processo", type: .matter, selection: $model.matter, placeholder: "Vincular processo")
                OEntityField("Pessoa", type: .contact, selection: $model.contact, placeholder: "Vincular pessoa")
                if let calcType {
                    CalcsRgpsReadingButton(type: calcType, label: "Abrir arquivo .calc", allowed: [.data, .json],
                                           disabled: !editable || !model.integrationActive) { r in
                        model.applyCalcFile(r, keys: calcKeys)
                    }
                }
            }
        }
        .disabled(!editable)
    }
}

/// Demonstrativos em PDF, links da Fábrica e mensagens do cálculo.
struct CalcsRgpsOutputsCard: View {
    let model: CalcsRgpsModel
    let previewer: FilePreviewer
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var saving: String?

    var body: some View {
        if let d = model.detail, d.status == "COMPUTED" {
            OSectionCard("Demonstrativos", icon: .filePdf) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    if d.pdfs.isEmpty {
                        Text("Este cálculo não gera demonstrativo em PDF.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                    }
                    ForEach(d.pdfs) { pdf in pdfRow(d, pdf) }
                    ForEach(d.permalinks.keys.sorted(), id: \.self) { part in
                        if let raw = d.permalinks[part], let url = URL(string: raw) {
                            Link(destination: url) {
                                HStack(spacing: 6) {
                                    IconView(.externalLink, size: 15)
                                    Text("Reabrir \(part == "rmi" ? "a RMI" : part == "tempo" ? "o tempo" : "os atrasados") na Fábrica de Cálculos")
                                }
                                .font(.oSubheadlineMedium)
                                .foregroundStyle(Color.oPrimaryText)
                            }
                        }
                    }
                    ForEach(Array(d.messages.prefix(20).enumerated()), id: \.offset) { _, m in
                        Text(m).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    }
                    if let at = d.computedAt {
                        Text("Calculado pela Fábrica de Cálculos em \(BR.dateTime(at, timeZone: .saoPaulo)). Ferramenta de apoio: o resultado não é oficial.")
                            .font(.oCaption)
                            .foregroundStyle(Color.oTextSubtle)
                    }
                }
            }
        }
    }

    private func pdfRow(_ d: RgpsDetail, _ pdf: RgpsPdf) -> some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: OSpace.sm) {
                IconView(.filePdf, size: 18).foregroundStyle(Color.oDanger)
                VStack(alignment: .leading, spacing: 1) {
                    Text(pdf.label).font(.oCalloutMedium).foregroundStyle(Color.oText)
                    if let pages = pdf.pages {
                        Text("\(pages) \(pages == 1 ? "página" : "páginas")").font(.oCaption).foregroundStyle(Color.oTextMuted)
                    }
                }
            }
            HStack(spacing: OSpace.sm) {
                OButton("Baixar", icon: .download, variant: .secondary, size: .small) { Task { await open(d, pdf) } }
                if session.me?.isReadOnly != true {
                    OButton("Salvar em Documentos", icon: .folderOpen, variant: .ghost, size: .small, isLoading: saving == pdf.part) {
                        Task { await saveToDocuments(d, pdf) }
                    }
                    .disabled(saving != nil)
                }
            }
        }
        .padding(OSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.oCanvas, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
        .accessibilityIdentifier("calculations.rgps.pdf.\(pdf.part)")
    }

    private func open(_ d: RgpsDetail, _ pdf: RgpsPdf) async {
        guard let service = model.service else { return }
        let id = d.id
        let part = pdf.part
        let name = pdf.name
        await previewer.open({ try await service.rgpsPdf(id, part: part, fallbackName: name) }, toasts: toasts)
    }

    private func saveToDocuments(_ d: RgpsDetail, _ pdf: RgpsPdf) async {
        guard let service = model.service else { return }
        saving = pdf.part
        defer { saving = nil }
        do {
            _ = try await service.rgpsSavePdf(d.id, part: pdf.part)
            ChangeFeed.shared.bump(.documents)
            toasts.success("\(pdf.label) salvo em Documentos\(d.matter != nil ? ", no processo vinculado" : "").")
        } catch {
            toasts.error(error)
        }
    }
}

/// Moldura das calculadoras da Fábrica: título, voltar com confirmação, ações (duplicar, excluir), a barra de baixo
/// (Salvar rascunho / Salvar e calcular), o acompanhamento da fila e a visualização dos PDFs.
struct CalcsRgpsChrome: ViewModifier {
    @Bindable var model: CalcsRgpsModel
    let title: String
    let previewer: FilePreviewer
    var runLabel = "Salvar e calcular"

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var confirmLeave = false
    @State private var saving: Int?

    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var editable: Bool { model.editable(readOnly: readOnly) }
    private var showsActions: Bool { session.me?.flag("rgpsCalculations") == true && model.isLoaded && editable }

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(model.dirty && editable)
            .disabled(model.runner.isRunning)
            .safeAreaInset(edge: .bottom) {
                if showsActions { actionBar }
            }
            .toolbar { toolbar }
            .task(id: "\(model.detail?.status ?? "")-\(model.pollTick)") {
                guard model.isRunning else { return }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                await model.poll(toasts: toasts)
            }
            .task { await model.start(client: session.client) }
            .filePreview(previewer)
            .confirmationDialog("Excluir cálculo?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) {
                    Task { if await model.remove(toasts: toasts) { dismiss() } }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("A entrada, o resultado e os demonstrativos salvos serão excluídos.")
            }
            .confirmationDialog("Sair sem salvar?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Sair sem salvar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            } message: {
                Text("As alterações feitas neste cálculo não foram salvas.")
            }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if model.dirty && editable {
            ToolbarItem(placement: .topBarLeading) {
                Button { confirmLeave = true } label: {
                    HStack(spacing: 4) {
                        IconView(.angleLeft, size: 18)
                        Text("Voltar")
                    }
                }
                .accessibilityIdentifier("calculations.rgps.voltar")
            }
        }
        if model.id != nil {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if !readOnly {
                        Button { Task { await model.duplicate(toasts: toasts) } } label: { Label("Duplicar", icon: .copy) }
                    }
                    if editable {
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Excluir", icon: .trashAlt) }
                            .disabled(model.isRunning)
                    }
                } label: {
                    IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Ações do cálculo")
            }
        }
    }

    private var actionBar: some View {
        CalcsBottomBar {
            OButton("Salvar rascunho", variant: .secondary, fullWidth: true, isLoading: saving == 0) {
                saving = 0
                Task {
                    await model.saveDraft(toasts: toasts)
                    saving = nil
                }
            }
            .disabled(model.isRunning || model.runner.isRunning)
            .accessibilityIdentifier("calculations.salvar")
            OButton(runLabel, icon: .calculator, fullWidth: true, isLoading: saving == 1) {
                saving = 1
                Task {
                    await model.saveAndRun(toasts: toasts)
                    saving = nil
                }
            }
            .disabled(!model.canRun(readOnly: readOnly))
            .accessibilityIdentifier("calculations.calcular")
        }
    }
}

/// Conteúdo do resultado quando ainda não há cálculo concluído.
struct CalcsRgpsNoResult: View {
    let model: CalcsRgpsModel

    var body: some View {
        if model.detail?.status != "COMPUTED" {
            OEmptyState(icon: model.isRunning ? .spinnerThird : .calculator,
                        title: model.isRunning ? "Calculando na Fábrica de Cálculos" : "Sem resultado ainda",
                        message: model.isRunning
                            ? "O resultado aparece aqui assim que a Fábrica responder."
                            : "Preencha os dados e use “Salvar e calcular”. O resultado e os demonstrativos aparecem aqui.")
                .frame(minHeight: 280)
        }
    }
}
