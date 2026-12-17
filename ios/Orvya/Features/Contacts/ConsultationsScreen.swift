import OrvyaKit
import SwiftUI

/// Raiz da seção "Atendimentos" (web: `modules/consultations/ConsultationsListPage`): pesquisa, situação (ativos,
/// encerrados, todos), filtros de cliente e período de criação, e a lista com assunto, clientes, último registro e
/// responsável.
struct ConsultationsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var store: ConsultationsListStore?

    var body: some View {
        Group {
            if let store {
                ConsultationsListContent(store: store)
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .task {
            if store == nil { store = ConsultationsListStore(client: session.client) }
        }
    }
}

// MARK: - Estado

@MainActor
@Observable
private final class ConsultationsListStore {
    var filters = ConsultationFilters()
    /// Cliente escolhido no filtro (o id vai em `filters.clientId`; o nome só para mostrar).
    var client: PickedEntity?
    private(set) var grandTotal: Int?
    let service: ConsultationsService
    @ObservationIgnored private(set) var loader: PagedLoader<Consultation>!

    init(client: APIClient) {
        let service = ConsultationsService(client: client)
        self.service = service
        loader = PagedLoader { [weak self] cursor in
            guard let self else { throw APIError.cancelled }
            let page = try await service.list(self.filters, cursor: cursor, limit: 30)
            self.grandTotal = page.grandTotal
            return page.page
        }
    }
}

// MARK: - Lista

private struct ConsultationsListContent: View {
    @Bindable var store: ConsultationsListStore

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var query = ""
    @State private var showFilters = false
    @State private var showCreate = false
    @State private var editing: ConsultationsEditTarget?
    @State private var deleting: Consultation?

    private var loader: PagedLoader<Consultation> { store.loader }
    private var readOnly: Bool { session.me?.isReadOnly ?? true }
    private var feedVersion: Int { ChangeFeed.shared.version(for: .consultations) }
    private var timeZone: TimeZone { session.me?.timeZone ?? .current }

    private static let statusOptions: [(ConsultationFilters.Status, String)] = [(.active, "Ativos"), (.closed, "Encerrados"), (.all, "Todos")]

    var body: some View {
        content
            .toolbar { toolbar }
            .task(id: store.filters) {
                if loader.loadedOnce { try? await Task.sleep(nanoseconds: 350_000_000) }
                guard !Task.isCancelled else { return }
                await loader.reload()
            }
            .onChange(of: query) { _, value in store.filters.q = value }
            .onChange(of: feedVersion) { _, _ in Task { await loader.reload() } }
            .sheet(isPresented: $showFilters) { ConsultationsFiltersSheet(store: store) }
            .sheet(isPresented: $showCreate) { ConsultationFormScreen(consultationId: nil, contactId: nil, matterId: nil) }
            .sheet(item: $editing) { target in
                ConsultationFormScreen(consultationId: target.id, contactId: nil, matterId: nil)
            }
            .confirmationDialog("Excluir atendimento?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { c in
                Button("Excluir", role: .destructive) { Task { await delete(c) } }
                Button("Cancelar", role: .cancel) {}
            } message: { c in
                Text("O atendimento \"\(c.subject)\" e seus registros serão excluídos.")
            }
    }

    @ViewBuilder
    private var content: some View {
        if loader.loadedOnce, loader.items.isEmpty, loader.error == nil, !store.filters.isFiltering, (store.grandTotal ?? 0) == 0 {
            ScrollView {
                VStack(spacing: OSpace.md) {
                    OEmptyState(icon: .userSound, title: "Agilize e organize seus atendimentos",
                                message: "Registre as conversas com clientes e vincule documentos e atividades.")
                        .frame(minHeight: 300)
                    if !readOnly {
                        OButton("Adicionar atendimento", icon: .plus) { showCreate = true }
                            .accessibilityIdentifier("consultations.empty.add")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .refreshable { await loader.reload() }
        } else {
            OPagedList(loader, emptyIcon: .search, emptyTitle: "Nenhum atendimento encontrado",
                       emptyMessage: "Tente outra pesquisa ou mude os filtros.") {
                header
            } row: { c in
                row(c)
            }
            .scrollDismissesKeyboard(.immediately)
            .accessibilityIdentifier("consultations.list")
        }
    }

    private func row(_ c: Consultation) -> some View {
        NavigationLink(value: AppRoute.consultation(id: c.id)) {
            ConsultationsListRow(consultation: c, timeZone: timeZone)
        }
        .accessibilityIdentifier("consultations.row.\(c.id)")
        .swipeActions(edge: .trailing) {
            if !readOnly, c.permissions.canDelete {
                Button(role: .destructive) { deleting = c } label: { Label("Excluir", icon: .trashAlt) }
            }
            if !readOnly, c.permissions.canEdit {
                Button { editing = ConsultationsEditTarget(id: c.id) } label: { Label("Editar", icon: .edit) }
                    .tint(Color.oPrimary)
            }
        }
        .swipeActions(edge: .leading) {
            if !readOnly, c.permissions.canEdit {
                Button { Task { await toggleStatus(c) } } label: {
                    Label(c.isActive ? "Encerrar" : "Reabrir", icon: c.isActive ? .checkCircle : .undo)
                }
                .tint(c.isActive ? Color.oSuccess : Color.oWarning)
            }
        }
    }

    // MARK: Cabeçalho

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            OSearchField(text: $query, placeholder: "Pesquisar atendimentos", identifier: "consultations.search")
                .padding(.horizontal, OSpace.page)
                .padding(.top, OSpace.sm)
            chipsRow
            if store.filters.isFiltering {
                filterSummary
            }
        }
        .padding(.bottom, OSpace.xs)
    }

    /// Situação (Ativos, Encerrados, Todos) e a ficha "Filtros" com a seta, que abre o painel de filtros.
    private var chipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                ForEach(Array(Self.statusOptions.enumerated()), id: \.offset) { _, option in
                    OChip(title: option.1, isSelected: store.filters.status == option.0) { store.filters.status = option.0 }
                }
                OChip(title: "Filtros", icon: .filter, isSelected: hasPanelFilters, showsChevron: true) { showFilters = true }
                    .accessibilityLabel("Filtros dos atendimentos")
                    .accessibilityIdentifier("consultations.filters")
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
    }

    private var hasPanelFilters: Bool { store.filters.clientId != nil || store.filters.from != nil || store.filters.to != nil }

    private var filterSummary: some View {
        HStack(spacing: OSpace.sm) {
            Text(countText).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            if let client = store.client, store.filters.clientId != nil {
                OBadge(client.label, tone: .primary, icon: .user)
            }
            if let period = periodText {
                OBadge(period, tone: .neutral, icon: .calendar)
            }
            Spacer(minLength: 0)
            OTextLink("Limpar filtros") {
                query = ""
                store.client = nil
                store.filters = ConsultationFilters()
            }
            .font(.oFootnoteMedium)
            .accessibilityIdentifier("consultations.clearFilters")
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.xs)
    }

    private var countText: String {
        ContactsUI.consultationsCount(loader.total ?? loader.items.count)
    }

    private var periodText: String? {
        let from = store.filters.from.map { BR.date($0) }
        let to = store.filters.to.map { BR.date($0) }
        switch (from, to) {
        case let (f?, t?): return "\(f) a \(t)"
        case let (f?, nil): return "Desde \(f)"
        case let (nil, t?): return "Até \(t)"
        default: return nil
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if !readOnly {
                    Button { showCreate = true } label: { Label("Adicionar atendimento", icon: .plus) }
                        .accessibilityIdentifier("consultations.menu.add")
                }
                Button { showFilters = true } label: { Label("Filtros", icon: .filter) }
                if store.filters.isFiltering {
                    Button {
                        query = ""
                        store.client = nil
                        store.filters = ConsultationFilters()
                    } label: { Label("Limpar filtros", icon: .funnelX) }
                }
            } label: {
                IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .accessibilityLabel("Mais ações dos atendimentos")
            .accessibilityIdentifier("consultations.menu")
        }
    }

    // MARK: Ações

    private func toggleStatus(_ c: Consultation) async {
        do {
            let updated = c.isActive ? try await store.service.close(c.id) : try await store.service.reopen(c.id)
            toasts.success(updated.isActive ? "O atendimento foi reaberto." : "O atendimento foi encerrado.")
            ChangeFeed.shared.bump(.consultations)
        } catch {
            toasts.error(error)
        }
    }

    private func delete(_ c: Consultation) async {
        deleting = nil
        do {
            try await store.service.delete(c.id)
            loader.remove(id: c.id)
            toasts.success("O atendimento foi excluído.")
            ChangeFeed.shared.bump(.consultations)
        } catch {
            toasts.error(error)
        }
    }
}

/// Atendimento aberto na edição pela lista (folha por item).
private struct ConsultationsEditTarget: Identifiable {
    let id: String
}

// MARK: - Linha

private struct ConsultationsListRow: View {
    let consultation: Consultation
    let timeZone: TimeZone

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            IconTile(icon: .userSound, tone: consultation.isActive ? .primary : .neutral, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(consultation.subject).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                Text(statusLine).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
                if !consultation.clientNames.isEmpty {
                    HStack(spacing: 4) {
                        IconView(.user, size: 12)
                        Text(consultation.clientNames).lineLimit(1)
                    }
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oText)
                }
                if let detail = ContactsUI.join(consultation.lastNoteAt.map { "Último registro \(BR.relative($0))" }, consultation.responsibleName) {
                    Text(detail).font(.oFootnote).foregroundStyle(Color.oTextSubtle).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if !consultation.isActive {
                OBadge("Encerrado", tone: .neutral)
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var statusLine: String {
        let status = consultation.isActive ? "Ativo" : "Encerrado em \(BR.date(consultation.closedAt, timeZone: timeZone))"
        if let matter = consultation.matter { return "\(status) · \(matter.title)" }
        return status
    }
}

// MARK: - Filtros

/// Painel de filtros: situação, cliente e período de criação, aplicados juntos.
private struct ConsultationsFiltersSheet: View {
    @Bindable var store: ConsultationsListStore
    @Environment(\.dismiss) private var dismiss
    @State private var status: ConsultationFilters.Status = .active
    @State private var client: PickedEntity?
    @State private var from: LocalDate?
    @State private var to: LocalDate?

    private static let statusOptions: [(ConsultationFilters.Status, String)] = [(.active, "Ativos"), (.closed, "Encerrados"), (.all, "Todos")]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    OSelectField("Situação", selection: $status, options: Self.statusOptions)
                    OEntityField("Cliente", type: .contact, selection: $client, placeholder: "Todos os clientes",
                                 identifier: "consultations.filters.client")
                    OFormSection("Criados") {
                        HStack(alignment: .top, spacing: OSpace.md) {
                            ContactsUI.LocalDateField(label: "De", date: $from)
                            ContactsUI.LocalDateField(label: "Até", date: $to)
                        }
                    }
                }
                .padding(OSpace.page)
            }
            .oScreenBackground()
            .navigationTitle("Filtros dos atendimentos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: OSpace.sm) {
                    OButton("Limpar", variant: .secondary, fullWidth: true) {
                        status = .active
                        client = nil
                        from = nil
                        to = nil
                    }
                    OButton("Aplicar filtros", fullWidth: true) { apply() }
                        .accessibilityIdentifier("consultations.filters.apply")
                }
                .padding(OSpace.page)
                .background(Color.oCanvas)
            }
            .onAppear {
                status = store.filters.status
                client = store.client
                from = store.filters.from
                to = store.filters.to
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func apply() {
        var next = store.filters
        next.status = status
        next.clientId = client?.id
        next.from = from
        next.to = to
        store.client = client
        store.filters = next
        dismiss()
    }
}
