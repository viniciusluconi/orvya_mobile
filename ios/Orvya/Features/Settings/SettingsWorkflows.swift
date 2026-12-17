import OrvyaKit
import SwiftUI

/// Configurações › Workflows (`/app/workflows` do web): listas de atividades predefinidas, aplicadas na conclusão das
/// publicações e nas atividades. Administradores criam, editam e excluem.
struct CfgWorkflowsScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var workflows: LoadState<[Workflow]> = .idle
    @State private var form: CfgWorkflowTarget?
    @State private var confirmDelete: Workflow?
    @State private var query = ""
    @State private var runner = ActionRunner()

    enum CfgWorkflowTarget: Identifiable {
        case new
        case edit(String)
        var id: String {
            switch self {
            case .new: "new"
            case let .edit(id): id
            }
        }
    }

    private var canManage: Bool { session.member?.can(.adminAccess) == true && session.me?.isReadOnly != true }

    private var filtered: [Workflow] {
        let list = workflows.value ?? []
        let q = query.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: BR.locale)
        guard !q.isEmpty else { return list }
        return list.filter { "\($0.title) \($0.description ?? "")".folding(options: [.caseInsensitive, .diacriticInsensitive], locale: BR.locale).contains(q) }
    }

    var body: some View {
        List {
            OSearchField(text: $query, placeholder: "Buscar workflow")
                .padding(.horizontal, OSpace.page)
                .padding(.vertical, OSpace.md)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.oBackground)
            rows
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.oBackground)
        .refreshable { await load() }
        .navigationTitle("Workflows")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { form = .new } label: { IconView(.plus, size: 20) }
                    .disabled(!canManage)
                    .accessibilityLabel("Novo workflow")
                    .accessibilityIdentifier("settings.workflows.add")
            }
        }
        .task { if case .idle = workflows { await load() } }
        .sheet(item: $form) { target in
            switch target {
            case .new: CfgWorkflowEditorSheet(workflowId: nil) { Task { await load() } }
            case let .edit(id): CfgWorkflowEditorSheet(workflowId: id) { Task { await load() } }
            }
        }
        .confirmationDialog("Excluir workflow", isPresented: isPresent($confirmDelete), titleVisibility: .visible, presenting: confirmDelete) { w in
            Button("Excluir", role: .destructive) { Task { await remove(w) } }
            Button("Cancelar", role: .cancel) {}
        } message: { w in
            Text("Excluir “\(w.title)”? As atividades já criadas por ele não mudam.")
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch workflows {
        case .idle, .loading:
            OSkeletonList(rows: 5).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await load() }.frame(minHeight: 300).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .loaded(all):
            if all.isEmpty {
                OEmptyState(icon: .sitemap, title: canManage ? "Você ainda não possui workflows" : "O escritório ainda não possui workflows",
                            message: canManage ? "Crie listas de atividades predefinidas." : "Os administradores do escritório criam os workflows.",
                            actionTitle: canManage ? "Novo workflow" : nil) { form = .new }
                    .frame(minHeight: 300).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            } else if filtered.isEmpty {
                OEmptyState(icon: .search, title: "Nenhum workflow encontrado")
                    .frame(minHeight: 260).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            }
            ForEach(filtered) { w in
                Button { form = .edit(w.id) } label: {
                    OListRow(w.title, subtitle: w.description,
                             detail: w.activityCount == 1 ? "1 atividade" : "\(w.activityCount) atividades",
                             leading: { IconTile(icon: .sitemap, tone: .primary, size: 36) },
                             trailing: { OChevron() })
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                .listRowBackground(Color.oBackground)
                .listRowSeparatorTint(Color.oBorderSubtle)
                .swipeActions(edge: .trailing) {
                    if canManage {
                        Button(role: .destructive) { confirmDelete = w } label: { Label("Excluir", icon: .trashAlt) }
                    }
                }
                .contextMenu {
                    Button { form = .edit(w.id) } label: { Label(canManage ? "Editar" : "Ver", icon: canManage ? .edit : .eye) }
                    if canManage {
                        Button(role: .destructive) { confirmDelete = w } label: { Label("Excluir", icon: .trashAlt) }
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            workflows = .loaded(try await WorkflowsService(client: session.client).list())
        } catch APIError.cancelled {
        } catch {
            if case .loaded = workflows, (error as? APIError)?.isNetwork == true { return }
            workflows = .failed(error)
        }
    }

    private func remove(_ w: Workflow) async {
        let svc = WorkflowsService(client: session.client)
        let ok = await runner.acctPerform(toasts, success: "O workflow foi excluído.") { _ in try await svc.delete(id: w.id) }
        if ok { await load() }
    }
}

// MARK: - Editor

/// Etapa em edição, com identidade estável na tela.
struct CfgDraftStep: Identifiable, Hashable {
    let id: UUID
    var step: WorkflowStep

    init(_ step: WorkflowStep) {
        id = UUID()
        self.step = step
    }
}

/// Novo workflow ou edição: título, descrição, atividades (com a regra da data) e a simulação das datas.
private struct CfgWorkflowEditorSheet: View {
    let workflowId: String?
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var details = ""
    @State private var steps: [CfgDraftStep] = []
    @State private var errors: [String: String] = [:]
    @State private var loading = false
    @State private var loadError: Error?
    @State private var editingStep: CfgStepTarget?
    @State private var runner = ActionRunner()
    @State private var baseDate = Date()
    @State private var preview: [LocalDate?] = []
    @State private var previewing = false

    enum CfgStepTarget: Identifiable {
        case new
        case edit(CfgDraftStep)
        var id: String {
            switch self {
            case .new: "new"
            case let .edit(s): s.id.uuidString
            }
        }
    }

    private var canManage: Bool { session.member?.can(.adminAccess) == true && session.me?.isReadOnly != true }

    var body: some View {
        OFormSheet(workflowId == nil ? "Novo workflow" : (canManage ? "Editar workflow" : "Workflow"), isSaving: runner.isRunning,
                   canConfirm: canManage && !loading && !title.trimmingCharacters(in: .whitespaces).isEmpty,
                   error: generalError, onConfirm: { Task { await save() } }) {
            if loading {
                OLoadingView()
            } else if let loadError {
                OErrorState(error: loadError) { await load() }
            } else {
                dataSection
                stepsSection
                if !steps.isEmpty { simulationSection }
            }
        }
        .task { if workflowId != nil, title.isEmpty, steps.isEmpty { await load() } }
        .sheet(item: $editingStep) { target in
            switch target {
            case .new:
                CfgStepEditorSheet(step: WorkflowStep(), isNew: true) { saved, another in
                    steps.append(CfgDraftStep(saved))
                    preview = []
                    if another { Task { @MainActor in editingStep = .new } }
                }
            case let .edit(draft):
                CfgStepEditorSheet(step: draft.step, isNew: false) { saved, _ in
                    if let i = steps.firstIndex(where: { $0.id == draft.id }) { steps[i].step = saved }
                    preview = []
                }
            }
        }
    }

    private var generalError: String? {
        if let e = runner.error, e.fieldMessages.isEmpty { return e.userMessage }
        if !errors.isEmpty, errors["title"] == nil, errors["description"] == nil { return APIError.validationMessage }
        return nil
    }

    private var dataSection: some View {
        OFormSection("Dados do workflow") {
            OTextField("Título", text: $title, placeholder: "Ex.: Contestação — rito comum", required: true, error: errors["title"],
                       identifier: "settings.workflow.title")
                .disabled(!canManage)
            OTextArea("Descrição", text: $details, placeholder: "Descreva quando usar este workflow", minHeight: 72, error: errors["description"])
                .disabled(!canManage)
        }
    }

    private var stepsSection: some View {
        OFormSection("Atividades") {
            if steps.isEmpty {
                Text("Nenhuma atividade").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, OSpace.lg)
                    .oCard(padding: OSpace.md)
            } else {
                ORowGroup {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { index, draft in
                        if index > 0 { ODivider() }
                        CfgStepRow(index: index, step: draft.step, hasError: hasErrors(index), canManage: canManage,
                                   isFirst: index == 0, isLast: index == steps.count - 1,
                                   onEdit: { editingStep = .edit(draft) },
                                   onMoveUp: { move(index, by: -1) },
                                   onMoveDown: { move(index, by: 1) },
                                   onRemove: { steps.remove(at: index); preview = [] })
                    }
                }
            }
            if let e = errors["steps"] { Text(e).font(.oFootnote).foregroundStyle(Color.oDanger) }
            if canManage {
                OButton("Adicionar atividade", icon: .plus, variant: .ghost, size: .small) { editingStep = .new }
                    .accessibilityIdentifier("settings.workflow.addStep")
            }
        }
    }

    private var simulationSection: some View {
        OFormSection("Simular datas") {
            HStack(alignment: .bottom, spacing: OSpace.md) {
                ODateField("Data da atividade", date: $baseDate)
                OButton("Simular", icon: .calendarCheck, variant: .secondary, isLoading: previewing) { Task { await simulate() } }
                    .padding(.bottom, 2)
            }
            if !preview.isEmpty {
                ORowGroup {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { index, draft in
                        if index > 0 { ODivider() }
                        HStack {
                            Text(draft.step.title.nilIfBlank ?? "Nova tarefa").font(.oSubheadline).foregroundStyle(Color.oText).lineLimit(1)
                            Spacer()
                            Text(index < preview.count ? BR.date(preview[index]) : "—").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                        }
                        .frame(minHeight: 40)
                    }
                }
            }
        }
    }

    private func hasErrors(_ index: Int) -> Bool {
        errors.keys.contains { $0.hasPrefix("steps.\(index).") }
    }

    private func move(_ index: Int, by offset: Int) {
        let target = index + offset
        guard steps.indices.contains(index), steps.indices.contains(target) else { return }
        steps.swapAt(index, target)
        preview = []
    }

    private func load() async {
        guard let workflowId else { return }
        loading = true
        loadError = nil
        defer { loading = false }
        do {
            let w = try await WorkflowsService(client: session.client).get(id: workflowId)
            title = w.title
            details = w.description ?? ""
            steps = w.steps.sorted { ($0.position ?? 0) < ($1.position ?? 0) }.map { CfgDraftStep($0) }
        } catch {
            loadError = error
        }
    }

    private func simulate() async {
        previewing = true
        defer { previewing = false }
        let base = LocalDate(baseDate)
        let list = steps.map(\.step)
        do {
            let result = try await WorkflowsService(client: session.client).previewDraft(baseDate: base, steps: list)
            preview = result.localDates
        } catch {
            toasts.error(error)
        }
    }

    private func save() async {
        let input = WorkflowInput(title: title.trimmingCharacters(in: .whitespacesAndNewlines), description: details.nilIfBlank,
                                  steps: steps.map(\.step))
        errors = input.validationErrors
        guard errors.isEmpty else { return }
        let svc = WorkflowsService(client: session.client)
        let id = workflowId
        let ok = await runner.run { _ in
            if let id {
                _ = try await svc.update(id: id, input)
            } else {
                _ = try await svc.create(input)
            }
        }
        if ok {
            toasts.success(id == nil ? "Workflow criado." : "Workflow salvo.")
            onSaved()
            dismiss()
        } else {
            errors = runner.error?.fieldMessages ?? [:]
        }
    }
}

/// Linha de uma atividade do workflow: ordem, título, regra da data, prioridade e responsável.
private struct CfgStepRow: View {
    let index: Int
    let step: WorkflowStep
    let hasError: Bool
    let canManage: Bool
    let isFirst: Bool
    let isLast: Bool
    let onEdit: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            Text("\(index + 1)")
                .font(.oFootnoteMedium)
                .foregroundStyle(Color.oPrimaryText)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.oPrimarySoft))
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(step.title.nilIfBlank ?? "Nova tarefa").font(.oCalloutMedium).foregroundStyle(Color.oText).multilineTextAlignment(.leading)
                    Text(step.ruleText).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    Text(meta).font(.oCaption).foregroundStyle(Color.oTextSubtle)
                    if hasError { Text("Revise esta atividade").font(.oCaption).foregroundStyle(Color.oDanger) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canManage)
            if canManage {
                Menu {
                    Button(action: onEdit) { Label("Editar", icon: .edit) }
                    if !isFirst { Button(action: onMoveUp) { Label("Mover para cima", icon: .arrowUp) } }
                    if !isLast { Button(action: onMoveDown) { Label("Mover para baixo", icon: .arrowDown) } }
                    Button(role: .destructive, action: onRemove) { Label("Remover", icon: .trashAlt) }
                } label: {
                    IconView(.ellipsisV, size: 18).foregroundStyle(Color.oTextMuted).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Ações da atividade \(index + 1)")
            }
        }
        .padding(.vertical, OSpace.md)
    }

    private var meta: String {
        let responsible: String
        switch step.responsibleModeValue {
        case .specificUser: responsible = MembersCache.shared.name(for: step.responsibleUserId) ?? "Pessoa específica"
        default: responsible = step.responsibleModeValue.label
        }
        return "\(step.activityType.label) · \(WorkflowPriority.label(step.priority)) · \(responsible)"
    }
}

/// Atividade do workflow: título, regra da data (somar/subtrair dias úteis ou corridos à data base), prioridade e
/// responsável.
private struct CfgStepEditorSheet: View {
    let step: WorkflowStep
    let isNew: Bool
    let onSave: (WorkflowStep, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = WorkflowStep()
    @State private var daysText = "0"
    @State private var another = false
    @State private var errors: [String: String] = [:]
    @State private var filled = false

    var body: some View {
        OFormSheet(isNew ? "Adicionar atividade" : "Editar atividade", confirmTitle: isNew ? "Adicionar" : "Salvar",
                   canConfirm: !draft.title.trimmingCharacters(in: .whitespaces).isEmpty, onConfirm: submit) {
            OTextField("Título", text: $draft.title, placeholder: "Nova tarefa", required: true, error: errors["title"],
                       identifier: "settings.step.title")
            VStack(alignment: .leading, spacing: OSpace.sm) {
                Text("Data da tarefa").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                HStack(alignment: .top, spacing: OSpace.sm) {
                    OSelectField(nil, selection: $draft.sign, options: [(1, "Somar"), (-1, "Subtrair")])
                    OTextField(nil, text: $daysText, placeholder: "0", error: errors["days"], keyboard: .numberPad)
                        .frame(width: 84)
                }
                HStack(alignment: .top, spacing: OSpace.sm) {
                    OSelectField(nil, selection: $draft.businessDays, options: [(true, "Dias úteis"), (false, "Dias corridos")])
                    OSelectField(nil, selection: $draft.baseDate,
                                 options: WorkflowBaseDate.allCases.map { ($0.rawValue, "À \($0.label)") })
                }
                Text(previewRule).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            OSelectField("Prioridade", selection: $draft.priority, options: WorkflowPriority.levels.map { ($0, WorkflowPriority.label($0)) })
            OSelectField("Responsável", selection: $draft.responsibleMode,
                         options: WorkflowResponsibleMode.allCases.map { ($0.rawValue, $0.label) })
            if draft.responsibleMode == WorkflowResponsibleMode.specificUser.rawValue {
                OMemberField("Pessoa responsável", selection: $draft.responsibleUserId, allowsNone: false, required: true,
                             error: errors["responsibleUserId"])
            }
            if isNew {
                OCheckbox(title: "Criar outra", isOn: $another)
            }
        }
        .onAppear {
            guard !filled else { return }
            filled = true
            draft = step
            daysText = String(step.days)
        }
        .onChange(of: daysText) { _, v in
            let digits = String(v.filter(\.isNumber).prefix(4))
            if digits != v { daysText = digits }
            draft.days = Int(digits) ?? 0
        }
    }

    private var previewRule: String {
        var s = draft
        s.days = Int(daysText) ?? 0
        return s.ruleText
    }

    private func submit() {
        var s = draft
        s.days = Int(daysText) ?? 0
        s.title = s.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.responsibleMode != WorkflowResponsibleMode.specificUser.rawValue { s.responsibleUserId = nil }
        errors = s.validationErrors
        guard errors.isEmpty else { return }
        onSave(s, another)
        dismiss()
    }
}
