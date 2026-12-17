import OrvyaKit
import SwiftUI

// Honorários e despesas (módulo billing do web): resumo, listas com filtros, criação, edição e exclusão.

private enum FinBillingTab: Hashable { case honoraries, expenses }

private enum FinBillingSheet: Identifiable {
    case honorary(kind: String, editing: FinHonorary?)
    case expense(kind: String, editing: FinExpense?)

    var id: String {
        switch self {
        case let .honorary(kind, editing): "h.\(kind).\(editing?.id ?? "new")"
        case let .expense(kind, editing): "e.\(kind).\(editing?.id ?? "new")"
        }
    }
}

@MainActor
@Observable
final class FinHonoraryListModel {
    let service: FinancialBillingService
    var status = ""
    var query = ""
    private(set) var loader: PagedLoader<FinHonorary>
    private(set) var appliedKey = ""

    var key: String { status + "|" + query }

    init(client: APIClient) {
        service = FinancialBillingService(client: client)
        loader = PagedLoader { _ in Page(items: [], nextCursor: nil, total: 0) }
        rebuild()
    }

    func rebuild() {
        let filters = FinBillingFilters(q: query.nilIfBlank, status: status.isEmpty ? [] : [status])
        let service = self.service
        appliedKey = key
        loader = PagedLoader { cursor in try await service.honoraries(filters, cursor: cursor) }
    }
}

@MainActor
@Observable
final class FinExpenseListModel {
    let service: FinancialBillingService
    var status = ""
    var kind = ""
    var query = ""
    private(set) var loader: PagedLoader<FinExpense>
    private(set) var appliedKey = ""

    var key: String { status + "|" + kind + "|" + query }

    init(client: APIClient) {
        service = FinancialBillingService(client: client)
        loader = PagedLoader { _ in Page(items: [], nextCursor: nil, total: 0) }
        rebuild()
    }

    func rebuild() {
        let filters = FinBillingFilters(q: query.nilIfBlank, status: status.isEmpty ? [] : [status], kind: kind.isEmpty ? nil : kind)
        let service = self.service
        appliedKey = key
        loader = PagedLoader { cursor in try await service.expenses(filters, cursor: cursor) }
    }
}

/// Honorários e despesas (aba do Financeiro ou tela inteira para quem só tem honorários).
struct FinHonorariesView: View {
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @State private var tab: FinBillingTab = .honoraries
    @State private var honoraries: FinHonoraryListModel?
    @State private var expenses: FinExpenseListModel?
    @State private var summary: FinBillingSummary?
    @State private var sheet: FinBillingSheet?

    private var perms: FinPerms { session.finPerms }

    var body: some View {
        VStack(spacing: 0) {
            OTabs(selection: $tab, tabs: [(FinBillingTab.honoraries, "Honorários"), (FinBillingTab.expenses, "Despesas e adiantamentos")])
            Group {
                switch tab {
                case .honoraries:
                    if let honoraries {
                        FinHonoraryList(model: honoraries, summary: summary, sheet: $sheet)
                    } else {
                        OLoadingView()
                    }
                case .expenses:
                    if let expenses {
                        FinExpenseList(model: expenses, summary: summary, sheet: $sheet)
                    } else {
                        OLoadingView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .oScreenBackground()
        .sheet(item: $sheet) { item in
            switch item {
            case let .honorary(kind, editing): FinHonoraryFormSheet(kind: kind, editing: editing)
            case let .expense(kind, editing): FinExpenseFormSheet(kind: kind, editing: editing)
            }
        }
        .task {
            if honoraries == nil { honoraries = FinHonoraryListModel(client: session.client) }
            if expenses == nil { expenses = FinExpenseListModel(client: session.client) }
            await loadSummary()
        }
        .onChange(of: ChangeFeed.shared.version(for: .financial)) { _, _ in
            Task {
                await loadSummary()
                await honoraries?.loader.reload()
                await expenses?.loader.reload()
            }
        }
    }

    private func loadSummary() async {
        if let value = try? await FinancialBillingService(client: session.client).summary() { summary = value }
    }
}

private struct FinHonoraryList: View {
    @Bindable var model: FinHonoraryListModel
    let summary: FinBillingSummary?
    @Binding var sheet: FinBillingSheet?
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var deleting: FinHonorary?

    var body: some View {
        OPagedList(model.loader, emptyIcon: .moneyBill, emptyTitle: "Nenhum honorário encontrado",
                   emptyMessage: "Cadastre honorários fixos ou com percentual no êxito.") {
            VStack(alignment: .leading, spacing: OSpace.md) {
                FinBillingAddRow(sheet: $sheet)
                if let s = summary?.honoraries {
                    FinKPIGrid {
                        OKPICard(title: "A faturar", value: BR.money(s.toBillNet), caption: "\(BR.money(s.toBillGross)) bruto", icon: .clock, tone: .warning)
                        OKPICard(title: "Faturado e recebido", value: BR.money(s.billedReceivedNet), caption: FinFmt.plural(s.count, "honorário", "honorários"),
                                 icon: .checkCircle, tone: .success)
                    }
                }
                OSearchField(text: $model.query, placeholder: "Pesquisar honorários", identifier: "billing.honoraries.search")
                OChips(selection: $model.status, options: [("", "Todos"), ("TO_BILL", "A faturar"), ("PENDING_SUCCESS", "Aguardando êxito"),
                                                           ("BILLED", "Faturados"), ("RECEIVED", "Recebidos")])
                    .padding(.horizontal, -OSpace.page)
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        } row: { item in
            Button { sheet = .honorary(kind: item.kind, editing: item) } label: { FinHonoraryRow(item: item) }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if session.finPerms.canWrite && item.isEditable {
                        Button { deleting = item } label: { Label("Excluir", icon: .trashAlt) }.tint(Color.oDanger)
                    }
                }
                .contextMenu { FinBillingLinksMenu(clientId: item.clientId, matterId: item.matterId, consultationId: item.consultationId) }
        }
        .accessibilityIdentifier("billing.honoraries.list")
        .task(id: model.key) {
            guard model.appliedKey != model.key else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            model.rebuild()
            await model.loader.reload()
        }
        .confirmationDialog("Excluir honorário?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { item in
            Button("Excluir", role: .destructive) { Task { await delete(item) } }
            Button("Cancelar", role: .cancel) {}
        } message: { item in Text("\"\(item.description)\" será excluído.") }
    }

    private func delete(_ item: FinHonorary) async {
        do {
            try await model.service.deleteHonorary(item.id)
            model.loader.remove(id: item.id)
            toasts.success("Honorário excluído.")
            ChangeFeed.shared.bump(.financial)
        } catch {
            toasts.error(error)
        }
    }
}

private struct FinExpenseList: View {
    @Bindable var model: FinExpenseListModel
    let summary: FinBillingSummary?
    @Binding var sheet: FinBillingSheet?
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var deleting: FinExpense?

    var body: some View {
        OPagedList(model.loader, emptyIcon: .receipt, emptyTitle: "Nenhuma despesa encontrada",
                   emptyMessage: "Registre despesas de clientes e adiantamentos recebidos.") {
            VStack(alignment: .leading, spacing: OSpace.md) {
                FinBillingAddRow(sheet: $sheet)
                if let s = summary {
                    FinKPIGrid {
                        OKPICard(title: "A reembolsar", value: BR.money(s.expenses.toReimburse), caption: "\(BR.money(s.expenses.reimbursed)) reembolsado",
                                 icon: .receipt, tone: .warning)
                        OKPICard(title: "Saldo de adiantamentos", value: BR.money(s.advances.balance), caption: "\(BR.money(s.advances.used)) utilizado",
                                 icon: .wallet, tone: FinFmt.isNegative(s.advances.balance) ? .danger : .primary)
                    }
                }
                OSearchField(text: $model.query, placeholder: "Pesquisar despesas", identifier: "billing.expenses.search")
                VStack(spacing: 0) {
                    OChips(selection: $model.kind, options: [("", "Despesas e adiantamentos"), ("CLIENT_EXPENSE", "Despesas"), ("ADVANCE", "Adiantamentos")])
                    OChips(selection: $model.status, options: [("", "Todas"), ("TO_REIMBURSE", "A reembolsar"), ("ADVANCED", "Adiantado"),
                                                               ("BILLED", "Faturadas"), ("REIMBURSED", "Reembolsadas")])
                }
                .padding(.horizontal, -OSpace.page)
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        } row: { item in
            Button { sheet = .expense(kind: item.kind, editing: item) } label: { FinExpenseRow(item: item) }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if session.finPerms.canWrite && item.isEditable {
                        Button { deleting = item } label: { Label("Excluir", icon: .trashAlt) }.tint(Color.oDanger)
                    }
                }
                .contextMenu { FinBillingLinksMenu(clientId: item.clientId, matterId: item.matterId, consultationId: item.consultationId) }
        }
        .accessibilityIdentifier("billing.expenses.list")
        .task(id: model.key) {
            guard model.appliedKey != model.key else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            model.rebuild()
            await model.loader.reload()
        }
        .confirmationDialog("Excluir despesa?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { item in
            Button("Excluir", role: .destructive) { Task { await delete(item) } }
            Button("Cancelar", role: .cancel) {}
        } message: { item in Text("\"\(item.description)\" será excluída.") }
    }

    private func delete(_ item: FinExpense) async {
        do {
            try await model.service.deleteExpense(item.id)
            model.loader.remove(id: item.id)
            toasts.success(item.isAdvance ? "Adiantamento excluído." : "Despesa excluída.")
            ChangeFeed.shared.bump(.financial)
        } catch {
            toasts.error(error)
        }
    }
}

/// "Adicionar ˅" no topo das listas de honorários e despesas (no lugar do botão flutuante).
private struct FinBillingAddRow: View {
    @Binding var sheet: FinBillingSheet?
    @Environment(SessionStore.self) private var session

    var body: some View {
        if session.finPerms.canWrite {
            HStack {
                Spacer(minLength: 0)
                FinAddMenuButton(label: "Adicionar honorário ou despesa") {
                    Button { sheet = .honorary(kind: "FIXED", editing: nil) } label: { Label("Honorário", icon: .moneyBill) }
                    Button { sheet = .honorary(kind: "SUCCESS_PERCENTAGE", editing: nil) } label: { Label("Honorário com % no êxito", icon: .trendUp) }
                    Button { sheet = .expense(kind: "CLIENT_EXPENSE", editing: nil) } label: { Label("Despesa", icon: .receipt) }
                    Button { sheet = .expense(kind: "ADVANCE", editing: nil) } label: { Label("Adiantamento", icon: .wallet) }
                }
            }
        }
    }
}

/// Atalhos do menu de contexto: abrir o cliente, o processo ou o atendimento.
private struct FinBillingLinksMenu: View {
    let clientId: String
    let matterId: String?
    let consultationId: String?
    @Environment(AppRouter.self) private var router

    var body: some View {
        Button { router.push(.contact(id: clientId)) } label: { Label("Abrir cliente", icon: .user) }
        if let matterId {
            Button { router.push(.matter(id: matterId)) } label: { Label("Abrir processo", icon: .folder) }
        }
        if let consultationId {
            Button { router.push(.consultation(id: consultationId)) } label: { Label("Abrir atendimento", icon: .userSound) }
        }
    }
}

private struct FinHonoraryRow: View {
    let item: FinHonorary

    var body: some View {
        HStack(spacing: OSpace.md) {
            IconView(item.isSuccess ? .trendUp : .moneyBill).foregroundStyle(Color.oTextMuted)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.description).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                Text(links).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
                Text(detail).font(.oFootnote).foregroundStyle(Color.oTextSubtle).lineLimit(1)
            }
            Spacer(minLength: OSpace.sm)
            VStack(alignment: .trailing, spacing: 4) {
                Text(valueText).font(.oCalloutMedium).monospacedDigit().foregroundStyle(Color.oText)
                OBadge(item.statusLabel, tone: FinTone.honorary(item.status))
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var links: String {
        [item.client?.label, item.matter?.label ?? item.consultation?.label].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var detail: String {
        if item.isSuccess { return "Honorário de êxito" + ((item.alertOnClose ?? false) ? " · alerta no encerramento" : "") }
        return item.dueDate.map { "Vence em \(BR.date($0))" } ?? "Honorário fixo"
    }

    private var valueText: String {
        if item.isSuccess, let pct = item.successPct { return FinFmt.percent(FinFmt.double(pct)) }
        return BR.money(item.value)
    }
}

private struct FinExpenseRow: View {
    let item: FinExpense

    var body: some View {
        HStack(spacing: OSpace.md) {
            IconView(item.isAdvance ? .wallet : .receipt).foregroundStyle(Color.oTextMuted)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(item.description).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                    if !(item.attachments ?? []).isEmpty {
                        IconView(.paperclip, size: 12).foregroundStyle(Color.oTextMuted).accessibilityLabel("Com anexos")
                    }
                }
                Text([item.client?.label, item.matter?.label ?? item.consultation?.label].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
                Text("\(item.isAdvance ? "Adiantamento" : "Despesa") · \(BR.date(item.date))").font(.oFootnote).foregroundStyle(Color.oTextSubtle)
            }
            Spacer(minLength: OSpace.sm)
            VStack(alignment: .trailing, spacing: 4) {
                Text(BR.money(item.value)).font(.oCalloutMedium).monospacedDigit().foregroundStyle(Color.oText)
                OBadge(item.statusLabel, tone: FinTone.expense(item.status))
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Formulários

private struct FinMoneyRowDraft: Identifiable, Equatable {
    let id = UUID()
    var date = Date()
    var value = ""
    var description = ""
    var files: [PickedFile] = []
}

/// Vínculos comuns: cliente (obrigatório), processo e responsável.
private struct FinBillingLinksFields: View {
    @Binding var client: PickedEntity?
    @Binding var matter: PickedEntity?
    @Binding var responsibleId: String?
    let runner: ActionRunner

    var body: some View {
        OFormSection("Vínculos") {
            OEntityField("Cliente", type: .client, selection: $client, required: true, error: runner.message(for: "clientId"),
                         identifier: "billing.client")
            OEntityField("Processo", type: .matter, selection: $matter, placeholder: "Opcional", error: runner.message(for: "matterId"))
            OMemberField("Responsável", selection: $responsibleId, allowsNone: false, required: true, error: runner.message(for: "responsibleId"))
        }
    }
}

/// Honorário fixo (uma ou mais parcelas) ou com percentual no êxito; edição de um honorário.
struct FinHonoraryFormSheet: View {
    let kind: String
    let editing: FinHonorary?
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var client: PickedEntity?
    @State private var matter: PickedEntity?
    @State private var responsibleId: String?
    @State private var rows: [FinMoneyRowDraft]
    @State private var recurring = false
    @State private var successPct = ""
    @State private var alertOnClose = true
    @State private var descriptionText = ""

    init(kind: String, editing: FinHonorary?) {
        self.kind = kind
        self.editing = editing
        var row = FinMoneyRowDraft()
        if let e = editing {
            row.date = e.dueDate?.localDate ?? Date()
            row.value = e.value ?? ""
            row.description = e.description
            _client = State(initialValue: PickedEntity(id: e.clientId, label: e.client?.label ?? "Cliente"))
            _matter = State(initialValue: e.matterId.map { PickedEntity(id: $0, label: e.matter?.label ?? "Processo") })
            _responsibleId = State(initialValue: e.responsibleId)
            _successPct = State(initialValue: e.successPct.map { FinFmt.numberText(FinFmt.double($0)) } ?? "")
            _alertOnClose = State(initialValue: e.alertOnClose ?? false)
            _descriptionText = State(initialValue: e.description)
        }
        _rows = State(initialValue: [row])
    }

    private var isSuccess: Bool { kind == "SUCCESS_PERCENTAGE" }
    private var locked: Bool { editing.map { !$0.isEditable } ?? false }

    private var canSave: Bool {
        guard !locked, client != nil, responsibleId != nil else { return false }
        if isSuccess { return FinFmt.number(successPct) > 0 && !descriptionText.trimmingCharacters(in: .whitespaces).isEmpty }
        return rows.allSatisfy { Decimal(finAPI: $0.value) > 0 && !$0.description.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private var title: String {
        if editing != nil { return "Editar honorário" }
        return isSuccess ? "Honorário com % no êxito" : "Adicionar honorário"
    }

    var body: some View {
        OFormSheet(title, confirmTitle: editing == nil ? "Adicionar" : "Salvar", isSaving: runner.isRunning, canConfirm: canSave,
                   error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            if locked, let e = editing {
                OBanner("Este honorário está \(e.statusLabel.lowercased()) e não pode ser alterado.", tone: .neutral)
            }
            FinBillingLinksFields(client: $client, matter: $matter, responsibleId: $responsibleId, runner: runner)
            if isSuccess { successFields } else { fixedFields }
        }
        .onAppear {
            if responsibleId == nil { responsibleId = session.finPerms.userId }
        }
    }

    private var successFields: some View {
        OFormSection("Êxito") {
            OTextField("Descrição", text: $descriptionText, placeholder: "Ex.: Êxito na ação de cobrança", required: true,
                       error: runner.message(for: "description"))
            FinPercentField(label: "Percentual sobre o êxito", text: $successPct, error: runner.message(for: "successPct"))
            OToggleRow("Avisar no encerramento do processo", subtitle: "Lembra de lançar o valor quando o processo for encerrado.", isOn: $alertOnClose)
        }
    }

    private var fixedFields: some View {
        OFormSection(rows.count > 1 ? "Parcelas" : "Honorário") {
            ForEach($rows) { $row in
                VStack(alignment: .leading, spacing: OSpace.md) {
                    if rows.count > 1, let index = rows.firstIndex(where: { $0.id == row.id }) {
                        HStack {
                            Text("Parcela \(index + 1)").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                            Spacer()
                            OIconButton(.trashAlt, label: "Remover parcela \(index + 1)", tint: .oTextMuted) {
                                rows.removeAll { $0.id == row.id }
                            }
                        }
                    }
                    OTextField("Descrição", text: $row.description, placeholder: "Ex.: Honorários iniciais", required: true)
                    OMoneyField("Valor", value: $row.value, required: true)
                    ODateField("Vencimento", date: $row.date, required: true)
                }
                .padding(.bottom, OSpace.sm)
            }
            if editing == nil {
                if rows.count == 1 {
                    OToggleRow("Repetir mensalmente", subtitle: recurring ? "Gera 12 honorários mensais." : nil, isOn: $recurring)
                }
                if !recurring && rows.count < 60 {
                    OButton("Adicionar parcela", icon: .plus, variant: .ghost, size: .small) { addRow() }
                }
            }
        }
    }

    private func addRow() {
        var next = FinMoneyRowDraft()
        if let last = rows.last {
            next.date = Calendar.current.date(byAdding: .month, value: 1, to: last.date) ?? last.date
            next.value = last.value
            next.description = last.description
        }
        rows.append(next)
    }

    private func save() async {
        let service = FinancialBillingService(client: session.client)
        let links = FinBillingLinks(matterId: matter?.id, consultationId: matter == nil ? editing?.consultationId : nil,
                                    clientId: client?.id ?? "", responsibleId: responsibleId ?? "")
        let pct = FinFmt.number(successPct)
        let description = descriptionText.trimmingCharacters(in: .whitespaces)
        let alert = alertOnClose
        let editingId = editing?.id
        let success = isSuccess
        let honoraryKind = self.kind
        let items = rows.enumerated().map { index, row in
            FinHonoraryRowInput(dueDate: row.date.finLocal, value: row.value, description: row.description.trimmingCharacters(in: .whitespaces),
                                recurringMonthly: index == 0 && recurring && rows.count == 1)
        }
        let first = rows.first
        let ok = await runner.run { _ in
            if let editingId {
                let input = success
                    ? FinHonoraryUpdateInput(description: description, successPct: pct, alertOnClose: alert, links: links)
                    : FinHonoraryUpdateInput(dueDate: first?.date.finLocal, value: first?.value,
                                             description: first?.description.trimmingCharacters(in: .whitespaces) ?? "", links: links)
                _ = try await service.updateHonorary(editingId, input)
            } else {
                let input = success
                    ? FinHonoraryCreateInput(kind: honoraryKind, successPct: pct, alertOnClose: alert, description: description, links: links)
                    : FinHonoraryCreateInput(kind: honoraryKind, items: items, links: links)
                _ = try await service.createHonoraries(input)
            }
        }
        guard ok else { return }
        toasts.success(editing != nil ? "Honorário salvo." : "Honorário adicionado.")
        ChangeFeed.shared.bump(.financial)
        dismiss()
    }
}

/// Despesa de cliente ou adiantamento (uma ou mais linhas, com anexos) e edição.
struct FinExpenseFormSheet: View {
    let kind: String
    let editing: FinExpense?
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var currentKind: String
    @State private var client: PickedEntity?
    @State private var matter: PickedEntity?
    @State private var responsibleId: String?
    @State private var rows: [FinMoneyRowDraft]
    @State private var attachments: [FinAttachment]
    @State private var uploading = false
    @State private var previewer = FilePreviewer()

    init(kind: String, editing: FinExpense?) {
        self.kind = kind
        self.editing = editing
        var row = FinMoneyRowDraft()
        _currentKind = State(initialValue: editing?.kind ?? kind)
        if let e = editing {
            row.date = e.date.localDate
            row.value = e.value
            row.description = e.description
            _client = State(initialValue: PickedEntity(id: e.clientId, label: e.client?.label ?? "Cliente"))
            _matter = State(initialValue: e.matterId.map { PickedEntity(id: $0, label: e.matter?.label ?? "Processo") })
            _responsibleId = State(initialValue: e.responsibleId)
        }
        _rows = State(initialValue: [row])
        _attachments = State(initialValue: editing?.attachments ?? [])
    }

    private var isAdvance: Bool { currentKind == "ADVANCE" }
    private var locked: Bool { editing.map { !$0.isEditable } ?? false }

    private var canSave: Bool {
        !locked && client != nil && responsibleId != nil
            && rows.allSatisfy { Decimal(finAPI: $0.value) > 0 && !$0.description.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private var title: String {
        if editing != nil { return isAdvance ? "Editar adiantamento" : "Editar despesa" }
        return isAdvance ? "Adicionar adiantamento" : "Adicionar despesa"
    }

    var body: some View {
        OFormSheet(title, confirmTitle: editing == nil ? "Adicionar" : "Salvar", isSaving: runner.isRunning, canConfirm: canSave,
                   error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            if locked, let e = editing {
                OBanner("Esta despesa está \(e.statusLabel.lowercased()) e não pode ser alterada.", tone: .neutral)
            }
            OSelectField("Tipo", selection: $currentKind, options: [("CLIENT_EXPENSE", "Despesa de cliente"), ("ADVANCE", "Adiantamento")])
            FinBillingLinksFields(client: $client, matter: $matter, responsibleId: $responsibleId, runner: runner)
            rowsSection
            if let editing {
                FinAttachmentsCard(attachments: attachments, canEdit: !locked && session.finPerms.canWrite,
                                   open: { file in Task { await open(file, expenseId: editing.id) } },
                                   delete: { file in Task { await deleteAttachment(file, expenseId: editing.id) } },
                                   upload: { files in Task { await upload(files, expenseId: editing.id) } },
                                   isUploading: uploading)
            }
        }
        .filePreview(previewer)
        .onAppear {
            if responsibleId == nil { responsibleId = session.finPerms.userId }
        }
    }

    private var rowsSection: some View {
        OFormSection(isAdvance ? "Adiantamento" : "Despesa") {
            ForEach($rows) { $row in
                VStack(alignment: .leading, spacing: OSpace.md) {
                    if rows.count > 1, let index = rows.firstIndex(where: { $0.id == row.id }) {
                        HStack {
                            Text("Item \(index + 1)").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                            Spacer()
                            OIconButton(.trashAlt, label: "Remover item \(index + 1)", tint: .oTextMuted) {
                                rows.removeAll { $0.id == row.id }
                            }
                        }
                    }
                    OTextField("Descrição", text: $row.description, placeholder: isAdvance ? "Ex.: Adiantamento para custas" : "Ex.: Custas judiciais",
                               required: true)
                    OMoneyField("Valor", value: $row.value, required: true)
                    ODateField("Data", date: $row.date, required: true)
                    if editing == nil {
                        PickedFilesList(files: $row.files)
                        AttachmentPicker(files: $row.files, label: "Anexar comprovante")
                    }
                }
                .padding(.bottom, OSpace.sm)
            }
            if editing == nil && rows.count < 60 {
                OButton("Adicionar item", icon: .plus, variant: .ghost, size: .small) {
                    var next = FinMoneyRowDraft()
                    next.date = rows.last?.date ?? Date()
                    rows.append(next)
                }
            }
        }
    }

    private func save() async {
        let service = FinancialBillingService(client: session.client)
        let links = FinBillingLinks(matterId: matter?.id, consultationId: matter == nil ? editing?.consultationId : nil,
                                    clientId: client?.id ?? "", responsibleId: responsibleId ?? "")
        let kind = currentKind
        let editingId = editing?.id
        let items = rows.map { FinExpenseRowInput(date: $0.date.finLocal, value: $0.value, description: $0.description.trimmingCharacters(in: .whitespaces)) }
        var files: [Int: [FinUpload]] = [:]
        for (index, row) in rows.enumerated() where !row.files.isEmpty {
            files[index] = row.files.map { FinUpload($0) }
        }
        let filesByRow = files
        let first = rows.first
        let ok = await runner.run { _ in
            if let editingId, let first {
                let input = FinExpenseUpdateInput(kind: kind, date: first.date.finLocal, value: first.value,
                                                  description: first.description.trimmingCharacters(in: .whitespaces), links: links)
                _ = try await service.updateExpense(editingId, input)
            } else {
                _ = try await service.createExpenses(FinExpenseCreateInput(kind: kind, items: items, links: links), filesByRow: filesByRow)
            }
        }
        guard ok else { return }
        toasts.success(editing != nil ? "Despesa salva." : (kind == "ADVANCE" ? "Adiantamento adicionado." : "Despesa adicionada."))
        ChangeFeed.shared.bump(.financial)
        dismiss()
    }

    private func open(_ file: FinAttachment, expenseId: String) async {
        let service = FinancialBillingService(client: session.client)
        await previewer.open({ try await service.downloadExpenseAttachment(expenseId, index: file.index, name: file.name) }, toasts: toasts)
    }

    private func deleteAttachment(_ file: FinAttachment, expenseId: String) async {
        let service = FinancialBillingService(client: session.client)
        do {
            let updated = try await service.deleteExpenseAttachment(expenseId, index: file.index, attachmentId: file.id)
            attachments = updated.attachments ?? []
            toasts.success("Anexo excluído.")
            ChangeFeed.shared.bump(.financial)
        } catch {
            toasts.error(error)
        }
    }

    private func upload(_ files: [PickedFile], expenseId: String) async {
        let service = FinancialBillingService(client: session.client)
        uploading = true
        defer { uploading = false }
        do {
            let updated = try await service.addExpenseAttachments(expenseId, files: files.map { FinUpload($0) })
            attachments = updated.attachments ?? []
            toasts.success(files.count == 1 ? "Anexo adicionado." : "Anexos adicionados.")
            ChangeFeed.shared.bump(.financial)
        } catch {
            toasts.error(error)
        }
    }
}
