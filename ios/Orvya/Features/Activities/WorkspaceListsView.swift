import OrvyaKit
import SwiftUI

/// Listas de tarefas da pessoa (`/app/workspace?list=`, `/app/workspace/lists`) e a lixeira (`?trash=1`).
struct WorkspaceListsView: View {
    init() {}

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var lists: [ActivityTaskList] = []
    @State private var error: Error?
    @State private var loaded = false
    @State private var events = ActivityEvents.shared
    @State private var adding = false
    @State private var newName = ""

    var body: some View {
        List {
            if let error, lists.isEmpty {
                ErrorStateView(error: error) { await load() }
            } else if !loaded {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
            Section {
                ForEach(lists) { l in
                    NavigationLink(value: ActivitiesRoute.taskList(l)) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(l.name)
                                    if l.isDefault { StatusBadge(text: "Padrão") }
                                }
                                Text(openText(l.openCount ?? 0)).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("workspace.lista")
                }
            } header: {
                Text("Listas de tarefas")
            }
            Section {
                NavigationLink(value: ActivitiesRoute.manageLists) { Label("Gerenciar listas", systemImage: "list.bullet.indent") }
                    .accessibilityIdentifier("workspace.gerenciarListas")
                NavigationLink(value: ActivitiesRoute.trash) { Label("Lixeira", systemImage: "trash") }
                    .accessibilityIdentifier("workspace.lixeira")
                NavigationLink(value: ActivitiesRoute.comments) { Label("Comentários recentes", systemImage: "text.bubble") }
            }
        }
        .navigationTitle("Listas e lixeira")
        .activitiesDestinations()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !session.activityReadOnly {
                    Button { newName = ""; adding = true } label: { Label("Adicionar lista", systemImage: "plus") }
                        .accessibilityIdentifier("workspace.novaLista")
                }
            }
        }
        .alert("Adicionar lista", isPresented: $adding) {
            TextField("Nome", text: $newName)
            Button("Salvar") { Task { await create() } }
            Button("Cancelar", role: .cancel) {}
        }
        .refreshable { await load() }
        .task(id: events.revision) { await load() }
    }

    private func openText(_ n: Int) -> String { n == 1 ? "1 tarefa a concluir" : "\(n) tarefas a concluir" }

    private func load() async {
        do {
            lists = try await ActivitiesService(client: session.client).taskLists()
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
        loaded = true
    }

    private func create() async {
        guard let name = newName.nilIfBlank else { toasts.error("Informe o nome da lista."); return }
        do {
            _ = try await ActivitiesService(client: session.client).createTaskList(name: String(name.prefix(60)))
            toasts.success("Lista adicionada.")
            await load()
        } catch {
            toasts.error(error)
        }
    }
}

/// Tarefas de uma lista: abertas, e as concluídas e canceladas recolhidas.
struct TaskListTasksView: View {
    let list: ActivityTaskList

    @Environment(SessionStore.self) private var session
    @State private var center = ActivityActionCenter()
    @State private var loader: PagedLoader<Activity>?
    @State private var events = ActivityEvents.shared
    @State private var showDone = false
    @State private var showCanceled = false

    var body: some View {
        Group {
            if let loader {
                content(loader)
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(list.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if session.creatableActivityTypes.contains(.task) {
                    Button {
                        var c = ActivityFormContext()
                        c.taskListId = list.id
                        center.create(.task, context: c)
                    } label: { Label("Adicionar tarefa", systemImage: "plus") }
                        .accessibilityIdentifier("activities.novo")
                }
            }
        }
        .activityActions(center)
        .task {
            if loader == nil {
                let client = session.client
                let listId = list.id
                loader = PagedLoader { cursor in
                    var q = ActivityListQuery()
                    q.types = [.task]
                    q.taskListId = listId
                    q.cursor = cursor
                    return try await ActivitiesService(client: client).list(q)
                }
            }
            await loader?.reload()
        }
        .onChange(of: events.revision) { Task { await loader?.reload() } }
    }

    @ViewBuilder private func content(_ loader: PagedLoader<Activity>) -> some View {
        if !loader.loadedOnce && loader.isLoading {
            LoadingStateView()
        } else if let error = loader.error, loader.items.isEmpty {
            ErrorStateView(error: error) { await loader.reload() }
        } else if loader.items.isEmpty {
            EmptyStateView(title: "Nenhuma tarefa nesta lista.", systemImage: "checklist")
                .refreshable { await loader.reload() }
        } else {
            let open = loader.items.filter(\.isOpen)
            let done = loader.items.filter(\.isDone)
            let canceled = loader.items.filter(\.isCanceled)
            List {
                Section {
                    ForEach(open) { a in
                        ActivityRow(activity: a, center: center)
                            .activityRowActions(a, center: center)
                            .task { await loader.loadMoreIfNeeded(current: a) }
                    }
                }
                if !done.isEmpty {
                    Section { DisclosureGroup("Concluídas (\(done.count))", isExpanded: $showDone) { rows(done, loader) } }
                }
                if !canceled.isEmpty {
                    Section { DisclosureGroup("Canceladas (\(canceled.count))", isExpanded: $showCanceled) { rows(canceled, loader) } }
                }
                if loader.isLoadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
            }
            .listStyle(.insetGrouped)
            .refreshable { await loader.reload() }
            .accessibilityIdentifier("activities.lista")
        }
    }

    private func rows(_ items: [Activity], _ loader: PagedLoader<Activity>) -> some View {
        ForEach(items) { a in
            ActivityRow(activity: a, center: center)
                .activityRowActions(a, center: center)
                .task { await loader.loadMoreIfNeeded(current: a) }
        }
    }
}

/// Gerenciar listas: adicionar, renomear, reordenar e excluir (a padrão fica protegida; as tarefas vão para ela).
struct TaskListsManageView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var lists: [ActivityTaskList] = []
    @State private var error: Error?
    @State private var loaded = false
    @State private var editMode: EditMode = .inactive
    @State private var selection: Set<String> = []
    @State private var renaming: ActivityTaskList?
    @State private var newName = ""
    @State private var adding = false
    @State private var deleting: [ActivityTaskList] = []
    @State private var busy = false

    private var defaultList: ActivityTaskList? { lists.first(where: \.isDefault) }
    private var custom: [ActivityTaskList] { lists.filter { !$0.isDefault } }

    var body: some View {
        List(selection: $selection) {
            if let error, lists.isEmpty { ErrorStateView(error: error) { await load() } }
            if let d = defaultList {
                Section {
                    row(d).selectionDisabled()
                } footer: {
                    Text("A lista padrão não pode ser excluída.")
                }
            }
            Section {
                ForEach(custom) { l in row(l) }
                    .onMove { from, to in Task { await move(from: from, to: to) } }
                    .onDelete { offsets in deleting = offsets.map { custom[$0] } }
            } header: {
                Text("Suas listas")
            } footer: {
                Text("As tarefas das listas excluídas vão para a lista padrão.")
            }
        }
        .environment(\.editMode, $editMode)
        .disabled(busy)
        .navigationTitle("Gerenciar listas")
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(editMode.isEditing ? "OK" : "Editar") {
                    editMode = editMode.isEditing ? .inactive : .active
                    selection = []
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { newName = ""; adding = true } label: { Label("Adicionar lista", systemImage: "plus") }
            }
            if editMode.isEditing {
                ToolbarItem(placement: .bottomBar) {
                    Button("Excluir listas (\(selection.count))", role: .destructive) {
                        deleting = custom.filter { selection.contains($0.id) }
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
        .alert("Adicionar lista", isPresented: $adding) {
            TextField("Nome", text: $newName)
            Button("Salvar") { Task { await create() } }
            Button("Cancelar", role: .cancel) {}
        }
        .alert("Renomear lista", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nome da lista", text: $newName)
            Button("Salvar") { if let l = renaming { Task { await rename(l) } } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog(deleting.count == 1 ? "Excluir a lista “\(deleting[0].name)”?" : "Excluir \(deleting.count) listas?",
                            isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } }), titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { Task { await remove(deleting) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("As tarefas \(deleting.count == 1 ? "desta lista" : "das listas selecionadas") serão movidas para a lista padrão.")
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func row(_ l: ActivityTaskList) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(l.name)
                    if l.isDefault { StatusBadge(text: "Padrão") }
                }
                Text((l.openCount ?? 0) == 1 ? "1 tarefa a concluir" : "\(l.openCount ?? 0) tarefas a concluir").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Button { newName = l.name; renaming = l } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Renomear \(l.name)")
        }
        .swipeActions(edge: .leading) {
            Button { newName = l.name; renaming = l } label: { Label("Renomear", systemImage: "pencil") }.tint(Color.brandPrimary)
        }
    }

    private var svc: ActivitiesService { ActivitiesService(client: session.client) }

    private func load() async {
        do {
            lists = try await svc.taskLists()
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
        loaded = true
    }

    private func create() async {
        guard let name = newName.nilIfBlank else { toasts.error("Obrigatório"); return }
        do {
            _ = try await svc.createTaskList(name: String(name.prefix(60)))
            toasts.success("Lista adicionada.")
            await load()
            ActivityEvents.shared.changed()
        } catch { toasts.error(error) }
    }

    private func rename(_ l: ActivityTaskList) async {
        guard let name = newName.nilIfBlank else { return }
        do {
            _ = try await svc.renameTaskList(id: l.id, name: String(name.prefix(60)))
            toasts.success("Lista renomeada.")
            await load()
            ActivityEvents.shared.changed()
        } catch { toasts.error(error) }
    }

    private func move(from: IndexSet, to: Int) async {
        var next = custom
        next.move(fromOffsets: from, toOffset: to)
        let ids = next.map(\.id)
        lists = (defaultList.map { [$0] } ?? []) + next
        do {
            lists = try await svc.reorderTaskLists(ids: ids)
            toasts.success("Ordem das listas atualizada.")
            ActivityEvents.shared.changed()
        } catch {
            toasts.error(error)
            await load()
        }
    }

    private func remove(_ rows: [ActivityTaskList]) async {
        busy = true
        defer { busy = false }
        var failed = 0
        for l in rows where !l.isDefault {
            do { try await svc.deleteTaskList(id: l.id) } catch { failed += 1; toasts.error(error) }
        }
        if failed == 0 { toasts.success(rows.count == 1 ? "Lista excluída." : "Listas excluídas.") }
        selection = []
        deleting = []
        await load()
        ActivityEvents.shared.changed()
    }
}

/// Lixeira: atividades excluídas nos últimos 30 dias, com Restaurar (uma ou várias).
struct ActivityTrashView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var items: [Activity] = []
    @State private var error: Error?
    @State private var loaded = false
    @State private var editMode: EditMode = .inactive
    @State private var selection: Set<String> = []
    @State private var busy = false

    var body: some View {
        let tz = session.activityTimeZone
        let readOnly = session.activityReadOnly
        List(selection: $selection) {
            Section {
                if let error, items.isEmpty {
                    ErrorStateView(error: error) { await load() }
                } else if !loaded {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if items.isEmpty {
                    Text("A lixeira está vazia.").foregroundStyle(.secondary).selectionDisabled()
                }
                ForEach(items) { a in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.title)
                        Text("\(a.type.label) · Excluída — remoção definitiva em \(BR.date(a.purgeAt, timeZone: tz))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        if !readOnly {
                            Button { Task { await restore([a]) } } label: { Label("Restaurar", systemImage: "arrow.uturn.backward") }
                                .tint(Color.brandPrimary)
                        }
                    }
                    .contextMenu {
                        if !readOnly {
                            Button { Task { await restore([a]) } } label: { Label("Restaurar", systemImage: "arrow.uturn.backward") }
                        }
                    }
                }
            } footer: {
                Text("As atividades ficam aqui por 30 dias e depois são removidas definitivamente.")
            }
        }
        .environment(\.editMode, $editMode)
        .disabled(busy)
        .navigationTitle("Lixeira")
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            if !readOnly && !items.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editMode.isEditing ? "OK" : "Selecionar") {
                        editMode = editMode.isEditing ? .inactive : .active
                        selection = []
                    }
                }
            }
            if editMode.isEditing {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(selection.count == items.count ? "Limpar seleção" : "Selecionar todas") {
                        selection = selection.count == items.count ? [] : Set(items.map(\.id))
                    }
                    Spacer()
                    Button("Restaurar atividades (\(selection.count))") { Task { await restore(items.filter { selection.contains($0.id) }) } }
                        .disabled(selection.isEmpty)
                        .accessibilityIdentifier("activities.lixeira.restaurar")
                }
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .accessibilityIdentifier("activities.lixeira")
    }

    private func load() async {
        do {
            items = try await ActivitiesService(client: session.client).trash().items
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
        loaded = true
    }

    private func restore(_ rows: [Activity]) async {
        busy = true
        defer { busy = false }
        var ok = 0
        var firstError: Error?
        for a in rows {
            do {
                _ = try await ActivitiesService(client: session.client).restore(id: a.id)
                ok += 1
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError, ok == 0 { toasts.error(firstError) }
        else if firstError != nil { toasts.error("\(ok) de \(rows.count) atividades restauradas.") }
        else { toasts.success(ok == 1 ? "A atividade foi restaurada." : "\(ok) atividades restauradas.") }
        selection = []
        editMode = .inactive
        ActivityEvents.shared.changed()
        await load()
    }
}
