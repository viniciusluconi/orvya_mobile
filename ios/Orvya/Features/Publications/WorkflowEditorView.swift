import OrvyaKit
import SwiftUI

/// Etapa em edição na lista (a chave identifica a linha também antes de salvar).
struct WorkflowEditorStep: Identifiable, Equatable {
    let key: String
    var step: WorkflowStep
    var id: String { key }

    init(_ step: WorkflowStep, key: String = UUID().uuidString) {
        self.key = step.id ?? key
        self.step = step
    }
}

struct WorkflowStepEditItem: Identifiable {
    let id = UUID()
    /// Nil: nova etapa.
    let key: String?
}

/// Editor do workflow: título, descrição, etapas (reordenar, editar, remover) e simulação de datas a partir de uma data.
struct WorkflowEditorView: View {
    let workflowId: String?
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var loaded = false
    @State private var loadError: Error?
    @State private var title = ""
    @State private var descriptionText = ""
    @State private var steps: [WorkflowEditorStep] = []
    @State private var errors: [String: String] = [:]
    @State private var dirty = false
    @State private var saving = false
    @State private var baseDate = Date()
    @State private var preview: [LocalDate?] = []
    @State private var previewError: Error?
    @State private var members: [MemberLookup] = []
    @State private var stepEditor: WorkflowStepEditItem?
    @State private var reordering = false
    @State private var confirmDiscard = false

    private var isNew: Bool { workflowId == nil }
    private var tz: TimeZone { session.me?.timeZone ?? .saoPaulo }
    private var service: WorkflowsService { WorkflowsService(client: session.client) }
    private var previewKey: String {
        steps.map { "\($0.step.sign)\($0.step.days)\($0.step.businessDays)\($0.step.baseDate)" }.joined(separator: ",") + "@" + PubDates.local(from: baseDate, in: tz).iso
    }

    var body: some View {
        NavigationStack {
            Group {
                if loaded {
                    form
                } else if let loadError {
                    ErrorStateView(error: loadError) { await load() }
                } else {
                    LoadingStateView()
                }
            }
            .navigationTitle(isNew ? "Novo workflow" : "Editar workflow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Salvar") { Task { await save() } }
                            .disabled(!loaded)
                            .accessibilityIdentifier("workflows.salvar")
                    }
                }
            }
            .confirmationDialog("Descartar as alterações?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            }
            .interactiveDismissDisabled(dirty || saving)
            .sheet(item: $stepEditor) { item in
                WorkflowStepEditorSheet(step: item.key.flatMap { k in steps.first { $0.key == k }?.step } ?? WorkflowStep(),
                                        isNew: item.key == nil, members: members) { saved, _ in
                    dirty = true
                    if let k = item.key, let i = steps.firstIndex(where: { $0.key == k }) {
                        steps[i].step = saved
                    } else {
                        steps.append(WorkflowEditorStep(saved))
                    }
                }
            }
            .task { await load() }
            .task(id: previewKey) { await runPreview() }
        }
    }

    private var form: some View {
        Form {
            Section {
                TextField("Ex.: Contestação — rito comum", text: Binding(get: { title }, set: { title = String($0.prefix(116)); dirty = true }), axis: .vertical)
                    .lineLimit(1...3)
                    .accessibilityIdentifier("workflows.titulo")
                HStack {
                    FieldErrorText(message: errors["title"])
                    Spacer()
                    Text("\(title.count)/116").font(.caption2).foregroundStyle(.secondary)
                }
            } header: {
                Text("Título")
            }
            Section {
                TextField("Descreva quando usar este workflow", text: Binding(get: { descriptionText }, set: { descriptionText = String($0.prefix(256)); dirty = true }), axis: .vertical)
                    .lineLimit(2...6)
                HStack {
                    FieldErrorText(message: errors["description"])
                    Spacer()
                    Text("\(descriptionText.count)/256").font(.caption2).foregroundStyle(.secondary)
                }
            } header: {
                Text("Descrição")
            }
            Section {
                if steps.isEmpty {
                    Text("Nenhuma atividade").foregroundStyle(.secondary)
                }
                ForEach(Array(steps.enumerated()), id: \.element.key) { index, item in
                    Button {
                        if !reordering { stepEditor = WorkflowStepEditItem(key: item.key) }
                    } label: {
                        stepRow(index: index, item: item)
                    }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("workflows.etapa")
                }
                .onMove { from, to in
                    steps.move(fromOffsets: from, toOffset: to)
                    dirty = true
                }
                .onDelete { offsets in
                    steps.remove(atOffsets: offsets)
                    dirty = true
                }
                Button {
                    stepEditor = WorkflowStepEditItem(key: nil)
                } label: {
                    Label("Adicionar atividade", systemImage: "plus")
                }
                .accessibilityIdentifier("workflows.adicionarEtapa")
                FieldErrorText(message: errors["steps"])
            } header: {
                HStack {
                    Text("Atividades")
                    Spacer()
                    if steps.count > 1 {
                        Button(reordering ? "OK" : "Reordenar") { withAnimation { reordering.toggle() } }
                            .font(.footnote)
                    }
                }
            }
            .environment(\.editMode, .constant(reordering ? .active : .inactive))
            Section {
                DatePicker("Data da atividade", selection: $baseDate, displayedComponents: [.date])
                    .environment(\.timeZone, tz)
                    .accessibilityLabel("Data base da simulação")
                if let previewError {
                    Text((previewError as? LocalizedError)?.errorDescription ?? APIError.genericMessage).font(.footnote).foregroundStyle(Color.statusDanger)
                    Button("Tentar novamente") { Task { await runPreview() } }
                }
            } header: {
                Text("Simular datas")
            } footer: {
                if steps.contains(where: { $0.step.baseDateValue == .creationDate }) { Text("“Data da criação” usa hoje.") }
            }
        }
    }

    private func stepRow(index: Int, item: WorkflowEditorStep) -> some View {
        let st = item.step
        let hasError = errors.keys.contains { $0.hasPrefix("steps.\(index).") }
        let responsible: String = st.responsibleModeValue == .specificUser
            ? (members.first { $0.userId == st.responsibleUserId }?.name ?? "Pessoa específica")
            : st.responsibleModeValue.label
        return HStack(alignment: .top, spacing: 10) {
            Text("\(index + 1)")
                .font(.footnote.weight(.semibold))
                .frame(width: 26, height: 26)
                .background(Color.brandPrimary.opacity(0.12), in: Circle())
                .foregroundStyle(Color.brandPrimary)
            VStack(alignment: .leading, spacing: 2) {
                Text(st.title.nilIfBlank ?? "Nova tarefa").font(.subheadline)
                Text("\(st.ruleText) · \(st.priority > 0 ? "Prioridade \(WorkflowPriority.label(st.priority).lowercased())" : WorkflowPriority.label(0)) · \(responsible)")
                    .font(.caption).foregroundStyle(.secondary)
                if hasError { Text("Revise esta atividade").font(.caption).foregroundStyle(Color.statusDanger) }
            }
            Spacer(minLength: 4)
            if preview.indices.contains(index), let d = preview[index] {
                StatusBadge(text: BR.date(d), tone: .info)
                    .accessibilityLabel("Data simulada \(BR.date(d))")
            }
        }
    }

    // MARK: Dados

    private func load() async {
        guard !loaded else { return }
        members = (try? await LookupService(client: session.client).members()) ?? []
        guard let workflowId else {
            loaded = true
            return
        }
        do {
            let w = try await service.get(id: workflowId)
            title = w.title
            descriptionText = w.description ?? ""
            steps = w.steps.map { WorkflowEditorStep($0) }
            loaded = true
            loadError = nil
        } catch APIError.cancelled {
        } catch {
            loadError = error
        }
    }

    private func runPreview() async {
        guard loaded, !steps.isEmpty else {
            preview = []
            return
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled else { return }
        do {
            let r = try await service.previewDraft(baseDate: PubDates.local(from: baseDate, in: tz), steps: steps.map(\.step))
            preview = r.localDates
            previewError = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            preview = []
            previewError = error
        }
    }

    private func save() async {
        guard !saving else { return }
        let input = WorkflowInput(title: title.trimmingCharacters(in: .whitespacesAndNewlines), description: descriptionText, steps: steps.map(\.step))
        let local = input.validationErrors
        guard local.isEmpty else {
            errors = local
            toasts.error(APIError.validationMessage)
            return
        }
        errors = [:]
        saving = true
        defer { saving = false }
        do {
            if let workflowId {
                _ = try await service.update(id: workflowId, input)
            } else {
                _ = try await service.create(input)
            }
            toasts.success(isNew ? "O workflow foi criado." : "O workflow foi atualizado.")
            dirty = false
            onSaved()
            dismiss()
        } catch let e as APIError {
            if e.code == "VALIDATION_ERROR" { errors = e.fieldMessages }
            toasts.error(e)
        } catch {
            toasts.error(error)
        }
    }
}

/// Editor de uma etapa: título, regra da data (somar/subtrair N dias úteis/corridos à data da atividade ou da criação),
/// prioridade e responsável; "Criar outra" para seguir cadastrando.
struct WorkflowStepEditorSheet: View {
    let isNew: Bool
    let members: [MemberLookup]
    let onSave: (WorkflowStep, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var step: WorkflowStep
    @State private var another = false
    @State private var errors: [String: String] = [:]

    init(step: WorkflowStep, isNew: Bool, members: [MemberLookup], onSave: @escaping (WorkflowStep, Bool) -> Void) {
        self.isNew = isNew
        self.members = members
        self.onSave = onSave
        _step = State(initialValue: step)
    }

    private var activeMembers: [MemberLookup] { members.filter { $0.status == nil || $0.status == "ACTIVE" } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nova tarefa", text: Binding(get: { step.title }, set: { step.title = String($0.prefix(500)) }), axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityIdentifier("workflows.etapa.titulo")
                    FieldErrorText(message: errors["title"])
                } header: {
                    Text("Título")
                }
                Section {
                    Picker("Operação", selection: $step.sign) {
                        Text("Somar").tag(1)
                        Text("Subtrair").tag(-1)
                    }
                    Stepper(value: $step.days, in: 0...3650) {
                        LabeledContent("Quantidade de dias") {
                            TextField("0", value: $step.days, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 80)
                        }
                    }
                    Picker("Tipo de dias", selection: $step.businessDays) {
                        Text("dias úteis").tag(true)
                        Text("dias corridos").tag(false)
                    }
                    Picker("Data base", selection: $step.baseDate) {
                        ForEach(WorkflowBaseDate.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                    }
                    FieldErrorText(message: errors["days"])
                } header: {
                    Text("Data da tarefa")
                } footer: {
                    Text(step.ruleText)
                }
                Section {
                    Picker("Prioridade", selection: $step.priority) {
                        ForEach(WorkflowPriority.levels, id: \.self) { Text(WorkflowPriority.label($0)).tag($0) }
                    }
                }
                Section {
                    Picker("Responsável", selection: $step.responsibleMode) {
                        ForEach(WorkflowResponsibleMode.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if step.responsibleModeValue == .specificUser {
                        Picker("Pessoa responsável", selection: Binding(get: { step.responsibleUserId ?? "" }, set: { step.responsibleUserId = $0.nilIfBlank })) {
                            Text("Selecione").tag("")
                            ForEach(activeMembers) { m in Text(m.name).tag(m.userId) }
                        }
                        FieldErrorText(message: errors["responsibleUserId"])
                    }
                } header: {
                    Text("Responsável")
                }
                if isNew {
                    Section { Toggle("Criar outra", isOn: $another) }
                }
            }
            .navigationTitle(isNew ? "Nova atividade" : "Editar atividade")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { submit() }
                        .accessibilityIdentifier("workflows.etapa.salvar")
                }
            }
        }
    }

    private func submit() {
        var s = step
        s.days = max(0, min(3650, s.days))
        if s.responsibleModeValue != .specificUser { s.responsibleUserId = nil }
        let e = s.validationErrors
        guard e.isEmpty else {
            errors = e
            return
        }
        onSave(s, another)
        if another {
            // "Criar outra": a folha continua aberta com uma etapa em branco.
            step = WorkflowStep()
            errors = [:]
        } else {
            dismiss()
        }
    }
}
