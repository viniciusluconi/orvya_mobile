import OrvyaKit
import SwiftUI

/// Item do editor (novo ou existente) para a folha.
struct WorkflowEditorItem: Identifiable {
    let id = UUID()
    let workflowId: String?
}

/// Workflows: modelos de atividades aplicados na conclusão das publicações. Só administradores criam, editam e excluem.
struct WorkflowsListView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var workflows: [Workflow]?
    @State private var error: Error?
    @State private var editor: WorkflowEditorItem?
    @State private var toDelete: Workflow?
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive
    @State private var confirmBulk = false
    @State private var busy = false

    init() {}

    private var enabled: Bool { session.me?.feature("workflows") != false }
    private var canManage: Bool { session.member?.can(.adminAccess) == true && session.me?.isReadOnly != true }
    private var service: WorkflowsService { WorkflowsService(client: session.client) }

    var body: some View {
        Group {
            if !enabled {
                PubLockedView(title: "Indisponível no seu plano", message: "Os workflows não estão incluídos no plano do escritório.")
            } else if let workflows {
                if workflows.isEmpty {
                    ContentUnavailableView {
                        Label(canManage ? "Você ainda não possui workflows" : "O escritório ainda não possui workflows", systemImage: "arrow.triangle.branch")
                    } description: {
                        Text(canManage ? "Crie listas de atividades predefinidas." : "Os administradores do escritório criam os workflows.")
                    } actions: {
                        if canManage {
                            Button("Criar workflow") { editor = WorkflowEditorItem(workflowId: nil) }
                                .buttonStyle(.borderedProminent)
                                .accessibilityIdentifier("workflows.novo.vazio")
                        }
                    }
                    .refreshable { await load() }
                } else {
                    list(workflows)
                }
            } else if let error {
                ErrorStateView(error: error) { await load() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle("Workflows")
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            if enabled, canManage {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if workflows?.isEmpty == false {
                        Button(editMode.isEditing ? "OK" : "Selecionar") {
                            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                            if !editMode.isEditing { selection = [] }
                        }
                    }
                    Button { editor = WorkflowEditorItem(workflowId: nil) } label: { Label("Criar workflow", systemImage: "plus") }
                        .accessibilityIdentifier("workflows.novo")
                }
                if editMode.isEditing {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Excluir workflows (\(selection.count))", role: .destructive) { confirmBulk = true }
                            .disabled(selection.isEmpty || busy)
                    }
                }
            }
        }
        .sheet(item: $editor) { item in
            WorkflowEditorView(workflowId: item.workflowId) {
                Task { await load() }
            }
        }
        .confirmationDialog(toDelete.map { "Excluir o workflow \"\($0.title)\"?" } ?? "Excluir workflow?",
                            isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Excluir mesmo assim", role: .destructive) { if let w = toDelete { Task { await delete([w.id]) } } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("As atividades já criadas a partir dele não serão afetadas.")
        }
        .confirmationDialog("Excluir \(selection.count) workflow(s)?", isPresented: $confirmBulk, titleVisibility: .visible) {
            Button("Excluir workflows", role: .destructive) { Task { await delete(Array(selection)) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os modelos selecionados serão excluídos. Atividades já criadas não serão afetadas.")
        }
        .task(id: session.contextVersion) {
            guard enabled else { return }
            await load()
        }
    }

    private func list(_ items: [Workflow]) -> some View {
        List(selection: canManage ? $selection : nil) {
            ForEach(items) { w in
                Group {
                    if canManage {
                        Button { if !editMode.isEditing { editor = WorkflowEditorItem(workflowId: w.id) } } label: { row(w) }
                            .foregroundStyle(.primary)
                    } else {
                        row(w)
                    }
                }
                .accessibilityIdentifier("workflows.item")
                .swipeActions(edge: .trailing) {
                    if canManage {
                        Button(role: .destructive) { toDelete = w } label: { Label("Excluir", systemImage: "trash") }
                    }
                }
                .contextMenu {
                    if canManage {
                        Button { editor = WorkflowEditorItem(workflowId: w.id) } label: { Label("Editar", systemImage: "pencil") }
                        Button(role: .destructive) { toDelete = w } label: { DestructiveLabel("Excluir", systemImage: "trash") }
                    }
                }
            }
        }
        .environment(\.editMode, $editMode)
        .refreshable { await load() }
        .accessibilityIdentifier("workflows.lista")
    }

    private func row(_ w: Workflow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(w.title).font(.headline)
            if let d = w.description?.nilIfBlank {
                Text(d).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
            }
            Text(w.activityCount == 1 ? "1 atividade" : "\(w.activityCount) atividades")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        do {
            workflows = try await service.list()
            error = nil
        } catch APIError.cancelled {
        } catch {
            if workflows == nil { self.error = error } else { toasts.error(error) }
        }
    }

    private func delete(_ ids: [String]) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        var failed: [String] = []
        var message: String?
        for id in ids {
            do {
                try await service.delete(id: id)
            } catch {
                failed.append(id)
                message = message ?? (error as? LocalizedError)?.errorDescription
            }
        }
        if failed.isEmpty {
            toasts.success(ids.count == 1 ? "O workflow foi excluído." : "\(ids.count) workflows excluídos.")
            editMode = .inactive
        } else {
            toasts.error(message ?? APIError.genericMessage)
        }
        selection = Set(failed)
        toDelete = nil
        await load()
    }
}
