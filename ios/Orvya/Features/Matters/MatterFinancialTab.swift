import OrvyaKit
import SwiftUI

/// Aba Financeiro do processo, nas seções do web: valores cadastrais (judicial), valores do processo (matérias com
/// correção e provisão) e lançamentos do escritório (honorários e despesas, só com acesso a honorários e o plano com
/// faturamento).
struct MatterFinancialTab: View {
    let overview: MatterOverview
    let model: MatterDetailModel
    let open: (MatterDetailSheet) -> Void
    @Environment(SessionStore.self) private var session
    @State private var section = ""

    private var m: MatterDetail { overview.matter }
    private var readOnly: Bool { session.me?.isReadOnly ?? false }
    private var canEdit: Bool { m.permissions.canEdit && !readOnly }
    private var canBill: Bool {
        (session.member?.can(.honorariesAccess) ?? false) && (session.me?.feature("billing") ?? false)
    }

    private var sections: [(String, String)] {
        var out: [(String, String)] = []
        if m.isLawsuit { out.append(("registered", "Valores cadastrais")) }
        out.append(("values", "Valores do processo"))
        if canBill { out.append(("records", "Lançamentos do escritório")) }
        return out
    }

    private var current: String {
        sections.contains { $0.0 == section } ? section : (sections.first?.0 ?? "values")
    }

    var body: some View {
        VStack(spacing: 0) {
            OChips(selection: Binding(get: { current }, set: { section = $0 }), options: sections)
                .background(Color.oBackground)
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    switch current {
                    case "registered":
                        registered
                    case "records":
                        MatterBillingRecords(overview: overview, model: model, open: open)
                    default:
                        MatterDemandsSection(matter: m, model: model, canEdit: canEdit, open: open)
                    }
                }
                .padding(OSpace.page)
                .oReadableWidth()
            }
            .refreshable { await model.refresh() }
        }
        .background(Color.oCanvas)
        .accessibilityIdentifier("matter.financial")
    }

    private var registered: some View {
        OSectionCard("Valores cadastrais", icon: .fileAlt) {
            if canEdit {
                Button { open(.edit) } label: {
                    IconView(.edit, size: 16).foregroundStyle(Color.oPrimaryText).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Editar valores cadastrais")
            }
        } content: {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OInfoRow("Valor da causa", MattersTexts.moneyOrNil(m.claimValue).map { BR.money($0) } ?? "Não informado")
                OInfoRow("Valor da condenação", MattersTexts.moneyOrNil(m.convictionValue).map { BR.money($0) } ?? "Não informado")
            }
        }
    }
}

// MARK: - Valores do processo

private struct MatterDemandsSection: View {
    let matter: MatterDetail
    let model: MatterDetailModel
    let canEdit: Bool
    let open: (MatterDetailSheet) -> Void
    @Environment(ToastCenter.self) private var toasts
    @State private var data: MatterDemandsResponse? = nil
    @State private var error: Error? = nil
    @State private var recalculating = false
    @State private var deleting: MatterDemand? = nil
    @State private var previewer = FilePreviewer()

    var body: some View {
        Group {
            if let data {
                content(data)
            } else if let error {
                OErrorState(error: error) { await load() }.frame(minHeight: 260)
            } else {
                OLoadingView().frame(minHeight: 200)
            }
        }
        .task(id: model.refreshToken) { await load() }
        .filePreview(previewer)
        .confirmationDialog("Excluir valor?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { d in
            Button("Excluir", role: .destructive) { Task { await delete(d) } }
            Button("Cancelar", role: .cancel) {}
        } message: { d in
            Text("“\(d.subject)” será excluído dos valores do processo.")
        }
    }

    private var editable: Bool { canEdit && (data?.matter.canEdit ?? true) }

    @ViewBuilder
    private func content(_ data: MatterDemandsResponse) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: OSpace.md), GridItem(.flexible(), spacing: OSpace.md)], spacing: OSpace.md) {
            OKPICard(title: "Valor original", value: BR.money(data.totals.original), icon: .dollarSign)
            OKPICard(title: "Valor corrigido", value: BR.money(data.totals.corrected), icon: .trendUp, tone: .success)
            OKPICard(title: "Provisão", value: BR.money(data.totals.provision), icon: .shield, tone: .warning)
            OKPICard(title: "Provisão corrigida", value: BR.money(data.totals.correctedProvision), icon: .shieldCheck, tone: .warning)
        }
        if let last = data.lastCorrectedAt {
            Text("Valores atualizados em \(BR.dateTime(last))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        HStack(spacing: OSpace.sm) {
            if editable {
                OButton("Adicionar valor", icon: .plus, size: .small) { open(.demand(nil)) }
                    .accessibilityIdentifier("matter.demands.add")
            }
            if !data.items.isEmpty {
                if editable {
                    OButton("Atualizar valores", icon: .syncAlt, variant: .secondary, size: .small, isLoading: recalculating) {
                        Task { await recalculate() }
                    }
                }
                OIconButton(.download, label: "Exportar valores (XLSX)", size: 18, tint: .oTextMuted) { export() }
            }
        }
        if data.items.isEmpty {
            OEmptyState(icon: .chartLine, title: "Nenhum valor cadastrado",
                        message: "Cadastre as matérias do processo para acompanhar o valor corrigido e a provisão.")
                .frame(minHeight: 220)
        } else {
            ORowGroup {
                ForEach(Array(data.items.enumerated()), id: \.element.id) { index, d in
                    if index > 0 { ODivider() }
                    demandRow(d)
                }
            }
        }
    }

    private func demandRow(_ d: MatterDemand) -> some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            VStack(alignment: .leading, spacing: 3) {
                Text(d.subject).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2)
                Text("Original \(BR.money(d.originalValue)) · base \(BR.date(d.baseDate))")
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
                if let corrected = d.correctedValue {
                    Text("Corrigido \(BR.money(corrected))").font(.oFootnote).foregroundStyle(Color.oSuccessText)
                }
                HStack(spacing: 6) {
                    if let risk = d.riskLabel { OBadge(risk, tone: .neutral) }
                    if d.indexMissing == true { OBadge("Índice sem série", tone: .warning) }
                    Text("Provisão \(BR.money(d.correctedProvisionValue))").font(.oCaption).foregroundStyle(Color.oTextSubtle)
                }
            }
            Spacer(minLength: 0)
            if editable {
                Menu {
                    Button { open(.demand(d)) } label: { Label("Editar", icon: .edit) }
                    Button(role: .destructive) { deleting = d } label: { Label("Excluir", icon: .trashAlt) }
                } label: {
                    IconView(.ellipsisV, size: 18).foregroundStyle(Color.oTextMuted).frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .accessibilityLabel("Ações do valor \(d.subject)")
            }
        }
        .padding(.vertical, OSpace.md)
    }

    private func load() async {
        do {
            data = try await model.service.demands(matter.id)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if data == nil { self.error = error }
        }
    }

    private func recalculate() async {
        recalculating = true
        defer { recalculating = false }
        let service = model.service
        let id = matter.id
        do {
            let r = try await service.recalculateDemands(id)
            if r.indexMissing {
                toasts.info("Valores atualizados. Algum índice ainda não tem a série do período; o valor ficou sem correção.")
            } else {
                toasts.success("Valores atualizados.")
            }
            await load()
        } catch {
            toasts.error(error)
        }
    }

    private func delete(_ d: MatterDemand) async {
        let service = model.service
        let id = matter.id
        if await mattersRun(toasts, success: "Valor excluído.", { try await service.deleteDemand(id, demandId: d.id) }) {
            await load()
        }
    }

    private func export() {
        let service = model.service
        let id = matter.id
        Task { await previewer.open({ try await service.exportDemands(id) }, toasts: toasts) }
    }
}

// MARK: - Lançamentos do escritório

private struct MatterBillingRecords: View {
    let overview: MatterOverview
    let model: MatterDetailModel
    let open: (MatterDetailSheet) -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var kind = "honoraries"
    @State private var honoraries: [MatterHonoraryRow] = []
    @State private var expenses: [MatterExpenseRow] = []
    @State private var loaded = false
    @State private var error: Error? = nil
    @State private var deletingHonorary: MatterHonoraryRow? = nil
    @State private var deletingExpense: MatterExpenseRow? = nil

    private var readOnly: Bool { session.me?.isReadOnly ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.lg) {
            totals
            HStack {
                Picker("Tipo de lançamento", selection: $kind) {
                    Text("Honorários").tag("honoraries")
                    Text("Despesas").tag("expenses")
                }
                .pickerStyle(.segmented)
                if !readOnly {
                    OIconButton(.plus, label: kind == "honoraries" ? "Adicionar honorário" : "Adicionar despesa", tint: .oPrimaryText, filled: true) {
                        open(kind == "honoraries" ? .honorary(nil) : .expense(nil))
                    }
                    .accessibilityIdentifier("matter.billing.add")
                }
            }
            list
        }
        .task(id: model.refreshToken) { await load() }
        .confirmationDialog("Excluir honorário?", isPresented: isPresent($deletingHonorary), titleVisibility: .visible, presenting: deletingHonorary) { h in
            Button("Excluir", role: .destructive) { Task { await deleteHonorary(h) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("Excluir despesa?", isPresented: isPresent($deletingExpense), titleVisibility: .visible, presenting: deletingExpense) { e in
            Button("Excluir", role: .destructive) { Task { await deleteExpense(e) } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var totals: some View {
        if kind == "honoraries", let h = overview.honoraries {
            HStack(spacing: OSpace.md) {
                OKPICard(title: "A faturar", value: BR.money(h.toBill), icon: .receipt, tone: .warning)
                OKPICard(title: "Faturado", value: BR.money(h.billed), icon: .checkCircle, tone: .success)
            }
        } else if kind == "expenses", let e = overview.expenses {
            HStack(spacing: OSpace.md) {
                OKPICard(title: "A reembolsar", value: BR.money(e.toReimburse), icon: .receipt, tone: .warning)
                OKPICard(title: "Reembolsado", value: BR.money(e.reimbursed), icon: .checkCircle, tone: .success)
            }
        }
    }

    @ViewBuilder
    private var list: some View {
        if !loaded {
            OLoadingView().frame(minHeight: 160)
        } else if let error, honoraries.isEmpty, expenses.isEmpty {
            OErrorState(error: error) { await load() }.frame(minHeight: 220)
        } else if kind == "honoraries" {
            if honoraries.isEmpty {
                OEmptyState(icon: .handHoldingUsd, title: "Nenhum honorário lançado").frame(minHeight: 200)
            } else {
                ORowGroup {
                    ForEach(Array(honoraries.enumerated()), id: \.element.id) { index, h in
                        if index > 0 { ODivider() }
                        honoraryRow(h)
                    }
                }
            }
        } else {
            if expenses.isEmpty {
                OEmptyState(icon: .receipt, title: "Nenhuma despesa lançada").frame(minHeight: 200)
            } else {
                ORowGroup {
                    ForEach(Array(expenses.enumerated()), id: \.element.id) { index, e in
                        if index > 0 { ODivider() }
                        expenseRow(e)
                    }
                }
            }
        }
    }

    private func honoraryRow(_ h: MatterHonoraryRow) -> some View {
        let value = h.kind == "SUCCESS_PERCENTAGE" ? (MatterPercent.format(h.successPct).nilIfBlank.map { "\($0) do êxito" } ?? "Êxito")
            : BR.money(h.value)
        return recordRow(title: h.description?.nilIfBlank ?? (h.kind == "SUCCESS_PERCENTAGE" ? "Honorário de êxito" : "Honorário"),
                         subtitle: [h.dueDate.map { "Vencimento \(BR.date($0))" }, MatterBillingLabels.honoraryStatus(h.status)].compactMap { $0 }.joined(separator: " · "),
                         value: value, tone: h.status == "RECEIVED" || h.status == "BILLED" ? .success : .warning,
                         editable: !readOnly && h.isEditable,
                         edit: { open(.honorary(h)) }, delete: { deletingHonorary = h })
    }

    private func expenseRow(_ e: MatterExpenseRow) -> some View {
        let kindLabel = MatterBillingLabels.expenseKinds.first { $0.value == e.kind }?.label
        return recordRow(title: e.description,
                         subtitle: [kindLabel, e.date.map { BR.date($0) }, MatterBillingLabels.expenseStatus(e.status)].compactMap { $0 }.joined(separator: " · "),
                         value: BR.money(e.value), tone: e.status == "REIMBURSED" || e.status == "BILLED" ? .success : .warning,
                         editable: !readOnly && e.isEditable,
                         edit: { open(.expense(e)) }, delete: { deletingExpense = e })
    }

    private func recordRow(title: String, subtitle: String, value: String, tone: OTone, editable: Bool,
                           edit: @escaping () -> Void, delete: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2)
                Text(subtitle).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(2)
            }
            Spacer(minLength: 0)
            Text(value).font(.oCalloutMedium).foregroundStyle(tone.text).monospacedDigit()
            if editable {
                Menu {
                    Button(action: edit) { Label("Editar", icon: .edit) }
                    Button(role: .destructive, action: delete) { Label("Excluir", icon: .trashAlt) }
                } label: {
                    IconView(.ellipsisV, size: 18).foregroundStyle(Color.oTextMuted).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Ações do lançamento")
            }
        }
        .padding(.vertical, OSpace.md)
    }

    private func load() async {
        let linked = model.linked
        let id = model.id
        do {
            async let h = linked.honoraries(matterId: id, limit: 100)
            async let e = linked.expenses(matterId: id, limit: 100)
            honoraries = try await h.items
            expenses = try await e.items
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
        loaded = true
    }

    private func deleteHonorary(_ h: MatterHonoraryRow) async {
        let linked = model.linked
        if await mattersRun(toasts, success: "Honorário excluído.", { try await linked.deleteHonorary(h.id) }) {
            ChangeFeed.shared.bump(.financial)
        }
    }

    private func deleteExpense(_ e: MatterExpenseRow) async {
        let linked = model.linked
        if await mattersRun(toasts, success: "Despesa excluída.", { try await linked.deleteExpense(e.id) }) {
            ChangeFeed.shared.bump(.financial)
        }
    }
}

// MARK: - Formulários

/// Clientes do processo (contatos marcados como cliente), sem repetir.
@MainActor
private func matterClientOptions(_ matter: MatterDetail) -> [(String, String)] {
    var seen = Set<String>()
    return matter.parties.filter { $0.isClient && seen.insert($0.contactId).inserted }.map { ($0.contactId, $0.contactName) }
}

/// Honorário fixo ou percentual no êxito (criar e editar).
struct MatterHonoraryFormSheet: View {
    let matter: MatterDetail
    let honorary: MatterHonoraryRow?
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var kind: String
    @State private var due: Date
    @State private var value: String
    @State private var pct: String
    @State private var description: String
    @State private var monthly = false
    @State private var alertOnClose = true
    @State private var clientId: String
    @State private var responsible: String? = nil
    @State private var runner = ActionRunner()
    @State private var localError: String? = nil

    init(matter: MatterDetail, honorary: MatterHonoraryRow?, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.honorary = honorary
        self.onSaved = onSaved
        _kind = State(initialValue: honorary?.kind ?? "FIXED")
        _due = State(initialValue: honorary?.dueDate?.localDate ?? Date())
        _value = State(initialValue: honorary?.value ?? "")
        _pct = State(initialValue: MatterPercent.editable(honorary?.successPct))
        _description = State(initialValue: honorary?.description ?? "")
        _clientId = State(initialValue: honorary?.clientId ?? matter.mainClient?.contactId ?? "")
        _responsible = State(initialValue: honorary?.responsibleId)
    }

    private var isFixed: Bool { kind != "SUCCESS_PERCENTAGE" }

    var body: some View {
        OFormSheet(honorary == nil ? "Adicionar honorário" : "Editar honorário", isSaving: runner.isRunning,
                   error: localError ?? runner.error?.userMessage) {
            Task { await save() }
        } content: {
            if honorary == nil {
                OSelectField("Tipo", selection: $kind, options: [("FIXED", "Valor fixo"), ("SUCCESS_PERCENTAGE", "Percentual no êxito")])
            }
            if isFixed {
                OMoneyField("Valor", value: $value, required: true, error: runner.message(for: "items.0.value"))
                ODateField("Vencimento", date: $due, required: true)
                if honorary == nil {
                    OToggleRow("Repetir todo mês", subtitle: "Lança o mesmo valor nos meses seguintes.", isOn: $monthly)
                }
            } else {
                OTextField("Percentual do êxito (%)", text: $pct, placeholder: "Ex.: 20", required: true, error: runner.message(for: "successPct"),
                           keyboard: .decimalPad)
                if honorary == nil {
                    OToggleRow("Avisar ao encerrar o processo", subtitle: "Os responsáveis são avisados para lançar o êxito.", isOn: $alertOnClose)
                }
            }
            OTextField("Descrição", text: $description, placeholder: "Ex.: Honorários contratuais", required: true,
                       error: runner.message(for: "description"))
            if honorary == nil {
                OSelectField("Cliente", selection: $clientId, options: matterClientOptions(matter), required: true,
                             error: runner.message(for: "clientId"))
                OMemberField("Responsável", selection: $responsible, allowsNone: false, required: true)
            }
        }
        .task { if responsible == nil { responsible = session.me?.user.id } }
    }

    private func save() async {
        guard let text = description.nilIfBlank else {
            localError = "Informe a descrição."
            return
        }
        let pctValue = pct.replacingOccurrences(of: ",", with: ".").nilIfBlank
        if isFixed, MattersTexts.moneyOrNil(value) == nil {
            localError = "Informe o valor."
            return
        }
        if !isFixed, pctValue == nil {
            localError = "Informe o percentual do êxito."
            return
        }
        let linked = MattersLinkedService(client: session.client)
        if let honorary {
            localError = nil
            let update = MatterHonoraryUpdate(dueDate: isFixed ? LocalDate(due) : nil, value: isFixed ? value : nil, description: text,
                                              successPct: isFixed ? nil : pctValue)
            let id = honorary.id
            let ok = await runner.run { _ in _ = try await linked.updateHonorary(id, update) }
            guard ok else { return }
            toasts.success("Honorário atualizado.")
        } else {
            guard !clientId.isEmpty else {
                localError = "Inclua um cliente nas partes do processo para lançar honorários."
                return
            }
            guard let responsible else {
                localError = "Selecione o responsável."
                return
            }
            localError = nil
            let rows = isFixed ? [MatterHonoraryInput.Row(dueDate: LocalDate(due), value: value, description: text, recurringMonthly: monthly)] : []
            let input = MatterHonoraryInput(kind: kind, items: rows, successPct: isFixed ? nil : pctValue, alertOnClose: isFixed ? false : alertOnClose,
                                            description: isFixed ? nil : text, matterId: matter.id, clientId: clientId, responsibleId: responsible)
            let ok = await runner.run { _ in _ = try await linked.createHonorary(input) }
            guard ok else { return }
            toasts.success("Honorário adicionado.")
        }
        ChangeFeed.shared.bump(.financial)
        onSaved()
        dismiss()
    }
}

/// Despesa ou adiantamento do processo (criar e editar).
struct MatterExpenseFormSheet: View {
    let matter: MatterDetail
    let expense: MatterExpenseRow?
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var kind: String
    @State private var date: Date
    @State private var value: String
    @State private var description: String
    @State private var clientId: String
    @State private var responsible: String? = nil
    @State private var runner = ActionRunner()
    @State private var localError: String? = nil

    init(matter: MatterDetail, expense: MatterExpenseRow?, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.expense = expense
        self.onSaved = onSaved
        _kind = State(initialValue: expense?.kind ?? "CLIENT_EXPENSE")
        _date = State(initialValue: expense?.date?.localDate ?? Date())
        _value = State(initialValue: expense?.value ?? "")
        _description = State(initialValue: expense?.description ?? "")
        _clientId = State(initialValue: expense?.clientId ?? matter.mainClient?.contactId ?? "")
        _responsible = State(initialValue: expense?.responsibleId)
    }

    var body: some View {
        OFormSheet(expense == nil ? "Adicionar despesa" : "Editar despesa", isSaving: runner.isRunning,
                   error: localError ?? runner.error?.userMessage) {
            Task { await save() }
        } content: {
            OSelectField("Tipo", selection: $kind, options: MatterBillingLabels.expenseKinds.map { ($0.value, $0.label) })
            OMoneyField("Valor", value: $value, required: true)
            ODateField("Data", date: $date, required: true)
            OTextField("Descrição", text: $description, placeholder: "Ex.: Custas iniciais", required: true,
                       error: runner.message(for: "description"))
            if expense == nil {
                OSelectField("Cliente", selection: $clientId, options: matterClientOptions(matter), required: true,
                             error: runner.message(for: "clientId"))
                OMemberField("Responsável", selection: $responsible, allowsNone: false, required: true)
            }
        }
        .task { if responsible == nil { responsible = session.me?.user.id } }
    }

    private func save() async {
        guard let text = description.nilIfBlank else {
            localError = "Informe a descrição."
            return
        }
        guard MattersTexts.moneyOrNil(value) != nil else {
            localError = "Informe o valor."
            return
        }
        let linked = MattersLinkedService(client: session.client)
        let day = LocalDate(date)
        let amount = value
        if let expense {
            localError = nil
            let update = MatterExpenseUpdate(kind: kind, date: day, value: amount, description: text)
            let id = expense.id
            let ok = await runner.run { _ in _ = try await linked.updateExpense(id, update) }
            guard ok else { return }
            toasts.success("Despesa atualizada.")
        } else {
            guard !clientId.isEmpty else {
                localError = "Inclua um cliente nas partes do processo para lançar despesas."
                return
            }
            guard let responsible else {
                localError = "Selecione o responsável."
                return
            }
            localError = nil
            let input = MatterExpenseInput(kind: kind, items: [MatterExpenseInput.Row(date: day, value: amount, description: text)],
                                           matterId: matter.id, clientId: clientId, responsibleId: responsible)
            let ok = await runner.run { _ in _ = try await linked.createExpense(input) }
            guard ok else { return }
            toasts.success(kind == "ADVANCE" ? "Adiantamento adicionado." : "Despesa adicionada.")
        }
        ChangeFeed.shared.bump(.financial)
        onSaved()
        dismiss()
    }
}

/// Matéria dos valores do processo: valor original, data-base, índice de correção, juros, multa, risco e provisão.
struct MatterDemandFormSheet: View {
    let matterId: String
    let demand: MatterDemand?
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var types: MatterDemandTypes? = nil
    @State private var subject: String
    @State private var original: String
    @State private var baseDate: Date
    @State private var indexCode: String? = nil
    @State private var interestType: Int
    @State private var interestPct: String
    @State private var penaltyType: Int
    @State private var penaltyPct: String
    @State private var risk: Int? = nil
    @State private var provisionPct: String
    @State private var runner = ActionRunner()
    @State private var localError: String? = nil

    init(matterId: String, demand: MatterDemand?, onSaved: @escaping () -> Void) {
        self.matterId = matterId
        self.demand = demand
        self.onSaved = onSaved
        _subject = State(initialValue: demand?.subject ?? "")
        _original = State(initialValue: demand?.originalValue ?? "")
        _baseDate = State(initialValue: demand?.baseDate.localDate ?? Date())
        _indexCode = State(initialValue: demand?.indexCode)
        _interestType = State(initialValue: demand?.interestType ?? 1)
        _interestPct = State(initialValue: MatterPercent.editable(demand?.interestPct))
        _penaltyType = State(initialValue: demand?.penaltyType ?? 1)
        _penaltyPct = State(initialValue: MatterPercent.editable(demand?.penaltyPct))
        _risk = State(initialValue: demand?.risk)
        _provisionPct = State(initialValue: MatterPercent.editable(demand?.provisionPct))
    }

    private var chargeOptions: [(Int, String)] {
        if let list = types?.chargeTypes, !list.isEmpty { return list.map { ($0.value, $0.label) } }
        return MatterLabels.chargeTypes.map { ($0.value, $0.label) }
    }

    private var indexOptions: [(String?, String)] {
        var out: [(String?, String)] = [(nil, "Sem correção")]
        for index in types?.economicIndexes ?? [] { out.append((index.value, index.display)) }
        return out
    }

    private var riskOptions: [(Int?, String)] {
        var out: [(Int?, String)] = [(nil, "Não informado")]
        for option in types?.riskTypes ?? [] { out.append((option.value, option.label)) }
        return out
    }

    var body: some View {
        OFormSheet(demand == nil ? "Adicionar valor" : "Editar valor", isSaving: runner.isRunning,
                   error: localError ?? runner.error?.userMessage) {
            Task { await save() }
        } content: {
            OTextField("Matéria", text: $subject, placeholder: "Ex.: Horas extras", required: true, error: runner.message(for: "subject"))
            OMoneyField("Valor original", value: $original, required: true, error: runner.message(for: "originalValue"))
            ODateField("Data-base", date: $baseDate, required: true)
            OSelectField("Índice de correção", selection: $indexCode, options: indexOptions)
            OFormSection("Juros") {
                OSelectField("Base dos juros", selection: $interestType, options: chargeOptions)
                OTextField("Juros (% ao mês)", text: $interestPct, placeholder: "0", keyboard: .decimalPad)
            }
            OFormSection("Multa") {
                OSelectField("Base da multa", selection: $penaltyType, options: chargeOptions)
                OTextField("Multa (%)", text: $penaltyPct, placeholder: "0", keyboard: .decimalPad)
            }
            OFormSection("Risco e provisão") {
                OSelectField("Risco", selection: $risk, options: riskOptions)
                OTextField("Provisão (%)", text: $provisionPct, placeholder: "0", keyboard: .decimalPad)
            }
        }
        .task {
            if types == nil { types = try? await MattersService(client: session.client).demandTypes() }
        }
    }

    private func save() async {
        guard let s = subject.nilIfBlank else {
            localError = "Informe a matéria."
            return
        }
        guard MattersTexts.moneyOrNil(original) != nil else {
            localError = "Informe o valor original."
            return
        }
        localError = nil
        func pct(_ text: String) -> String? { text.replacingOccurrences(of: ",", with: ".").nilIfBlank }
        let input = MatterDemandInput(subject: s, originalValue: original, baseDate: LocalDate(baseDate), indexCode: indexCode,
                                      interestType: interestType, interestPct: pct(interestPct), penaltyType: penaltyType,
                                      penaltyPct: pct(penaltyPct), risk: risk, provisionPct: pct(provisionPct))
        let service = MattersService(client: session.client)
        let id = matterId
        let existing = demand?.id
        let ok = await runner.run { _ in
            if let existing {
                _ = try await service.updateDemand(id, demandId: existing, input)
            } else {
                _ = try await service.createDemand(id, input)
            }
        }
        guard ok else { return }
        toasts.success(existing == nil ? "Valor adicionado." : "Valor atualizado.")
        ChangeFeed.shared.bump(.financial)
        onSaved()
        dismiss()
    }
}
