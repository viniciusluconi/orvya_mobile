import OrvyaKit
import SwiftUI

// Financeiro › Faturas (BillsTab do web): faturas emitidas por mês, itens a faturar por cliente e emissão da fatura.

private enum FinBillsMode: Hashable { case issued, toBill }

/// Aba Faturas.
struct FinBillsView: View {
    let lookups: FinLookupStore
    @State private var mode: FinBillsMode = .issued

    var body: some View {
        VStack(spacing: 0) {
            Picker("Faturas", selection: $mode) {
                Text("Faturas emitidas").tag(FinBillsMode.issued)
                Text("A faturar").tag(FinBillsMode.toBill)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
            switch mode {
            case .issued: FinIssuedBillsList(lookups: lookups)
            case .toBill: FinToBillClientsView(lookups: lookups)
            }
        }
    }
}

// MARK: - Faturas emitidas

private struct FinIssuedBillsList: View {
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @State private var year = 2000
    @State private var month = 1
    @State private var status = ""
    @State private var query = ""
    @State private var loader: Loader<FinBillList>?
    @State private var ready = false

    private var key: String { "\(year)-\(month)|\(status)|\(query)" }

    var body: some View {
        Group {
            if let loader {
                List {
                    header.listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
                    rows(loader)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable { await loader.load() }
            } else {
                OLoadingView()
            }
        }
        .background(Color.oBackground)
        .task(id: key) {
            if !ready {
                ready = true
                let today = session.finPerms.today
                year = today.year
                month = today.month
                return
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let service = FinancialService(client: session.client)
            let monthKey = String(format: "%04d-%02d", year, month)
            let statuses = status.isEmpty ? [] : [status]
            let q = query
            let newLoader = Loader { try await service.bills(month: monthKey, status: statuses, q: q) }
            loader = newLoader
            await newLoader.load()
        }
        .onChange(of: ChangeFeed.shared.version(for: .financial)) { _, _ in
            Task { await loader?.load() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            FinMonthBar(year: $year, month: $month) {
                let today = session.finPerms.today
                year = today.year
                month = today.month
            }
            OSearchField(text: $query, placeholder: "Pesquisar faturas", identifier: "financial.bills.search")
            OChips(selection: $status, options: [("", "Todas"), ("OPEN", "Em aberto"), ("OVERDUE", "Vencidas"), ("PAID", "Pagas"), ("CANCELED", "Canceladas")])
                .padding(.horizontal, -OSpace.page)
            if let totals = loader?.value?.totals {
                FinKPIGrid {
                    OKPICard(title: "Valor bruto", value: BR.money(totals.gross), icon: .receipt, tone: .primary)
                    OKPICard(title: "Valor líquido", value: BR.money(totals.net), icon: .moneyBill, tone: .primary)
                    OKPICard(title: "Recebido", value: BR.money(totals.paid), icon: .checkCircle, tone: .success)
                }
            }
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.sm)
    }

    @ViewBuilder
    private func rows(_ loader: Loader<FinBillList>) -> some View {
        switch loader.state {
        case .idle, .loading:
            OSkeletonList(rows: 4).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await loader.load() }.listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .loaded(list):
            if list.items.isEmpty {
                OEmptyState(icon: .receipt, title: "Nenhuma fatura neste mês", message: "Gere faturas na opção \"A faturar\".")
                    .listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            } else {
                ForEach(list.items) { bill in
                    NavigationLink {
                        FinBillDetailView(billId: bill.id, lookups: lookups)
                    } label: {
                        FinBillRow(bill: bill)
                    }
                    .listRowBackground(Color.oBackground)
                    .listRowSeparatorTint(Color.oBorderSubtle)
                }
            }
        }
    }
}

private struct FinBillRow: View {
    let bill: FinBill

    var body: some View {
        HStack(spacing: OSpace.md) {
            IconTile(icon: .receipt, tone: FinTone.bill(bill.status), size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text("Fatura nº \(bill.number)").font(.oHeadline).foregroundStyle(Color.oText)
                Text(bill.client?.name ?? "—").font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
                Text("Vence em \(BR.date(bill.dueDate))").font(.oFootnote).foregroundStyle(Color.oTextSubtle)
            }
            Spacer(minLength: OSpace.sm)
            VStack(alignment: .trailing, spacing: 4) {
                Text(BR.money(bill.netValue)).font(.oCalloutMedium).monospacedDigit().foregroundStyle(Color.oText)
                OBadge(bill.label, tone: FinTone.bill(bill.status))
            }
        }
        .padding(.vertical, OSpace.sm)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - A faturar

private struct FinToBillClientsView: View {
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @State private var query = ""
    @State private var loader: Loader<FinToBillList>?

    var body: some View {
        Group {
            if let loader {
                List {
                    VStack(alignment: .leading, spacing: OSpace.md) {
                        OSearchField(text: $query, placeholder: "Pesquisar cliente", identifier: "financial.tobill.search")
                        if let totals = loader.value?.totals {
                            FinKPIGrid {
                                OKPICard(title: "Honorários", value: BR.money(totals.honoraries), icon: .moneyBill, tone: .primary)
                                OKPICard(title: "Despesas", value: BR.money(totals.expenses), icon: .receipt, tone: .warning)
                                OKPICard(title: "Total a faturar", value: BR.money(totals.total), icon: .handHoldingUsd, tone: .success)
                            }
                        }
                    }
                    .padding(.horizontal, OSpace.page)
                    .padding(.vertical, OSpace.sm)
                    .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
                    content(loader)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable { await loader.load() }
            } else {
                OLoadingView()
            }
        }
        .background(Color.oBackground)
        .task(id: query) {
            if loader != nil {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
            }
            let service = FinancialService(client: session.client)
            let q = query
            let newLoader = Loader { try await service.toBill(q: q) }
            loader = newLoader
            await newLoader.load()
        }
        .onChange(of: ChangeFeed.shared.version(for: .financial)) { _, _ in
            Task { await loader?.load() }
        }
    }

    @ViewBuilder
    private func content(_ loader: Loader<FinToBillList>) -> some View {
        switch loader.state {
        case .idle, .loading:
            OSkeletonList(rows: 4).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await loader.load() }.listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .loaded(list):
            if list.items.isEmpty {
                OEmptyState(icon: .checkCircle, title: "Nada a faturar", message: "Honorários e despesas a faturar aparecem aqui, agrupados por cliente.")
                    .listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            } else {
                ForEach(list.items) { row in
                    NavigationLink {
                        FinNewBillView(clientId: row.clientId, clientName: row.clientName, lookups: lookups)
                    } label: {
                        OListRow(row.clientName, subtitle: "Honorários \(BR.money(row.honoraries)) · Despesas \(BR.money(row.expenses))",
                                 detail: FinFmt.plural(row.itemsCount, "item", "itens")) {
                            OAvatar(name: row.clientName, size: 36)
                        } trailing: {
                            Text(BR.money(row.total)).font(.oCalloutMedium).monospacedDigit().foregroundStyle(Color.oText)
                        }
                    }
                    .listRowBackground(Color.oBackground)
                    .listRowSeparatorTint(Color.oBorderSubtle)
                }
            }
        }
    }
}

/// Emissão da fatura de um cliente: escolha dos itens, prévia das retenções, vencimento e observações.
private struct FinNewBillView: View {
    let clientId: String
    let clientName: String
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var loader: Loader<FinToBillClient>?
    @State private var honoraryIds: Set<String> = []
    @State private var expenseIds: Set<String> = []
    @State private var preview: FinBillPreview?
    @State private var dueDate = Date()
    @State private var notes = ""
    @State private var runner = ActionRunner()
    @State private var selectedOnce = false

    private var perms: FinPerms { session.finPerms }
    private var selectionKey: String { honoraryIds.sorted().joined(separator: ",") + "|" + expenseIds.sorted().joined(separator: ",") }

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { data in content(data) }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle(clientName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let service = FinancialService(client: session.client)
                let id = clientId
                let newLoader = Loader { try await service.toBillClient(id) }
                loader = newLoader
                dueDate = perms.today.adding(days: 10).localDate
                await newLoader.load()
                if let data = newLoader.value, !selectedOnce {
                    selectedOnce = true
                    honoraryIds = Set(data.honoraries.map(\.id))
                    expenseIds = Set(data.expenses.map(\.id))
                }
            }
        }
        .task(id: selectionKey) { await loadPreview() }
    }

    private func content(_ data: FinToBillClient) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                if let error = runner.error { OBanner(error.userMessage, tone: .danger) }
                if !data.honoraries.isEmpty {
                    OSectionCard("Honorários", icon: .moneyBill) {
                        VStack(spacing: 0) {
                            ForEach(Array(data.honoraries.enumerated()), id: \.offset) { index, h in
                                if index > 0 { ODivider() }
                                FinBillItemToggle(title: h.description, subtitle: h.dueDate.map { "Vence em \(BR.date($0))" } ?? h.statusLabel,
                                                  value: h.value, isOn: binding(h.id, in: $honoraryIds))
                            }
                        }
                    }
                }
                if !data.expenses.isEmpty {
                    OSectionCard("Despesas", icon: .receipt) {
                        VStack(spacing: 0) {
                            ForEach(Array(data.expenses.enumerated()), id: \.offset) { index, e in
                                if index > 0 { ODivider() }
                                FinBillItemToggle(title: e.description, subtitle: "\(e.isAdvance ? "Adiantamento" : "Despesa") · \(BR.date(e.date))",
                                                  value: e.value, isOn: binding(e.id, in: $expenseIds))
                            }
                        }
                    }
                }
                if let preview { previewCard(preview) }
                OSectionCard("Fatura", icon: .calendar) {
                    VStack(alignment: .leading, spacing: OSpace.md) {
                        ODateField("Vencimento", date: $dueDate, required: true, error: runner.message(for: "dueDate"))
                        OTextArea("Observações", text: $notes, placeholder: "Aparecem no PDF da fatura", minHeight: 72)
                    }
                }
                if perms.canWrite {
                    OButton("Gerar fatura", icon: .receipt, fullWidth: true, isLoading: runner.isRunning) { Task { await create() } }
                        .disabled(honoraryIds.isEmpty && expenseIds.isEmpty)
                        .accessibilityIdentifier("financial.bill.create")
                }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
    }

    private func previewCard(_ p: FinBillPreview) -> some View {
        OSectionCard("Resumo", icon: .calculator) {
            VStack(spacing: 0) {
                FinTotalLine(label: "Honorários", value: BR.money(p.honoraries))
                FinTotalLine(label: "Despesas", value: BR.money(p.expenses))
                FinTotalLine(label: "Valor bruto", value: BR.money(p.gross))
                ForEach(Array((p.taxes.items ?? []).enumerated()), id: \.offset) { _, tax in
                    if tax.applied {
                        FinTotalLine(label: "\(tax.name) (\(FinFmt.percent(tax.pct.double)))", value: "− " + BR.money(tax.value.double), color: .oDangerText)
                    }
                }
                ODivider()
                FinTotalLine(label: "Valor líquido", value: BR.money(p.net), bold: true)
            }
        }
    }

    private func binding(_ id: String, in set: Binding<Set<String>>) -> Binding<Bool> {
        Binding(get: { set.wrappedValue.contains(id) }, set: { on in
            if on { set.wrappedValue.insert(id) } else { set.wrappedValue.remove(id) }
        })
    }

    private func loadPreview() async {
        guard selectedOnce, !(honoraryIds.isEmpty && expenseIds.isEmpty) else { preview = nil; return }
        let service = FinancialService(client: session.client)
        preview = try? await service.previewBill(clientId: clientId, honoraryIds: Array(honoraryIds), expenseIds: Array(expenseIds))
    }

    private func create() async {
        let service = FinancialService(client: session.client)
        let id = clientId
        let honoraries = Array(honoraryIds)
        let expenses = Array(expenseIds)
        let day = dueDate.finLocal
        let text = notes
        var bill: FinBill?
        let ok = await runner.run { _ in
            bill = try await service.createBill(clientId: id, honoraryIds: honoraries, expenseIds: expenses, dueDate: day, notes: text)
        }
        guard ok, let bill else { return }
        toasts.success("Fatura nº \(bill.number) gerada.")
        ChangeFeed.shared.bump(.financial)
        dismiss()
    }
}

private struct FinBillItemToggle: View {
    let title: String
    let subtitle: String
    let value: String?
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: OSpace.md) {
                IconView(isOn ? .checkSquare : .square, size: 20).foregroundStyle(isOn ? Color.oPrimary : Color.oTextMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.oCallout).foregroundStyle(Color.oText).multilineTextAlignment(.leading)
                    Text(subtitle).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                Spacer(minLength: OSpace.sm)
                Text(BR.money(value)).font(.oCallout).monospacedDigit().foregroundStyle(Color.oText)
            }
            .padding(.vertical, OSpace.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Detalhe da fatura

private enum FinBillSheet: Identifiable {
    case pay, emitCharge
    var id: Int { hashValue }
}

struct FinBillDetailView: View {
    let billId: String
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: Loader<FinBill>?
    @State private var charge: FinChargeResult?
    @State private var sheet: FinBillSheet?
    @State private var confirmCancel = false
    @State private var confirmReopen = false
    @State private var confirmCancelCharge = false
    @State private var previewer = FilePreviewer()

    private var perms: FinPerms { session.finPerms }
    private var service: FinancialService { FinancialService(client: session.client) }

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { bill in content(bill) }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle(loader?.value.map { "Fatura nº \($0.number)" } ?? "Fatura")
        .navigationBarTitleDisplayMode(.inline)
        .filePreview(previewer)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let bill = loader?.value { actionsMenu(bill) }
            }
        }
        .task {
            if loader == nil {
                let service = self.service
                let id = billId
                let newLoader = Loader { try await service.bill(id) }
                loader = newLoader
                await newLoader.load()
            }
            await loadCharge()
        }
        .sheet(item: $sheet) { item in sheetContent(item) }
        .confirmationDialog("Cancelar fatura?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Cancelar fatura", role: .destructive) { Task { await run("Fatura cancelada.") { try await $0.cancelBill(billId) } } }
            Button("Voltar", role: .cancel) {}
        } message: { Text("Os honorários e despesas voltam a ficar a faturar.") }
        .confirmationDialog("Reabrir fatura?", isPresented: $confirmReopen, titleVisibility: .visible) {
            Button("Reabrir fatura") { Task { await run("Fatura reaberta.") { try await $0.reopenBill(billId) } } }
            Button("Voltar", role: .cancel) {}
        } message: { Text("A baixa da fatura é desfeita e ela volta a ficar em aberto.") }
        .confirmationDialog("Cancelar cobrança?", isPresented: $confirmCancelCharge, titleVisibility: .visible) {
            Button("Cancelar cobrança", role: .destructive) { Task { await cancelCharge() } }
            Button("Voltar", role: .cancel) {}
        }
    }

    private func content(_ bill: FinBill) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                FinDetailHeader(title: bill.client?.name ?? "Fatura", value: BR.money(bill.netValue), subtitle: "Fatura nº \(bill.number)") {
                    OBadge(bill.label, tone: FinTone.bill(bill.status))
                }
                .oCard()
                OSectionCard("Dados da fatura", icon: .receipt) {
                    VStack(alignment: .leading, spacing: OSpace.md) {
                        NavigationLink(value: AppRoute.contact(id: bill.clientId)) {
                            FinLinkRow(label: "Cliente", value: bill.client?.name ?? "Cliente", icon: .user)
                        }
                        .buttonStyle(.plain)
                        OInfoRow("Emissão", BR.date(bill.issueDate), icon: .calendar)
                        OInfoRow("Vencimento", BR.date(bill.dueDate), icon: .clock)
                        if let paid = bill.paidAt { OInfoRow("Pagamento", BR.date(paid), icon: .calendarCheck) }
                        if let notes = bill.notes, !notes.isEmpty { OInfoRow("Observações", notes, icon: .commentAlt) }
                        if let entryId = bill.entryId {
                            NavigationLink(value: AppRoute.financialEntry(id: entryId)) {
                                FinLinkRow(label: "Lançamento", value: "Abrir o lançamento da fatura", icon: .exchange)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                totalsCard(bill)
                itemsCard(bill)
                if let current = charge ?? bill.charge {
                    FinChargeResultCard(charge: current, onCancel: perms.canWrite && bill.isOpen ? { confirmCancelCharge = true } : nil)
                }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable {
            await loader?.load()
            await loadCharge()
        }
    }

    private func totalsCard(_ bill: FinBill) -> some View {
        OSectionCard("Valores", icon: .calculator) {
            VStack(spacing: 0) {
                FinTotalLine(label: "Valor bruto", value: BR.money(bill.grossValue))
                ForEach(Array((bill.taxes?.items ?? []).enumerated()), id: \.offset) { _, tax in
                    if tax.applied {
                        FinTotalLine(label: "\(tax.name) (\(FinFmt.percent(tax.pct.double)))", value: "− " + BR.money(tax.value.double), color: .oDangerText)
                    }
                }
                if bill.taxes?.simplesNacional == true {
                    Text("Optante pelo Simples Nacional: sem retenções.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                }
                ODivider()
                FinTotalLine(label: "Valor líquido", value: BR.money(bill.netValue), bold: true)
            }
        }
    }

    @ViewBuilder
    private func itemsCard(_ bill: FinBill) -> some View {
        let honoraries = bill.honoraries ?? []
        let expenses = bill.expenses ?? []
        if !honoraries.isEmpty || !expenses.isEmpty {
            OSectionCard("Itens", icon: .listUl) {
                VStack(spacing: 0) {
                    ForEach(Array(honoraries.enumerated()), id: \.offset) { index, h in
                        if index > 0 { ODivider() }
                        FinTotalLine(label: h.description, value: BR.money(h.value))
                    }
                    if !honoraries.isEmpty && !expenses.isEmpty { ODivider() }
                    ForEach(Array(expenses.enumerated()), id: \.offset) { index, e in
                        if index > 0 { ODivider() }
                        FinTotalLine(label: "\(e.description) · \(BR.date(e.date))", value: BR.money(e.value))
                    }
                }
            }
        }
    }

    private func actionsMenu(_ bill: FinBill) -> some View {
        Menu {
            Button { Task { await pdf(bill, layout: "grouped") } } label: { Label("Baixar PDF", icon: .filePdf) }
            Button { Task { await pdf(bill, layout: "separated") } } label: { Label("PDF com itens separados", icon: .fileAlt) }
            if perms.canWrite {
                if bill.isOpen {
                    Button { sheet = .pay } label: { Label("Marcar como paga", icon: .check) }
                    if (charge ?? bill.charge) == nil {
                        Button { sheet = .emitCharge } label: { Label("Emitir cobrança", icon: .qrcode) }
                    }
                    Button(role: .destructive) { confirmCancel = true } label: { Label("Cancelar fatura", icon: .ban) }
                } else if bill.status == "PAID" {
                    Button { confirmReopen = true } label: { Label("Reabrir fatura", icon: .undo) }
                }
            }
        } label: {
            IconView(.ellipsisV, size: 20)
        }
        .accessibilityLabel("Ações da fatura")
        .accessibilityIdentifier("financial.bill.actions")
    }

    @ViewBuilder
    private func sheetContent(_ item: FinBillSheet) -> some View {
        switch item {
        case .pay:
            if let bill = loader?.value {
                FinBillPaySheet(bill: bill, lookups: lookups) { updated in loader?.set(updated) }
            }
        case .emitCharge:
            FinEmitChargeSheet(defaultDueDate: max(loader?.value?.dueDate ?? perms.today, perms.today)) { billingType, dueDate, notify in
                let service = FinancialService(client: session.client)
                charge = try await service.chargeBill(billId, billingType: billingType, dueDate: dueDate, notifyClient: notify)
                await loader?.load()
            }
        }
    }

    private func loadCharge() async {
        guard loader?.value?.chargeExternalId != nil else { return }
        if let result = try? await service.billCharge(billId) { charge = result }
    }

    private func run(_ message: String, _ action: (FinancialService) async throws -> FinBill) async {
        do {
            loader?.set(try await action(service))
            toasts.success(message)
            ChangeFeed.shared.bump(.financial)
        } catch {
            toasts.error(error)
        }
    }

    private func cancelCharge() async {
        do {
            try await service.cancelBillCharge(billId)
            charge = nil
            await loader?.load()
            toasts.success("Cobrança cancelada.")
            ChangeFeed.shared.bump(.charges)
        } catch {
            toasts.error(error)
        }
    }

    private func pdf(_ bill: FinBill, layout: String) async {
        let service = self.service
        let id = bill.id
        let number = bill.number
        await previewer.open({ try await service.billPDF(id, layout: layout, number: number) }, toasts: toasts)
    }
}

/// Baixa da fatura: data e conta.
private struct FinBillPaySheet: View {
    let bill: FinBill
    let lookups: FinLookupStore
    var onDone: (FinBill) -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var date = Date()
    @State private var accountId = ""
    @State private var ready = false

    var body: some View {
        OFormSheet("Marcar como paga", confirmTitle: "Confirmar", isSaving: runner.isRunning, canConfirm: !accountId.isEmpty,
                   error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            Text("Fatura nº \(bill.number) · \(BR.money(bill.netValue))").font(.oHeadline).foregroundStyle(Color.oText)
            ODateField("Paga em", date: $date, required: true, error: runner.message(for: "date"))
            OSelectField("Conta", selection: $accountId, options: lookups.accountOptions(current: accountId), required: true,
                         error: runner.message(for: "accountId"))
        }
        .onAppear {
            guard !ready else { return }
            ready = true
            date = session.finPerms.today.localDate
            accountId = bill.entry?.accountId ?? lookups.defaultAccount?.id ?? ""
        }
    }

    private func save() async {
        let service = FinancialService(client: session.client)
        let id = bill.id
        let day = date.finLocal
        let account = accountId
        var updated: FinBill?
        let ok = await runner.run { _ in updated = try await service.markBillPaid(id, date: day, accountId: account) }
        guard ok, let updated else { return }
        toasts.success("Fatura marcada como paga.")
        ChangeFeed.shared.bump(.financial)
        onDone(updated)
        dismiss()
    }
}
