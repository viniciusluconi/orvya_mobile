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
            let page = try await service.list(self.filters, cursor: cursor, limit: 50)
            self.totalAll = page.totalAll
            return page.page
        }
    }

    func configure(_ client: APIClient) {
        if service == nil { service = ContactsService(client: client) }
    }
}

/// Lista de contatos (`/app/contacts`) no padrão do Astrea: cartões do perfil logo abaixo do topo, linhas com o nome e
/// os dados em cinza; pesquisa pela lupa do cabeçalho, filtros, seleção com lote, mesclagem, importação e exportação.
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
            .navigationBarTitleDisplayMode(.inline)
            .orvyaSearch(text: $model.filters.q, prompt: "Buscar contatos")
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
            .navigationDestination(for: ContactNotificationsRoute.self) { route in
                ContactDetailView(id: route.id, initialTab: .notifications)
            }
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
            OrvyaUnavailableView {
                Label("Organize seus clientes e contatos", systemImage: "person.2")
            } description: {
                Text("Cadastre clientes, partes contrárias e parceiros.")
            } actions: {
                if !readOnly {
                    VStack(spacing: 10) {
                        Button("Adicionar contato") { showForm = true }
                            .buttonStyle(.orvyaPrimary)
                        Button("Importar planilha") { showImport = true }
                            .buttonStyle(.orvyaSecondary)
                    }
                    .frame(maxWidth: 280)
                }
            }
            .background(Color.orvyaCanvas)
            .refreshable { await loader.reload() }
        } else {
            list
        }
    }

    private var list: some View {
        List(selection: $selection) {
            Group {
                if !editMode.isEditing {
                    filtersHeader
                }
                if model.filters.isFiltering || editMode.isEditing {
                    Section {
                        HStack {
                            Text(countText).font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                            Spacer()
                            if model.filters.isFiltering {
                                Button("Limpar filtros") { model.filters = ContactFilters() }
                                    .font(.orvya(.footnote))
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
                    ContactRowLink(contact: c)
                        .tag(c.id)
                        .accessibilityIdentifier("contacts.row.\(c.id)")
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                        .listRowSeparatorTint(Color.orvyaLine)
                        .task { await loader.loadMoreIfNeeded(current: c) }
                        .swipeActions(edge: .trailing) {
                            if !readOnly, c.canDelete == true {
                                Button(role: .destructive) { deleting = c } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                            }
                            if !readOnly, c.canEdit == true {
                                Button { editing = c } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                                    .tint(Color.brandPrimary)
                            }
                        }
                        .contextMenu {
                            if !readOnly, c.canEdit == true {
                                Button { editing = c } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                            }
                            Button {
                                openNotifications(c)
                            } label: {
                                Label((c.notificationsCount ?? 0) > 0 ? "Notificações (\(c.notificationsCount ?? 0))" : "Notificações", systemImage: "bell")
                            }
                            if !readOnly, c.canDelete == true {
                                Button(role: .destructive) { deleting = c } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                            }
                        }
                }
                if loader.isLoadingMore {
                    HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
                } else if loader.hasMore, loader.loadMoreError != nil {
                    LoadMoreRetryRow { await loader.loadMore() }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.plain)
        // A pesquisa do cabeçalho abre o teclado; rolar os resultados o fecha.
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await loader.reload() }
        .accessibilityIdentifier("contacts.lista")
    }

    /// Cartões do perfil, logo abaixo do topo. Somem durante a seleção, como o botão de filtros.
    private var filtersHeader: some View {
        Section {
            FilterCardBar {
                ForEach(ContactsProfileCard.allCases) { card in
                    FilterCard(title: card.title, systemImage: card.systemImage, selected: model.filters.isClient == card.filter) {
                        model.filters.isClient = card.filter
                    }
                    .accessibilityIdentifier("contacts.perfil.\(card.identifier)")
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }

    private var countText: String {
        if editMode.isEditing {
            if selection.isEmpty { return "Toque para selecionar" }
            return "\(ContactsPlural.contacts(selection.count)) \(selection.count == 1 ? "selecionado" : "selecionados") de \(loader.total ?? loader.items.count)"
        }
        return ContactsPlural.contacts(loader.total ?? loader.items.count)
    }

    // MARK: Barra

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) { Group {
            if editMode.isEditing {
                Button("OK") { editMode = .inactive; selection = [] }
                    .accessibilityIdentifier("contacts.selecaoFim")
            } else {
                // Só ícones: no iOS 26, os dois viram a cápsula de vidro do Astrea.
                Button { showFilters = true } label: {
                    Image(systemName: OrvyaIcon.filter)
                }
                .accessibilityLabel("Filtros")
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
                        Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                            .accessibilityIdentifier("contacts.selecionar")
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Adicionar")
                .accessibilityIdentifier("contacts.menu")
            }
        }.orvyaHeaderTint() }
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
                    Button(role: .destructive) { confirmBatchDelete = true } label: { DestructiveLabel("Excluir selecionados", systemImage: OrvyaIcon.delete) }
                } label: {
                    Text(batchRunning ? "Processando…" : "Ações (\(selection.count))")
                }
                .disabled(selection.isEmpty || batchRunning || readOnly)
                .accessibilityIdentifier("contacts.acoesLote")
            }
        }
    }

    // MARK: Ações

    /// "Notificações" do menu da linha: abre o contato direto na aba Notificações, como o botão da lista do web
    /// (`/app/contacts/:id/notifications`). Fora de uma folha, abre o contato pela rota comum.
    private func openNotifications(_ c: Contact) {
        if router.sheet != nil || router.fullScreen != nil {
            router.sheetPath.append(ContactNotificationsRoute(id: c.id))
        } else {
            router.push(.contact(id: c.id))
        }
    }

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

/// Contato aberto direto na aba Notificações (empilhado na folha da lista).
private struct ContactNotificationsRoute: Hashable {
    let id: String
}

/// Linha da lista no padrão do Astrea: o nome em peso médio (com o selo de cliente) e, em cinza embaixo, o apelido, o
/// primeiro telefone e o primeiro e-mail; o sino azul quando o contato recebe notificações.
struct ContactListRow: View {
    let contact: Contact

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(contact.name)
                        .font(.orvya(.body, weight: .medium))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(2)
                    if contact.isClient { StatusBadge(text: "Cliente", tone: .info) }
                }
                if let nickname = contact.nickname, !nickname.isEmpty {
                    detail(nickname)
                }
                if let phone = contact.phones.first {
                    detail(phone.label)
                }
                if let email = contact.emails.first?.address, !email.isEmpty {
                    detail(email)
                }
            }
            Spacer(minLength: 0)
            if (contact.notificationsCount ?? 0) > 0 {
                Image(systemName: "bell.fill")
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.brandPrimary)
                    .padding(.top, 3)
                    .accessibilityLabel("Com notificação")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.orvya(.subheadline))
            .foregroundStyle(Color.graphite)
            .lineLimit(1)
    }
}

/// Linha que abre o contato sem a seta do sistema, como as do Astrea. Dentro da folha, empilha pelo link escondido atrás
/// da linha (a lista o aciona ao toque fora da seleção, como antes); na raiz de uma aba, abre em folha (`RouteLink`).
private struct ContactRowLink: View {
    let contact: Contact

    @Environment(\.routePresentation) private var presentation
    @Environment(\.editMode) private var editMode

    var body: some View {
        switch presentation {
        case .push, .pushView:
            ZStack(alignment: .leading) {
                // `RouteLink` empilha pelo valor ou, fora do caminho do roteador (`.pushView`), pelo destino.
                RouteLink(.contact(id: contact.id)) {
                    EmptyView()
                }
                .opacity(0)
                ContactListRow(contact: contact)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        case .sheet:
            if editMode?.wrappedValue.isEditing == true {
                // Na seleção em lote, o toque marca a linha: o botão que abre a folha sai da frente.
                ContactListRow(contact: contact)
            } else {
                RouteLink(.contact(id: contact.id)) {
                    ContactListRow(contact: contact)
                }
            }
        }
    }
}

/// Cartões do perfil no alto da lista (o filtro "Tipo" do web: Todos, Cliente e Contato).
private enum ContactsProfileCard: CaseIterable, Identifiable {
    case all, clients, contacts

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "Todos"
        case .clients: "Clientes"
        case .contacts: "Contatos"
        }
    }

    var systemImage: String {
        switch self {
        case .all: "person.2"
        case .clients: "person.crop.circle.badge.checkmark"
        case .contacts: "person.crop.circle"
        }
    }

    /// Final do identificador de teste (`contacts.perfil.<final>`).
    var identifier: String {
        switch self {
        case .all: "todos"
        case .clients: "clientes"
        case .contacts: "contatos"
        }
    }

    var filter: ContactFilters.ClientFilter {
        switch self {
        case .all: .all
        case .clients: .client
        case .contacts: .contact
        }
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
                Group {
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
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Filtros dos contatos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            // "Limpar" e "Aplicar filtros" fixos embaixo, lado a lado.
            .orvyaBottomBar {
                Button("Limpar") { draft = ContactFilters() }
                    .buttonStyle(.orvyaSecondary)
                    .accessibilityIdentifier("contacts.filtros.limpar")
                Button("Aplicar filtros") {
                    // A pesquisa fica na lista; a folha cuida só dos filtros que mostra.
                    var next = draft
                    next.q = filters.q
                    filters = next
                    dismiss()
                }
                .buttonStyle(.orvyaPrimary)
                .accessibilityIdentifier("contacts.filtros.aplicar")
            }
            .onAppear { draft = filters }
        }
        .presentationDetents([.medium, .large])
    }
}
