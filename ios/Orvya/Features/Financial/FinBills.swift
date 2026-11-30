import OrvyaKit
import SwiftUI

/// Faturas (Central de cobrança): A faturar | Faturas emitidas.
struct FinBillsSection: View {
    let lookups: FinLookups
    @State private var view = "to-bill"

    var body: some View {
        VStack(spacing: 0) {
            Picker("Central de cobrança", selection: $view) {
                Text("A faturar").tag("to-bill")
                Text("Faturas emitidas").tag("issued")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .accessibilityIdentifier("financial.faturas.visao")
            if view == "to-bill" {
                FinToBillListView(lookups: lookups)
            } else {
                FinIssuedBills(lookups: lookups)
            }
        }
        .background(Color.orvyaCanvas)
    }
}

// MARK: - A faturar

struct FinToBillListView: View {
    let lookups: FinLookups
    @Environment(SessionStore.self) private var session
    @State private var state = FinState<FinToBillList>()
    @State private var q = ""

    var body: some View {
        List {
            Group {
                if let data = state.value {
                    let rows = data.items.filter { q.isEmpty || $0.clientName.localizedCaseInsensitiveContains(q) }
                    Section {
                        FinKpiGrid {
                            FinKpi(label: "Honorários", value: BR.money(data.totals.honoraries))
                            FinKpi(label: "Despesas", value: BR.money(data.totals.expenses))
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 8, leading: OrvyaLayout.margin, bottom: 8, trailing: OrvyaLayout.margin))
                    }
                    if rows.isEmpty {
                        // Com a busca, o vazio é "nenhum cliente encontrado", e não "nada a faturar".
                        EmptyStateView(title: q.isEmpty ? "Nenhum item a faturar" : "Nenhum cliente encontrado",
                                       message: q.isEmpty ? "Honorários e despesas ficam aqui até entrarem numa fatura." : "Ajuste a busca.", systemImage: "doc.text")
                            .listRowBackground(Color.clear)
                    } else {
                        Section("Clientes") {
                            ForEach(rows) { r in
                                NavigationLink {
                                    FinToBillClientView(clientId: r.clientId, clientName: r.clientName, lookups: lookups) { Task { await load() } }
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(r.clientName).font(.orvya(.body, weight: .medium))
                                            Text("\(r.itemsCount) \(r.itemsCount == 1 ? "item" : "itens") · honorários \(BR.money(r.honoraries)) · despesas \(BR.money(r.expenses))")
                                                .font(.orvya(.caption)).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(BR.money(r.total)).font(.orvya(.body).monospacedDigit().weight(.semibold))
                                    }
                                }
                            }
                        }
                    }
                } else if let error = state.error {
                    ErrorStateView(error: error) { await load() }
                        .listRowBackground(Color.clear)
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .orvyaSearch(text: $q, prompt: "Buscar faturamentos")
        .task { await load() }
        .refreshable { await load() }
        .accessibilityIdentifier("financial.afaturar")
    }

    private func load() async {
        await state.load { try await session.finService.toBill() }
    }
}

/// Itens a faturar de um cliente: seleção de honorários e despesas e "Gerar fatura".
struct FinToBillClientView: View {
    let clientId: String
    let clientName: String
    let lookups: FinLookups
    var onIssued: () -> Void

    @Environment(SessionStore.self) private var session
    @State private var state = FinState<FinToBillClient>()
    @State private var honoraries = Set<String>()
    @State private var expenses = Set<String>()
    @State private var generating = false
    @State private var issued: FinBill?

    var body: some View {
        Group {
            if let d = state.value {
                content(d)
            } else if let error = state.error {
                ErrorStateView(error: error) { await load() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(clientName)
        .navigationBarTitleDisplayMode(.inline)
        .task { if state.value == nil { await load() } }
        .sheet(isPresented: $generating) {
            FinGenerateBillSheet(clientId: clientId, clientName: clientName, honoraryIds: Array(honoraries), expenseIds: Array(expenses)) { bill in
                issued = bill
                onIssued()
                Task { await load() }
            }
        }
        .navigationDestination(item: $issued) { bill in FinBillDetailView(billId: bill.id, lookups: lookups) { onIssued() } }
    }

    private func content(_ d: FinToBillClient) -> some View {
        let honorarySum: Decimal = d.honoraries.filter { honoraries.contains($0.id) }.reduce(Decimal(0)) { $0 + Decimal(finAPI: $1.value) }
        let expenseSum: Decimal = d.expenses.filter { expenses.contains($0.id) }.reduce(Decimal(0)) { $0 + Decimal(finAPI: $1.value) }
        let sum = honorarySum + expenseSum
        let count = honoraries.count + expenses.count
        let canWrite = session.finAccess.canWrite
        return List {
            Group {
                if d.honoraries.isEmpty && d.expenses.isEmpty {
                    EmptyStateView(title: "Nenhum item a faturar para este cliente", systemImage: "doc.text")
                        .listRowBackground(Color.clear)
                }
                if !d.honoraries.isEmpty {
                    Section {
                        ForEach(d.honoraries) { h in
                            selectableRow(selected: honoraries.contains(h.id), title: h.description, sub: [BR.date(h.dueDate), h.matter?.label ?? h.consultation?.label ?? ""],
                                          value: h.value) { honoraries = toggled(honoraries, h.id) }
                        }
                    } header: {
                        HStack {
                            Text("Honorários")
                            Spacer()
                            Button(honoraries.count == d.honoraries.count ? "Limpar" : "Todos") {
                                honoraries = honoraries.count == d.honoraries.count ? [] : Set(d.honoraries.map(\.id))
                            }
                            .font(.orvya(.caption))
                        }
                    }
                }
                if !d.expenses.isEmpty {
                    Section {
                        ForEach(d.expenses) { e in
                            selectableRow(selected: expenses.contains(e.id), title: e.description, sub: [BR.date(e.date), e.matter?.label ?? e.consultation?.label ?? ""],
                                          value: e.value) { expenses = toggled(expenses, e.id) }
                        }
                    } header: {
                        HStack {
                            Text("Despesas (reembolso)")
                            Spacer()
                            Button(expenses.count == d.expenses.count ? "Limpar" : "Todas") {
                                expenses = expenses.count == d.expenses.count ? [] : Set(d.expenses.map(\.id))
                            }
                            .font(.orvya(.caption))
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        // O total escolhido e "Gerar fatura" fixos embaixo, na barra das folhas (botão azul em largura total).
        .orvyaBottomBar {
            VStack(alignment: .leading) {
                Text("\(count) \(count == 1 ? "item" : "itens")").font(.orvya(.caption)).foregroundStyle(.secondary)
                Text("\(BR.money(sum)) bruto").font(.orvya(.headline).monospacedDigit())
            }
            .layoutPriority(1)
            .accessibilityElement(children: .combine)
            Button("Gerar fatura") { generating = true }
                .buttonStyle(.orvyaPrimary)
                .disabled(count == 0 || !canWrite)
                .accessibilityIdentifier("financial.gerarFatura")
        }
    }

    private func selectableRow(selected: Bool, title: String, sub: [String], value: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.brandPrimary : Color.secondary)
                    .imageScale(.large)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.orvyaInk)
                    Text(sub.filter { !$0.isEmpty }.joined(separator: " · ")).font(.orvya(.caption)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(BR.money(value)).font(.orvya(.body).monospacedDigit()).foregroundStyle(Color.orvyaInk)
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func toggled(_ set: Set<String>, _ id: String) -> Set<String> {
        var out = set
        if out.contains(id) { out.remove(id) } else { out.insert(id) }
        return out
    }

    private func load() async {
        await state.load { try await session.finService.toBillClient(clientId) }
        if let d = state.value {
            let today = session.finAccess.today
            honoraries = Set(d.honoraries.filter { $0.dueDate.map { $0 <= today } ?? true }.map(\.id))
            expenses = Set(d.expenses.map(\.id))
        }
    }
}

/// "Gerar fatura": vencimento, observações e prévia das retenções.
struct FinGenerateBillSheet: View {
    let clientId: String
    let clientName: String
    let honoraryIds: [String]
    let expenseIds: [String]
    var onIssued: (FinBill) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var dueDate = LocalDate.today.adding(days: 10)
    @State private var notes = ""
    @State private var preview = FinState<FinBillPreview>()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    FinFormError(runner: runner)
                    Section {
                        DatePicker("Vencimento", selection: $dueDate.finDate, displayedComponents: .date)
                        TextField("Observações", text: $notes, prompt: Text("Aparecem na fatura impressa"), axis: .vertical)
                            .lineLimit(2...5)
                    } header: {
                        Text("Cliente: \(clientName)")
                    }
                    Section {
                        if let p = preview.value {
                            FinTotalRow(label: "Honorários", value: p.honoraries)
                            FinTotalRow(label: "Despesas (sem retenção)", value: p.expenses)
                            FinTotalRow(label: "Valor bruto", value: p.gross, bold: true)
                            ForEach(p.taxes.items ?? [], id: \.name) { t in
                                FinTotalRow(label: "Retenção \(t.name) (\(t.pct.raw.replacingOccurrences(of: ".", with: ","))%)\(t.applied ? "" : " — não aplicada")",
                                            value: t.applied ? t.value.raw : "0", negative: t.applied)
                            }
                            if p.taxes.simplesNacional == true { Text("Isento de retenções (Simples Nacional)").font(.orvya(.footnote)).foregroundStyle(.secondary) }
                            FinTotalRow(label: "Valor líquido", value: p.net, bold: true)
                        } else if let error = preview.error {
                            ErrorStateView(error: error) { await loadPreview() }
                        } else {
                            HStack { Spacer(); ProgressView(); Spacer() }
                        }
                    } header: {
                        Text("Resumo da fatura")
                    } footer: {
                        Text("Gera um lançamento \"A receber\" na conta padrão.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Gerar fatura")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(runner.isRunning) }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Gerar fatura", isEnabled: preview.value != nil, isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await create() }
            }
            .task {
                dueDate = session.finAccess.today.adding(days: 10)
                await loadPreview()
            }
        }
    }

    private func loadPreview() async {
        await preview.load { try await session.finService.previewBill(clientId: clientId, honoraryIds: honoraryIds, expenseIds: expenseIds) }
    }

    private func create() async {
        let svc = session.finService
        var bill: FinBill?
        let ok = await runner.run { _ in
            bill = try await svc.createBill(clientId: clientId, honoraryIds: honoraryIds, expenseIds: expenseIds, dueDate: dueDate, notes: notes)
        }
        guard ok, let bill else { return }
        toasts.success("Fatura nº \(bill.number) gerada.")
        dismiss()
        onIssued(bill)
    }
}

struct FinTotalRow: View {
    let label: String
    let value: String?
    var bold = false
    var negative = false

    var body: some View {
        HStack {
            Text(label).font(.orvya(.body, weight: bold ? .semibold : .regular))
            Spacer()
            Text((negative ? "− " : "") + BR.money(value)).font(.orvya(.body, weight: bold ? .semibold : .regular).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Faturas emitidas

struct FinIssuedBills: View {
    let lookups: FinLookups
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var year: Int
    @State private var month: Int
    @State private var status = ""
    @State private var q = ""
    @State private var state = FinState<FinBillList>()
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var bulkPaying = false
    @State private var confirmReopen = false
    @State private var confirmCancel = false
    @State private var paying: FinBill?
    @State private var files: FinFilesSheet?
    @State private var previewer = FilePreviewer()
    @State private var running = false

    init(lookups: FinLookups) {
        self.lookups = lookups
        let today = LocalDate(Date(), timeZone: .saoPaulo)
        _year = State(initialValue: today.year)
        _month = State(initialValue: today.month)
    }

    private var key: String { "\(year)-\(month)-\(status)" }

    var body: some View {
        List(selection: $selection) {
            Group {
                Section {
                    FinMonthNav(year: $year, month: $month)
                    if let t = state.value {
                        Text("\(t.count) \(t.count == 1 ? "fatura" : "faturas") · \(BR.money(t.totals.net)) líquido · \(BR.money(t.totals.paid)) pago")
                            .font(.orvya(.footnote)).foregroundStyle(.secondary)
                    }
                }
                .selectionDisabled()
                if state.value != nil {
                    let rows = visibleBills
                    if rows.isEmpty {
                        // Com a busca ou a situação, o vazio é "nenhuma encontrada", e não "nenhuma emitida no mês".
                        let filtered = !q.isEmpty || !status.isEmpty
                        EmptyStateView(title: filtered ? "Nenhuma fatura encontrada" : "Nenhuma fatura emitida neste mês",
                                       message: filtered ? "Ajuste a busca ou a situação." : "Gere faturas a partir da aba A faturar.", systemImage: "doc.text")
                            .listRowBackground(Color.clear)
                            .selectionDisabled()
                    }
                    ForEach(rows) { b in
                        NavigationLink {
                            FinBillDetailView(billId: b.id, lookups: lookups) { Task { await load() } }
                        } label: {
                            FinBillRow(bill: b)
                        }
                        .tag(b.id)
                        .contextMenu { rowMenu(b) }
                        .swipeActions {
                            if session.finAccess.canWrite && b.isOpen && b.chargeExternalId == nil {
                                Button { paying = b } label: { Label("Paga", systemImage: OrvyaIcon.complete) }.tint(Color.statusSuccess)
                            }
                        }
                    }
                } else if let error = state.error {
                    ErrorStateView(error: error) { await load() }
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("financial.faturas")
        .environment(\.editMode, $editMode)
        .orvyaSearch(text: $q, prompt: "Buscar faturas")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) { Group {
                if editMode.isEditing {
                    Button("OK") {
                        editMode = .inactive
                        selection = []
                    }
                    .accessibilityIdentifier("financial.faturas.selecaoFim")
                } else {
                    // Sem o filtro de situação (saiu do Financeiro em 30/11/2026, decisão do dono do produto).
                    if !visibleBills.isEmpty {
                        Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                            .accessibilityIdentifier("financial.faturas.selecionar")
                    }
                }
            }.orvyaHeaderTint() }
        }
        .safeAreaInset(edge: .bottom) { if editMode.isEditing { bulkBar } }
        .task(id: key) { await load() }
        .refreshable { await load() }
        .filePreview(previewer)
        .sheet(item: $files) { $0 }
        .sheet(item: $paying) { b in
            FinSettleSheet(title: "Marcar como paga", confirmLabel: "Confirmar pagamento", defaultAccountId: b.entry?.accountId, accounts: lookups.activeAccounts) { date, accountId in
                await markPaid(b, date: date, accountId: accountId)
            }
        }
        .sheet(isPresented: $bulkPaying) {
            FinSettleSheet(title: "Marcar como pagas", confirmLabel: "Confirmar pagamentos", defaultAccountId: nil, accounts: lookups.activeAccounts) { date, accountId in
                Task { await bulk(.paid(date, accountId)) }
                return true
            }
        }
        .confirmationDialog("Desfazer pagamentos?", isPresented: $confirmReopen, titleVisibility: .visible) {
            Button("Desfazer pagamentos") { Task { await bulk(.reopen) } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("As faturas voltarão a ficar em aberto. Pagamentos no provedor precisam ser tratados no fluxo de estorno.") }
        .confirmationDialog("Cancelar faturas?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Cancelar faturas", role: .destructive) { Task { await bulk(.cancel) } }
            Button("Voltar", role: .cancel) {}
        } message: { Text("Os itens voltarão para A faturar e os lançamentos a receber serão excluídos. Os números das faturas não serão reutilizados.") }
    }

    @ViewBuilder
    private func rowMenu(_ b: FinBill) -> some View {
        Button { Task { await previewer.open({ try await session.finService.billPDF(b.id, layout: "grouped", number: b.number) }, toasts: toasts) } } label: {
            Label("Imprimir agrupada", systemImage: "printer")
        }
        Button { Task { await previewer.open({ try await session.finService.billPDF(b.id, layout: "separated", number: b.number) }, toasts: toasts) } } label: {
            Label("Imprimir separada", systemImage: "printer")
        }
        if session.finAccess.canWrite && b.isOpen && b.chargeExternalId == nil {
            Button { paying = b } label: { Label("Marcar como paga", systemImage: OrvyaIcon.complete) }
        }
    }

    private var bulkBar: some View {
        // "Selecionar todas" pega só as faturas visíveis: com a busca, as escondidas não entram nas ações em lote.
        let visible = Set(visibleBills.map(\.id))
        let allSelected = !visible.isEmpty && visible.isSubset(of: selection)
        return HStack {
            Button(allSelected ? "Limpar seleção" : "Selecionar todas") {
                selection = allSelected ? [] : visible
            }
            .disabled(visible.isEmpty)
            Spacer()
            Menu {
                Button { Task { await downloadPDFs("grouped") } } label: { Label("Baixar faturas agrupadas", systemImage: "arrow.down.doc") }
                Button { Task { await downloadPDFs("separated") } } label: { Label("Baixar faturas separadas", systemImage: "arrow.down.doc") }
                if session.finAccess.canWrite {
                    Button { bulkPaying = true } label: { Label("Marcar como pagas", systemImage: OrvyaIcon.complete) }
                    Button { confirmReopen = true } label: { Label("Desfazer pagamentos", systemImage: OrvyaIcon.reopen) }
                    Button(role: .destructive) { confirmCancel = true } label: { DestructiveLabel("Cancelar faturas", systemImage: "xmark") }
                }
            } label: {
                Label("Ações (\(selectedBills.count))", systemImage: OrvyaIcon.more)
            }
            .disabled(selectedBills.isEmpty || running)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        // Barra opaca com a linha fina do web por cima (sem o material translúcido).
        .background(Color.orvyaCanvas)
        .overlay(alignment: .top) { OrvyaDivider() }
    }

    private func load() async {
        let m = String(format: "%04d-%02d", year, month)
        let st = status.isEmpty ? [] : [status]
        await state.load { try await session.finService.bills(month: m, status: st) }
        selection = []
    }

    private func markPaid(_ b: FinBill, date: LocalDate, accountId: String?) async -> Bool {
        do {
            _ = try await session.finService.markBillPaid(b.id, date: date, accountId: accountId)
            toasts.success("Fatura marcada como paga.")
            await load()
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    /// Faturas do mês que passam pela busca (cliente ou número).
    private var visibleBills: [FinBill] {
        (state.value?.items ?? []).filter { q.isEmpty || ($0.client?.name ?? "").localizedCaseInsensitiveContains(q) || String($0.number) == q.trimmingCharacters(in: .whitespaces) }
    }

    /// Faturas marcadas e visíveis: as ações em lote não alcançam as que a busca esconde.
    private var selectedBills: [FinBill] { visibleBills.filter { selection.contains($0.id) } }

    private func downloadPDFs(_ layout: String) async {
        running = true
        defer { running = false }
        var urls: [URL] = []
        for b in selectedBills {
            do {
                let file = try await session.finService.billPDF(b.id, layout: layout, number: b.number)
                urls.append(try TemporaryFiles.write(file))
            } catch {
                toasts.error(error)
            }
        }
        if !urls.isEmpty { files = FinFilesSheet(title: "Faturas", urls: urls) }
    }

    private enum Bulk { case paid(LocalDate, String?), reopen, cancel }

    private func bulk(_ action: Bulk) async {
        let rows: [FinBill]
        switch action {
        case .paid: rows = selectedBills.filter { $0.isOpen && $0.chargeExternalId == nil }
        case .reopen: rows = selectedBills.filter { $0.status == "PAID" }
        case .cancel: rows = selectedBills.filter(\.isOpen)
        }
        guard !rows.isEmpty else {
            toasts.error("Nenhuma das faturas selecionadas aceita esta ação.")
            return
        }
        running = true
        defer { running = false }
        var ok = 0
        var firstError: Error?
        for b in rows {
            do {
                switch action {
                case let .paid(date, accountId): _ = try await session.finService.markBillPaid(b.id, date: date, accountId: accountId)
                case .reopen: _ = try await session.finService.reopenBill(b.id)
                case .cancel: _ = try await session.finService.cancelBill(b.id)
                }
                ok += 1
            } catch {
                firstError = firstError ?? error
            }
        }
        if ok == rows.count {
            toasts.success(ok == 1 ? "1 fatura processada." : "\(ok) faturas processadas.")
        } else {
            toasts.error("\(ok) de \(rows.count) faturas processadas. \((firstError as? APIError)?.userMessage ?? "")")
        }
        editMode = .inactive
        await load()
    }
}

struct FinBillRow: View {
    let bill: FinBill

    private var dates: String {
        var s = "Vencimento " + BR.date(bill.dueDate)
        if let paid = bill.paidAt { s += " · pago em " + BR.date(paid) }
        return s
    }

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nº \(bill.number) · \(bill.client?.name ?? "")").font(.orvya(.body, weight: .medium)).lineLimit(2)
                Text(dates).font(.orvya(.caption)).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    StatusBadge(text: bill.label, tone: .finBill(bill.status))
                    if let cs = bill.chargeStatus { StatusBadge(text: "Cobrança: \(FinChargeLabels.status(cs))", tone: .info) }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(BR.money(bill.netValue)).font(.orvya(.body).monospacedDigit().weight(.semibold))
                if Decimal(finAPI: bill.netValue) != Decimal(finAPI: bill.grossValue) {
                    Text("bruto \(BR.money(bill.grossValue))").font(.orvya(.caption2)).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Detalhe da fatura: itens, retenções, cobrança e ações (pagar, desfazer, cancelar, emitir boleto/Pix, PDF).
struct FinBillDetailView: View {
    let billId: String
    let lookups: FinLookups
    var onChange: () -> Void = {}

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var state = FinState<FinBill>()
    @State private var paying = false
    @State private var confirmCancel = false
    @State private var confirmReopen = false
    @State private var emitted: FinChargeResult?
    @State private var previewer = FilePreviewer()
    @State private var running = false

    var body: some View {
        Group {
            if let b = state.value {
                content(b)
            } else if let error = state.error {
                ErrorStateView(error: error) { await load() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(state.value.map { "Fatura nº \($0.number)" } ?? "Fatura")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .filePreview(previewer)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Menu {
                    Button("Agrupada") { printPDF("grouped") }
                    Button("Separada") { printPDF("separated") }
                } label: { Label("Imprimir", systemImage: "printer") }
                    .disabled(state.value == nil)
                    .accessibilityIdentifier("financial.imprimir")
            }.orvyaHeaderTint() }
        }
        .sheet(isPresented: $paying) {
            if let b = state.value {
                FinSettleSheet(title: "Marcar como paga", confirmLabel: "Confirmar pagamento", defaultAccountId: b.entry?.accountId, accounts: lookups.activeAccounts) { date, accountId in
                    await act("mark-paid") { try await session.finService.markBillPaid(billId, date: date, accountId: accountId) }
                }
            }
        }
        .sheet(item: $emitted) { FinChargeResultSheet(charge: $0) }
        .confirmationDialog(state.value.map { "Cancelar a fatura nº \($0.number)?" } ?? "Cancelar a fatura?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Cancelar fatura", role: .destructive) { Task { _ = await act("cancel") { try await session.finService.cancelBill(billId) } } }
            Button("Voltar", role: .cancel) {}
        } message: { Text("Os itens voltam para \"A faturar\" e o lançamento a receber é excluído. O número não será reutilizado.") }
        .confirmationDialog(state.value.map { "Desfazer pagamento da fatura nº \($0.number)?" } ?? "Desfazer pagamento?", isPresented: $confirmReopen, titleVisibility: .visible) {
            Button("Desfazer pagamento") { Task { _ = await act("reopen") { try await session.finService.reopenBill(billId) } } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("A fatura voltará a ficar em aberto. Pagamentos no provedor precisam ser tratados no fluxo de estorno.") }
    }

    private func content(_ b: FinBill) -> some View {
        let canWrite = session.finAccess.canWrite
        return List {
            Group {
                Section {
                    LabeledContent("Situação") { StatusBadge(text: b.label, tone: .finBill(b.status)) }
                    InfoRow(label: "Cliente", value: b.client?.name)
                    InfoRow(label: "Emissão", value: BR.date(b.issueDate))
                    InfoRow(label: "Vencimento", value: BR.date(b.dueDate))
                    InfoRow(label: "Pagamento", value: b.paidAt.map { BR.date($0) } ?? "—")
                    InfoRow(label: "Conta", value: b.entry?.account?.name ?? lookups.account(b.entry?.accountId)?.name ?? "—")
                }
                Section("Itens da fatura") {
                    let items = FinBillItemRow.rows(b)
                    if items.isEmpty {
                        Text("Os itens desta fatura foram devolvidos para A faturar").foregroundStyle(.secondary)
                    }
                    ForEach(items) { it in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(it.description)
                                Text([it.type, it.date, it.matter].filter { !$0.isEmpty }.joined(separator: " · ")).font(.orvya(.caption)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(BR.money(it.value)).font(.orvya(.body).monospacedDigit())
                        }
                    }
                }
                Section("Totais") {
                    FinTotalRow(label: "Valor bruto", value: b.grossValue, bold: true)
                    ForEach((b.taxes?.items ?? []).filter(\.applied), id: \.name) { t in
                        FinTotalRow(label: "Retenção \(t.name) (\(t.pct.raw.replacingOccurrences(of: ".", with: ","))%)", value: t.value.raw, negative: true)
                    }
                    if b.taxes?.simplesNacional == true { Text("Sem retenções (Simples Nacional)").font(.orvya(.footnote)).foregroundStyle(.secondary) }
                    FinTotalRow(label: "Valor líquido", value: b.netValue, bold: true)
                }
                if let notes = b.notes, !notes.isEmpty {
                    Section("Observações") { Text(notes) }
                }
                if let c = b.charge { FinChargeInfoSection(charge: c) }
                if b.isOpen && b.charge == nil, let acc = b.entry?.account, acc.chargeEnabled != true {
                    Section { Text("Credencie a conta \"\(acc.name)\" em Configurações › Contas para emitir boleto/Pix.").font(.orvya(.footnote)).foregroundStyle(.secondary) }
                }
                if canWrite {
                    Section {
                        if b.isOpen {
                            Button { paying = true } label: { Label("Marcar como paga", systemImage: OrvyaIcon.complete) }
                                .accessibilityIdentifier("financial.fatura.pagar")
                            if b.charge == nil {
                                Button { Task { await emit() } } label: { Label("Emitir boleto/Pix", systemImage: "qrcode") }
                                    .disabled(running)
                                    .accessibilityIdentifier("financial.fatura.boleto")
                            }
                        }
                        if b.status == "PAID" {
                            Button { confirmReopen = true } label: { Label("Desfazer pagamento", systemImage: OrvyaIcon.reopen) }
                        }
                        if b.isOpen {
                            Button(role: .destructive) { confirmCancel = true } label: { DestructiveLabel("Cancelar fatura", systemImage: "xmark") }
                                .accessibilityIdentifier("financial.fatura.cancelar")
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("financial.fatura.detalhe")
    }

    private func load() async {
        await state.load { try await session.finService.bill(billId) }
    }

    private func printPDF(_ layout: String) {
        let number = state.value?.number
        Task { await previewer.open({ try await session.finService.billPDF(billId, layout: layout, number: number) }, toasts: toasts) }
    }

    @discardableResult
    private func act(_ path: String, _ call: () async throws -> FinBill) async -> Bool {
        running = true
        defer { running = false }
        do {
            state.set(try await call())
            toasts.success(path == "mark-paid" ? "Fatura marcada como paga." : path == "cancel" ? "Fatura cancelada. Os itens voltaram para \"A faturar\"." : "Pagamento desfeito.")
            onChange()
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    private func emit() async {
        running = true
        defer { running = false }
        do {
            emitted = try await session.finService.chargeBill(billId, billingType: "UNDEFINED")
            toasts.success("Cobrança emitida.")
            await load()
            onChange()
        } catch {
            toasts.error(error)
        }
    }
}

/// Linha de item da fatura (honorário ou despesa).
struct FinBillItemRow: Identifiable {
    let id: String
    let type: String
    let date: String
    let description: String
    let matter: String
    let value: String?

    static func rows(_ b: FinBill) -> [FinBillItemRow] {
        var out: [FinBillItemRow] = []
        for h in b.honoraries ?? [] {
            out.append(FinBillItemRow(id: h.id, type: "Honorário", date: BR.date(h.dueDate), description: h.description, matter: h.matter?.label ?? "", value: h.value))
        }
        for e in b.expenses ?? [] {
            out.append(FinBillItemRow(id: e.id, type: "Despesa", date: BR.date(e.date), description: e.description, matter: e.matter?.label ?? "", value: e.value))
        }
        return out
    }
}
