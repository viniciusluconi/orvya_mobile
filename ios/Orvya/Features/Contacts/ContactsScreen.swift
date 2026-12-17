import OrvyaKit
import SwiftUI

/// Raiz da seção "Contatos" (web: `modules/contacts/ContactsListPage`): pesquisa, perfil (todos, clientes, contatos),
/// filtros de notificação, lista com avatar, documento, telefone e e-mail, seleção em lote (definir perfil, mesclar e
/// excluir), importar e exportar planilha.
struct ContactsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var store: ContactsListStore?

    var body: some View {
        Group {
            if let store {
                ContactsListContent(store: store)
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .task {
            if store == nil { store = ContactsListStore(client: session.client) }
        }
    }
}

// MARK: - Estado

@MainActor
@Observable
private final class ContactsListStore {
    var filters = ContactFilters()
    private(set) var totalAll: Int?
    let service: ContactsService
    @ObservationIgnored private(set) var loader: PagedLoader<Contact>!

    init(client: APIClient) {
        let service = ContactsService(client: client)
        self.service = service
        loader = PagedLoader { [weak self] cursor in
            guard let self else { throw APIError.cancelled }
            let page = try await service.list(self.filters, cursor: cursor, limit: 50)
            self.totalAll = page.totalAll
            return page.page
        }
    }
}

/// Perfil do contato no alto da lista (o filtro "Tipo" do web).
private enum ContactsProfileFilter: CaseIterable {
    case all, clients, contacts

    var title: String {
        switch self {
        case .all: "Todos"
        case .clients: "Clientes"
        case .contacts: "Contatos"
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

/// Ids enviados à mesclagem.
private struct ContactsMergeRequest: Identifiable {
    let id = UUID()
    let ids: [String]
}

// MARK: - Lista

private struct ContactsListContent: View {
    @Bindable var store: ContactsListStore

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router

    @State private var query = ""
    @State private var selecting = false
    @State private var selected = Set<String>()
    @State private var showFilters = false
    @State private var showCreate = false
    @State private var showImport = false
    @State private var editing: Contact?
    @State private var deleting: Contact?
    @State private var mergeRequest: ContactsMergeRequest?
    @State private var confirmBatchDelete = false
    @State private var batchRunning = false
    @State private var selectingAll = false
    @State private var previewer = FilePreviewer()

    private var loader: PagedLoader<Contact> { store.loader }
    private var readOnly: Bool { session.me?.isReadOnly ?? true }
    private var feedVersion: Int { ChangeFeed.shared.version(for: .contacts) }

    var body: some View {
        content
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) {
                if selecting { batchBar }
            }
            .task(id: store.filters) {
                if loader.loadedOnce { try? await Task.sleep(nanoseconds: 350_000_000) }
                guard !Task.isCancelled else { return }
                selected = []
                await loader.reload()
            }
            .onChange(of: query) { _, value in store.filters.q = value }
            .onChange(of: feedVersion) { _, _ in Task { await loader.reload() } }
            .sheet(isPresented: $showFilters) { ContactsFiltersSheet(filters: $store.filters) }
            .sheet(isPresented: $showCreate) { ContactFormScreen(contactId: nil) }
            .sheet(item: $editing) { c in ContactFormScreen(contactId: c.id) }
            .sheet(isPresented: $showImport, onDismiss: { Task { await loader.reload() } }) { ContactsUI.ImportSheet() }
            .sheet(item: $mergeRequest) { request in
                ContactsUI.MergeSheet(ids: request.ids) { keptId in
                    selected = []
                    selecting = false
                    Task { await loader.reload() }
                    router.push(.contact(id: keptId))
                }
            }
            .confirmationDialog("Excluir contato", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { c in
                Button("Excluir", role: .destructive) { Task { await delete(c) } }
                Button("Cancelar", role: .cancel) {}
            } message: { c in
                Text("Confirma a exclusão do contato \(c.name)? Contatos vinculados a processos ativos não podem ser excluídos.")
            }
            .confirmationDialog("Excluir \(ContactsUI.contactsCount(selected.count))?", isPresented: $confirmBatchDelete, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) { Task { await runBatch(.delete) } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Contatos vinculados a processos ativos não serão excluídos e continuarão selecionados.")
            }
            .filePreview(previewer)
    }

    // MARK: Conteúdo

    @ViewBuilder
    private var content: some View {
        if loader.loadedOnce, loader.items.isEmpty, loader.error == nil, !store.filters.isFiltering, (store.totalAll ?? 0) == 0 {
            emptyOffice
        } else {
            list
        }
    }

    private var emptyOffice: some View {
        ScrollView {
            VStack(spacing: OSpace.md) {
                OEmptyState(icon: .users, title: "Organize seus clientes e contatos",
                            message: "Cadastre clientes, partes contrárias e parceiros.")
                    .frame(minHeight: 280)
                if !readOnly {
                    OButton("Adicionar contato", icon: .plus) { showCreate = true }
                        .accessibilityIdentifier("contacts.empty.add")
                    OButton("Importar planilha", icon: .fileUpload, variant: .outline) { showImport = true }
                        .accessibilityIdentifier("contacts.empty.import")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, OSpace.xxxl)
        }
        .refreshable { await loader.reload() }
    }

    private var list: some View {
        List {
            Section {
                // Busca e filtros na largura toda, sobre o fundo cinza (fora dos cartões).
                header
                    .padding(.horizontal, -OSpace.page)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            rows
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OSpace.md)
        .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .environment(\.defaultMinListRowHeight, 1)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await loader.reload() }
        .accessibilityIdentifier("contacts.list")
    }

    @ViewBuilder
    private var rows: some View {
        if !loader.loadedOnce && loader.isLoading {
            Section {
                OSkeletonList()
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.oSurface)
            }
        } else if let error = loader.error, loader.items.isEmpty {
            OErrorState(error: error) { await loader.reload() }
                .frame(minHeight: 320)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else if loader.items.isEmpty {
            OEmptyState(icon: .search, title: "Nenhum contato encontrado", message: "Tente outra pesquisa ou limpe os filtros.")
                .frame(minHeight: 320)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else {
            // Linhas num cartão branco arredondado, com divisórias finas.
            Section {
                ForEach(loader.items) { c in
                    row(c)
                        .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
                        .listRowSeparatorTint(Color.oBorderSubtle)
                        .listRowBackground(selected.contains(c.id) ? Color.oPrimarySoft : Color.oSurface)
                        .task { await loader.loadMoreIfNeeded(current: c) }
                }
            }
            footer
        }
    }

    @ViewBuilder
    private var footer: some View {
        if loader.isLoadingMore {
            HStack { Spacer(); ProgressView(); Spacer() }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else if loader.hasMore, loader.loadMoreError != nil {
            VStack(spacing: 6) {
                Text("Não foi possível carregar mais contatos.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                OButton("Tentar novamente", variant: .ghost, size: .small) { Task { await loader.loadMore() } }
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private func row(_ c: Contact) -> some View {
        if selecting {
            Button { toggle(c.id) } label: {
                ContactsListRow(contact: c, selection: selected.contains(c.id))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("contacts.row.\(c.id)")
            .accessibilityAddTraits(selected.contains(c.id) ? .isSelected : [])
        } else {
            NavigationLink(value: AppRoute.contact(id: c.id)) {
                ContactsListRow(contact: c, selection: nil)
            }
            .accessibilityIdentifier("contacts.row.\(c.id)")
            .swipeActions(edge: .trailing) {
                if !readOnly, c.canDelete == true {
                    Button(role: .destructive) { deleting = c } label: { Label("Excluir", icon: .trashAlt) }
                }
                if !readOnly, c.canEdit == true {
                    Button { editing = c } label: { Label("Editar", icon: .edit) }
                        .tint(Color.oPrimary)
                }
            }
            .contextMenu { rowMenu(c) }
        }
    }

    @ViewBuilder
    private func rowMenu(_ c: Contact) -> some View {
        if let phone = c.phones.first {
            if let url = ContactsUI.telURL(phone.number) {
                Link(destination: url) { Label("Ligar", icon: .phone) }
            }
            if let url = ContactsUI.whatsappURL(phone.number) {
                Link(destination: url) { Label("WhatsApp", icon: .whatsapp) }
            }
        }
        if let email = c.emails.first?.address.nilIfBlank, let url = URL(string: "mailto:\(email)") {
            Link(destination: url) { Label("Enviar e-mail", icon: .envelope) }
        }
        if !readOnly, c.canEdit == true {
            Button { editing = c } label: { Label("Editar", icon: .edit) }
        }
        if !readOnly, c.canDelete == true {
            Button(role: .destructive) { deleting = c } label: { Label("Excluir", icon: .trashAlt) }
        }
    }

    // MARK: Cabeçalho

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            OSearchField(text: $query, placeholder: "Buscar contatos", identifier: "contacts.search")
                .padding(.horizontal, OSpace.page)
                .padding(.top, OSpace.sm)
            chipsRow
            if store.filters.isFiltering || selecting {
                countLine
            }
        }
        .padding(.bottom, OSpace.xs)
    }

    /// Perfil (Todos, Clientes, Contatos) e a ficha "Filtros" com a seta, que abre o painel de filtros.
    private var chipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                ForEach(ContactsProfileFilter.allCases, id: \.self) { profile in
                    OChip(title: profile.title, isSelected: profile == currentProfile) {
                        store.filters.isClient = profile.filter
                    }
                }
                OChip(title: "Filtros", icon: .filter, isSelected: hasPanelFilters, showsChevron: true) { showFilters = true }
                    .accessibilityLabel("Filtros dos contatos")
                    .accessibilityIdentifier("contacts.filters")
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
    }

    private var countLine: some View {
        HStack {
            Text(countText).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            Spacer()
            if store.filters.isFiltering, !selecting {
                OTextLink("Limpar filtros") {
                    query = ""
                    store.filters = ContactFilters()
                }
                .font(.oFootnoteMedium)
                .accessibilityIdentifier("contacts.clearFilters")
            }
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.xs)
    }

    private var currentProfile: ContactsProfileFilter {
        ContactsProfileFilter.allCases.first { $0.filter == store.filters.isClient } ?? .all
    }

    private var hasPanelFilters: Bool { store.filters.notifications != .all || !store.filters.notificationType.isEmpty }

    private var countText: String {
        let total = loader.total ?? loader.items.count
        if selecting {
            if selected.isEmpty { return "Toque nos contatos para selecionar" }
            return "\(ContactsUI.contactsCount(selected.count)) \(selected.count == 1 ? "selecionado" : "selecionados") de \(total)"
        }
        return ContactsUI.contactsCount(total)
    }

    // MARK: Barra

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if selecting {
                    Button { endSelection() } label: { Label("Concluir seleção", icon: .check) }
                } else {
                    if !readOnly {
                        Button { showCreate = true } label: { Label("Adicionar contato", icon: .userPlus) }
                            .accessibilityIdentifier("contacts.menu.add")
                        Button { showImport = true } label: { Label("Importar planilha", icon: .fileUpload) }
                            .accessibilityIdentifier("contacts.menu.import")
                    }
                    Button { export() } label: { Label("Exportar planilha", icon: .fileExcel) }
                        .accessibilityIdentifier("contacts.menu.export")
                    Button { showFilters = true } label: { Label("Filtros", icon: .filter) }
                    if !readOnly, !loader.items.isEmpty {
                        Divider()
                        Button { selecting = true } label: { Label("Selecionar", icon: .checkSquare) }
                            .accessibilityIdentifier("contacts.menu.select")
                    }
                }
            } label: {
                IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .accessibilityLabel("Mais ações dos contatos")
            .accessibilityIdentifier("contacts.menu")
        }
    }

    private var batchBar: some View {
        VStack(spacing: 0) {
            ODivider()
            HStack(spacing: OSpace.sm) {
                OButton(selectingAll ? "Selecionando…" : "Todos", variant: .ghost, size: .small) { Task { await selectAll() } }
                    .disabled(selectingAll || batchRunning)
                    .accessibilityIdentifier("contacts.batch.all")
                Spacer(minLength: 0)
                OButton("Concluir", variant: .cancel, size: .small) { endSelection() }
                    .accessibilityIdentifier("contacts.batch.done")
                Menu {
                    Button { Task { await runBatch(.setClient) } } label: { Label("Definir como clientes", icon: .userCheck) }
                    Button { Task { await runBatch(.setContact) } } label: { Label("Definir como contatos", icon: .user) }
                    Divider()
                    Button { mergeRequest = ContactsMergeRequest(ids: Array(selected)) } label: {
                        Label(mergeTitle, icon: .codeMerge)
                    }
                    .disabled(selected.count < 2 || selected.count > 10)
                    Divider()
                    Button(role: .destructive) { confirmBatchDelete = true } label: { Label("Excluir selecionados", icon: .trashAlt) }
                } label: {
                    Text(batchRunning ? "Processando…" : "Ações (\(selected.count))")
                        .oButtonText()
                        .foregroundStyle(Color.oOnPrimary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: OSize.controlSmall)
                        .background(Capsule().fill(Color.oPrimary))
                }
                .disabled(selected.isEmpty || batchRunning || readOnly)
                .opacity(selected.isEmpty || batchRunning ? 0.45 : 1)
                .accessibilityIdentifier("contacts.batch.actions")
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
        .background(Color.oSurface)
    }

    private var mergeTitle: String {
        if selected.count > 10 { return "Mesclar contatos (no máximo 10)" }
        if selected.count < 2 { return "Mesclar contatos (ao menos 2)" }
        return "Mesclar contatos"
    }

    // MARK: Ações

    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func endSelection() {
        selecting = false
        selected = []
    }

    private func export() {
        let service = store.service
        let filters = store.filters
        Task { await previewer.open({ try await service.export(filters) }, toasts: toasts) }
    }

    private func delete(_ c: Contact) async {
        deleting = nil
        do {
            try await store.service.delete(c.id)
            loader.remove(id: c.id)
            toasts.success("O contato foi excluído.")
            ChangeFeed.shared.bump(.contacts)
        } catch {
            toasts.error(error)
        }
    }

    private func selectAll() async {
        selectingAll = true
        defer { selectingAll = false }
        do {
            selected = Set(try await store.service.allIds(store.filters))
        } catch {
            toasts.error(error)
        }
    }

    private func runBatch(_ action: ContactBatchAction) async {
        guard !selected.isEmpty, !batchRunning else { return }
        batchRunning = true
        defer { batchRunning = false }
        let ids = Array(selected)
        do {
            let result = try await store.service.batchAll(ids: ids, action: action)
            selected = Set(result.failed.map(\.id))
            if selected.isEmpty { selecting = false }
            await loader.reload()
            showBatchResult(action, ok: result.updated.count, failed: result.failed.count, total: ids.count, detail: result.failed.first?.message)
        } catch {
            toasts.error(error)
        }
    }

    private func showBatchResult(_ action: ContactBatchAction, ok: Int, failed: Int, total: Int, detail: String?) {
        let isDelete = action == .delete
        let many = isDelete ? "excluídos" : "atualizados"
        let one = isDelete ? "excluído" : "atualizado"
        let verb = isDelete ? "excluído" : "alterado"
        let reason = detail.map { " \($0)" } ?? ""
        if failed == 0 {
            toasts.success("\(ok) \(ok == 1 ? "contato \(one)" : "contatos \(many)") com sucesso.")
        } else if ok > 0 {
            toasts.error("\(ok) de \(total) contatos \(many). \(failed) não \(failed == 1 ? "pôde ser \(verb)" : "puderam ser \(verb)s").\(reason)")
        } else {
            toasts.error((failed == 1 ? "O contato não foi \(verb)." : "Nenhum dos \(failed) contatos foi \(verb).") + reason)
        }
    }
}

// MARK: - Linha

/// Linha da lista: avatar com as iniciais, nome com o selo de cliente, apelido, documento e o primeiro telefone/e-mail.
/// `selection` não nulo mostra a marca de seleção à esquerda.
private struct ContactsListRow: View {
    let contact: Contact
    let selection: Bool?

    var body: some View {
        HStack(alignment: .center, spacing: OSpace.md) {
            if let selection {
                selectionMark(selection)
            }
            OAvatar(name: contact.name, size: 40)
                .overlay(alignment: .bottomTrailing) { kindBadge }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(contact.name).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                    if contact.isClient { OBadge("Cliente", tone: .primary) }
                }
                if let line = ContactsUI.join(contact.nickname, contact.documents.mainDocumentLabel.nilIfBlank) {
                    Text(line).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
                }
                if let line = ContactsUI.join(contact.phones.first?.number, contact.emails.first?.address) {
                    Text(line).font(.oFootnote).foregroundStyle(Color.oTextSubtle).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if (contact.notificationsCount ?? 0) > 0 {
                IconView(.bell, size: 16).foregroundStyle(Color.oTextMuted).accessibilityLabel("Com notificação")
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var kindBadge: some View {
        IconView(contact.isPerson ? .user : .building, size: 12)
            .foregroundStyle(Color.oTextMuted)
            .frame(width: 18, height: 18)
            .background(Circle().fill(Color.oSurface))
            .overlay(Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            .offset(x: 3, y: 3)
            .accessibilityLabel(contact.kindLabel)
    }

    private func selectionMark(_ on: Bool) -> some View {
        ZStack {
            Circle().fill(on ? Color.oPrimary : Color.clear)
            Circle().strokeBorder(on ? Color.oPrimary : Color.oBorder, lineWidth: 1.5)
            if on { IconView(.check, size: 12).foregroundStyle(Color.oOnPrimary) }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

// MARK: - Filtros

/// Filtros da lista (Tipo, Notificações, Tipo de notificação), aplicados juntos.
private struct ContactsFiltersSheet: View {
    @Binding var filters: ContactFilters
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ContactFilters()

    private static let clientOptions: [(ContactFilters.ClientFilter, String)] = [(.all, "Todos"), (.client, "Cliente"), (.contact, "Contato")]
    private static let notificationOptions: [(ContactFilters.NotificationFilter, String)] = [
        (.all, "Todos"), (.with, "Com notificação"), (.without, "Sem notificação"),
    ]

    private var typeOptions: [(String, String)] {
        [("", "Todas")] + ContactLabels.notificationTypes
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    OSelectField("Tipo", selection: $draft.isClient, options: Self.clientOptions)
                    OSelectField("Notificações", selection: $draft.notifications, options: Self.notificationOptions)
                    OSelectField("Tipo de notificação", selection: $draft.notificationType, options: typeOptions)
                }
                .padding(OSpace.page)
            }
            .oScreenBackground()
            .navigationTitle("Filtros dos contatos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: OSpace.sm) {
                    OButton("Limpar", variant: .secondary, fullWidth: true) { draft = ContactFilters() }
                        .accessibilityIdentifier("contacts.filters.clear")
                    OButton("Aplicar filtros", fullWidth: true) {
                        var next = draft
                        next.q = filters.q
                        filters = next
                        dismiss()
                    }
                    .accessibilityIdentifier("contacts.filters.apply")
                }
                .padding(OSpace.page)
                .background(Color.oCanvas)
            }
            .onAppear { draft = filters }
        }
        .presentationDetents([.medium, .large])
    }
}
