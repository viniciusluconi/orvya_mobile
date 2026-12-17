import OrvyaKit
import SwiftUI

// Financeiro › Lançamentos (EntriesTab do web): período por mês, filtros, totais, lista com baixa/estorno/exclusão.

@MainActor
@Observable
final class FinEntriesModel {
    let service: FinancialService
    var year: Int
    var month: Int
    var direction = ""
    var status = ""
    var accountId = ""
    var categoryId = ""
    var costCenterId = ""
    var query = ""
    private(set) var totals: FinEntriesTotals?
    private(set) var loader: PagedLoader<FinEntry>
    private(set) var appliedKey = ""

    init(client: APIClient, today: LocalDate) {
        service = FinancialService(client: client)
        year = today.year
        month = today.month
        loader = PagedLoader { _ in Page(items: [], nextCursor: nil, total: 0) }
        rebuild()
    }

    var filters: FinEntryFilters {
        let bounds = FinEntryFilters.month(year, month)
        return FinEntryFilters(q: query.nilIfBlank, from: bounds.from, to: bounds.to,
                               accountIds: accountId.isEmpty ? [] : [accountId],
                               categoryIds: categoryId.isEmpty ? [] : [categoryId],
                               costCenterIds: costCenterId.isEmpty ? [] : [costCenterId],
                               direction: direction.isEmpty ? nil : direction,
                               status: status.isEmpty ? nil : status)
    }

    var filterKey: String {
        "\(year)-\(month)|\(direction)|\(status)|\(accountId)|\(categoryId)|\(costCenterId)|\(query)"
    }

    var hasExtraFilters: Bool { !accountId.isEmpty || !categoryId.isEmpty || !costCenterId.isEmpty }

    func clearExtraFilters() {
        accountId = ""
        categoryId = ""
        costCenterId = ""
    }

    func rebuild() {
        let f = filters
        let service = self.service
        appliedKey = filterKey
        loader = PagedLoader { [weak self] cursor in
            let page = try await service.entries(f, cursor: cursor)
            if cursor == nil { self?.totals = page.totals }
            return page.page
        }
    }
}

/// Aba Lançamentos.
struct FinEntriesView: View {
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @State private var model: FinEntriesModel?

    var body: some View {
        Group {
            if let model {
                FinEntriesList(model: model, lookups: lookups)
            } else {
                OLoadingView()
            }
        }
        .task {
            if model == nil { model = FinEntriesModel(client: session.client, today: session.finPerms.today) }
        }
    }
}

private enum FinEntrySheet: Identifiable {
    case create(direction: String)
    case transfer
    case honorary
    case settle(FinEntry)

    var id: String {
        switch self {
        case let .create(direction): "create.\(direction)"
        case .transfer: "transfer"
        case .honorary: "honorary"
        case let .settle(entry): "settle.\(entry.id)"
        }
    }
}

private struct FinEntriesList: View {
    @Bindable var model: FinEntriesModel
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var sheet: FinEntrySheet?
    @State private var deleting: FinEntry?
    @State private var unsettling: FinEntry?

    private var perms: FinPerms { session.finPerms }

    var body: some View {
        OPagedList(model.loader, emptyIcon: .exchange, emptyTitle: "Nenhum lançamento encontrado",
                   emptyMessage: "Não há lançamentos neste período com os filtros escolhidos.") {
            VStack(spacing: 0) {
                if perms.canWrite {
                    HStack {
                        Spacer(minLength: 0)
                        FinAddMenuButton(label: "Adicionar lançamento") { addItems }
                    }
                    .padding(.horizontal, OSpace.page)
                    .padding(.top, OSpace.sm)
                }
                FinEntriesHeader(model: model, lookups: lookups)
            }
        } row: { entry in
            NavigationLink(value: AppRoute.financialEntry(id: entry.id)) {
                FinEntryRow(entry: entry, showAccount: model.accountId.isEmpty && lookups.accounts.count > 1)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) { leadingActions(entry) }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) { trailingActions(entry) }
            .contextMenu { contextActions(entry) }
        }
        .accessibilityIdentifier("financial.entries.list")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { filtersMenu }
        }
        .task(id: model.filterKey) {
            guard model.appliedKey != model.filterKey else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            model.rebuild()
            await model.loader.reload()
        }
        .onChange(of: ChangeFeed.shared.version(for: .financial)) { _, _ in
            Task { await model.loader.reload() }
        }
        .sheet(item: $sheet) { item in sheetContent(item) }
        .confirmationDialog("Excluir lançamento?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { entry in
            deleteButtons(entry)
        } message: { entry in
            Text(entry.transfer ? "A transferência será excluída nas duas contas." : "O lançamento \"\(entry.description)\" será excluído.")
        }
        .confirmationDialog("Desfazer baixa?", isPresented: isPresent($unsettling), titleVisibility: .visible, presenting: unsettling) { entry in
            Button("Desfazer baixa") { Task { await unsettle(entry) } }
            Button("Voltar", role: .cancel) {}
        } message: { entry in
            Text("O lançamento \"\(entry.description)\" volta a ficar em aberto.")
        }
    }

    @ViewBuilder
    private var addItems: some View {
        if perms.planBilling && perms.honoraries {
            Button { sheet = .honorary } label: { Label("Honorário", icon: .moneyBill) }
        }
        Button { sheet = .create(direction: "IN") } label: { Label("Outras entradas", icon: .arrowDown) }
        Button { sheet = .create(direction: "OUT") } label: { Label("Saída", icon: .arrowUp) }
        Button { sheet = .transfer } label: { Label("Transferência", icon: .exchange) }
    }

    private var filtersMenu: some View {
        Menu {
            Picker("Conta", selection: $model.accountId) {
                Text("Todas as contas").tag("")
                ForEach(lookups.accounts) { a in Text(a.name).tag(a.id) }
            }
            .pickerStyle(.menu)
            Picker("Categoria", selection: $model.categoryId) {
                Text("Todas as categorias").tag("")
                ForEach(lookups.allCategories) { c in Text(c.parentId == nil ? c.name : "   \(c.name)").tag(c.id) }
            }
            .pickerStyle(.menu)
            Picker("Centro de custo", selection: $model.costCenterId) {
                Text("Todos os centros de custo").tag("")
                ForEach(lookups.costCenters) { c in Text(c.name).tag(c.id) }
            }
            .pickerStyle(.menu)
            if model.hasExtraFilters {
                Button(role: .destructive) { model.clearExtraFilters() } label: { Label("Limpar filtros", icon: .funnelX) }
            }
        } label: {
            IconView(.ellipsisV, size: 20)
        }
        .accessibilityLabel("Filtros dos lançamentos")
        .accessibilityIdentifier("financial.entries.filters")
    }

    @ViewBuilder
    private func leadingActions(_ entry: FinEntry) -> some View {
        if perms.canWrite && !entry.transfer {
            if entry.settled {
                Button { unsettling = entry } label: { Label("Desfazer baixa", icon: .undo) }
                    .tint(Color.oWarning)
            } else {
                Button { sheet = .settle(entry) } label: { Label(entry.isIn ? "Recebida" : "Paga", icon: .check) }
                    .tint(Color.oSuccess)
            }
        }
    }

    @ViewBuilder
    private func trailingActions(_ entry: FinEntry) -> some View {
        if perms.canWrite {
            Button { deleting = entry } label: { Label("Excluir", icon: .trashAlt) }
                .tint(Color.oDanger)
        }
    }

    @ViewBuilder
    private func contextActions(_ entry: FinEntry) -> some View {
        if perms.canWrite && !entry.transfer {
            if entry.settled {
                Button { unsettling = entry } label: { Label("Desfazer baixa", icon: .undo) }
            } else {
                Button { sheet = .settle(entry) } label: { Label(entry.isIn ? "Marcar como recebida" : "Marcar como paga", icon: .check) }
            }
        }
        if perms.canWrite {
            Button(role: .destructive) { deleting = entry } label: { Label("Excluir", icon: .trashAlt) }
        }
    }

    @ViewBuilder
    private func deleteButtons(_ entry: FinEntry) -> some View {
        if entry.isRecurringSeries {
            Button("Excluir somente este", role: .destructive) { Task { await delete(entry, scope: "this") } }
            Button("Excluir este e os próximos", role: .destructive) { Task { await delete(entry, scope: "following") } }
        } else {
            Button("Excluir", role: .destructive) { Task { await delete(entry, scope: "this") } }
        }
        Button("Cancelar", role: .cancel) {}
    }

    @ViewBuilder
    private func sheetContent(_ item: FinEntrySheet) -> some View {
        switch item {
        case let .create(direction):
            FinEntryFormSheet(direction: direction, editing: nil, lookups: lookups) { _ in }
        case .transfer:
            FinTransferFormSheet(lookups: lookups)
        case .honorary:
            FinHonoraryFormSheet(kind: "FIXED", editing: nil)
        case let .settle(entry):
            FinSettleSheet(entry: entry, lookups: lookups) { _ in }
        }
    }

    private func delete(_ entry: FinEntry, scope: String) async {
        do {
            try await model.service.deleteEntry(entry.id, scope: scope)
            model.loader.remove(id: entry.id)
            toasts.success(entry.transfer ? "Transferência excluída." : "Lançamento excluído.")
            ChangeFeed.shared.bump(.financial)
        } catch {
            toasts.error(error)
        }
    }

    private func unsettle(_ entry: FinEntry) async {
        do {
            let updated = try await model.service.unsettleEntry(entry.id)
            model.loader.replace(updated)
            toasts.success("Baixa desfeita.")
            ChangeFeed.shared.bump(.financial)
        } catch {
            toasts.error(error)
        }
    }
}

/// Cabeçalho da lista: período, busca, tipo, situação e totais do período.
private struct FinEntriesHeader: View {
    @Bindable var model: FinEntriesModel
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            FinMonthBar(year: $model.year, month: $model.month) {
                let today = session.finPerms.today
                model.year = today.year
                model.month = today.month
            }
            OSearchField(text: $model.query, placeholder: "Pesquisar lançamentos", identifier: "financial.entries.search")
            VStack(spacing: 0) {
                OChips(selection: $model.direction, options: [("", "Entradas e saídas"), ("IN", "Entradas"), ("OUT", "Saídas")])
                OChips(selection: $model.status, options: [("", "Todas as situações"), ("pending", "Em aberto"), ("overdue", "Vencidas"), ("settled", "Liquidadas")])
            }
            .padding(.horizontal, -OSpace.page)
            if model.hasExtraFilters { activeFilters }
            Text("Totais do período").oOverlineText()
            FinKPIGrid {
                OKPICard(title: "Saldo", value: BR.money(balance.current), caption: "\(BR.money(balance.forecast)) previsto",
                         icon: .wallet, tone: balance.current < 0 ? .danger : .primary)
                OKPICard(title: "Realizado", value: BR.money(model.totals?.settledBalance),
                         caption: FinFmt.plural(model.totals?.settledCount ?? 0, "lançamento", "lançamentos"),
                         icon: .checkCircle, tone: FinFmt.isNegative(model.totals?.settledBalance) ? .danger : .success)
                OKPICard(title: "A receber", value: BR.money(model.totals?.inPending),
                         caption: FinFmt.plural(model.totals?.inPendingCount ?? 0, "lançamento", "lançamentos"),
                         icon: .arrowDown, tone: .warning)
                OKPICard(title: "A pagar", value: BR.money(model.totals?.outPending),
                         caption: FinFmt.plural(model.totals?.outPendingCount ?? 0, "lançamento", "lançamentos"),
                         icon: .arrowUp, tone: .warning)
            }
        }
        .padding(.horizontal, OSpace.page)
        .padding(.top, OSpace.sm)
        .padding(.bottom, OSpace.md)
    }

    private var balance: (current: Decimal, forecast: Decimal) {
        let accounts = model.accountId.isEmpty ? lookups.activeAccounts : lookups.accounts.filter { $0.id == model.accountId }
        let current = accounts.reduce(Decimal(0)) { $0 + Decimal(finAPI: $1.balance) }
        let forecast = accounts.reduce(Decimal(0)) { $0 + Decimal(finAPI: $1.forecastBalance) }
        return (current, forecast)
    }

    private var activeFilters: some View {
        let names: [String] = [
            lookups.account(model.accountId)?.name,
            lookups.category(model.categoryId)?.name,
            lookups.costCenters.first { $0.id == model.costCenterId }?.name,
        ].compactMap { $0 }
        return HStack(spacing: OSpace.sm) {
            IconView(.filter, size: 12).foregroundStyle(Color.oTextMuted)
            Text(names.joined(separator: " · ")).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(2)
            Spacer(minLength: 0)
            OTextLink("Limpar") { model.clearExtraFilters() }.font(.oFootnoteMedium)
        }
    }
}

/// Linha do lançamento: direção, descrição, contato/categoria, vencimento, valor e situação.
struct FinEntryRow: View {
    let entry: FinEntry
    var showAccount = false

    var body: some View {
        HStack(alignment: .center, spacing: OSpace.md) {
            IconView(icon).foregroundStyle(Color.oTextMuted)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(entry.description).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                    if entry.recurrenceGroupId != nil {
                        IconView(.syncAlt, size: 12).foregroundStyle(Color.oTextMuted).accessibilityLabel("Lançamento mensal")
                    }
                    if !(entry.attachments ?? []).isEmpty {
                        IconView(.paperclip, size: 12).foregroundStyle(Color.oTextMuted).accessibilityLabel("Com anexos")
                    }
                }
                if !subtitle.isEmpty {
                    Text(subtitle).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
                }
                Text(dateLine).font(.oFootnote).foregroundStyle(Color.oTextSubtle).lineLimit(1)
            }
            Spacer(minLength: OSpace.sm)
            VStack(alignment: .trailing, spacing: 4) {
                FinAmountText(value: entry.value, direction: entry.direction, font: .oCalloutMedium)
                OBadge(entry.statusLabel, tone: FinTone.entry(entry.status))
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("financial.entry.\(entry.id)")
    }

    private var icon: OIcon {
        if entry.transfer { return .exchange }
        return entry.isIn ? .arrowDown : .arrowUp
    }

    private var subtitle: String {
        var parts: [String] = []
        if let name = entry.counterpart?.name { parts.append(name) }
        if let category = entry.category?.name { parts.append(category) }
        if showAccount, let account = entry.account?.name { parts.append(account) }
        return parts.joined(separator: " · ")
    }

    private var dateLine: String {
        if entry.settled, let settledAt = entry.settledAt {
            return "\(entry.isIn ? "Recebida" : "Paga") em \(BR.date(settledAt))"
        }
        return "Vence em \(BR.date(entry.dueDate))"
    }
}

/// Baixa do lançamento: data e conta (`settle` do web).
struct FinSettleSheet: View {
    let entry: FinEntry
    let lookups: FinLookupStore
    var onDone: (FinEntry) -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var date = Date()
    @State private var accountId = ""

    var body: some View {
        OFormSheet(entry.isIn ? "Marcar como recebida" : "Marcar como paga", confirmTitle: "Confirmar",
                   isSaving: runner.isRunning, canConfirm: !accountId.isEmpty, error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            VStack(alignment: .leading, spacing: OSpace.xs) {
                Text(entry.description).font(.oHeadline).foregroundStyle(Color.oText)
                FinAmountText(value: entry.value, direction: entry.direction, font: .oTitle3)
            }
            ODateField(entry.isIn ? "Recebida em" : "Paga em", date: $date, required: true, error: runner.message(for: "date"))
            OSelectField("Conta", selection: $accountId, options: lookups.accountOptions(current: accountId), required: true,
                         error: runner.message(for: "accountId"))
        }
        .onAppear {
            date = session.finPerms.today.localDate
            accountId = entry.accountId
        }
    }

    private func save() async {
        let service = FinancialService(client: session.client)
        let day = date.finLocal
        let account = accountId == entry.accountId ? nil : accountId
        var updated: FinEntry?
        let ok = await runner.run { _ in
            updated = try await service.settleEntry(entry.id, date: day, accountId: account)
        }
        guard ok, let updated else { return }
        toasts.success(entry.isIn ? "Lançamento marcado como recebido." : "Lançamento marcado como pago.")
        ChangeFeed.shared.bump(.financial)
        onDone(updated)
        dismiss()
    }
}
