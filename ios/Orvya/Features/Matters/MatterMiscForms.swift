import OrvyaKit
import SwiftUI

/// Recurso ou desdobramento: "Buscar no tribunal" ou "Adicionar manualmente", com a opção de monitorar.
struct MatterInstanceFormView: View {
    let matter: MatterDetail
    let kind: String
    let onSaved: () -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var mode = "AUTO"
    @State var parentId = "ROOT"
    @State var instance = "SECOND"
    @State var court: SuggestOption? = nil
    @State var searchType = ""
    @State var cnj = ""
    @State var monitor = false
    @State var origins: [MatterInstanceRow] = []
    @State var rootInstance: String? = nil
    @State var runner = ActionRunner()
    @State var localErrors: [String: String] = [:]
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let texts: [String]
        let courtId: String?
        let monitor: Bool
    }

    private var snapshot: Snapshot {
        Snapshot(texts: [mode, parentId, instance, searchType, cnj], courtId: court?.id, monitor: monitor)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    private var title: String { kind == "APPEAL" ? "Adicionar recurso" : "Adicionar desdobramento" }

    private var instanceOptions: [(value: String, label: String)] {
        MatterLabels.instances.filter { kind == "APPEAL" ? ($0.value != "FIRST" && $0.value != "OTHER") : $0.value != "OTHER" }
    }

    private var noSlots: Bool {
        guard let plan = session.me?.plan, let limit = plan.limits.monitoredLawsuits else { return false }
        return Int(limit) - plan.usage.monitoredLawsuits < 1
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    Section {
                        Picker("Modo", selection: $mode) {
                            Text("Buscar no tribunal").tag("AUTO")
                            Text("Adicionar manualmente").tag("MANUAL")
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("matters.instancia.modo")
                    } footer: {
                        Text("Fica vinculado ao processo principal.")
                    }
                    Section {
                        if kind == "INCIDENT" {
                            Picker("Desdobramento de", selection: $parentId) {
                                Text(MatterLabels.instance(rootInstance).nilIfBlank ?? "1º Grau").tag("ROOT")
                                ForEach(origins) { o in
                                    Text("\(MatterLabels.instanceKind(o.kind)) — \(MatterLabels.instance(o.instance))\(o.court.map { " (\($0.code))" } ?? "")").tag(o.id)
                                }
                            }
                        }
                        Picker("Instância", selection: $instance) {
                            ForEach(instanceOptions, id: \.value) { Text($0.label).tag($0.value) }
                        }
                        FieldErrorText(message: runner.message(for: "instance"))
                        MatterSuggestField(title: "Tribunal", type: .court, selection: $court, placeholder: "Selecione o tribunal", identifier: "matters.instancia.tribunal")
                        FieldErrorText(message: localErrors["courtId"] ?? runner.message(for: "courtId"))
                    }
                    Section {
                        if mode == "AUTO" {
                            Picker("Tipo de pesquisa", selection: $searchType) {
                                Text("Selecione o tipo de pesquisa").tag("")
                                ForEach(MatterLabels.courtSearchTypes, id: \.value) { Text($0.label).tag($0.value) }
                            }
                            FieldErrorText(message: localErrors["searchType"] ?? runner.message(for: "searchType"))
                            if searchType == "CNJ" {
                                TextField("Número do processo (CNJ)", text: Binding(get: { cnj }, set: { cnj = MatterCNJ.mask($0) }))
                                    .keyboardType(.numberPad)
                                    .monospacedDigit()
                                FieldErrorText(message: localErrors["cnjNumber"] ?? runner.message(for: "cnjNumber"))
                            }
                        } else {
                            TextField("Número do processo (CNJ)", text: Binding(get: { cnj }, set: { cnj = MatterCNJ.mask($0) }))
                                .keyboardType(.numberPad)
                                .monospacedDigit()
                            FieldErrorText(message: runner.message(for: "cnjNumber"))
                        }
                        Picker("Monitoramento", selection: $monitor) {
                            Text("Somente cadastrar").tag(false)
                            Text("Monitorar após cadastrar").tag(true)
                        }
                    } footer: {
                        if mode == "AUTO" {
                            Text(noSlots ? "Não há vagas para novos monitoramentos. Você ainda pode consultar e cadastrar."
                                         : "A consulta não consome vagas. Monitorar um CNJ ainda não monitorado usa uma vaga.")
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            // "Adicionar recurso" ou "Adicionar desdobramento", como o título.
            .orvyaBottomAction(title, isLoading: runner.isRunning, identifier: "matters.instancia.salvar") {
                Task { await save() }
            }
            .task {
                // A carga só traz as opções de origem (nenhum campo é preenchido): o retrato vale desde a abertura.
                baseline.capture(snapshot)
                if let r = try? await MattersService(client: session.client).instances(matter.id) {
                    origins = r.items
                    rootInstance = r.root.instance
                }
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        var errs: [String: String] = [:]
        if court == nil { errs["courtId"] = "Obrigatório" }
        if mode == "AUTO", searchType.isEmpty { errs["searchType"] = "Obrigatório" }
        if mode == "AUTO", searchType == "CNJ", MatterCNJ.digits(cnj).count != 20 { errs["cnjNumber"] = "Número CNJ inválido" }
        localErrors = errs
        guard errs.isEmpty, let court else { return }
        let input = MatterInstanceInput(kind: kind, mode: mode, parentId: kind == "INCIDENT" && parentId != "ROOT" ? parentId : nil, instance: instance,
                                        courtId: court.id, searchType: searchType.isEmpty ? nil : searchType, cnjNumber: cnj.nilIfBlank, monitor: monitor)
        let svc = MattersService(client: session.client)
        var row: MatterInstanceRow?
        let ok = await runner.run { _ in row = try await svc.addInstance(matter.id, input) }
        guard ok, let row else { return }
        if monitor && !row.isMonitored {
            toasts.info("Cadastro concluído. O monitoramento ficou desligado porque não há vagas disponíveis.")
        } else if mode == "AUTO" && row.found == false {
            toasts.info("Processo não localizado no tribunal. O vínculo foi registrado com falha de conexão.")
        } else {
            toasts.success(kind == "APPEAL" ? "Recurso adicionado." : "Desdobramento adicionado.")
        }
        await session.refresh()
        onSaved()
        dismiss()
    }
}

/// Atendimento já vinculado ao processo: clientes, assunto, primeiro registro e responsável.
struct MatterConsultationFormView: View {
    let matter: MatterDetail
    let onSaved: () -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var clientIds: Set<String>
    @State var extra: [SuggestOption] = []
    @State var adding: SuggestOption? = nil
    @State var subject = ""
    @State var note = ""
    @State var responsibleId: String? = nil
    @State var runner = ActionRunner()
    @State var localErrors: [String: String] = [:]
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let clientIds: Set<String>
        let texts: [String]
        let responsibleId: String?
    }

    private var snapshot: Snapshot {
        Snapshot(clientIds: clientIds, texts: [subject, note], responsibleId: responsibleId)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    init(matter: MatterDetail, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.onSaved = onSaved
        _clientIds = State(initialValue: Set(matter.mainClient.map { [$0.contactId] } ?? []))
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    Section("Clientes") {
                        ForEach(matter.parties.filter(\.isClient)) { p in
                            Toggle(p.contactName, isOn: Binding(get: { clientIds.contains(p.contactId) }, set: { on in
                                if on { clientIds.insert(p.contactId) } else { clientIds.remove(p.contactId) }
                            }))
                        }
                        ForEach(extra) { o in
                            Toggle(o.label, isOn: Binding(get: { clientIds.contains(o.id) }, set: { on in
                                if on { clientIds.insert(o.id) } else { clientIds.remove(o.id) }
                            }))
                        }
                        // Campo cinza de adicionar, como o "Adicionar cliente" do atendimento criado pelo contato.
                        MatterSuggestField(title: "Adicionar cliente", type: .contact, selection: $adding, addField: true)
                        FieldErrorText(message: localErrors["clientIds"] ?? runner.message(for: "clientIds"))
                    }
                    Section {
                        TextField("Assunto", text: $subject)
                            .submitLabel(.next)
                            .accessibilityIdentifier("matters.atendimento.assunto")
                        FieldErrorText(message: localErrors["subject"] ?? runner.message(for: "subject"))
                        LabeledContent("Processo", value: matter.title)
                        MatterMemberField(title: "Responsável", userId: $responsibleId)
                    }
                    Section("Primeiro registro") {
                        TextField("Registro do atendimento", text: $note, axis: .vertical)
                            .lineLimit(4...12)
                        FieldErrorText(message: localErrors["noteHtml"] ?? runner.message(for: "noteHtml"))
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Adicionar atendimento")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Adicionar atendimento", isLoading: runner.isRunning, identifier: "matters.atendimento.salvar") {
                Task { await save() }
            }
            .onChange(of: adding) { _, option in
                guard let option else { return }
                if !extra.contains(where: { $0.id == option.id }) && !matter.parties.contains(where: { $0.contactId == option.id }) { extra.append(option) }
                clientIds.insert(option.id)
                adding = nil
            }
            .task {
                if responsibleId == nil { responsibleId = session.me?.user.id }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        var errs: [String: String] = [:]
        if clientIds.isEmpty { errs["clientIds"] = "Selecione ao menos um cliente" }
        if subject.trimmingCharacters(in: .whitespaces).isEmpty { errs["subject"] = "Obrigatório" }
        if note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errs["noteHtml"] = "Obrigatório" }
        localErrors = errs
        guard errs.isEmpty else { return }
        let input = MatterConsultationInput(clientIds: Array(clientIds), subject: subject.trimmingCharacters(in: .whitespaces), matterId: matter.id,
                                            responsibleId: responsibleId, noteHtml: MatterHTML.fromPlainText(note))
        let linked = MattersLinkedService(client: session.client)
        let ok = await runner.run { _ in _ = try await linked.createConsultation(input) }
        guard ok else { return }
        toasts.success("Atendimento adicionado.")
        onSaved()
        dismiss()
    }
}

/// "Apensar outro processo a este" / "Apensar este processo a outro".
struct MatterAttachSheet: View {
    enum Mode { case child, parent }

    let matter: MatterDetail
    let mode: Mode
    let onSaved: (MatterDetail) -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var target: SuggestOption? = nil
    @State var runner = ActionRunner()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error {
                        Section { FieldErrorText(message: error.fieldMessages["childId"] ?? error.fieldMessages["parentId"] ?? error.userMessage) }
                    }
                    Section {
                        MatterSuggestField(title: mode == .child ? "Processo apensado" : "Processo principal", type: .matter, selection: $target,
                                           placeholder: "Selecionar", exclude: [matter.id], identifier: "matters.apenso.processo")
                    } footer: {
                        Text(mode == .child ? "O processo escolhido fica apensado a “\(matter.title)”." : "“\(matter.title)” fica apensado ao processo escolhido.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(mode == .child ? "Apensar processo" : "Apensar a outro processo")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(mode == .child ? "Apensar processo" : "Apensar a outro processo", isEnabled: target != nil,
                               isLoading: runner.isRunning, identifier: "matters.apenso.salvar") {
                Task { await save() }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        guard let target else { return }
        let svc = MattersService(client: session.client)
        let id = matter.id
        let child = mode == .child
        var saved: MatterDetail?
        let ok = await runner.run { _ in
            if child {
                saved = try await svc.attach(id, childId: target.id)
            } else {
                saved = try await svc.attachTo(id, parentId: target.id)
            }
        }
        guard ok, let saved else { return }
        toasts.success("Apenso registrado.")
        onSaved(saved)
        dismiss()
    }
}

/// "Alterar instância atual".
struct MatterCurrentInstanceSheet: View {
    let matter: MatterDetail
    let onSaved: (MatterDetail) -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var instance: String
    @State var runner = ActionRunner()

    init(matter: MatterDetail, onSaved: @escaping (MatterDetail) -> Void) {
        self.matter = matter
        self.onSaved = onSaved
        _instance = State(initialValue: matter.instance ?? "FIRST")
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error { Section { FieldErrorText(message: error.userMessage) } }
                    Picker("Instância", selection: $instance) {
                        ForEach(MatterLabels.instances, id: \.value) { Text($0.label).tag($0.value) }
                    }
                    .pickerStyle(.inline)
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Alterar instância atual")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Salvar", isLoading: runner.isRunning, identifier: "matters.instanciaAtual.salvar") {
                Task { await save() }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        let svc = MattersService(client: session.client)
        let id = matter.id
        let value = instance
        var saved: MatterDetail?
        let ok = await runner.run { _ in saved = try await svc.setCurrentInstance(id, value) }
        guard ok, let saved else { return }
        toasts.success("Instância atual alterada.")
        onSaved(saved)
        dismiss()
    }
}
