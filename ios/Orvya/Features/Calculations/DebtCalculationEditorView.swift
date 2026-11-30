import OrvyaKit
import SwiftUI

/// Rota `/app/calculos/{id}`: o cálculo de débitos salvo, aberto no editor.
struct CalculationDetailView: View {
    let id: String

    init(id: String) { self.id = id }

    var body: some View {
        DebtCalculationEditorView(id: id)
    }
}

/// Cálculo de débitos: dados, juros, multas e honorários, e as parcelas; salva como rascunho ou calcula.
struct DebtCalculationEditorView: View {
    let initialId: String?
    let prefillMatterId: String?
    let prefillContactId: String?

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var currentId: String?
    @State private var detail: CalcDetail?
    @State private var loadError: Error?
    @State private var loading = false
    @State private var input = CalcInput.defaults(today: CalcDates.todaySP())
    @State private var matter: SuggestOption?
    @State private var contact: SuggestOption?
    @State private var indices: [CalcIndexInfo] = []
    @State private var runner = ActionRunner()
    @State private var baseline: CalcEditorSnapshot?
    @State private var remoteChanged = false
    @State private var showMemory = false
    @State private var duplicatedId: String?
    @State private var confirmDelete = false
    @State private var editingItem: CalcItemInput?
    /// Parcela criada por "Adicionar parcela" e ainda não confirmada na folha da parcela: sai da lista se a folha for
    /// cancelada.
    @State private var addedItemId: UUID?
    @State private var generateCount = 12
    @State private var confirmLeave = false
    /// Botão de baixo que está salvando (o indicador vai só nele).
    @State private var saving: CalcSaving?

    private enum CalcSaving { case draft, run }

    init(id: String?, prefillMatterId: String? = nil, prefillContactId: String? = nil) {
        initialId = id
        self.prefillMatterId = prefillMatterId
        self.prefillContactId = prefillContactId
        _currentId = State(initialValue: id)
    }

    private var service: CalculationsService { CalculationsService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var editable: Bool { !readOnly && (currentId == nil || detail?.canManage == true) }
    private var snapshot: CalcEditorSnapshot { CalcEditorSnapshot(input: input, matterId: matter?.id, contactId: contact?.id) }
    private var dirty: Bool { baseline.map { $0 != snapshot } ?? false }

    var body: some View {
        Group {
            if session.me?.feature("calculations") == false {
                CalcPlanUnavailable(message: "Seu plano não inclui Cálculos.")
            } else if currentId != nil && detail == nil {
                if let loadError {
                    ErrorStateView(error: loadError) { await load() }
                } else {
                    LoadingStateView()
                }
            } else {
                form
            }
        }
        .navigationTitle(currentId == nil ? "Novo cálculo" : "Cálculo de débitos")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(dirty && editable)
        // Com alterações pendentes, a folha não fecha arrastando para baixo (sairia sem a confirmação do "Cancelar").
        .interactiveDismissDisabled(dirty && editable)
        // O botão de calcular fica embaixo, como nos editores RGPS: a barra de abas flutuante o cobriria.
        .hidesTabBar(true)
        .toolbar { toolbar }
        .task {
            if indices.isEmpty { indices = (try? await service.indices()) ?? [] }
            if currentId != nil, detail == nil { await load() } else if currentId == nil { await prefill() }
        }
        .navigationDestination(isPresented: $showMemory) {
            if let id = currentId { CalculationMemoryView(id: id) }
        }
        .navigationDestination(item: $duplicatedId) { id in DebtCalculationEditorView(id: id) }
        .confirmDelete("Excluir cálculo?", message: "As parcelas e os resultados salvos serão excluídos.", isPresented: $confirmDelete) {
            Task { await remove() }
        }
        .confirmationDialog("Sair sem salvar?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Sair sem salvar", role: .destructive) { dismiss() }
            Button("Continuar editando", role: .cancel) {}
        } message: {
            Text("As alterações feitas nesta tela não foram salvas.")
        }
        .sheet(item: $editingItem, onDismiss: discardCancelledNewItem) { item in
            CalcItemEditorSheet(item: item, editable: editable, isNew: item.id == addedItemId) { updated in
                if updated.id == addedItemId { addedItemId = nil }
                if let i = input.items.firstIndex(where: { $0.id == updated.id }) { input.items[i] = updated }
            }
        }
    }

    // MARK: Formulário

    private var form: some View {
        Form {
            Group {
                if remoteChanged {
                    Section { BannerView(text: "O cálculo mudou em outra sessão. Reabra antes de salvar.", tone: .warning) }
                }
                if runner.error != nil {
                    Section { CalcErrorsBanner(error: runner.error) }
                }
                if detail?.status == "STALE" {
                    Section { BannerView(text: "Os índices foram revisados. Recalcule para usar as séries atuais.", tone: .warning) }
                }
                if let detail, !detail.canManage {
                    Section { BannerView(text: "Só quem criou o cálculo ou um coordenador pode alterá-lo.", tone: .info, systemImage: "lock") }
                }
                dataSection
                interestSection
                adjustmentsSection
                itemsSection
                if currentId != nil, detail?.lastResult != nil {
                    Section {
                        Button { showMemory = true } label: { Label("Ver memória de cálculo", systemImage: "doc.text.magnifyingglass") }
                            .accessibilityIdentifier("calculations.memoria")
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .disabled(runner.isRunning)
        // Sem forçar: com alterações pendentes, puxar o formulário para baixo ao rolar até o topo recarregava o cálculo
        // do servidor e apagava a edição sem aviso. Como nos editores RGPS.
        .refreshable { if currentId != nil { await load() } }
        .accessibilityIdentifier("calculations.editor")
        // "Salvar rascunho" e "Salvar e calcular" fixos embaixo, como no rodapé do web (a barra de abas fica escondida).
        // Sem permissão para alterar, a barra não aparece: os dois botões ficariam sempre desabilitados.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if editable { actionBar }
        }
    }

    private var actionBar: some View {
        BottomActionBar {
            Button {
                saving = .draft
                Task {
                    await saveDraft()
                    saving = nil
                }
            } label: {
                if saving == .draft { ProgressView().accessibilityLabel("Salvar rascunho") } else { Text("Salvar rascunho") }
            }
            .buttonStyle(.orvyaSecondary)
            .disabled(!editable || runner.isRunning)
            .accessibilityIdentifier("calculations.salvar")
            Button {
                saving = .run
                Task {
                    await saveAndRun()
                    saving = nil
                }
            } label: {
                if saving == .run { ProgressView().accessibilityLabel("Salvar e calcular") } else { Text("Salvar e calcular") }
            }
            .buttonStyle(.orvyaPrimary)
            .disabled(!editable || runner.isRunning)
            .accessibilityIdentifier("calculations.calcular")
        }
    }

    private var dataSection: some View {
        Section("Dados do cálculo") {
            TextField("Descrição", text: Binding(get: { input.description }, set: { input.description = String($0.prefix(400)) }), axis: .vertical)
                .lineLimit(1...4)
                .accessibilityIdentifier("calculations.descricao")
            EntityPicker(title: "Processo", type: .matter, selection: $matter, placeholder: "Vincular processo")
            EntityPicker(title: "Pessoa", type: .contact, selection: $contact, placeholder: "Vincular pessoa")
            CalcRequiredDateField(title: "Atualizar até", date: $input.updateDate, identifier: "calculations.atualizarAte")
            Picker("Índice de correção", selection: $input.index) {
                ForEach(CalcCatalog.indexCodes, id: \.self) { code in
                    let info = indices.first { $0.code == code }
                    let unavailable = info?.available == false
                    Text(unavailable ? "\(CalcCatalog.indexLabel(code)) — indisponível" : CalcCatalog.indexLabel(code))
                        .tag(code)
                        .selectionDisabled(unavailable && code != input.index)
                }
            }
            .accessibilityIdentifier("calculations.indice")
            if let hint = coverageHint {
                Text(hint).font(.orvya(.footnote)).foregroundStyle(.secondary)
            }
            Toggle("Aplicar deflação", isOn: $input.deflate)
        }
        .disabled(!editable)
    }

    private var coverageHint: String? {
        if input.index == "NONE" { return nil }
        guard let info = indices.first(where: { $0.code == input.index }) else { return nil }
        if info.available == false { return info.unavailableReason }
        if let covered = info.coveredThrough { return "Série disponível até \(BR.date(covered))" }
        return "Série ainda sem cobertura."
    }

    private var interestSection: some View {
        Section("Juros") {
            Picker("Modalidade", selection: Binding(get: { input.interest.kind }, set: { input.interest = .switching(to: $0) })) {
                ForEach(CalcCatalog.interestKinds, id: \.value) { k in Text(k.label).tag(k.value) }
            }
            .accessibilityIdentifier("calculations.juros")
            if input.interest.kind == "COUNTING" {
                CalcDecimalField("Taxa (%)", value: $input.interest.ratePct, money: false, prompt: "1")
                Picker("Período", selection: Binding(get: { input.interest.period ?? "MONTH" }, set: { input.interest.period = $0 })) {
                    ForEach(CalcCatalog.periods, id: \.value) { p in Text(p.label).tag(p.value) }
                }
                Toggle("Juros compostos", isOn: Binding(get: { input.interest.compound == true }, set: { input.interest.compound = $0 }))
                Toggle("Proporcional aos dias", isOn: Binding(get: { input.interest.proRata == true }, set: { input.interest.proRata = $0 }))
            }
            if input.interest.kind == "LEGAL_RATE_12_6" {
                CalcRequiredDateField(title: "Início dos juros de 12%", date: Binding(get: { input.interest.cutover12Date ?? CalcCatalog.defaultCutover12 }, set: { input.interest.cutover12Date = $0 }))
                CalcRequiredDateField(title: "Início da Taxa Legal", date: Binding(get: { input.interest.legalRateStartDate ?? CalcCatalog.defaultLegalRateStart }, set: { input.interest.legalRateStartDate = $0 }))
            }
        }
        .disabled(!editable)
    }

    private var adjustmentsSection: some View {
        Section {
            CalcDecimalField("Multa (%)", value: Binding(get: { input.penalty.percent }, set: { input.penalty.percent = $0 ?? "0" }), money: false, prompt: "0")
            Toggle("Multa sobre juros", isOn: $input.penalty.onInterest)
            Toggle("Multa nas parcelas futuras", isOn: $input.penalty.onFutureInstallments)
            Picker("Art. 523", selection: $input.article523) {
                ForEach(CalcCatalog.article523, id: \.value) { a in Text(a.label).tag(a.value) }
            }
            Picker("Honorários", selection: $input.attorneyFee.type) {
                ForEach(CalcCatalog.feeTypes, id: \.value) { f in Text(f.label).tag(f.value) }
            }
            CalcDecimalField(input.attorneyFee.type == "PERCENT" ? "Honorários (%)" : "Honorários (R$)",
                             value: Binding(get: { input.attorneyFee.value }, set: { input.attorneyFee.value = $0 ?? "0" }),
                             money: input.attorneyFee.type == "FIXED", prompt: "0")
            Toggle("Honorários sobre multa", isOn: $input.attorneyFee.onPenalty)
            TextField("Descrição do ajuste livre", text: Binding(
                get: { input.freeField?.description ?? "" },
                set: { input.freeField = CalcFreeField(description: String($0.prefix(100)), value: input.freeField?.value ?? "0") }))
            CalcDecimalField("Valor do ajuste livre", value: Binding(
                get: { input.freeField?.value },
                set: { v in input.freeField = v.map { CalcFreeField(description: input.freeField?.description ?? "", value: $0) } }), allowNegative: true)
        } header: {
            Text("Multas, honorários e ajustes")
        }
        .disabled(!editable)
    }

    private var itemsSection: some View {
        Section {
            ForEach(input.items) { item in
                Button {
                    editingItem = item
                } label: {
                    itemRow(item)
                }
                .accessibilityIdentifier("calculations.parcela")
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if editable && input.items.count > 1 {
                        Button(role: .destructive) { input.items.removeAll { $0.id == item.id } } label: {
                            Label("Remover", systemImage: OrvyaIcon.delete)
                        }
                    }
                    if editable && input.items.count < CalcCatalog.maxItems {
                        Button {
                            if let i = input.items.firstIndex(where: { $0.id == item.id }) {
                                var copy = item
                                copy.id = UUID()
                                input.items.insert(copy, at: i + 1)
                            }
                        } label: {
                            Label("Duplicar", systemImage: OrvyaIcon.duplicate)
                        }
                        .tint(.brandPrimary)
                    }
                }
            }
            .onMove { from, to in if editable { input.items.move(fromOffsets: from, toOffset: to) } }
            if editable {
                Button {
                    let item = CalcItemInput(seq: input.items.count + 1)
                    input.items.append(item)
                    addedItemId = item.id
                    editingItem = item
                } label: {
                    Label("Adicionar parcela", systemImage: "plus")
                }
                .orvyaAddField()
                .disabled(input.items.count >= CalcCatalog.maxItems)
                .accessibilityIdentifier("calculations.parcela.adicionar")
                Stepper("Quantidade de parcelas: \(generateCount)", value: $generateCount, in: 1...CalcCatalog.maxItems)
                Button("Gerar parcelas mensais") { input = input.generatingMonthlyItems(count: generateCount) }
                    .disabled(input.items.first?.date == nil)
            }
        } header: {
            Text("Parcelas, pagamentos e custas")
        } footer: {
            Text("\(input.items.count) de \(CalcCatalog.maxItems) parcelas. Pagamentos e abatimentos em valor negativo. Custas só têm correção monetária.")
        }
    }

    private func itemRow(_ item: CalcItemInput) -> some View {
        let n = (input.items.firstIndex { $0.id == item.id } ?? 0) + 1
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(n). \(item.description.isEmpty ? (item.kind == "COST" ? "Custas" : "Parcela") : item.description)")
                    .foregroundStyle(Color.orvyaInk)
                Text([item.date.map { BR.date($0) } ?? "Sem data", item.kind == "COST" ? "Custas" : nil, item.interestFrom.map { "juros desde \(BR.date($0))" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.orvya(.caption))
                    .foregroundStyle(item.date == nil ? Color.statusWarning : .secondary)
            }
            Spacer()
            Text(item.value.map { BR.money($0) } ?? "—")
                .font(.orvya(.subheadline).monospacedDigit())
                .foregroundStyle(CalcDecimal.isNegative(item.value ?? "0") ? Color.statusSuccess : Color.orvyaInk)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if dirty && editable {
            ToolbarItem(placement: .cancellationAction) { Group {
                SheetCloseButton("Cancelar") { confirmLeave = true }
            }.orvyaHeaderTint() }
        }
        if currentId != nil {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Menu {
                    if detail?.lastResult != nil {
                        Button { showMemory = true } label: { Label("Ver memória de cálculo", systemImage: "doc.text.magnifyingglass") }
                    }
                    if !readOnly {
                        Button { Task { await duplicate() } } label: { Label("Duplicar", systemImage: OrvyaIcon.duplicate) }
                    }
                    if editable {
                        Button(role: .destructive) { confirmDelete = true } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                    }
                } label: {
                    Label("Mais ações", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("calculations.mais")
            }.orvyaHeaderTint() }
        }
    }

    // MARK: Ações

    /// "Adicionar parcela" seguido de "Cancelar": a parcela em branco não fica na lista.
    private func discardCancelledNewItem() {
        guard let id = addedItemId else { return }
        addedItemId = nil
        if input.items.count > 1 { input.items.removeAll { $0.id == id } }
    }

    private func hydrate(_ d: CalcDetail) {
        detail = d
        input = d.input
        if input.items.isEmpty { input.items = [CalcItemInput()] }
        matter = d.matter.map { SuggestOption(id: $0.id, label: $0.title) }
        contact = d.contact.map { SuggestOption(id: $0.id, label: $0.name) }
        baseline = snapshot
        remoteChanged = false
    }

    private func load(force: Bool = false) async {
        guard let id = currentId, !loading else { return }
        if dirty && !force { return }
        loading = true
        defer { loading = false }
        do {
            let d = try await service.get(id)
            hydrate(d)
            loadError = nil
        } catch APIError.cancelled {
        } catch {
            if detail == nil { loadError = error } else { toasts.error(error) }
        }
    }

    /// "Novo cálculo" a partir do processo ou da pessoa.
    private func prefill() async {
        defer { baseline = snapshot }
        if let id = prefillMatterId, matter == nil, let m = try? await session.client.send(.get("/matters/\(id)"), as: JSONValue.self) {
            matter = SuggestOption(id: id, label: m["title"]?.stringValue ?? "Processo")
        }
        if let id = prefillContactId, contact == nil, let c = try? await session.client.send(.get("/contacts/\(id)"), as: JSONValue.self) {
            contact = SuggestOption(id: id, label: c["name"]?.stringValue ?? "Pessoa")
        }
    }

    private func envelope() -> CalcEnvelope {
        CalcEnvelope(input: input, matterId: matter?.id, contactId: contact?.id, expectedUpdatedAt: currentId == nil ? nil : detail?.updatedAt)
    }

    /// Grava; devolve o id salvo.
    private func save() async throws -> String {
        let id: String
        if let current = currentId {
            id = try await service.update(current, envelope())
        } else {
            id = try await service.create(envelope())
        }
        return id
    }

    private func handle(_ error: APIError?) {
        guard let error else { return }
        if error.code == "CALCULATION_CHANGED" { remoteChanged = true }
        toasts.error(error)
    }

    private func saveDraft() async {
        var savedId: String?
        let ok = await runner.run { _ in savedId = try await save() }
        guard ok, let savedId else { return handle(runner.error) }
        currentId = savedId
        baseline = snapshot
        await load(force: true)
        toasts.success("Cálculo salvo.")
    }

    private func saveAndRun() async {
        var savedId: String?
        let ok = await runner.run { _ in
            let id = try await save()
            savedId = id
            _ = try await service.run(id)
        }
        if let savedId { currentId = savedId }
        guard ok else {
            if savedId != nil { baseline = snapshot; await load(force: true) }
            return handle(runner.error)
        }
        baseline = snapshot
        await load(force: true)
        toasts.success("Cálculo salvo e calculado.")
        showMemory = true
    }

    private func duplicate() async {
        guard let id = currentId else { return }
        var newId: String?
        let ok = await runner.run { _ in newId = try await service.duplicate(id) }
        guard ok, let newId else { return handle(runner.error) }
        toasts.success("Cálculo duplicado.")
        duplicatedId = newId
    }

    private func remove() async {
        guard let id = currentId else { return }
        let ok = await runner.run { _ in try await service.delete(id) }
        guard ok else { return handle(runner.error) }
        toasts.success("Cálculo excluído.")
        baseline = snapshot
        dismiss()
    }
}

/// Edição de uma parcela (data, valor, juros a partir de, descrição e tipo).
struct CalcItemEditorSheet: View {
    let original: CalcItemInput
    let editable: Bool
    /// Parcela recém-criada por "Adicionar parcela" (o botão de baixo diz "Adicionar parcela"; na edição, "Salvar").
    let isNew: Bool
    let onSave: (CalcItemInput) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var item: CalcItemInput

    init(item: CalcItemInput, editable: Bool, isNew: Bool = false, onSave: @escaping (CalcItemInput) -> Void) {
        original = item
        self.editable = editable
        self.isNew = isNew
        self.onSave = onSave
        _item = State(initialValue: item)
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        CalcDateField(title: "Data", date: $item.date, identifier: "calculations.parcela.data")
                        CalcDecimalField("Valor", value: $item.value, allowNegative: true, identifier: "calculations.parcela.valor")
                        CalcDateField(title: "Juros a partir de", date: $item.interestFrom)
                        TextField("Descrição", text: Binding(get: { item.description }, set: { item.description = String($0.prefix(50)) }))
                            .accessibilityIdentifier("calculations.parcela.descricao")
                        Picker("Tipo", selection: $item.kind) {
                            ForEach(CalcCatalog.itemKinds, id: \.value) { k in Text(k.label).tag(k.value) }
                        }
                    } footer: {
                        Text("Valor negativo = pagamento ou abatimento: recebe correção e juros, mas não multa. Preencha “Juros a partir de” só se os juros começarem em data diferente da parcela. Custas recebem só correção monetária.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .disabled(!editable)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Parcela")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(isNew ? "Adicionar parcela" : "Salvar", isEnabled: editable, identifier: "calculations.parcela.ok") {
                onSave(item)
                dismiss()
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Estado salvo do editor, para saber se há alterações pendentes.
struct CalcEditorSnapshot: Equatable {
    let input: CalcInput
    let matterId: String?
    let contactId: String?
}
