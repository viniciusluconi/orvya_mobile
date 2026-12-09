import OrvyaKit
import SwiftUI

/// Item de revisão em lote (editar, nota fiscal, replicar carnê, vincular a lançamento), uma cobrança por vez.
struct FinChargeReview: Identifiable {
    enum Mode { case edit, invoice, replicate, link }
    let id = UUID()
    let mode: Mode
    let row: FinChargeRow
    let label: String
}

/// Filtros da listagem de cobranças.
struct FinChargeListFilters: Equatable {
    var status = ""
    var billingType = ""
    var period = FinChargePeriod.all
    var source = ""

    var activeCount: Int { [status, billingType, period == .all ? "" : "x", source].filter { !$0.isEmpty }.count }
}

/// Cobranças do escritório aos seus clientes: conta credenciada, situação (recebidas, confirmadas, aguardando, vencidas),
/// listagem paginada com busca, filtros, ordenação, ações por cobrança e em lote, emissão e exportação.
struct ChargesListView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var accounts = FinState<[FinAccount]>()
    @State private var accountId = ""
    @State private var provider: FinChargeProvider?
    @State private var summaryPeriod = FinChargePeriod.thisMonth
    @State private var summary = FinState<FinChargeSummary>()
    @State private var filters = FinChargeListFilters()
    @State private var q = ""
    @State private var sort = "created"
    @State private var ascending = false
    @State private var userSorted = false
    @State private var rows: [FinChargeRow] = []
    @State private var page = 1
    @State private var total = 0
    @State private var totalValue = "0"
    @State private var existing = 0
    @State private var hasMore = false
    @State private var loading = false
    @State private var loadingMore = false
    @State private var listError: Error?
    @State private var loadedOnce = false
    @State private var fresh = false
    @State private var sync: FinChargeSync?
    @State private var syncing = false
    @State private var creating = false
    @State private var template: FinChargeTemplate?
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var selectedRows: [String: FinChargeRow] = [:]
    @State private var selectingAll = false
    @State private var removing: [FinChargeRow] = []
    @State private var bulkAction: FinChargeBulkAction?
    @State private var reviewQueue: [FinChargeReview] = []
    @State private var review: FinChargeReview?
    @State private var previewer = FilePreviewer()
    @State private var files: FinFilesSheet?
    @State private var lookups = FinLookups()

    init() {}

    private var access: FinAccess { session.finAccess }
    private var credentialed: [FinAccount] { (accounts.value ?? []).filter(\.isChargeAccount) }
    private var account: FinAccount? { credentialed.first { $0.id == accountId } }
    private var efi: Bool { provider?.provider == "EFI" || account?.chargeProvider == "EFI" }
    private var caps: FinChargeCapabilities { provider?.capabilities ?? summary.value?.capabilities ?? .full }
    private var contactLinks: Bool { provider?.contactLinks == true }
    private var listKey: String { "\(accountId)|\(filters.status)|\(filters.billingType)|\(filters.period.rawValue)|\(filters.source)|\(q)|\(sort)|\(ascending)" }

    var body: some View {
        Group {
            if !access.financial {
                FinLockedView(title: "Acesso restrito", message: "Você não tem permissão para acessar as cobranças. Solicite ao administrador do escritório.")
            } else if let error = accounts.error, accounts.value == nil {
                ErrorStateView(error: error) { await loadAccounts() }
            } else if accounts.value == nil {
                LoadingStateView()
            } else if credentialed.isEmpty {
                OrvyaUnavailableView {
                    Label("Credencie uma conta para emitir cobranças", systemImage: "qrcode")
                } description: {
                    Text("Conecte uma conta financeira ao Asaas ou à Efí Bank.")
                } actions: {
                    NavigationLink { FinAccountsView(lookups: lookups) } label: { Text("Credenciar conta") }
                        .buttonStyle(.borderedProminent)
                        .disabled(access.readOnly)
                }
            } else {
                content
            }
        }
        .navigationTitle("Cobranças")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadAccounts() }
        .task(id: accountId) { await accountChanged() }
        .task(id: listKey) {
            guard !accountId.isEmpty else { return }
            if !q.isEmpty { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard !Task.isCancelled else { return }
            await reloadList()
        }
        .task(id: "\(accountId)|\(summaryPeriod.rawValue)") { await loadSummary() }
        .filePreview(previewer)
        .sheet(item: $files) { $0 }
        .sheet(isPresented: $creating, onDismiss: { template = nil }) {
            FinChargeFormView(accountId: accountId, provider: provider, template: template) { row, print in
                Task {
                    await reloadAll()
                    if print { await boletos([row]) }
                }
            }
        }
        .sheet(item: $bulkAction) { action in
            FinChargeActionSheet(accountId: accountId, rows: chosen, action: action) { failed in
                Task {
                    await reloadAll()
                    selection = Set(failed)
                    if failed.isEmpty { editMode = .inactive }
                }
            }
        }
        .sheet(item: $review, onDismiss: nextReview) { item in reviewSheet(item) }
        .confirmationDialog(removeTitle, isPresented: Binding(get: { !removing.isEmpty }, set: { if !$0 { removing = [] } }), titleVisibility: .visible) {
            Button(removing.count == 1 && removing[0].isCarnet ? "Cancelar carnê" : "Remover", role: .destructive) {
                let items = removing
                Task { await remove(items) }
            }
            Button("Voltar", role: .cancel) {}
        } message: {
            Text(removeMessage)
        }
    }

    // MARK: - Conteúdo

    private var content: some View {
        List(selection: $selection) {
            Group {
                Section {
                    if credentialed.count > 1 {
                        Picker("Conta de cobrança", selection: $accountId) {
                            ForEach(credentialed) { a in Text("\(a.name) · \(FinChargeLabels.provider(a.chargeProvider))").tag(a.id) }
                        }
                    }
                    if let env = account?.chargeEnvironment, env != "PRODUCTION" {
                        StatusBadge(text: "\(FinChargeLabels.environment(provider: account?.chargeProvider, env)) — cobranças sem valor real", tone: .warning)
                    }
                    Picker("Período da situação", selection: $summaryPeriod) {
                        ForEach(FinChargePeriod.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                .selectionDisabled()
                // Os indicadores, de fundo transparente, ficam numa seção própria: na mesma seção do período, a última linha
                // transparente deixava a cápsula sem os cantos de baixo.
                Section {
                    summaryGrid
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                    // O toque num indicador filtra a lista; sem os filtros no topo, a etiqueta mostra o filtro e o remove.
                    if filters.activeCount > 0 { filterChip }
                }
                .selectionDisabled()

                if !loadedOnce && loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                } else if let error = listError, rows.isEmpty {
                    ErrorStateView(error: error) { await reloadList() }
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                } else if rows.isEmpty {
                    Group {
                        if existing == 0 && q.isEmpty && filters.status.isEmpty && filters.billingType.isEmpty && filters.source.isEmpty {
                            OrvyaUnavailableView {
                                Label("Nenhuma cobrança emitida", systemImage: "qrcode")
                            } actions: {
                                if access.canWrite { Button("Adicionar cobrança") { creating = true }.buttonStyle(.borderedProminent) }
                            }
                        } else {
                            EmptyStateView(title: "Nenhuma cobrança encontrada", systemImage: "line.3.horizontal.decrease")
                        }
                    }
                    .listRowBackground(Color.clear)
                    .selectionDisabled()
                } else {
                    Section {
                        ForEach(rows) { r in
                            NavigationLink {
                                ChargeDetailView(accountId: accountId, row: r, provider: provider) { Task { await reloadAll() } }
                            } label: {
                                FinChargeRowView(row: r, efi: efi, contactLinks: contactLinks)
                            }
                            .tag(r.id)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if access.canWrite && r.isRemovable {
                                    Button(role: .destructive) { removing = [r] } label: { Label(r.isCarnet ? "Cancelar" : "Remover", systemImage: OrvyaIcon.delete) }
                                }
                                if r.isPrintable {
                                    Button { Task { await boletos([r]) } } label: { Label("Boleto", systemImage: "printer") }.tint(Color.brandPrimary)
                                }
                            }
                            .contextMenu { rowMenu(r) }
                            .task { if r.id == rows.last?.id { await loadMore() } }
                        }
                        if loadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
                    } header: {
                        Text("\(total) \(total == 1 ? "cobrança" : "cobranças") · \(BR.money(totalValue))")
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("financial.cobrancas.lista")
        .environment(\.editMode, $editMode)
        .orvyaSearch(text: $q, prompt: "Buscar cobranças")
        .refreshable {
            fresh = true
            await reloadAll()
        }
        .toolbar { toolbar }
        .orvyaBottomInset { if editMode.isEditing { bulkBar } }
    }

    private var summaryGrid: some View {
        FinKpiGrid {
            ForEach(FinChargeLabels.groups, id: \.self) { g in
                let s = summary.value?.groups[g]
                let count = s?.count ?? 0
                let share = s?.share.map { Int(($0 * 100).rounded()) }
                let hint = (count == 1 ? "1 cobrança" : "\(count) cobranças") + (share.map { " · \($0)%" } ?? "")
                FinKpi(label: FinChargeLabels.groupLabels[g] ?? g, value: summary.value == nil ? "…" : BR.money(s?.value), hint: hint,
                       tone: .finChargeGroup(g)) {
                    filters = FinChargeListFilters(status: g, period: summaryPeriod)
                }
                .disabled(count == 0)
            }
        }
        .accessibilityIdentifier("financial.cobrancas.resumo")
    }

    private var filterLabel: String {
        let parts = [FinChargeLabels.groupLabels[filters.status] ?? "", FinChargeLabels.billingTypes[filters.billingType] ?? "",
                     filters.period == .all ? "" : filters.period.label]
        let text = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        return text.isEmpty ? "Filtros" : text
    }

    private var filterChip: some View {
        let label = filterLabel
        return Button { filters = FinChargeListFilters() } label: {
            Label(label, systemImage: "xmark.circle.fill")
                .font(.orvya(.caption))
                .padding(.horizontal, 10)
                .frame(minHeight: 32)
                .background(Color(.secondarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .accessibilityLabel("Remover filtro \(label)")
    }

    @ViewBuilder
    private func rowMenu(_ r: FinChargeRow) -> some View {
        if let link = r.paymentLink, let url = URL(string: link) {
            Link(destination: url) { Label(r.isCarnet ? "Visualizar carnê" : "Abrir cobrança", systemImage: "safari") }
        }
        if r.isPrintable { Button { Task { await boletos([r]) } } label: { Label(r.isCarnet ? "Baixar PDF" : "Imprimir boleto", systemImage: "printer") } }
        if access.canWrite {
            if r.isCarnet {
                Button { replicate(r) } label: { Label("Replicar carnê", systemImage: OrvyaIcon.duplicate) }
            }
            if !efi && r.isEditable {
                Button { startReview(.edit, [r]) } label: { Label("Editar cobrança", systemImage: OrvyaIcon.edit) }
            }
            if !efi && caps.allowsInvoices {
                Button { startReview(.invoice, [r]) } label: { Label(r.invoice != nil ? "Nota fiscal" : "Emitir nota fiscal", systemImage: "doc.text") }
            }
            if efi && linkable(r) {
                Button { startReview(.link, [r]) } label: { Label("Vincular a lançamento", systemImage: "link") }
            }
            if r.isRemovable {
                Button(role: .destructive) { removing = [r] } label: { DestructiveLabel(r.isCarnet ? "Cancelar carnê" : "Remover cobrança", systemImage: OrvyaIcon.delete) }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) { Group {
            if editMode.isEditing {
                // A seleção termina pelo topo (antes, só reabrindo o menu "Mais").
                Button("OK") {
                    editMode = .inactive
                    selection = []
                    selectedRows = [:]
                }
                .accessibilityIdentifier("financial.cobrancas.selecaoFim")
            } else {
                moreMenu
                if access.canWrite {
                    Button { creating = true } label: { Label("Adicionar cobrança", systemImage: "plus") }
                        .accessibilityIdentifier("financial.novo")
                }
            }
        }.orvyaHeaderTint() }
    }

    /// Ordenação, sincronização, exportação e a seleção em lote (os filtros saíram em 30/11/2026, decisão do dono do produto).
    private var moreMenu: some View {
        Menu {
            Picker("Ordenar por", selection: $sort) {
                Text("Emissão").tag("created")
                Text("Vencimento").tag("dueDate")
                Text("Nome").tag("name")
                Text("Valor").tag("value")
                Text("Descrição").tag("description")
                Text("Forma de pagamento").tag("billingType")
            }
            Toggle("Ordem crescente", isOn: $ascending)
            Divider()
            if efi {
                Button { Task { await runSync() } } label: {
                    Label(syncing ? "Sincronizando…" : "Sincronizar com a Efí", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(syncing)
                if let at = sync?.syncedAt { Text("Sincronizado \(BR.relative(at))") } else if sync?.supported == true { Text("Ainda não sincronizado") }
            } else {
                Button { fresh = true; Task { await reloadAll() } } label: { Label("Atualizar com o provedor", systemImage: "arrow.clockwise") }
            }
            Button { Task { await export() } } label: { Label("Exportar CSV", systemImage: "square.and.arrow.down") }
            if access.canWrite && !rows.isEmpty {
                Divider()
                Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                    .accessibilityIdentifier("financial.cobrancas.selecionar")
            }
        } label: {
            Label("Mais", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("financial.cobrancas.mais")
    }

    private var bulkBar: some View {
        let allSelected = !selection.isEmpty && selection.count >= total
        return SelectionBottomBar {
            Button(selectingAll ? "Carregando…" : allSelected ? "Limpar seleção" : "Selecionar todas (\(total))") {
                if allSelected {
                    selection = []
                    selectedRows = [:]
                } else {
                    Task { await selectAll() }
                }
            }
            .disabled(selectingAll)
            Spacer()
            Menu {
                if !efi { Button { startReview(.edit, chosen.filter(\.isEditable)) } label: { Label("Editar cobranças", systemImage: OrvyaIcon.edit) } }
                Button { bulkAction = .dueDate } label: { Label("Alterar vencimentos", systemImage: OrvyaIcon.reschedule) }
                if !efi && caps.allowsInvoices { Button { startReview(.invoice, chosen) } label: { Label("Emitir ou consultar notas fiscais", systemImage: "doc.text") } }
                if efi {
                    Button { bulkAction = .settle } label: { Label("Marcar como pagas", systemImage: OrvyaIcon.complete) }
                    Button { bulkAction = .note } label: { Label("Adicionar anotação", systemImage: OrvyaIcon.addNote) }
                    Button { bulkAction = .email } label: { Label("Enviar por e-mail", systemImage: "envelope") }
                    Button { startReview(.replicate, chosen.filter(\.isCarnet)) } label: { Label("Replicar carnês", systemImage: OrvyaIcon.duplicate) }
                    Button { startReview(.link, chosen.filter(linkable)) } label: { Label("Vincular a lançamentos", systemImage: "link") }
                }
                Divider()
                Button { Task { await boletos(chosen) } } label: { Label("Baixar boletos", systemImage: "arrow.down.doc") }
                Button(role: .destructive) { removing = chosen.filter(\.isRemovable) } label: { DestructiveLabel("Remover cobranças", systemImage: OrvyaIcon.delete) }
            } label: {
                Label("Ações (\(selection.count))", systemImage: OrvyaIcon.more)
            }
            .disabled(selection.isEmpty)
            .accessibilityIdentifier("financial.cobrancas.lote")
        }
    }

    @ViewBuilder
    private func reviewSheet(_ item: FinChargeReview) -> some View {
        let stop = { reviewQueue = [] }
        switch item.mode {
        case .edit:
            FinChargeFormView(accountId: accountId, provider: provider, editing: item.row, reviewLabel: item.label, onStopReview: stop) { _, _ in
                selection.remove(item.row.id)
            }
        case .replicate:
            FinChargeFormView(accountId: accountId, provider: provider,
                              template: FinChargeTemplate(billingType: "CARNET", value: item.row.value, installmentCount: item.row.carnet?.parcels ?? 1, description: item.row.description),
                              reviewLabel: item.label, onStopReview: stop) { _, _ in selection.remove(item.row.id) }
        case .invoice:
            FinChargeInvoiceSheet(accountId: accountId, charge: item.row, reviewLabel: item.label, onStopReview: stop) { selection.remove(item.row.id) }
        case .link:
            FinLinkEntrySheet(accountId: accountId, charge: item.row, reviewLabel: item.label, onStopReview: stop) { selection.remove(item.row.id) }
        }
    }

    // MARK: - Regras

    private var billingTypes: [String] { FinChargeLabels.billingTypeOrder.filter { caps.types.contains($0) } }

    private var chosen: [FinChargeRow] {
        selection.compactMap { id in selectedRows[id] ?? rows.first { $0.id == id } }
    }

    private func linkable(_ r: FinChargeRow) -> Bool {
        r.source == "PROVIDER" && r.installment == nil && !r.isCarnet && (r.isRemovable || r.group == "RECEIVED" || r.group == "CONFIRMED")
    }

    private var removeTitle: String {
        if removing.count == 1 { return removing[0].isCarnet ? "Cancelar este carnê?" : "Remover esta cobrança?" }
        return "Remover \(removing.count) cobranças?"
    }

    private var removeMessage: String {
        guard let one = removing.first, removing.count == 1 else { return "As cobranças serão canceladas no provedor." }
        if one.isCarnet { return "\(one.customerName) — \(BR.money(one.value)). As parcelas em aberto do carnê serão canceladas no provedor; parcelas pagas não mudam." }
        return "\(one.customerName) — \(BR.money(one.value)) com vencimento em \(BR.date(one.due)). A cobrança será cancelada no provedor\(one.installmentNumber != nil ? " (somente esta parcela)" : "")\(one.origin != nil ? " e o lançamento de origem deixará de ter boleto" : "")."
    }

    private func replicate(_ r: FinChargeRow) {
        template = FinChargeTemplate(billingType: "CARNET", value: r.value, installmentCount: r.carnet?.parcels ?? 1, description: r.description)
        creating = true
    }

    private func startReview(_ mode: FinChargeReview.Mode, _ items: [FinChargeRow]) {
        guard !items.isEmpty else {
            toasts.error("Nenhuma das cobranças selecionadas aceita esta ação.")
            return
        }
        if items.count < selection.count && items.count > 1 {
            toasts.info("\(selection.count - items.count) cobrança(s) não aceita(m) esta ação e continuará(ão) selecionada(s).")
        }
        let queue = items.enumerated().map { FinChargeReview(mode: mode, row: $1, label: "\($0 + 1) de \(items.count) — \($1.customerName)") }
        reviewQueue = Array(queue.dropFirst())
        review = queue.first
    }

    private func nextReview() {
        if reviewQueue.isEmpty {
            Task { await reloadAll() }
            return
        }
        review = reviewQueue.removeFirst()
    }

    // MARK: - Dados

    private func loadAccounts() async {
        await accounts.load { try await session.finService.accounts() }
        if accountId.isEmpty || !credentialed.contains(where: { $0.id == accountId }) {
            accountId = (credentialed.first { $0.isDefault } ?? credentialed.first)?.id ?? ""
        }
        await lookups.load(session)
    }

    private func accountChanged() async {
        guard !accountId.isEmpty else { return }
        selection = []
        editMode = .inactive
        provider = try? await session.finCharges.provider(accountId: accountId)
        if provider?.listSorts?.contains("created") != true && !userSorted { sort = "dueDate" }
        if efi { sync = try? await session.finCharges.syncStatus(accountId: accountId) } else { sync = nil }
    }

    private func loadSummary() async {
        guard !accountId.isEmpty else { return }
        let r = summaryPeriod.range(today: access.today)
        let f = FinChargeFilters(from: r.from, to: r.to, fresh: fresh)
        let id = accountId
        await summary.load { try await session.finCharges.summary(accountId: id, filters: f) }
    }

    private var apiFilters: FinChargeFilters {
        let r = filters.period.range(today: access.today)
        return FinChargeFilters(from: r.from, to: r.to, status: filters.status.isEmpty ? nil : filters.status,
                                billingType: filters.billingType.isEmpty ? nil : filters.billingType,
                                source: efi && !filters.source.isEmpty ? filters.source : nil, q: q, sort: sort, ascending: ascending, fresh: fresh)
    }

    private func reloadList() async {
        loading = true
        defer { loading = false }
        let f = apiFilters
        fresh = false
        do {
            let p = try await session.finCharges.list(accountId: accountId, filters: f, page: 1, pageSize: 30)
            rows = p.items
            page = 1
            total = p.total
            totalValue = p.totalValue
            existing = p.existing
            hasMore = p.hasMore
            listError = nil
            loadedOnce = true
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            listError = error
            loadedOnce = true
        }
    }

    private func reloadAll() async {
        await loadSummary()
        await reloadList()
    }

    private func loadMore() async {
        guard hasMore, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        var f = apiFilters
        f.fresh = false
        if let p = try? await session.finCharges.list(accountId: accountId, filters: f, page: page + 1, pageSize: 30) {
            page += 1
            let known = Set(rows.map(\.id))
            rows += p.items.filter { !known.contains($0.id) }
            hasMore = p.hasMore
        } else {
            hasMore = false
        }
    }

    private func selectAll() async {
        selectingAll = true
        defer { selectingAll = false }
        do {
            var f = apiFilters
            f.fresh = false
            let all = try await session.finCharges.listAll(accountId: accountId, filters: f)
            selectedRows = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            selection = Set(all.map(\.id))
        } catch {
            toasts.error(error)
        }
    }

    // MARK: - Ações

    private func remove(_ items: [FinChargeRow]) async {
        let targets = items.filter(\.isRemovable)
        guard !targets.isEmpty else {
            toasts.error("Somente cobranças aguardando pagamento ou vencidas podem ser removidas.")
            return
        }
        var removed = 0
        var failed: [FinChargeBulkResult.Failure] = []
        do {
            if targets.count == 1 {
                try await session.finCharges.remove(targets[0].id, accountId: accountId)
                removed = 1
            } else {
                var start = 0
                while start < targets.count {
                    let batch = Array(targets[start..<min(start + 50, targets.count)]).map(\.id)
                    toasts.info("Removendo \(targets.count) cobranças… \(start) de \(targets.count)")
                    let r = try await session.finCharges.removeMany(accountId: accountId, ids: batch)
                    removed += r.removed
                    failed += r.failed
                    start += 50
                }
            }
        } catch {
            toasts.error(error)
            await reloadAll()
            return
        }
        if failed.isEmpty {
            toasts.success(removed == 1 ? "Cobrança removida." : "\(removed) cobranças removidas.")
        } else {
            toasts.error("\(removed) removida(s); \(failed.count) não puderam ser removidas. \(failed[0].message)")
        }
        selection = Set(failed.map(\.id))
        if failed.isEmpty { editMode = .inactive }
        await reloadAll()
    }

    private func boletos(_ items: [FinChargeRow]) async {
        let printable = items.filter(\.isPrintable)
        guard !printable.isEmpty else {
            toasts.error("Nenhuma das cobranças selecionadas possui boleto em aberto.")
            return
        }
        let ids = printable.map(\.id)
        if ids.count <= 50 {
            await previewer.open({ try await session.finCharges.boletos(accountId: accountId, ids: ids) }, toasts: toasts)
            return
        }
        var urls: [URL] = []
        var start = 0
        while start < ids.count {
            toasts.info("Baixando os boletos de \(ids.count) cobranças… \(start) de \(ids.count)")
            let chunk = Array(ids[start..<min(start + 50, ids.count)])
            do {
                let file = try await session.finCharges.boletos(accountId: accountId, ids: chunk)
                urls.append(try TemporaryFiles.write(file))
            } catch {
                toasts.error(error)
            }
            start += 50
        }
        if !urls.isEmpty { files = FinFilesSheet(title: "Boletos", urls: urls) }
    }

    private func runSync() async {
        syncing = true
        defer { syncing = false }
        do {
            let r = try await session.finCharges.sync(accountId: accountId)
            sync = r
            let w = r.written ?? 0
            toasts.success(w > 0 ? "Sincronizado: \(w) \(w == 1 ? "cobrança atualizada" : "cobranças atualizadas")." : "Sincronizado: nenhuma mudança na Efí.")
            await reloadAll()
        } catch {
            toasts.error(error)
        }
    }

    private func export() async {
        let f = apiFilters
        let id = accountId
        await previewer.open({ try await session.finCharges.exportCSV(accountId: id, filters: f) }, toasts: toasts)
    }
}

/// Linha da cobrança: cliente, situação, vencimento, forma de pagamento, valor e notas (origem, sem contato).
struct FinChargeRowView: View {
    let row: FinChargeRow
    let efi: Bool
    let contactLinks: Bool

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(row.customerName).font(.orvya(.body, weight: .medium)).lineLimit(1)
                if let d = row.description, !d.isEmpty { Text(d).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                Text(meta).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(2)
                HStack(spacing: 6) {
                    StatusBadge(text: row.stateLabel, tone: row.isCarnet ? .finCarnet(row.status ?? "") : .finChargeGroup(row.group))
                    if let inv = row.invoice { StatusBadge(text: "NFS-e: \(FinChargeLabels.invoiceStatuses[inv.status] ?? inv.status)", tone: .info) }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(BR.money(row.value)).font(.orvya(.body).monospacedDigit().weight(.semibold))
                Text(BR.date(row.due)).font(.orvya(.caption)).foregroundStyle(.secondary)
                if let c = row.carnet { Text("\(c.paid)/\(c.parcels) pagas").font(.orvya(.caption2)).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var meta: String {
        var parts = [row.typeLabel]
        if let o = row.origin { parts.append(o == "bill" ? "Gerada por fatura" : "Gerada por lançamento") } else if row.source == "PROVIDER" { parts.append("Emitida fora do Orvya") }
        if contactLinks && row.contactId == nil { parts.append("Sem contato vinculado") }
        if let created = row.created { parts.append("Emissão \(BR.date(created))") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Filtros das cobranças: situação, forma de pagamento, vencimento e (Efí) origem.
struct FinChargeFiltersSheet: View {
    @Binding var filters: FinChargeListFilters
    let billingTypes: [String]
    let sources: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var draft = FinChargeListFilters()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Picker("Situação", selection: $draft.status) {
                        Text("Todas as situações").tag("")
                        ForEach(FinChargeLabels.groups, id: \.self) { Text(FinChargeLabels.groupLabels[$0] ?? $0).tag($0) }
                        Text("Estornadas e outras").tag("OTHER")
                    }
                    Picker("Forma de pagamento", selection: $draft.billingType) {
                        Text("Todas as formas").tag("")
                        ForEach(billingTypes, id: \.self) { Text(FinChargeLabels.billingTypes[$0] ?? $0).tag($0) }
                    }
                    Picker("Vencimento", selection: $draft.period) {
                        ForEach(FinChargePeriod.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if sources {
                        Picker("Origem", selection: $draft.source) {
                            Text("Todas as origens").tag("")
                            Text("Emitida pelo Orvya").tag("ORVYA")
                            Text("Emitida fora do Orvya").tag("PROVIDER")
                        }
                    }
                    if draft.activeCount > 0 {
                        Button("Limpar filtros", role: .destructive) { draft = FinChargeListFilters() }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Filtros")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Aplicar filtros", identifier: "financial.aplicar") {
                filters = draft
                dismiss()
            }
            .onAppear { draft = filters }
        }
        .presentationDetents([.medium, .large])
    }
}
