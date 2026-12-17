import OrvyaKit
import SwiftUI

/// Financeiro do processo: valores (com os cadastrais no topo) e lançamentos do escritório.
struct MatterFinancialTab: View {
    let overview: MatterOverview
    let refreshToken: Int
    let open: (MatterSheet) -> Void
    let onChanged: () async -> Void

    enum Part: String, CaseIterable, Identifiable {
        case values, records
        var id: String { rawValue }
        var label: String {
            switch self {
            case .values: "Valores"
            case .records: "Lançamentos"
            }
        }
    }

    @Environment(SessionStore.self) var session
    @State var part: Part = .values

    private var m: MatterDetail { overview.matter }
    private var canBill: Bool { (session.member?.can(.honorariesAccess) ?? false) && session.me?.feature("billing") == true }

    private var editRegistered: (() -> Void)? {
        guard m.permissions.canEdit && !session.matterReadOnly else { return nil }
        let present = self.open
        return { present(.edit(.values)) }
    }

    var body: some View {
        // Os valores cadastrais (causa e condenação) viraram a primeira seção de "Valores": um segmento a menos e sem
        // uma tela com só duas linhas.
        let current = canBill ? part : .values
        VStack(spacing: 0) {
            if canBill {
                Picker("Seção do financeiro", selection: $part) {
                    ForEach(Part.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 2)
                .accessibilityIdentifier("matters.financeiro.secao")
            }
            switch current {
            case .values:
                MatterValuesContent(matterId: m.id, embedded: true, canEditOverride: m.permissions.canEdit, refreshToken: refreshToken, onChanged: onChanged,
                                    registered: m.isLawsuit ? m : nil, onEditRegistered: editRegistered)
            case .records:
                MatterBillingRecords(matter: m, refreshToken: refreshToken, open: open, onChanged: onChanged)
            }
        }
        .background(Color.orvyaCanvas)
    }
}

// MARK: - Valores do processo

/// Página própria dos valores (`/app/matters/:id/values`).
struct MatterValuesView: View {
    let matterId: String

    var body: some View {
        MatterValuesContent(matterId: matterId, embedded: false, canEditOverride: nil, refreshToken: 0, onChanged: nil)
            .navigationTitle("Valores do processo")
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// Matérias com correção, juros, multa, risco e provisão; "Atualizar valores", inclusão, edição e exclusão (também em lote).
struct MatterValuesContent: View {
    let matterId: String
    let embedded: Bool
    let canEditOverride: Bool?
    let refreshToken: Int
    let onChanged: (() async -> Void)?
    /// Processo judicial cujos valores cadastrais (causa e condenação) abrem a lista, na aba Financeiro.
    var registered: MatterDetail? = nil
    var onEditRegistered: (() -> Void)? = nil

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @State var data: MatterDemandsResponse? = nil
    @State var types: MatterDemandTypes? = nil
    @State var error: Error? = nil
    @State var loading = false
    @State var recalculating = false
    @State var missingAfterRecalc = false
    @State var editing: MatterDemandEdit? = nil
    @State var askDelete: [MatterDemand] = []
    @State var editMode: EditMode = .inactive
    @State var selection = Set<String>()
    @State var previewer = FilePreviewer()

    private var svc: MattersService { MattersService(client: session.client) }

    private var editable: Bool {
        !session.matterReadOnly && (canEditOverride ?? data?.matter.canEdit ?? false)
    }

    var body: some View {
        Group {
            if data == nil && loading {
                LoadingStateView()
            } else if let error, data == nil {
                ErrorStateView(error: error) { await load() }
            } else if let data {
                list(data)
            } else {
                Color.clear
            }
        }
        .task(id: refreshToken) { await load() }
        .sheet(item: $editing) { edit in
            MatterDemandFormView(matterId: matterId, demand: edit.demand, types: types) { Task { await changed() } }
        }
        .confirmDelete(askDelete.count == 1 ? "Excluir valor?" : "Excluir \(askDelete.count) valores?",
                       message: askDelete.count == 1 ? "A matéria \"\(askDelete.first?.subject ?? "")\" será excluída." : "As matérias selecionadas serão excluídas.",
                       isPresented: Binding(get: { !askDelete.isEmpty }, set: { if !$0 { askDelete = [] } })) {
            let targets = askDelete
            Task { await delete(targets) }
        }
        .filePreview(previewer)
    }

    private func list(_ data: MatterDemandsResponse) -> some View {
        let allCorrected = data.items.allSatisfy { $0.correctedValue != nil }
        let showMissing = missingAfterRecalc || data.items.contains { isIndexMissing($0) }
        return List(selection: $selection) {
            Group {
                if let registered {
                    Section {
                        LabeledContent("Valor da causa", value: registered.claimValue.map { BR.money($0) } ?? "Não informado")
                        LabeledContent("Valor da condenação", value: registered.convictionValue.map { BR.money($0) } ?? "Não informado")
                    } header: {
                        MatterSectionHeader(title: "Valores cadastrais") {
                            if let onEditRegistered { MatterEditButton(label: "Editar valores cadastrais", action: onEditRegistered) }
                        }
                    }
                }
                Section {
                    if showMissing {
                        BannerView(text: "Alguns índices não têm série histórica: os valores marcados não foram corrigidos.", tone: .warning)
                            .listRowInsets(EdgeInsets(top: 8, leading: OrvyaLayout.margin, bottom: 8, trailing: OrvyaLayout.margin))
                    }
                    LabeledContent("Valor original total", value: BR.money(data.totals.original))
                    LabeledContent("Valor corrigido total", value: allCorrected && !data.items.isEmpty ? BR.money(data.totals.corrected) : "Atualização pendente")
                    LabeledContent("Provisão original", value: BR.money(data.totals.provision))
                    LabeledContent("Provisão corrigida", value: BR.money(data.totals.correctedProvision))
                    if editable {
                        Button {
                            Task { await recalc() }
                        } label: {
                            if recalculating { HStack { ProgressView(); Text("Atualizando valores…") } } else { Label("Atualizar valores", systemImage: "arrow.clockwise") }
                        }
                        .disabled(data.items.isEmpty || recalculating)
                        .accessibilityIdentifier("matters.valores.atualizar")
                    }
                } header: {
                    MatterSectionHeader(title: embedded ? "Valores do processo" : data.matter.title) {
                        HStack(spacing: 0) {
                            Menu {
                                Button { exportXlsx() } label: { Label("Exportar planilha (XLSX)", systemImage: "tablecells") }
                                if editable, !data.items.isEmpty {
                                    Button { editMode = editMode == .active ? .inactive : .active; selection = [] } label: {
                                        Label(editMode == .active ? "Concluir seleção" : "Selecionar", systemImage: OrvyaIcon.select)
                                    }
                                }
                            } label: {
                                MatterHeaderIcon("ellipsis")
                            }
                            .accessibilityLabel("Mais ações dos valores")
                            if editable {
                                Button { editing = MatterDemandEdit(demand: nil) } label: { MatterHeaderIcon("plus") }
                                    .accessibilityLabel("Adicionar valor")
                                    .accessibilityIdentifier("matters.valores.adicionar")
                            }
                        }
                    }
                } footer: {
                    if let last = data.lastCorrectedAt { Text("Atualizado em \(BR.dateTime(last, timeZone: session.matterTimeZone)).") }
                }
                Section("Matérias") {
                    if data.items.isEmpty { Text("Nenhuma matéria cadastrada").foregroundStyle(Color.graphite) }
                    ForEach(data.items) { d in
                        demandRow(d)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if editable {
                                    Button(role: .destructive) { askDelete = [d] } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                    Button { editing = MatterDemandEdit(demand: d) } label: { Label("Editar", systemImage: OrvyaIcon.edit) }.tint(.brandPrimary)
                                }
                            }
                            .contextMenu {
                                if editable {
                                    Button { editing = MatterDemandEdit(demand: d) } label: { Label("Editar valor", systemImage: OrvyaIcon.edit) }
                                    Button(role: .destructive) { askDelete = [d] } label: { DestructiveLabel("Excluir valor", systemImage: OrvyaIcon.delete) }
                                }
                            }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
        .refreshable { await load() }
        .orvyaBottomInset {
            // Barra da seleção (cápsula de vidro no iOS 26), como a da lista de processos.
            if editMode == .active {
                SelectionBottomBar {
                    Text(matterSelectionText(selection.count)).font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    Spacer()
                    Button("Excluir", role: .destructive) { askDelete = data.items.filter { selection.contains($0.id) } }
                        .font(.orvya(.body, weight: .medium))
                        .disabled(selection.isEmpty)
                }
            }
        }
        .accessibilityIdentifier("matters.valores")
    }

    private func demandRow(_ d: MatterDemand) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(d.subject).font(.orvya(.body, weight: .semibold)).lineLimit(2)
            if isIndexMissing(d) { Text("Índice indisponível").font(.orvya(.caption)).foregroundStyle(Color.statusDanger) }
            Text([
                "Data base \(BR.date(d.baseDate))",
                d.indexCode ?? "Sem correção",
                d.interestPct.map { "Juros \(MatterPercent.format($0)) a.m." },
                d.penaltyPct.map { "Multa \(MatterPercent.format($0))" },
                d.riskLabel.map { "Risco \($0)" },
            ].compactMap { $0 }.joined(separator: " · "))
                .font(.orvya(.caption))
                .foregroundStyle(Color.graphite)
            HStack {
                VStack(alignment: .leading) {
                    Text("Original").font(.orvya(.caption2)).foregroundStyle(Color.graphite)
                    Text(BR.money(d.originalValue)).font(.orvya(.footnote)).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .leading) {
                    Text("Corrigido").font(.orvya(.caption2)).foregroundStyle(Color.graphite)
                    Text(d.correctedValue.map { BR.money($0) } ?? "Pendente").font(.orvya(.footnote)).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text("Provisão").font(.orvya(.caption2)).foregroundStyle(Color.graphite)
                    Text(BR.money(d.provisionValue)).font(.orvya(.footnote)).monospacedDigit()
                    Text(d.correctedValue == nil ? "Pendente" : BR.money(d.correctedProvisionValue)).font(.orvya(.caption2)).foregroundStyle(Color.graphite).monospacedDigit()
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func isIndexMissing(_ d: MatterDemand) -> Bool {
        if d.indexMissing == true { return true }
        guard let code = d.indexCode else { return false }
        return types?.economicIndexes.contains { $0.value == code && !$0.hasSeries } ?? false
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            data = try await svc.demands(matterId)
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
        if types == nil { types = try? await svc.demandTypes() }
    }

    private func changed() async {
        await load()
        await onChanged?()
    }

    private func recalc() async {
        recalculating = true
        defer { recalculating = false }
        do {
            let r = try await svc.recalculateDemands(matterId)
            missingAfterRecalc = r.indexMissing
            if r.indexMissing {
                toasts.info("Valores atualizados, exceto os que dependem de índices sem série histórica.")
            } else {
                toasts.success("Valores atualizados.")
            }
            await changed()
        } catch {
            toasts.error(error)
        }
    }

    private func delete(_ targets: [MatterDemand]) async {
        let svc = svc
        var failed = 0
        var lastError: Error?
        for d in targets {
            do { try await svc.deleteDemand(matterId, demandId: d.id) } catch {
                failed += 1
                lastError = error
            }
        }
        if failed == 0 {
            toasts.success(targets.count == 1 ? "Valor excluído." : "\(targets.count) valores excluídos.")
            editMode = .inactive
            selection = []
        } else if let lastError {
            toasts.error(lastError)
        }
        await changed()
    }

    private func exportXlsx() {
        let svc = svc
        let id = matterId
        Task { await previewer.open({ try await svc.exportDemands(id) }, toasts: toasts) }
    }
}

/// Item do formulário de valor (novo ou existente).
struct MatterDemandEdit: Identifiable {
    let demand: MatterDemand?
    var id: String { demand?.id ?? "new" }
}

/// "Adicionar valor" / "Editar valor".
struct MatterDemandFormView: View {
    let matterId: String
    let demand: MatterDemand?
    let types: MatterDemandTypes?
    let onSaved: () -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var subject: String
    @State var original: String
    @State var baseDate: Date
    @State var indexCode: String
    @State var interestPct: String
    @State var interestType: Int
    @State var penaltyPct: String
    @State var penaltyType: Int
    @State var risk: Int? = nil
    @State var provisionPct: String
    @State var runner = ActionRunner()
    @State var localErrors: [String: String] = [:]
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let texts: [String]
        let numbers: [Int?]
        let baseDate: Date
    }

    private var snapshot: Snapshot {
        Snapshot(texts: [subject, original, indexCode, interestPct, penaltyPct, provisionPct],
                 numbers: [interestType, penaltyType, risk], baseDate: baseDate)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    init(matterId: String, demand: MatterDemand?, types: MatterDemandTypes?, onSaved: @escaping () -> Void) {
        self.matterId = matterId
        self.demand = demand
        self.types = types
        self.onSaved = onSaved
        _subject = State(initialValue: demand?.subject ?? "")
        _original = State(initialValue: MatterMoneyField.text(demand?.originalValue))
        _baseDate = State(initialValue: demand?.baseDate.localDate ?? Date())
        _indexCode = State(initialValue: demand?.indexCode ?? "")
        _interestPct = State(initialValue: MatterPercent.editable(demand?.interestPct))
        _interestType = State(initialValue: demand?.interestType ?? 1)
        _penaltyPct = State(initialValue: MatterPercent.editable(demand?.penaltyPct))
        _penaltyType = State(initialValue: demand?.penaltyType ?? 1)
        _risk = State(initialValue: demand?.risk)
        _provisionPct = State(initialValue: MatterPercent.editable(demand?.provisionPct))
    }

    private var chargeOptions: [(value: Int, label: String)] {
        MatterLabels.chargeTypes.map { ($0.value, "Sobre o valor \($0.label.lowercased())") }
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    Section {
                        TextField("Matéria (ex.: Danos morais)", text: $subject)
                            .accessibilityIdentifier("matters.valor.materia")
                        FieldErrorText(message: localErrors["subject"] ?? runner.message(for: "subject"))
                        MatterMoneyField(title: "Valor original", text: $original, identifier: "matters.valor.original")
                        FieldErrorText(message: localErrors["originalValue"] ?? runner.message(for: "originalValue"))
                        DatePicker("Data base", selection: $baseDate, displayedComponents: .date)
                    }
                    Section {
                        Picker("Índice de correção", selection: $indexCode) {
                            Text("Sem correção").tag("")
                            ForEach(types?.economicIndexes ?? []) { i in Text(i.display).tag(i.value) }
                        }
                        if !indexCode.isEmpty, types?.economicIndexes.first(where: { $0.value == indexCode })?.hasSeries == false {
                            Text("Índice sem série histórica: o valor original será mantido.").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                        }
                        FieldErrorText(message: runner.message(for: "indexCode"))
                        percentField("Juros (% ao mês)", text: $interestPct, error: runner.message(for: "interestPct"))
                        Picker("Juros incidem", selection: $interestType) {
                            ForEach(chargeOptions, id: \.value) { Text($0.label).tag($0.value) }
                        }
                        percentField("Multa (%)", text: $penaltyPct, error: runner.message(for: "penaltyPct"))
                        Picker("Multa incide", selection: $penaltyType) {
                            ForEach(chargeOptions, id: \.value) { Text($0.label).tag($0.value) }
                        }
                    }
                    Section {
                        Picker("Risco", selection: $risk) {
                            Text("Não informado").tag(Int?.none)
                            ForEach(types?.riskTypes ?? []) { r in Text(r.label).tag(Int?.some(r.value)) }
                        }
                        percentField("Provisão (%)", text: $provisionPct, error: runner.message(for: "provisionPct"))
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(demand == nil ? "Adicionar valor" : "Editar valor")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .environment(\.locale, BR.locale)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(demand == nil ? "Adicionar valor" : "Salvar", isLoading: runner.isRunning, identifier: "matters.valor.salvar") {
                Task { await save() }
            }
            .onAppear { baseline.capture(snapshot) }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    @ViewBuilder
    private func percentField(_ title: String, text: Binding<String>, error: String?) -> some View {
        LabeledContent(title) {
            TextField("0", text: Binding(get: { text.wrappedValue }, set: { text.wrappedValue = $0.filter { $0.isNumber || $0 == "," || $0 == "." } }))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
        FieldErrorText(message: error)
    }

    private func save() async {
        var errs: [String: String] = [:]
        if subject.trimmingCharacters(in: .whitespaces).isEmpty { errs["subject"] = "Obrigatório" }
        if original.trimmingCharacters(in: .whitespaces).isEmpty { errs["originalValue"] = "Obrigatório" }
        localErrors = errs
        guard errs.isEmpty else { return }
        let input = MatterDemandInput(subject: subject, originalValue: BR.parseMoney(original), baseDate: matterLocalDate(baseDate), indexCode: indexCode,
                                      interestType: interestType, interestPct: interestPct, penaltyType: penaltyType, penaltyPct: penaltyPct,
                                      risk: risk, provisionPct: provisionPct)
        let svc = MattersService(client: session.client)
        let id = matterId
        let existing = demand?.id
        let ok = await runner.run { _ in
            if let existing { _ = try await svc.updateDemand(id, demandId: existing, input) } else { _ = try await svc.createDemand(id, input) }
        }
        guard ok else { return }
        toasts.success(existing == nil ? "Valor adicionado." : "Valor atualizado.")
        onSaved()
        dismiss()
    }
}

// MARK: - Lançamentos do escritório (honorários e despesas)

struct MatterBillingRecords: View {
    let matter: MatterDetail
    let refreshToken: Int
    let open: (MatterSheet) -> Void
    let onChanged: () async -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @State var kind = "honoraries"
    @State var honoraries: [MatterHonoraryRow] = []
    @State var expenses: [MatterExpenseRow] = []
    @State var loading = false
    @State var error: Error? = nil
    @State var askHonorary: MatterHonoraryRow? = nil
    @State var askExpense: MatterExpenseRow? = nil

    private var linked: MattersLinkedService { MattersLinkedService(client: session.client) }
    private var canAdd: Bool { !session.matterReadOnly }

    var body: some View {
        List {
            Group {
                Section {
                    Picker("Tipo de lançamento", selection: $kind) {
                        Text("Honorários").tag("honoraries")
                        Text("Despesas").tag("expenses")
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                    .accessibilityIdentifier("matters.lancamentos.tipo")
                }
                Section {
                    // Indicador também ao trocar de Honorários para Despesas (cada lista carrega na primeira vez que aparece).
                    if loading && (kind == "honoraries" ? honoraries.isEmpty : expenses.isEmpty) {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if let error, (kind == "honoraries" ? honoraries.isEmpty : expenses.isEmpty) {
                        ErrorStateView(error: error) { await load() }
                            .listRowBackground(Color.clear)
                    } else if kind == "honoraries" {
                        if honoraries.isEmpty && !loading { Text("Nenhum honorário lançado").foregroundStyle(Color.graphite) }
                        ForEach(honoraries) { h in
                            let editable = canAdd && h.isEditable
                            billingRow(title: h.description ?? "Honorário",
                                       subtitle: [MatterBillingLabels.honoraryStatus(h.status), h.dueDate.map { BR.date($0) }].compactMap { $0 }.joined(separator: " · "),
                                       value: h.kind == "SUCCESS_PERCENTAGE" ? (h.successPct.map { MatterPercent.format($0) + " no êxito" } ?? "—") : (h.value.map { BR.money($0) } ?? "—"),
                                       editable: editable) { open(.honorary(h)) }
                                .swipeActions {
                                    if editable {
                                        Button(role: .destructive) { askHonorary = h } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                    }
                                }
                        }
                    } else {
                        if expenses.isEmpty && !loading { Text("Nenhuma despesa lançada").foregroundStyle(Color.graphite) }
                        ForEach(expenses) { e in
                            let editable = canAdd && e.isEditable
                            billingRow(title: e.description,
                                       subtitle: [MatterBillingLabels.expenseStatus(e.status), e.date.map { BR.date($0) }].compactMap { $0 }.joined(separator: " · "),
                                       value: BR.money(e.value), editable: editable) { open(.expense(e)) }
                                .swipeActions {
                                    if editable {
                                        Button(role: .destructive) { askExpense = e } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                    }
                                }
                        }
                    }
                } header: {
                    MatterSectionHeader(title: "Lançamentos do escritório") {
                        if canAdd {
                            Button { open(kind == "honoraries" ? .honorary(nil) : .expense(nil)) } label: {
                                MatterHeaderIcon("plus")
                            }
                            .accessibilityLabel(kind == "honoraries" ? "Adicionar honorário" : "Adicionar despesa")
                            .accessibilityIdentifier("matters.lancamentos.adicionar")
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .refreshable { await load() }
        .task(id: "\(kind)-\(refreshToken)") { await load() }
        .confirmDelete("Excluir honorário?", isPresented: Binding(get: { askHonorary != nil }, set: { if !$0 { askHonorary = nil } })) {
            if let h = askHonorary { Task { await removeHonorary(h) } }
        }
        .confirmDelete("Excluir despesa?", isPresented: Binding(get: { askExpense != nil }, set: { if !$0 { askExpense = nil } })) {
            if let e = askExpense { Task { await removeExpense(e) } }
        }
        .accessibilityIdentifier("matters.lancamentos")
    }

    /// Lançamento editável abre o formulário ao toque (linha-botão); os demais são só leitura, sem realce de toque.
    @ViewBuilder
    private func billingRow(title: String, subtitle: String, value: String, editable: Bool, edit: @escaping () -> Void) -> some View {
        let content = HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(2).multilineTextAlignment(.leading)
                if !subtitle.isEmpty { Text(subtitle).font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(1) }
            }
            Spacer(minLength: 8)
            Text(value).monospacedDigit()
        }
        if editable {
            Button(action: edit) { content }
                .foregroundStyle(Color.orvyaInk)
                .accessibilityHint("Toque para editar")
        } else {
            content
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            if kind == "honoraries" {
                honoraries = try await linked.honoraries(matterId: matter.id, limit: 100).items
            } else {
                expenses = try await linked.expenses(matterId: matter.id, limit: 100).items
            }
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }

    private func removeHonorary(_ h: MatterHonoraryRow) async {
        let linked = linked
        if await matterPerform(toasts, success: "Honorário excluído.", { try await linked.deleteHonorary(h.id) }) {
            await load()
            await onChanged()
        }
    }

    private func removeExpense(_ e: MatterExpenseRow) async {
        let linked = linked
        if await matterPerform(toasts, success: "Despesa excluída.", { try await linked.deleteExpense(e.id) }) {
            await load()
            await onChanged()
        }
    }
}

/// Clientes do processo para os lançamentos (o principal primeiro).
private func matterClients(_ m: MatterDetail) -> [MatterParty] {
    m.parties.filter(\.isClient).sorted { $0.isMainClient && !$1.isMainClient }
}

/// Honorário do processo: valor fixo (com vencimento e repetição mensal) ou percentual no êxito.
struct MatterHonoraryFormView: View {
    let matter: MatterDetail
    let honorary: MatterHonoraryRow?
    let onSaved: () -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var kind: String
    @State var due: Date
    @State var value: String
    @State var description: String
    @State var monthly = false
    @State var pct: String
    @State var alertOnClose = true
    @State var clientId: String
    @State var responsibleId: String? = nil
    @State var runner = ActionRunner()
    @State var localError: String? = nil
    /// Cliente e responsável do lançamento novo (sem eles, o lançamento não teria como ser enviado).
    @State var localErrors: [String: String] = [:]
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let texts: [String]
        let flags: [Bool]
        let due: Date
        let responsibleId: String?
    }

    private var snapshot: Snapshot {
        Snapshot(texts: [kind, value, description, pct, clientId], flags: [monthly, alertOnClose], due: due, responsibleId: responsibleId)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    init(matter: MatterDetail, honorary: MatterHonoraryRow?, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.honorary = honorary
        self.onSaved = onSaved
        _kind = State(initialValue: honorary?.kind ?? "FIXED")
        _due = State(initialValue: honorary?.dueDate?.localDate ?? Date())
        _value = State(initialValue: MatterMoneyField.text(honorary?.value))
        _description = State(initialValue: honorary?.description ?? "")
        _pct = State(initialValue: MatterPercent.editable(honorary?.successPct))
        _clientId = State(initialValue: honorary?.clientId ?? matterClients(matter).first?.contactId ?? "")
        _responsibleId = State(initialValue: honorary?.responsibleId)
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    if honorary == nil {
                        Section {
                            Picker("Tipo", selection: $kind) {
                                Text("Honorário").tag("FIXED")
                                Text("Honorário com % no êxito").tag("SUCCESS_PERCENTAGE")
                            }
                        }
                    }
                    Section {
                        if kind == "FIXED" {
                            DatePicker("Vencimento", selection: $due, displayedComponents: .date)
                            MatterMoneyField(title: "Valor", text: $value, identifier: "matters.honorario.valor")
                            FieldErrorText(message: runner.message(for: "items[0].value") ?? runner.message(for: "value"))
                            if honorary == nil { Toggle("Repetir mensalmente (12 meses)", isOn: $monthly) }
                        } else {
                            LabeledContent("Percentual no êxito") {
                                TextField("0", text: $pct).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            }
                            FieldErrorText(message: runner.message(for: "successPct"))
                            if honorary == nil { Toggle("Avisar o responsável ao encerrar o processo", isOn: $alertOnClose) }
                        }
                        TextField("Descrição", text: $description, axis: .vertical)
                            .accessibilityIdentifier("matters.honorario.descricao")
                        FieldErrorText(message: localError ?? runner.message(for: "items[0].description") ?? runner.message(for: "description"))
                    }
                    if honorary == nil {
                        Section {
                            Picker("Cliente", selection: $clientId) {
                                ForEach(matterClients(matter)) { p in Text(p.contactName).tag(p.contactId) }
                            }
                            FieldErrorText(message: localErrors["clientId"] ?? runner.message(for: "clientId"))
                            MatterMemberField(title: "Responsável", userId: $responsibleId)
                            FieldErrorText(message: localErrors["responsibleId"] ?? runner.message(for: "responsibleId"))
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(honorary == nil ? "Adicionar honorário" : "Editar honorário")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .environment(\.locale, BR.locale)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(honorary == nil ? "Adicionar honorário" : "Salvar", isLoading: runner.isRunning, identifier: "matters.honorario.salvar") {
                Task { await save() }
            }
            .task {
                if responsibleId == nil { responsibleId = session.me?.user.id }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { localError = "Obrigatório"; return }
        localError = nil
        let linked = MattersLinkedService(client: session.client)
        let pctValue = pct.replacingOccurrences(of: ",", with: ".").nilIfBlank
        if let honorary {
            let update = MatterHonoraryUpdate(dueDate: kind == "FIXED" ? matterLocalDate(due) : nil, value: kind == "FIXED" ? MatterMoneyField.api(value) : nil,
                                              description: text, successPct: kind == "FIXED" ? nil : pctValue)
            let ok = await runner.run { _ in _ = try await linked.updateHonorary(honorary.id, update) }
            guard ok else { return }
            toasts.success("Honorário atualizado.")
        } else {
            var errs: [String: String] = [:]
            if clientId.isEmpty { errs["clientId"] = "Inclua um cliente nas partes do processo para lançar honorários." }
            if responsibleId == nil { errs["responsibleId"] = "Selecione o responsável." }
            localErrors = errs
            guard errs.isEmpty, let responsibleId else { return }
            let rows = kind == "FIXED" ? [MatterHonoraryInput.Row(dueDate: matterLocalDate(due), value: BR.parseMoney(value), description: text, recurringMonthly: monthly)] : []
            let input = MatterHonoraryInput(kind: kind, items: rows, successPct: kind == "FIXED" ? nil : pctValue, alertOnClose: kind == "FIXED" ? false : alertOnClose,
                                            description: kind == "FIXED" ? nil : text, matterId: matter.id, clientId: clientId, responsibleId: responsibleId)
            let ok = await runner.run { _ in _ = try await linked.createHonorary(input) }
            guard ok else { return }
            toasts.success("Honorário adicionado.")
        }
        onSaved()
        dismiss()
    }
}

/// Despesa ou adiantamento do processo.
struct MatterExpenseFormView: View {
    let matter: MatterDetail
    let expense: MatterExpenseRow?
    let onSaved: () -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var kind: String
    @State var date: Date
    @State var value: String
    @State var description: String
    @State var clientId: String
    @State var responsibleId: String? = nil
    @State var runner = ActionRunner()
    @State var localError: String? = nil
    /// Cliente e responsável do lançamento novo (sem eles, o lançamento não teria como ser enviado).
    @State var localErrors: [String: String] = [:]
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let texts: [String]
        let date: Date
        let responsibleId: String?
    }

    private var snapshot: Snapshot {
        Snapshot(texts: [kind, value, description, clientId], date: date, responsibleId: responsibleId)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    init(matter: MatterDetail, expense: MatterExpenseRow?, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.expense = expense
        self.onSaved = onSaved
        _kind = State(initialValue: expense?.kind ?? "CLIENT_EXPENSE")
        _date = State(initialValue: expense?.date?.localDate ?? Date())
        _value = State(initialValue: MatterMoneyField.text(expense?.value))
        _description = State(initialValue: expense?.description ?? "")
        _clientId = State(initialValue: expense?.clientId ?? matterClients(matter).first?.contactId ?? "")
        _responsibleId = State(initialValue: expense?.responsibleId)
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    Section {
                        Picker("Tipo", selection: $kind) {
                            ForEach(MatterBillingLabels.expenseKinds, id: \.value) { Text($0.label).tag($0.value) }
                        }
                        DatePicker("Data", selection: $date, displayedComponents: .date)
                        MatterMoneyField(title: "Valor", text: $value, identifier: "matters.despesa.valor")
                        FieldErrorText(message: runner.message(for: "items[0].value") ?? runner.message(for: "value"))
                        TextField("Descrição", text: $description, axis: .vertical)
                        FieldErrorText(message: localError ?? runner.message(for: "items[0].description") ?? runner.message(for: "description"))
                    }
                    if expense == nil {
                        Section {
                            Picker("Cliente", selection: $clientId) {
                                ForEach(matterClients(matter)) { p in Text(p.contactName).tag(p.contactId) }
                            }
                            FieldErrorText(message: localErrors["clientId"] ?? runner.message(for: "clientId"))
                            MatterMemberField(title: "Responsável", userId: $responsibleId)
                            FieldErrorText(message: localErrors["responsibleId"] ?? runner.message(for: "responsibleId"))
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(expense == nil ? "Adicionar despesa" : "Editar despesa")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .environment(\.locale, BR.locale)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(expense == nil ? "Adicionar despesa" : "Salvar", isLoading: runner.isRunning, identifier: "matters.despesa.salvar") {
                Task { await save() }
            }
            .task {
                if responsibleId == nil { responsibleId = session.me?.user.id }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { localError = "Obrigatório"; return }
        localError = nil
        let linked = MattersLinkedService(client: session.client)
        let day = matterLocalDate(date)
        let amount = BR.parseMoney(value)
        if let expense {
            let update = MatterExpenseUpdate(kind: kind, date: day, value: amount, description: text)
            let ok = await runner.run { _ in _ = try await linked.updateExpense(expense.id, update) }
            guard ok else { return }
            toasts.success("Despesa atualizada.")
        } else {
            var errs: [String: String] = [:]
            if clientId.isEmpty { errs["clientId"] = "Inclua um cliente nas partes do processo para lançar despesas." }
            if responsibleId == nil { errs["responsibleId"] = "Selecione o responsável." }
            localErrors = errs
            guard errs.isEmpty, let responsibleId else { return }
            let input = MatterExpenseInput(kind: kind, items: [.init(date: day, value: amount, description: text)], matterId: matter.id, clientId: clientId, responsibleId: responsibleId)
            let ok = await runner.run { _ in _ = try await linked.createExpense(input) }
            guard ok else { return }
            toasts.success(kind == "ADVANCE" ? "Adiantamento adicionado." : "Despesa adicionada.")
        }
        onSaved()
        dismiss()
    }
}
