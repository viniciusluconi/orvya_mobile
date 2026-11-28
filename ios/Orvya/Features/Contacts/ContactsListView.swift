import OrvyaKit
import SwiftUI

/// Estado da lista de contatos: filtros, página por cursor e total geral (`totalAll`).
@MainActor
@Observable
private final class ContactsListModel {
    var filters = ContactFilters()
    private(set) var totalAll: Int?
    @ObservationIgnored private var service: ContactsService?
    @ObservationIgnored private(set) var loader: PagedLoader<Contact>!

    init() {
        loader = PagedLoader { [weak self] cursor in
            guard let self, let service = self.service else { throw APIError.cancelled }
            let page = try await service.list(self.filters, cursor: cursor)
            self.totalAll = page.totalAll
            return page.page
        }
    }

    func configure(_ client: APIClient) {
        if service == nil { service = ContactsService(client: client) }
    }
}

/// Lista de contatos (`/app/contacts`): busca, filtros, seleção com lote, mesclagem, importação e exportação.
struct ContactsListView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router

    @State private var model = ContactsListModel()
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var showFilters = false
    @State private var showForm = false
    @State private var editing: Contact?
    @State private var showImport = false
    @State private var mergeIds: ContactsMergeRequest?
    @State private var deleting: Contact?
    @State private var confirmBatchDelete = false
    @State private var batchRunning = false
    @State private var selectingAll = false
    @State private var previewer = FilePreviewer()
    @State private var appeared = false

    private var service: ContactsService { ContactsService(client: session.client) }
    private var readOnly: Bool { session.contactsReadOnly }
    private var loader: PagedLoader<Contact> { model.loader }

    var body: some View {
        content
            .navigationTitle("Contatos")
            .searchable(text: $model.filters.q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar contatos")
            .environment(\.editMode, $editMode)
            .hidesTabBar(editMode.isEditing)
            .toolbar { toolbar }
            .task(id: model.filters) {
                model.configure(session.client)
                if loader.loadedOnce { try? await Task.sleep(nanoseconds: 350_000_000) }
                guard !Task.isCancelled else { return }
                selection = []
                await loader.reload()
            }
            .sheet(isPresented: $showFilters) {
                ContactsFiltersSheet(filters: $model.filters)
            }
            .sheet(isPresented: $showForm) {
                ContactFormView(contactId: nil) { saved in
                    Task { await loader.reload() }
                    router.push(.contact(id: saved.id))
                }
            }
            .sheet(item: $editing) { c in
                ContactFormView(contactId: c.id) { _ in Task { await loader.reload() } }
            }
            .sheet(isPresented: $showImport, onDismiss: { Task { await loader.reload() } }) {
                ContactImportView()
            }
            .sheet(item: $mergeIds) { request in
                NavigationStack {
                    ContactMergeView(ids: request.ids) { keptId in
                        mergeIds = nil
                        selection = []
                        editMode = .inactive
                        Task { await loader.reload() }
                        router.push(.contact(id: keptId))
                    }
                }
            }
            .confirmDelete("Excluir contato", message: deleting.map { "Confirma a exclusão do contato \($0.name)?" },
                           isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                if let c = deleting { Task { await delete(c) } }
            }
            .confirmationDialog("Excluir \(ContactsPlural.contacts(selection.count))?", isPresented: $confirmBatchDelete, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) { Task { await runBatch(.delete) } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Contatos vinculados a processos ativos não serão excluídos e continuarão selecionados.")
            }
            .filePreview(previewer)
            .onAppear {
                // Volta do detalhe (edição ou exclusão): relê a lista, como a invalidação do web.
                if appeared, loader.loadedOnce { Task { await loader.reload() } }
                appeared = true
            }
    }

    // MARK: Conteúdo

    @ViewBuilder
    private var content: some View {
        if !loader.loadedOnce && loader.isLoading {
            LoadingStateView()
        } else if let error = loader.error, loader.items.isEmpty {
            ErrorStateView(error: error) { await loader.reload() }
        } else if loader.loadedOnce, loader.items.isEmpty, !model.filters.isFiltering, (model.totalAll ?? 0) == 0 {
            ContentUnavailableView {
                Label("Organize seus clientes e contatos", systemImage: "person.2")
            } description: {
                Text("Cadastre clientes, partes contrárias e parceiros.")
            } actions: {
                if !readOnly {
                    Button("Adicionar contato") { showForm = true }.buttonStyle(.borderedProminent)
                    Button("Importar planilha") { showImport = true }.buttonStyle(.bordered)
                }
            }
            .refreshable { await loader.reload() }
        } else {
            list
        }
    }

    private var list: some View {
        List(selection: $selection) {
            if model.filters.isFiltering || editMode.isEditing {
                Section {
                    HStack {
                        Text(countText).font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        if model.filters.isFiltering {
                            Button("Limpar filtros") { model.filters = ContactFilters() }
                                .font(.footnote)
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("contacts.limparFiltros")
                        }
                    }
                }
            }
            if loader.items.isEmpty {
                EmptyStateView(title: "Nenhum contato encontrado", systemImage: "magnifyingglass")
                    .listRowSeparator(.hidden)
            }
            ForEach(loader.items) { c in
                NavigationLink(value: AppRoute.contact(id: c.id)) {
                    ContactListRow(contact: c)
                }
                .tag(c.id)
                .accessibilityIdentifier("contacts.row.\(c.id)")
                .task { await loader.loadMoreIfNeeded(current: c) }
                .swipeActions(edge: .trailing) {
                    if !readOnly, c.canDelete == true {
                        Button(role: .destructive) { deleting = c } label: { Label("Excluir", systemImage: "trash") }
                    }
                    if !readOnly, c.canEdit == true {
                        Button { editing = c } label: { Label("Editar", systemImage: "pencil") }
                            .tint(Color.brandPrimary)
                    }
                }
                .contextMenu {
                    if !readOnly, c.canEdit == true {
                        Button { editing = c } label: { Label("Editar", systemImage: "pencil") }
                    }
                    Button {
                        router.push(.contact(id: c.id))
                    } label: {
                        Label((c.notificationsCount ?? 0) > 0 ? "Notificações (\(c.notificationsCount ?? 0))" : "Notificações", systemImage: "bell")
                    }
                    if !readOnly, c.canDelete == true {
                        Button(role: .destructive) { deleting = c } label: { DestructiveLabel("Excluir", systemImage: "trash") }
                    }
                }
            }
            if loader.isLoadingMore {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .refreshable { await loader.reload() }
        .accessibilityIdentifier("contacts.lista")
    }

    private var countText: String {
        if editMode.isEditing {
            return selection.isEmpty ? "Toque para selecionar" : "\(ContactsPlural.contacts(selection.count)) selecionados de \(loader.total ?? loader.items.count)"
        }
        return ContactsPlural.contacts(loader.total ?? loader.items.count)
    }

    // MARK: Barra

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if editMode.isEditing {
                Button("OK") { editMode = .inactive; selection = [] }
                    .accessibilityIdentifier("contacts.selecaoFim")
            } else {
                Button { showFilters = true } label: {
                    Label("Filtros", systemImage: model.filters.isClient != .all || model.filters.notifications != .all || !model.filters.notificationType.isEmpty
                          ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                .accessibilityIdentifier("contacts.filtros")
                Menu {
                    if !readOnly {
                        Button { showForm = true } label: { Label("Adicionar contato", systemImage: "person.badge.plus") }
                            .accessibilityIdentifier("contacts.novo")
                        Button { showImport = true } label: { Label("Importar planilha", systemImage: "square.and.arrow.down") }
                            .accessibilityIdentifier("contacts.importar")
                    }
                    Button {
                        Task { await previewer.open({ try await service.export(model.filters) }, toasts: toasts) }
                    } label: { Label("Exportar planilha", systemImage: "tablecells") }
                    .accessibilityIdentifier("contacts.exportar")
                    if !readOnly, !loader.items.isEmpty {
                        Divider()
                        Button { editMode = .active } label: { Label("Selecionar", systemImage: "checkmark.circle") }
                            .accessibilityIdentifier("contacts.selecionar")
                    }
                } label: {
                    Label("Adicionar", systemImage: "plus")
                }
                .accessibilityIdentifier("contacts.menu")
            }
        }
        if editMode.isEditing {
            ToolbarItemGroup(placement: .bottomBar) {
                Button(selectingAll ? "Selecionando…" : "Todos os resultados") { Task { await selectAll() } }
                    .disabled(selectingAll || batchRunning)
                    .accessibilityIdentifier("contacts.selecionarTodos")
                Spacer()
                Menu {
                    Button { Task { await runBatch(.setClient) } } label: { Label("Definir como clientes", systemImage: "person.crop.circle.badge.checkmark") }
                    Button { Task { await runBatch(.setContact) } } label: { Label("Definir como contatos", systemImage: "person.crop.circle") }
                    Divider()
                    Button {
                        mergeIds = ContactsMergeRequest(ids: Array(selection))
                    } label: {
                        Label(selection.count > 10 ? "Mesclar contatos (no máximo 10)" : selection.count < 2 ? "Mesclar contatos (ao menos 2)" : "Mesclar contatos",
                              systemImage: "arrow.triangle.merge")
                    }
                    .disabled(selection.count < 2 || selection.count > 10)
                    Divider()
                    Button(role: .destructive) { confirmBatchDelete = true } label: { DestructiveLabel("Excluir selecionados", systemImage: "trash") }
                } label: {
                    Text(batchRunning ? "Processando…" : "Ações (\(selection.count))")
                }
                .disabled(selection.isEmpty || batchRunning || readOnly)
                .accessibilityIdentifier("contacts.acoesLote")
            }
        }
    }

    // MARK: Ações

    private func delete(_ c: Contact) async {
        deleting = nil
        do {
            try await service.delete(c.id)
            loader.remove(id: c.id)
            toasts.success("O contato foi excluído.")
        } catch {
            toasts.error(error)
        }
    }

    private func selectAll() async {
        selectingAll = true
        defer { selectingAll = false }
        do {
            selection = Set(try await service.allIds(model.filters))
        } catch {
            toasts.error(error)
        }
    }

    private func runBatch(_ action: ContactBatchAction) async {
        guard !selection.isEmpty, !batchRunning else { return }
        batchRunning = true
        defer { batchRunning = false }
        let ids = Array(selection)
        do {
            let result = try await service.batchAll(ids: ids, action: action)
            selection = Set(result.failed.map(\.id))
            if selection.isEmpty { editMode = .inactive }
            await loader.reload()
            let done = action == .delete ? (one: "excluído", many: "excluídos", verb: "excluído") : (one: "atualizado", many: "atualizados", verb: "alterado")
            ContactsBatchMessage.show(ok: result.updated.count, failed: result.failed.count, total: ids.count, noun: ContactsPlural.contacts,
                                      done: done, detail: result.failed.first?.message, toasts: toasts)
        } catch {
            toasts.error(error)
        }
    }
}

/// Ids enviados à mesclagem (sheet por item).
struct ContactsMergeRequest: Identifiable {
    let id = UUID()
    let ids: [String]
}

/// Linha da lista: tipo (PF/PJ), nome, apelido, primeiro telefone e e-mail.
struct ContactListRow: View {
    let contact: Contact

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: contact.isPerson ? "person.fill" : "building.2.fill")
                .font(.subheadline)
                .foregroundStyle(contact.isClient ? Color.brandPrimary : Color.secondary)
                .frame(width: 36, height: 36)
                .background(Color(.secondarySystemFill), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(contact.name).font(.body.weight(.semibold)).lineLimit(2)
                    if contact.isClient { StatusBadge(text: "Cliente", tone: .info) }
                }
                if let nickname = contact.nickname, !nickname.isEmpty {
                    Text(nickname).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                if let phone = contact.phones.first {
                    Text(phone.label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if let email = contact.emails.first?.address, !email.isEmpty {
                    Text(email).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if (contact.notificationsCount ?? 0) > 0 {
                Image(systemName: "bell.fill")
                    .font(.caption)
                    .foregroundStyle(Color.brandPrimary)
                    .accessibilityLabel("Com notificação")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(contact.name), \(contact.kindLabel), \(contact.profileLabel)")
    }
}

/// Filtros da lista (Tipo, Notificações, Tipo de notificação), aplicados juntos.
private struct ContactsFiltersSheet: View {
    @Binding var filters: ContactFilters
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ContactFilters()

    var body: some View {
        NavigationStack {
            Form {
                Picker("Tipo", selection: $draft.isClient) {
                    Text("Todos").tag(ContactFilters.ClientFilter.all)
                    Text("Cliente").tag(ContactFilters.ClientFilter.client)
                    Text("Contato").tag(ContactFilters.ClientFilter.contact)
                }
                Picker("Notificações", selection: $draft.notifications) {
                    Text("Todos").tag(ContactFilters.NotificationFilter.all)
                    Text("Com notificação").tag(ContactFilters.NotificationFilter.with)
                    Text("Sem notificação").tag(ContactFilters.NotificationFilter.without)
                }
                Picker("Tipo de notificação", selection: $draft.notificationType) {
                    Text("Todas").tag("")
                    ForEach(ContactsOption.list(ContactLabels.notificationTypes)) { item in
                        Text(item.label).tag(item.value)
                    }
                }
            }
            .navigationTitle("Filtros dos contatos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aplicar") {
                        var next = draft
                        next.q = filters.q
                        filters = next
                        dismiss()
                    }
                    .accessibilityIdentifier("contacts.filtros.aplicar")
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Limpar") { draft = ContactFilters() }
                }
            }
            .onAppear { draft = filters }
        }
        .presentationDetents([.medium, .large])
    }
}
