import OrvyaKit
import SwiftUI

@MainActor
@Observable
private final class ConsultationsListModel {
    var filters = ConsultationFilters()
    var clientFilter: SuggestOption?
    private(set) var grandTotal: Int?
    @ObservationIgnored private var service: ConsultationsService?
    @ObservationIgnored private(set) var loader: PagedLoader<Consultation>!

    init() {
        loader = PagedLoader { [weak self] cursor in
            guard let self, let service = self.service else { throw APIError.cancelled }
            let page = try await service.list(self.filters, cursor: cursor)
            self.grandTotal = page.grandTotal
            return page.page
        }
    }

    func configure(_ client: APIClient) {
        if service == nil { service = ConsultationsService(client: client) }
    }
}

/// Lista de atendimentos (`/app/consultations`): busca, situação, período, cliente e ações em lote.
struct ConsultationsListView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router

    @State private var model = ConsultationsListModel()
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var showFilters = false
    @State private var showForm = false
    @State private var confirmDelete = false
    @State private var batchRunning = false
    @State private var appeared = false

    private var loader: PagedLoader<Consultation> { model.loader }
    private var readOnly: Bool { session.contactsReadOnly }
    private var service: ConsultationsService { ConsultationsService(client: session.client) }

    var body: some View {
        content
            .navigationTitle("Atendimentos")
            .orvyaSearch(text: $model.filters.q, prompt: "Buscar atendimentos")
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
                ConsultationsFiltersSheet(filters: $model.filters, client: $model.clientFilter)
            }
            .sheet(isPresented: $showForm) {
                ConsultationFormSheet { saved in
                    Task { await loader.reload() }
                    router.push(.consultation(id: saved.id))
                }
            }
            .confirmationDialog("Excluir atendimentos?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) { Task { await runBatch(.delete) } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Os atendimentos selecionados que você pode excluir serão excluídos com os registros.")
            }
            .onAppear {
                if appeared, loader.loadedOnce { Task { await loader.reload() } }
                appeared = true
            }
    }

    @ViewBuilder
    private var content: some View {
        if !loader.loadedOnce && loader.isLoading {
            LoadingStateView()
        } else if let error = loader.error, loader.items.isEmpty {
            ErrorStateView(error: error) { await loader.reload() }
        } else if loader.loadedOnce, loader.items.isEmpty, !model.filters.isFiltering, (model.grandTotal ?? 0) == 0 {
            OrvyaUnavailableView {
                Label("Agilize e organize seus atendimentos", systemImage: "bubble.left.and.text.bubble.right")
            } description: {
                Text("Registre as conversas com clientes e vincule documentos e atividades.")
            } actions: {
                if !readOnly {
                    Button("Adicionar atendimento") { showForm = true }
                        .buttonStyle(.orvyaPrimary)
                        .frame(maxWidth: 280)
                }
            }
            .background(Color.orvyaCanvas)
        } else {
            List(selection: $selection) {
                Group {
                    Section {
                        HStack {
                            Text(editMode.isEditing && !selection.isEmpty
                                 ? "\(ContactsPlural.consultations(selection.count)) \(selection.count == 1 ? "selecionado" : "selecionados")"
                                 : "\(loader.total ?? loader.items.count) de \(model.grandTotal ?? 0) atendimentos")
                                .font(.orvya(.footnote)).foregroundStyle(.secondary)
                            Spacer()
                            if model.filters.isFiltering {
                                Button("Limpar filtros") {
                                    model.filters = ConsultationFilters()
                                    model.clientFilter = nil
                                }
                                .font(.orvya(.footnote))
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                    if loader.items.isEmpty {
                        EmptyStateView(title: "Nenhum atendimento encontrado", systemImage: "magnifyingglass").listRowSeparator(.hidden)
                    }
                    ForEach(loader.items) { c in
                        NavigationLink(value: AppRoute.consultation(id: c.id)) {
                            ConsultationRow(consultation: c, timeZone: session.me?.timeZone ?? .saoPaulo)
                        }
                        .tag(c.id)
                        .task { await loader.loadMoreIfNeeded(current: c) }
                        .swipeActions(edge: .trailing) {
                            if !readOnly, c.permissions.canEdit {
                                Button { Task { await toggle(c) } } label: {
                                    Label(c.isActive ? "Encerrar" : "Reabrir", systemImage: c.isActive ? OrvyaIcon.complete : OrvyaIcon.reopen)
                                }
                                .tint(c.isActive ? Color.graphite : Color.brandPrimary)
                            }
                        }
                        .contextMenu {
                            if !readOnly, c.permissions.canEdit {
                                Button { Task { await toggle(c) } } label: {
                                    Label(c.isActive ? "Encerrar" : "Reabrir", systemImage: c.isActive ? OrvyaIcon.complete : OrvyaIcon.reopen)
                                }
                            }
                        }
                    }
                    if loader.isLoadingMore {
                        HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .listStyle(.plain)
            // A pesquisa do cabeçalho abre o teclado; rolar os resultados o fecha.
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await loader.reload() }
            .accessibilityIdentifier("consultations.lista")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) { Group {
            if editMode.isEditing {
                Button("OK") { editMode = .inactive; selection = [] }
            } else {
                Button { showFilters = true } label: {
                    Label("Filtros", systemImage: OrvyaIcon.filter)
                }
                .accessibilityIdentifier("consultations.filtros")
                if !readOnly {
                    Menu {
                        Button { showForm = true } label: { Label("Adicionar atendimento", systemImage: "plus") }
                            .accessibilityIdentifier("consultations.novo")
                        if !loader.items.isEmpty {
                            Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                        }
                    } label: {
                        Label("Adicionar", systemImage: "plus")
                    }
                    .accessibilityIdentifier("consultations.menu")
                }
            }
        }.orvyaHeaderTint() }
        if editMode.isEditing {
            ToolbarItemGroup(placement: .bottomBar) {
                Spacer()
                Menu {
                    Button { Task { await runBatch(.close) } } label: { Label("Encerrar atendimentos", systemImage: OrvyaIcon.complete) }
                    Button { Task { await runBatch(.reopen) } } label: { Label("Reabrir atendimentos", systemImage: OrvyaIcon.reopen) }
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: { DestructiveLabel("Excluir atendimentos", systemImage: OrvyaIcon.delete) }
                } label: {
                    Text(batchRunning ? "Processando…" : "Ações (\(selection.count))")
                }
                .disabled(selection.isEmpty || batchRunning)
            }
        }
    }

    private enum BatchAction { case close, reopen, delete }

    private func toggle(_ c: Consultation) async {
        do {
            let updated = c.isActive ? try await service.close(c.id) : try await service.reopen(c.id)
            toasts.success(updated.isActive ? "O atendimento foi reaberto." : "O atendimento foi encerrado.")
            await loader.reload()
        } catch {
            toasts.error(error)
        }
    }

    /// O backend não tem lote para atendimentos: um pedido por item, só nos que a permissão e a situação permitem.
    private func runBatch(_ action: BatchAction) async {
        guard !batchRunning else { return }
        batchRunning = true
        defer { batchRunning = false }
        let svc = service
        let chosen = loader.items.filter { selection.contains($0.id) }
        let eligible = chosen.filter { c in
            switch action {
            case .close: c.permissions.canEdit && c.isActive
            case .reopen: c.permissions.canEdit && !c.isActive
            case .delete: c.permissions.canDelete
            }
        }
        var ok: [String] = []
        var failed: [String] = []
        var firstError: String?
        for c in eligible {
            do {
                switch action {
                case .close: _ = try await svc.close(c.id)
                case .reopen: _ = try await svc.reopen(c.id)
                case .delete: try await svc.delete(c.id)
                }
                ok.append(c.id)
            } catch {
                failed.append(c.id)
                if firstError == nil { firstError = (error as? APIError)?.userMessage }
            }
        }
        let skipped = chosen.count - eligible.count
        selection = Set(failed)
        if selection.isEmpty { editMode = .inactive }
        await loader.reload()
        let done: (one: String, many: String, verb: String) = switch action {
        case .close: (one: "encerrado", many: "encerrados", verb: "encerrado")
        case .reopen: (one: "reaberto", many: "reabertos", verb: "reaberto")
        case .delete: (one: "excluído", many: "excluídos", verb: "excluído")
        }
        ContactsBatchMessage.show(ok: ok.count, failed: failed.count + skipped, total: chosen.count, noun: ContactsPlural.consultations,
                                  done: done, detail: firstError ?? (skipped > 0 ? "Alguns não se aplicam à ação ou à sua permissão." : nil), toasts: toasts)
    }
}

/// Linha: assunto, situação e processo, clientes, último registro e responsável.
struct ConsultationRow: View {
    let consultation: Consultation
    let timeZone: TimeZone

    var body: some View {
        let c = consultation
        VStack(alignment: .leading, spacing: 4) {
            Text(c.subject).font(.orvya(.body, weight: .semibold)).lineLimit(2)
            Text([c.isActive ? "Ativo" : "Encerrado em \(BR.date(c.closedAt, timeZone: timeZone))", c.matter?.title].compactMap { $0 }.joined(separator: " · "))
                .font(.orvya(.caption))
                .foregroundStyle(c.isActive ? Color.statusSuccess : Color.secondary)
            if !c.clients.isEmpty {
                Label(c.clientNames, systemImage: "person").font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack {
                if let last = c.lastNoteAt { Text("Último registro \(BR.relative(last))") }
                Spacer()
                if let r = c.responsibleName { Text(r) }
            }
            .font(.orvya(.caption))
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ConsultationsFiltersSheet: View {
    @Binding var filters: ConsultationFilters
    @Binding var client: SuggestOption?
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ConsultationFilters()
    @State private var draftClient: SuggestOption?

    /// "De" depois de "Até": o "Aplicar filtros" fica desabilitado e o aviso explica por quê.
    private var invalidRange: Bool {
        if let f = draft.from, let t = draft.to { return f > t }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Picker("Situação", selection: $draft.status) {
                        Text("Ativos").tag(ConsultationFilters.Status.active)
                        Text("Encerrados").tag(ConsultationFilters.Status.closed)
                        Text("Todos").tag(ConsultationFilters.Status.all)
                    }
                    .pickerStyle(.segmented)
                    Section {
                        ContactsOptionalDateField(title: "De", date: $draft.from)
                        ContactsOptionalDateField(title: "Até", date: $draft.to)
                    } header: {
                        Text("Criados")
                    } footer: {
                        if invalidRange {
                            Text("A data inicial precisa ser anterior à final.").foregroundStyle(Color.statusDanger)
                        }
                    }
                    Section("Cliente") {
                        EntityPicker(title: "Cliente", type: .contact, selection: $draftClient, placeholder: "Todos os clientes")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Filtros dos atendimentos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            // "Limpar" e "Aplicar filtros" fixos embaixo, lado a lado.
            .orvyaBottomBar {
                Button("Limpar") {
                    draft = ConsultationFilters()
                    draftClient = nil
                }
                .buttonStyle(.orvyaSecondary)
                .accessibilityIdentifier("consultations.filtros.limpar")
                Button("Aplicar filtros") {
                    var next = draft
                    next.q = filters.q
                    next.clientId = draftClient?.id
                    filters = next
                    client = draftClient
                    dismiss()
                }
                .buttonStyle(.orvyaPrimary)
                .disabled(invalidRange)
                .accessibilityIdentifier("consultations.filtros.aplicar")
            }
            .onAppear {
                draft = filters
                draftClient = client
            }
        }
        .presentationDetents([.medium, .large])
    }
}
