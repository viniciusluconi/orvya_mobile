import OrvyaKit
import SwiftUI

/// Filtros da lista de lançamentos (mês, conta, categoria, centro de custo, tipo e situação).
struct FinEntryListFilters: Equatable {
    var year: Int
    var month: Int
    var q = ""
    var accountId = ""
    var categoryId = ""
    var costCenterId = ""
    var direction = ""
    var status = ""

    var activeCount: Int { [accountId, categoryId, costCenterId, direction, status].filter { !$0.isEmpty }.count }

    var api: FinEntryFilters {
        let bounds = FinEntryFilters.month(year, month)
        return FinEntryFilters(q: q, from: bounds.from, to: bounds.to, accountIds: accountId.isEmpty ? [] : [accountId],
                               categoryIds: categoryId.isEmpty ? [] : [categoryId], costCenterIds: costCenterId.isEmpty ? [] : [costCenterId],
                               direction: direction.isEmpty ? nil : direction, status: status.isEmpty ? nil : status)
    }
}

/// O que o menu "Adicionar" abre.
enum FinAddKind: String, Identifiable {
    case income, expense, transfer, honorary, honorarySuccess, billingExpense
    var id: String { rawValue }
}

/// Lançamentos: saldo, totais do mês, filtros, busca, lista por cursor, baixa, exclusão e ações em lote.
struct FinEntriesSection: View {
    let lookups: FinLookups

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var filters: FinEntryListFilters
    @State private var list = FinCursorList<FinEntry, FinEntriesTotals>()
    @State private var hasAny: Bool?
    @State private var adding: FinAddKind?
    @State private var editing: FinEntry?
    @State private var settling: FinEntry?
    @State private var deleting: FinEntry?
    @State private var unsettling: FinEntry?
    @State private var charge: FinChargeResult?
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var selectingAll = false
    @State private var allRows: [FinEntry] = []
    @State private var bulkSettle = false
    @State private var bulkUnsettle = false
    @State private var bulkDelete = false
    @State private var bulkRunning = false

    init(lookups: FinLookups) {
        self.lookups = lookups
        let today = LocalDate(Date(), timeZone: .saoPaulo)
        _filters = State(initialValue: FinEntryListFilters(year: today.year, month: today.month))
    }

    private var access: FinAccess { session.finAccess }

    var body: some View {
        Group {
            if hasAny == false && list.items.isEmpty && filters.q.isEmpty && filters.activeCount == 0 && list.loadedOnce && list.error == nil {
                OrvyaUnavailableView {
                    Label("Organize o financeiro do escritório", systemImage: "banknote")
                } description: {
                    Text("Registre entradas, saídas e transferências e acompanhe o fluxo de caixa.")
                } actions: {
                    if access.canWrite { addMenu(selectable: false).buttonStyle(.borderedProminent) }
                }
            } else {
                listContent
            }
        }
        .orvyaSearch(text: $filters.q, prompt: "Buscar lançamentos")
        .toolbar { toolbar }
        .environment(\.editMode, $editMode)
        .task(id: filters) {
            if !filters.q.isEmpty { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard !Task.isCancelled else { return }
            await reload()
        }
        .refreshable {
            await lookups.load(session, force: true)
            await reload()
        }
        .sheet(item: $adding) { kind in addSheet(kind) }
        .sheet(item: $editing) { e in
            FinEntryFormView(direction: e.direction, editing: e, lookups: lookups) { _ in Task { await reload() } }
        }
        .sheet(item: $settling) { e in
            FinSettleSheet(title: e.isIn ? "Marcar como recebida" : "Marcar como paga", confirmLabel: e.isIn ? "Confirmar recebimento" : "Confirmar pagamento",
                           defaultAccountId: e.accountId, accounts: lookups.activeAccounts) { date, accountId in
                await settle(e, date: date, accountId: accountId)
            }
        }
        .sheet(isPresented: $bulkSettle) {
            FinSettleSheet(title: "Registrar baixas", confirmLabel: "Registrar baixas", defaultAccountId: nil, accounts: lookups.activeAccounts) { date, accountId in
                Task { await runBulk(.settle(date, accountId)) }
                return true
            }
        }
        .sheet(item: $charge) { FinChargeResultSheet(charge: $0) }
        .finEntryDeleteDialog($deleting) { e, scope in await remove(e, scope: scope) }
        .confirmationDialog("Desfazer baixa deste lançamento?", isPresented: Binding(get: { unsettling != nil }, set: { if !$0 { unsettling = nil } }), titleVisibility: .visible, presenting: unsettling) { e in
            Button("Desfazer baixa") { Task { await unsettle(e) } }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("O lançamento voltará a ficar em aberto. O saldo da conta será recalculado; esta ação não estorna um pagamento no provedor.")
        }
        // Como na baixa desfeita de um lançamento só (e nas faturas): confirma antes de reabrir os selecionados.
        .confirmationDialog("Desfazer as baixas dos lançamentos selecionados?", isPresented: $bulkUnsettle, titleVisibility: .visible) {
            Button("Desfazer baixas") { Task { await runBulk(.unsettle) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os lançamentos voltarão a ficar em aberto. O saldo das contas será recalculado; esta ação não estorna pagamentos no provedor.")
        }
        .confirmationDialog("Excluir os lançamentos selecionados?", isPresented: $bulkDelete, titleVisibility: .visible) {
            Button("Excluir lançamentos", role: .destructive) { Task { await runBulk(.delete) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Somente as ocorrências selecionadas serão excluídas. Em transferências, os dois lançamentos serão excluídos.")
        }
    }

    // MARK: - Lista

    private var listContent: some View {
        List(selection: $selection) {
            Group {
                // O mês (e os filtros ativos) numa seção e os indicadores, de fundo transparente, em outra: na mesma seção, a
                // última linha transparente deixava a cápsula do mês sem os cantos de baixo.
                Section {
                    // Setas com 44 pt de toque e sem recuo: o desenho da seta fica na margem do app.
                    FinMonthNav(year: $filters.year, month: $filters.month)
                        .listRowInsets(EdgeInsets())
                    if filters.activeCount > 0 { activeChips }
                }
                .selectionDisabled()
                Section {
                    kpis
                        .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                        .listRowBackground(Color.clear)
                }
                .selectionDisabled()

                // Estados sem o fundo de linha: soltos sobre a tela, como nas demais listas.
                if !list.loadedOnce && list.loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                } else if let error = list.error, list.items.isEmpty {
                    ErrorStateView(error: error) { await reload() }
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                } else if list.items.isEmpty {
                    EmptyStateView(title: "Nenhum lançamento encontrado", message: "Ajuste o mês ou a busca.", systemImage: "line.3.horizontal.decrease")
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                } else {
                    Section {
                        ForEach(list.items) { e in
                            NavigationLink {
                                FinEntryDetailView(entryId: e.id, lookups: lookups) { Task { await reload() } }
                            } label: {
                                FinEntryRow(entry: e, showAccount: lookups.accounts.count > 1 && filters.accountId.isEmpty)
                            }
                            .tag(e.id)
                            .accessibilityIdentifier("financial.lancamento")
                            .swipeActions(edge: .leading) {
                                if access.canWrite && !e.transfer {
                                    if e.settled {
                                        Button { unsettling = e } label: { Label("Desfazer baixa", systemImage: OrvyaIcon.reopen) }.tint(Color.statusWarning)
                                    } else {
                                        Button { settling = e } label: { Label(e.isIn ? "Recebida" : "Paga", systemImage: OrvyaIcon.complete) }.tint(Color.statusSuccess)
                                    }
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if access.canWrite {
                                    Button(role: .destructive) { askDelete(e) } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                    if !e.transfer {
                                        Button { editing = e } label: { Label("Editar", systemImage: OrvyaIcon.edit) }.tint(Color.brandPrimary)
                                    }
                                }
                            }
                            .contextMenu { rowMenu(e) }
                            .task { await list.loadMore(after: e) }
                        }
                        if list.loadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
                    } header: {
                        Text("\(list.total ?? list.items.count) \((list.total ?? list.items.count) == 1 ? "lançamento" : "lançamentos")")
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("financial.lista")
        .safeAreaInset(edge: .bottom) { if editMode.isEditing { bulkBar } }
    }

    @ViewBuilder
    private func rowMenu(_ e: FinEntry) -> some View {
        if let c = e.charge { Button { charge = c } label: { Label("Ver cobrança", systemImage: "qrcode") } }
        if access.canWrite {
            if !e.transfer {
                if e.settled {
                    Button { unsettling = e } label: { Label("Desfazer baixa", systemImage: OrvyaIcon.reopen) }
                } else {
                    Button { settling = e } label: { Label(e.isIn ? "Marcar como recebida" : "Marcar como paga", systemImage: OrvyaIcon.complete) }
                }
                Button { editing = e } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
            }
            Button(role: .destructive) { askDelete(e) } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
        }
    }

    private var kpis: some View {
        let accounts = lookups.activeAccounts.filter { filters.accountId.isEmpty || $0.id == filters.accountId }
        let balance = accounts.reduce(Decimal(0)) { $0 + Decimal(finAPI: $1.balance) }
        let forecast = accounts.reduce(Decimal(0)) { $0 + Decimal(finAPI: $1.forecastBalance) }
        let t = list.meta
        return FinKpiGrid {
            FinKpi(label: "Saldo", value: BR.money(balance), hint: "\(BR.money(forecast)) previsto", tone: balance < 0 ? .danger : .info)
            FinKpi(label: "Realizado", value: BR.money(t?.settledBalance), hint: count(t?.settledCount), tone: FinFormat.isNegative(t?.settledBalance) ? .danger : .success)
            FinKpi(label: "A receber", value: BR.money(t?.inPending), hint: count(t?.inPendingCount), tone: .warning)
            FinKpi(label: "A pagar", value: BR.money(t?.outPending), hint: count(t?.outPendingCount), tone: .warning)
        }
        .accessibilityIdentifier("financial.totais")
    }

    private func count(_ n: Int?) -> String {
        let n = n ?? 0
        return "\(n) \(n == 1 ? "lançamento" : "lançamentos")"
    }

    private var activeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(lookups.account(filters.accountId)?.name, clear: { filters.accountId = "" })
                chip(lookups.category(filters.categoryId)?.name, clear: { filters.categoryId = "" })
                chip(lookups.costCenters.first { $0.id == filters.costCenterId }?.name, clear: { filters.costCenterId = "" })
                chip(filters.direction.isEmpty ? nil : (filters.direction == "IN" ? "Entradas" : "Saídas"), clear: { filters.direction = "" })
                chip(filters.status.isEmpty ? nil : FinEntryFiltersSheet.statuses.first { $0.value == filters.status }?.label, clear: { filters.status = "" })
            }
        }
    }

    @ViewBuilder
    private func chip(_ label: String?, clear: @escaping () -> Void) -> some View {
        if let label {
            Button(action: clear) {
                Label(label, systemImage: "xmark.circle.fill")
                    .font(.orvya(.caption))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 32)
                    .background(Color(.secondarySystemFill), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remover filtro \(label)")
        }
    }

    private var bulkBar: some View {
        let total = list.total ?? list.items.count
        let allSelected = !selection.isEmpty && selection.count >= total
        return HStack {
            Button(selectingAll ? "Carregando…" : allSelected ? "Limpar seleção" : "Selecionar todos (\(total))") {
                if allSelected {
                    selection = []
                    allRows = []
                } else {
                    Task { await selectAll() }
                }
            }
            .disabled(selectingAll || bulkRunning)
            Spacer()
            Menu {
                Button { bulkSettle = true } label: { Label("Registrar baixas", systemImage: OrvyaIcon.complete) }
                Button { bulkUnsettle = true } label: { Label("Desfazer baixas", systemImage: OrvyaIcon.reopen) }
                Button(role: .destructive) { bulkDelete = true } label: { DestructiveLabel("Excluir lançamentos", systemImage: OrvyaIcon.delete) }
            } label: {
                Label("Ações (\(selection.count))", systemImage: OrvyaIcon.more)
            }
            .disabled(selection.isEmpty || bulkRunning)
            .accessibilityIdentifier("financial.lote")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        // Barra opaca com a linha fina do web por cima (sem o material translúcido).
        .background(Color.orvyaCanvas)
        .overlay(alignment: .top) { OrvyaDivider() }
    }

    // MARK: - Barra

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) { Group {
            if editMode.isEditing {
                // A seleção termina pelo topo, como nas demais listas (antes, só pelo menu "Mais").
                Button("OK") {
                    editMode = .inactive
                    selection = []
                    allRows = []
                }
                .accessibilityIdentifier("financial.selecaoFim")
            } else {
                // Filtros saíram do Financeiro a pedido do dono do produto (30/11/2026); as etiquetas de filtros que chegam
                // por link continuam removíveis.
                if access.canWrite { addMenu(selectable: !list.items.isEmpty) }
            }
        }.orvyaHeaderTint() }
    }

    /// Menu "Adicionar" (o "+" do topo); com lançamentos na lista, traz também "Selecionar", como em Contatos. O menu
    /// "Mais" só com "Selecionar" saiu do topo.
    private func addMenu(selectable: Bool) -> some View {
        Menu {
            if access.honoraries && access.planBilling { Button("Honorário") { adding = .honorary } }
            Button("Outras Entradas") { adding = .income }
            Button("Saída") { adding = .expense }
            Button("Transferência") { adding = .transfer }
            if selectable {
                Divider()
                Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                    .accessibilityIdentifier("financial.selecionar")
            }
        } label: {
            Label("Adicionar", systemImage: "plus")
        }
        .accessibilityIdentifier("financial.novo")
    }

    @ViewBuilder
    private func addSheet(_ kind: FinAddKind) -> some View {
        switch kind {
        case .income: FinEntryFormView(direction: "IN", editing: nil, lookups: lookups) { _ in Task { await reload() } }
        case .expense: FinEntryFormView(direction: "OUT", editing: nil, lookups: lookups) { _ in Task { await reload() } }
        case .transfer: FinTransferFormView(lookups: lookups) { Task { await reload() } }
        case .honorary: FinHonoraryFormView(kind: "FIXED", editing: nil) { Task { await reload() } }
        case .honorarySuccess: FinHonoraryFormView(kind: "SUCCESS_PERCENTAGE", editing: nil) { Task { await reload() } }
        case .billingExpense: FinExpenseFormView(editing: nil) { Task { await reload() } }
        }
    }

    // MARK: - Ações

    private func reload() async {
        let svc = session.finService
        let f = filters.api
        list.fetch = { cursor in
            let p = try await svc.entries(f, cursor: cursor, limit: 50)
            return (p.page, p.totals)
        }
        if hasAny != true {
            // Recalcula enquanto o escritório não tem lançamentos: o primeiro pode ter sido criado em outro mês, e o
            // convite "Organize o financeiro" ficava na tela.
            hasAny = ((try? await svc.entries(limit: 1))?.total ?? 1) > 0
        }
        selection = []
        allRows = []
        await list.reload()
    }

    private func askDelete(_ e: FinEntry) {
        if e.billId != nil {
            toasts.error("Este lançamento foi gerado por uma fatura. Cancele a fatura em Faturas.")
            return
        }
        deleting = e
    }

    private func settle(_ e: FinEntry, date: LocalDate, accountId: String?) async -> Bool {
        do {
            let updated = try await session.finService.settleEntry(e.id, date: date, accountId: accountId)
            list.replace(updated)
            toasts.success("Baixa registrada.")
            await lookups.reloadAccounts(session)
            await list.reload()
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    private func unsettle(_ e: FinEntry) async {
        do {
            let updated = try await session.finService.unsettleEntry(e.id)
            list.replace(updated)
            toasts.success("Baixa desfeita.")
            await lookups.reloadAccounts(session)
            await list.reload()
        } catch {
            toasts.error(error)
        }
    }

    private func remove(_ e: FinEntry, scope: String) async {
        do {
            try await session.finService.deleteEntry(e.id, scope: scope)
            list.remove(e.id)
            toasts.success("O lançamento foi excluído.")
            await lookups.reloadAccounts(session)
            await list.reload()
        } catch {
            toasts.error(error)
        }
    }

    private func selectAll() async {
        selectingAll = true
        defer { selectingAll = false }
        do {
            allRows = try await session.finService.allEntries(filters.api)
            selection = Set(allRows.map(\.id))
        } catch {
            toasts.error(error)
        }
    }

    private enum Bulk { case settle(LocalDate, String?), unsettle, delete }

    private func runBulk(_ action: Bulk) async {
        let known = Dictionary((allRows + list.items).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var rows = selection.compactMap { known[$0] }
        switch action {
        case .settle: rows = rows.filter { $0.status != "settled" && $0.billId == nil && !$0.transfer }
        case .unsettle: rows = rows.filter { $0.status == "settled" && $0.billId == nil && !$0.transfer }
        case .delete:
            rows = rows.filter { $0.billId == nil }
            var seen = Set<String>()
            rows = rows.filter { seen.insert($0.transferId ?? $0.id).inserted }
        }
        guard !rows.isEmpty else {
            toasts.error("Nenhum dos lançamentos selecionados aceita esta ação.")
            return
        }
        bulkRunning = true
        defer { bulkRunning = false }
        let svc = session.finService
        var ok = 0
        var failed: [String] = []
        var firstError: Error?
        for (i, e) in rows.enumerated() {
            toasts.info("Processando \(i + 1) de \(rows.count)…")
            do {
                switch action {
                case let .settle(date, accountId): _ = try await svc.settleEntry(e.id, date: date, accountId: accountId)
                case .unsettle: _ = try await svc.unsettleEntry(e.id)
                case .delete: try await svc.deleteEntry(e.id, scope: "this")
                }
                ok += 1
            } catch {
                failed.append(e.id)
                firstError = firstError ?? error
            }
        }
        if failed.isEmpty {
            toasts.success(ok == 1 ? "1 lançamento processado." : "\(ok) lançamentos processados.")
        } else {
            toasts.error("\(ok) de \(rows.count) processados. \((firstError as? APIError)?.userMessage ?? "")")
        }
        await lookups.reloadAccounts(session)
        await reload()
        selection = Set(failed)
        if failed.isEmpty { editMode = .inactive }
    }
}

/// Linha do lançamento: vencimento, descrição, contato, categoria, valor e situação.
struct FinEntryRow: View {
    let entry: FinEntry
    var showAccount = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if entry.transfer { Image(systemName: "arrow.left.arrow.right").font(.orvya(.caption)).accessibilityLabel("Transferência") }
                    if entry.recurrenceGroupId != nil { Image(systemName: "repeat").font(.orvya(.caption)).accessibilityLabel("Lançamento mensal") }
                    Text(entry.description).font(.orvya(.body, weight: .medium)).lineLimit(2)
                }
                Text(meta).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(2)
                HStack(spacing: 6) {
                    StatusBadge(text: entry.statusLabel, tone: .finEntry(entry.status))
                    if let cs = entry.chargeStatus { StatusBadge(text: "Boleto: \(FinChargeLabels.status(cs))", tone: .info) }
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text(FinFormat.signedMoney(entry.value, direction: entry.direction))
                    .font(.orvya(.body).monospacedDigit().weight(.semibold))
                    .foregroundStyle(entry.isIn ? Color.statusSuccess : Color.statusDanger)
                Text(BR.date(entry.dueDate)).font(.orvya(.caption)).foregroundStyle(.secondary)
                if entry.settled, let s = entry.settledAt, s != entry.dueDate {
                    Text("\(entry.isIn ? "Recebida" : "Paga") em \(BR.date(s))").font(.orvya(.caption2)).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var meta: String {
        var parts: [String] = []
        if let c = entry.counterpart?.name { parts.append(c) }
        parts.append(entry.transfer ? "Transferência" : (entry.category?.name ?? ""))
        if let b = entry.bill { parts.append("Fatura nº \(b.number)") }
        if let d = entry.documentNumber, !d.isEmpty { parts.append("Doc. \(d)") }
        if let cc = entry.costCenter?.name { parts.append(cc) }
        if showAccount, let a = entry.account?.name { parts.append(a) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Filtros dos lançamentos num sheet (aplicados juntos, como o botão único do web).
struct FinEntryFiltersSheet: View {
    @Binding var filters: FinEntryListFilters
    let lookups: FinLookups
    @Environment(\.dismiss) private var dismiss
    @State private var draft = FinEntryListFilters(year: 2000, month: 1)

    static let statuses: [FinOption] = [FinOption("", "Todas as situações"), FinOption("pending", "A receber / a pagar"), FinOption("overdue", "Vencidas"), FinOption("settled", "Recebidas / pagas")]

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Picker("Conta", selection: $draft.accountId) {
                        Text("Todas as contas").tag("")
                        ForEach(lookups.accounts) { Text($0.name).tag($0.id) }
                    }
                    Picker("Categoria", selection: $draft.categoryId) {
                        Text("Todas as categorias").tag("")
                        ForEach(lookups.categories?.items ?? []) { c in
                            Text(c.name).tag(c.id)
                            ForEach(c.children ?? []) { k in Text("\(c.name) › \(k.name)").tag(k.id) }
                        }
                    }
                    Picker("Centro de custo", selection: $draft.costCenterId) {
                        Text("Todos os centros de custo").tag("")
                        ForEach(lookups.costCenters) { Text($0.name).tag($0.id) }
                    }
                    Picker("Tipo", selection: $draft.direction) {
                        Text("Entradas e saídas").tag("")
                        Text("Entradas").tag("IN")
                        Text("Saídas").tag("OUT")
                    }
                    Picker("Situação", selection: $draft.status) {
                        ForEach(Self.statuses) { Text($0.label).tag($0.value) }
                    }
                    if draft.activeCount > 0 {
                        Button("Limpar filtros", role: .destructive) {
                            draft.accountId = ""
                            draft.categoryId = ""
                            draft.costCenterId = ""
                            draft.direction = ""
                            draft.status = ""
                        }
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

/// Baixa (data + conta), como `SettleDialog` do web.
struct FinSettleSheet: View {
    let title: String
    var confirmLabel = "Confirmar"
    let defaultAccountId: String?
    let accounts: [FinAccount]
    let onConfirm: (LocalDate, String?) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @State private var date = LocalDate.today
    @State private var accountId = ""
    @State private var running = false

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    DatePicker("Data", selection: $date.finDate, displayedComponents: .date)
                        .accessibilityIdentifier("financial.baixa.data")
                    Picker("Conta", selection: $accountId) {
                        Text("Manter a conta do lançamento").tag("")
                        ForEach(accounts) { Text($0.name).tag($0.id) }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(running) }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(confirmLabel, isLoading: running, identifier: "financial.baixa.confirmar") {
                running = true
                Task {
                    let ok = await onConfirm(date, accountId.isEmpty ? nil : accountId)
                    running = false
                    if ok { dismiss() }
                }
            }
            .onAppear {
                date = session.finAccess.today
                accountId = defaultAccountId ?? ""
            }
        }
        // Também em tela cheia: com o texto grande do sistema, a metade da tela cortava a conta.
        .presentationDetents([.medium, .large])
    }
}

extension View {
    /// Exclusão de lançamento: confirmação simples ou escolha do escopo na série mensal (`DeleteScopeDialog`).
    func finEntryDeleteDialog(_ entry: Binding<FinEntry?>, perform: @escaping (FinEntry, String) async -> Void) -> some View {
        let e = entry.wrappedValue
        let series = e?.isRecurringSeries == true
        let title = series ? "Excluir lançamento recorrente" : (e?.transfer == true ? "Deseja excluir esta transferência?" : "Deseja excluir este lançamento?")
        return confirmationDialog(title, isPresented: Binding(get: { entry.wrappedValue != nil }, set: { if !$0 { entry.wrappedValue = nil } }),
                                  titleVisibility: .visible, presenting: e) { item in
            if series {
                Button("Somente este lançamento", role: .destructive) { Task { await perform(item, "this") } }
                Button("Este e os próximos em aberto (encerra a série)", role: .destructive) { Task { await perform(item, "following") } }
            } else {
                Button("Excluir", role: .destructive) { Task { await perform(item, "this") } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { item in
            if series {
                Text("Este lançamento faz parte de uma série mensal. O que deseja excluir?")
            } else if item.transfer {
                Text("Os dois lançamentos da transferência (saída e entrada) serão excluídos.")
            } else {
                Text(item.description)
            }
        }
    }
}
