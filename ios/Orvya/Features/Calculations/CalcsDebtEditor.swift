import OrvyaKit
import SwiftUI

// Cálculo de débitos (web: CalculationPage): dados, juros, multas, honorários e ajustes, e a grade de parcelas,
// pagamentos e custas. Salva como rascunho ou salva e calcula.

/// Estado salvo do editor, para saber se há alterações pendentes.
private struct CalcsDebtSnapshot: Equatable {
    let input: CalcInput
    let matterId: String?
    let contactId: String?
}

/// Folha de criação/edição do cálculo de débitos. `onSaved` recebe o id salvo depois que a folha fecha.
struct CalcsDebtEditorSheet: View {
    let existing: CalcDetail?
    let onSaved: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var input: CalcInput
    @State private var matter: PickedEntity?
    @State private var contact: PickedEntity?
    @State private var indices: [CalcIndexInfo] = []
    @State private var runner = ActionRunner()
    @State private var saving: CalcsDebtSaving?
    @State private var editingItem: CalcItemInput?
    /// Parcela criada por "Adicionar parcela" ainda não confirmada: sai da grade se a folha da parcela for cancelada.
    @State private var addedItemId: UUID?
    @State private var generateCount = 12
    @State private var confirmDiscard = false
    @State private var remoteChanged = false
    /// Id e versão gravados nesta folha (o "Salvar e calcular" pode gravar e falhar no cálculo).
    @State private var savedId: String?
    @State private var updatedAt: String?
    private let baseline: CalcsDebtSnapshot

    init(existing: CalcDetail?, onSaved: @escaping (String) -> Void) {
        self.existing = existing
        self.onSaved = onSaved
        var start = existing?.input ?? CalcInput.defaults(today: CalcDates.todaySP())
        if start.items.isEmpty { start.items = [CalcItemInput()] }
        let m = existing?.matter.map { PickedEntity(id: $0.id, label: $0.title) }
        let c = existing?.contact.map { PickedEntity(id: $0.id, label: $0.name) }
        _input = State(initialValue: start)
        _matter = State(initialValue: m)
        _contact = State(initialValue: c)
        _savedId = State(initialValue: existing?.id)
        _updatedAt = State(initialValue: existing?.updatedAt)
        baseline = CalcsDebtSnapshot(input: start, matterId: m?.id, contactId: c?.id)
    }

    private var dirty: Bool { CalcsDebtSnapshot(input: input, matterId: matter?.id, contactId: contact?.id) != baseline }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.xl) {
                    notices
                    CalcsDebtDataSection(input: $input, matter: $matter, contact: $contact, indices: indices)
                    CalcsDebtInterestSection(input: $input)
                    CalcsDebtAdjustmentsSection(input: $input)
                    itemsSection
                }
                .padding(OSpace.page)
                .oReadableWidth(680)
            }
            .scrollDismissesKeyboard(.interactively)
            .oScreenBackground()
            .disabled(runner.isRunning)
            .navigationTitle(existing == nil ? "Novo cálculo" : "Cálculo de débitos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                        .foregroundStyle(Color.oTextMuted)
                        .accessibilityIdentifier("form.cancel")
                }
            }
            .safeAreaInset(edge: .bottom) { actionBar }
            .confirmationDialog("Sair sem salvar?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Sair sem salvar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            } message: {
                Text("As alterações feitas neste cálculo não foram salvas.")
            }
            .sheet(item: $editingItem, onDismiss: discardCancelledNewItem) { item in
                CalcsDebtItemSheet(item: item, isNew: item.id == addedItemId) { updated in
                    if updated.id == addedItemId { addedItemId = nil }
                    if let i = input.items.firstIndex(where: { $0.id == updated.id }) { input.items[i] = updated }
                }
            }
            .task {
                if indices.isEmpty { indices = (try? await CalculationsService(client: session.client).indices()) ?? [] }
            }
        }
        .interactiveDismissDisabled(dirty || runner.isRunning)
    }

    @ViewBuilder
    private var notices: some View {
        if remoteChanged {
            OBanner("O cálculo mudou em outra sessão. Feche e abra de novo antes de salvar.", tone: .warning)
        }
        if runner.error != nil, !remoteChanged {
            CalcsErrorsBanner(error: runner.error)
        }
        if existing?.status == "STALE" {
            OBanner("Os índices foram revisados. Recalcule para usar as séries atuais.", tone: .warning)
        }
    }

    private var actionBar: some View {
        CalcsBottomBar {
            OButton("Salvar rascunho", variant: .secondary, fullWidth: true, isLoading: saving == .draft) {
                Task { await save(run: false) }
            }
            .disabled(runner.isRunning)
            .accessibilityIdentifier("calculations.salvar")
            OButton("Salvar e calcular", icon: .calculator, fullWidth: true, isLoading: saving == .run) {
                Task { await save(run: true) }
            }
            .disabled(runner.isRunning)
            .accessibilityIdentifier("calculations.calcular")
        }
    }

    // MARK: Parcelas

    private var itemsSection: some View {
        OFormSection("Parcelas, pagamentos e custas") {
            if !input.items.isEmpty {
                ORowGroup {
                    ForEach(Array(input.items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { ODivider() }
                        itemRow(item, number: index + 1)
                    }
                }
            }
            OButton("Adicionar parcela", icon: .plus, variant: .outline, fullWidth: true) { addItem() }
                .disabled(input.items.count >= CalcCatalog.maxItems)
                .accessibilityIdentifier("calculations.parcela.adicionar")
            generator
            Text("\(input.items.count) de \(CalcCatalog.maxItems) parcelas. Pagamentos e abatimentos em valor negativo. Custas só têm correção monetária.")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
        }
    }

    private var generator: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Stepper(value: $generateCount, in: 1...CalcCatalog.maxItems) {
                Text("Quantidade de parcelas: \(generateCount)").font(.oCallout).foregroundStyle(Color.oText)
            }
            OButton("Gerar parcelas mensais", icon: .listOl, variant: .ghost, size: .small) {
                input = input.generatingMonthlyItems(count: generateCount)
            }
            .disabled(input.items.first?.date == nil)
            Text("Repete a primeira parcela (data, valor, descrição e tipo) mês a mês.")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
        }
        .oCard(padding: OSpace.md)
    }

    private func itemRow(_ item: CalcItemInput, number: Int) -> some View {
        HStack(spacing: OSpace.sm) {
            Button { editingItem = item } label: {
                HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(number). \(itemTitle(item))").font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2)
                        Text(itemSubtitle(item))
                            .font(.oCaption)
                            .foregroundStyle(item.date == nil ? Color.oWarning : Color.oTextMuted)
                    }
                    Spacer(minLength: OSpace.sm)
                    Text(item.value.map { BR.money($0) } ?? "—")
                        .font(.oSubheadlineMedium)
                        .monospacedDigit()
                        .foregroundStyle(CalcDecimal.isNegative(item.value ?? "0") ? Color.oSuccess : Color.oText)
                }
                .padding(.vertical, OSpace.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("calculations.parcela")
            Menu {
                Button { editingItem = item } label: { Label("Editar", icon: .edit) }
                Button { duplicateItem(item) } label: { Label("Duplicar", icon: .copy) }
                    .disabled(input.items.count >= CalcCatalog.maxItems)
                Button { moveItem(item, by: -1) } label: { Label("Mover para cima", icon: .arrowUp) }
                    .disabled(number == 1)
                Button { moveItem(item, by: 1) } label: { Label("Mover para baixo", icon: .arrowDown) }
                    .disabled(number == input.items.count)
                Button(role: .destructive) { input.items.removeAll { $0.id == item.id } } label: { Label("Remover", icon: .trashAlt) }
                    .disabled(input.items.count <= 1)
            } label: {
                IconView(.ellipsisV, size: 18).foregroundStyle(Color.oTextMuted).frame(width: 36, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Ações da parcela \(number)")
        }
    }

    private func itemTitle(_ item: CalcItemInput) -> String {
        if !item.description.isEmpty { return item.description }
        return item.kind == "COST" ? "Custas" : "Parcela"
    }

    private func itemSubtitle(_ item: CalcItemInput) -> String {
        [item.date.map { BR.date($0) } ?? "Sem data",
         item.kind == "COST" ? "Custas" : nil,
         item.interestFrom.map { "juros desde \(BR.date($0))" }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func addItem() {
        let item = CalcItemInput(seq: input.items.count + 1)
        input.items.append(item)
        addedItemId = item.id
        editingItem = item
    }

    private func duplicateItem(_ item: CalcItemInput) {
        guard let i = input.items.firstIndex(where: { $0.id == item.id }) else { return }
        var copy = item
        copy.id = UUID()
        input.items.insert(copy, at: i + 1)
    }

    private func moveItem(_ item: CalcItemInput, by delta: Int) {
        guard let i = input.items.firstIndex(where: { $0.id == item.id }) else { return }
        let j = i + delta
        guard input.items.indices.contains(j) else { return }
        input.items.swapAt(i, j)
    }

    /// "Adicionar parcela" seguido de "Cancelar": a parcela em branco não fica na grade.
    private func discardCancelledNewItem() {
        guard let id = addedItemId else { return }
        addedItemId = nil
        if input.items.count > 1 { input.items.removeAll { $0.id == id } }
    }

    // MARK: Salvar

    private enum CalcsDebtSaving { case draft, run }

    private func save(run: Bool) async {
        saving = run ? .run : .draft
        defer { saving = nil }
        let svc = CalculationsService(client: session.client)
        let envelope = CalcEnvelope(input: input, matterId: matter?.id, contactId: contact?.id, expectedUpdatedAt: savedId == nil ? nil : updatedAt)
        let currentId = savedId
        var stored: String?
        let ok = await runner.run { _ in
            let id: String
            if let currentId {
                id = try await svc.update(currentId, envelope)
            } else {
                id = try await svc.create(envelope)
            }
            stored = id
            if run { _ = try await svc.run(id) }
        }
        if let stored {
            ChangeFeed.shared.bump(.calculations)
            savedId = stored
            // Nova versão no servidor: a próxima gravação precisa do `updatedAt` atual.
            updatedAt = (try? await svc.get(stored))?.updatedAt ?? updatedAt
        }
        guard ok, let stored else {
            if runner.error?.code == "CALCULATION_CHANGED" { remoteChanged = true }
            if let e = runner.error, e.status != 422 { toasts.error(e) }
            return
        }
        toasts.success(run ? "Cálculo salvo e calculado." : "Cálculo salvo.")
        dismiss()
        onSaved(stored)
    }
}

// MARK: - Seções do formulário

private struct CalcsDebtDataSection: View {
    @Binding var input: CalcInput
    @Binding var matter: PickedEntity?
    @Binding var contact: PickedEntity?
    let indices: [CalcIndexInfo]

    var body: some View {
        OFormSection("Dados do cálculo") {
            OTextField("Descrição", text: Binding(get: { input.description }, set: { input.description = String($0.prefix(400)) }),
                       placeholder: "Ex.: Débito do contrato de locação", identifier: "calculations.descricao")
            OEntityField("Processo", type: .matter, selection: $matter, placeholder: "Vincular processo", identifier: "calculations.processo")
            OEntityField("Pessoa", type: .contact, selection: $contact, placeholder: "Vincular pessoa", identifier: "calculations.pessoa")
            CalcsDateField("Atualizar até", date: $input.updateDate)
            OSelectField("Índice de correção", selection: $input.index, options: indexOptions)
                .accessibilityIdentifier("calculations.indice")
            if let hint = coverageHint {
                Text(hint).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            OToggleRow("Aplicar deflação", subtitle: "Considera os índices negativos do período.", isOn: $input.deflate)
        }
    }

    private var indexOptions: [(String, String)] {
        CalcCatalog.indexCodes.map { code in
            let unavailable = indices.first { $0.code == code }?.available == false
            return (code, unavailable ? "\(CalcCatalog.indexLabel(code)) — indisponível" : CalcCatalog.indexLabel(code))
        }
    }

    private var coverageHint: String? {
        if input.index == "NONE" { return nil }
        guard let info = indices.first(where: { $0.code == input.index }) else { return nil }
        if info.available == false { return info.unavailableReason ?? "Índice indisponível no momento." }
        if let covered = info.coveredThrough { return "Série disponível até \(BR.date(covered))." }
        return "Série ainda sem cobertura."
    }
}

private struct CalcsDebtInterestSection: View {
    @Binding var input: CalcInput

    var body: some View {
        OFormSection("Juros") {
            OSelectField("Modalidade", selection: Binding(get: { input.interest.kind }, set: { input.interest = .switching(to: $0) }),
                         options: CalcCatalog.interestKinds.map { ($0.value, $0.label) })
                .accessibilityIdentifier("calculations.juros")
            if input.interest.kind == "COUNTING" { counting }
            if input.interest.kind == "LEGAL_RATE_12_6" {
                CalcsDateField("Início dos juros de 12%", date: Binding(
                    get: { input.interest.cutover12Date ?? CalcCatalog.defaultCutover12 },
                    set: { input.interest.cutover12Date = $0 }))
                CalcsDateField("Início da Taxa Legal", date: Binding(
                    get: { input.interest.legalRateStartDate ?? CalcCatalog.defaultLegalRateStart },
                    set: { input.interest.legalRateStartDate = $0 }))
            }
            Text(CalcSheetBuilder.interestHeader(input.interest)).font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
    }

    @ViewBuilder
    private var counting: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            CalcsDecimalField("Taxa (%)", value: $input.interest.ratePct, money: false, placeholder: "1")
            OSelectField("Período", selection: Binding(get: { input.interest.period ?? "MONTH" }, set: { input.interest.period = $0 }),
                         options: CalcCatalog.periods.map { ($0.value, $0.label) })
        }
        OToggleRow("Juros compostos", isOn: Binding(get: { input.interest.compound == true }, set: { input.interest.compound = $0 }))
        OToggleRow("Proporcional aos dias", isOn: Binding(get: { input.interest.proRata == true }, set: { input.interest.proRata = $0 }))
    }
}

private struct CalcsDebtAdjustmentsSection: View {
    @Binding var input: CalcInput

    var body: some View {
        OFormSection("Multas, honorários e ajustes") {
            CalcsDecimalField("Multa (%)", value: Binding(get: { input.penalty.percent }, set: { input.penalty.percent = $0 ?? "0" }),
                              money: false, placeholder: "0")
            OToggleRow("Multa sobre juros", isOn: $input.penalty.onInterest)
            OToggleRow("Multa nas parcelas futuras", isOn: $input.penalty.onFutureInstallments)
            OSelectField("Art. 523", selection: $input.article523, options: CalcCatalog.article523.map { ($0.value, $0.label) })
            HStack(alignment: .top, spacing: OSpace.md) {
                OSelectField("Honorários", selection: $input.attorneyFee.type, options: CalcCatalog.feeTypes.map { ($0.value, $0.label) })
                CalcsDecimalField(input.attorneyFee.type == "PERCENT" ? "Valor (%)" : "Valor dos honorários",
                                  value: Binding(get: { input.attorneyFee.value }, set: { input.attorneyFee.value = $0 ?? "0" }),
                                  money: input.attorneyFee.type == "FIXED", placeholder: "0")
            }
            OToggleRow("Honorários sobre multa", isOn: $input.attorneyFee.onPenalty)
            OTextField("Descrição do ajuste livre", text: Binding(
                get: { input.freeField?.description ?? "" },
                set: { input.freeField = CalcFreeField(description: String($0.prefix(100)), value: input.freeField?.value ?? "0") }),
                       placeholder: "Ex.: Despesas de diligência")
            CalcsDecimalField("Valor do ajuste livre", value: Binding(
                get: { input.freeField?.value },
                set: { v in input.freeField = v.map { CalcFreeField(description: input.freeField?.description ?? "", value: $0) } }),
                              allowNegative: true)
        }
    }
}

// MARK: - Parcela

/// Edição de uma parcela (data, valor, juros a partir de, descrição e tipo).
private struct CalcsDebtItemSheet: View {
    let isNew: Bool
    let onSave: (CalcItemInput) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var item: CalcItemInput

    init(item: CalcItemInput, isNew: Bool, onSave: @escaping (CalcItemInput) -> Void) {
        self.isNew = isNew
        self.onSave = onSave
        _item = State(initialValue: item)
    }

    var body: some View {
        OFormSheet("Parcela", confirmTitle: isNew ? "Adicionar" : "Salvar") {
            onSave(item)
            dismiss()
        } content: {
            CalcsAdaptiveRow {
                CalcsOptionalDateField("Data", date: $item.date)
                CalcsDecimalField("Valor", value: $item.value, allowNegative: true, identifier: "calculations.parcela.valor")
            }
            CalcsOptionalDateField("Juros a partir de", date: $item.interestFrom, placeholder: "Data da parcela")
            OTextField("Descrição", text: Binding(get: { item.description }, set: { item.description = String($0.prefix(50)) }),
                       identifier: "calculations.parcela.descricao")
            OSelectField("Tipo", selection: $item.kind, options: CalcCatalog.itemKinds.map { ($0.value, $0.label) })
            OBanner("Valor negativo = pagamento ou abatimento: recebe correção e juros, mas não multa. Preencha “Juros a partir de” só se os juros começarem em data diferente da parcela. Custas recebem só correção monetária.",
                    tone: .neutral)
        }
        .presentationDetents([.large])
    }
}
