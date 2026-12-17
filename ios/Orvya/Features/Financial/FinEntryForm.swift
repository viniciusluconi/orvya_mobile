import OrvyaKit
import SwiftUI

/// Adicionar/editar entrada ou saída (`EntryFormModal` do web), com "Salvar e emitir boleto".
struct FinEntryFormView: View {
    let direction: String
    let editing: FinEntry?
    let lookups: FinLookups
    var onSaved: (FinEntry) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var settled = false
    @State private var dueDate = LocalDate.today
    @State private var settledAt = LocalDate.today
    @State private var kind = "STANDALONE"
    @State private var counterpart: SuggestOption?
    @State private var descriptionText = ""
    @State private var value = ""
    @State private var documentNumber = ""
    @State private var categoryId = ""
    @State private var costCenterId = ""
    @State private var accountId = ""
    @State private var matter: SuggestOption?
    @State private var recurring = false
    @State private var scope = "this"
    @State private var hydrated = false
    @State private var saved: FinEntry?
    @State private var chargeError: APIError?
    @State private var charge: FinChargeResult?
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let flags: [Bool]
        let dates: [LocalDate]
        let options: [String?]
        let texts: [String]
    }

    private var snapshot: Snapshot {
        Snapshot(flags: [settled, recurring], dates: [dueDate, settledAt], options: [counterpart?.id, matter?.id],
                 texts: [kind, descriptionText, value, documentNumber, categoryId, costCenterId, accountId, scope])
    }

    /// Depois de salvo (cobrança pendente), o lançamento já não se perde ao fechar.
    private var dirty: Bool { saved == nil && baseline.isDirty(snapshot) }

    private var isIn: Bool { direction == "IN" }
    private var kinds: [FinOption] { isIn ? FinEntry.inKinds : FinEntry.outKinds }
    private var fromBill: Bool { editing?.billId != nil }
    private var account: FinAccount? { lookups.account(accountId) }
    private static let defaultFor = ["HONORARY": "HONORARY", "ADVANCE": "ADVANCE_EXPENSE", "CLIENT_EXPENSE": "EXPENSE"]

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let saved, let chargeError {
                        Section {
                            Text("O lançamento \(saved.description) foi salvo. Tentar de novo emite só a cobrança, sem duplicar o lançamento.")
                            Label(chargeError.userMessage, systemImage: "exclamationmark.triangle").foregroundStyle(Color.statusDanger)
                        } header: { Text("Lançamento salvo; cobrança pendente") }
                    } else {
                        fields
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton(saved != nil ? "Fechar" : "Cancelar") {
                        if dirty { confirmDiscard = true } else { dismiss() }
                    }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            // A ação principal fica fixa embaixo: salvar o lançamento ou, salvo com a cobrança pendente, tentar emiti-la.
            .orvyaBottomAction(saved != nil ? "Tentar emitir cobrança" : saveTitle,
                               isEnabled: saved != nil || editing?.transfer != true,
                               isLoading: runner.isRunning,
                               identifier: saved != nil ? "financial.emitir" : "financial.salvar") {
                Task {
                    if saved != nil { await emit() } else { await save(withCharge: false) }
                }
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
            .onAppear {
                hydrate()
                baseline.capture(snapshot)
            }
            .sheet(item: $charge, onDismiss: { dismiss() }) { FinChargeResultSheet(charge: $0) }
        }
    }

    private var title: String {
        editing != nil ? (isIn ? "Editar entrada" : "Editar saída") : (isIn ? "Adicionar entrada" : "Adicionar saída")
    }

    /// Texto do botão de baixo: o verbo e o objeto da folha na criação; "Salvar" na edição.
    private var saveTitle: String {
        editing != nil ? "Salvar" : (isIn ? "Adicionar entrada" : "Adicionar saída")
    }

    @ViewBuilder
    private var fields: some View {
        if editing?.transfer == true {
            Section { BannerView(text: "Lançamentos de transferência não podem ser editados. Exclua a transferência e crie outra.") }
        }
        if fromBill, let n = editing?.bill?.number {
            Section { BannerView(text: "Lançamento gerado pela fatura nº \(n). Valor e contato seguem a fatura.", tone: .neutral, systemImage: "info") }
        }
        FinFormError(runner: runner)
        Section {
            Picker("Situação", selection: $settled) {
                Text(isIn ? "A receber" : "A pagar").tag(false)
                Text(isIn ? "Recebida" : "Paga").tag(true)
            }
            .pickerStyle(.segmented)
            DatePicker(isIn ? "A receber em" : "Vencimento", selection: $dueDate.finDate, displayedComponents: .date)
            FieldErrorText(message: runner.message(for: "dueDate"))
            if settled {
                DatePicker(isIn ? "Recebida em" : "Paga em", selection: $settledAt.finDate, displayedComponents: .date)
            }
            Picker("Tipo", selection: $kind) {
                ForEach(kinds) { Text($0.label).tag($0.value) }
            }
            .disabled(fromBill)
            .onChange(of: kind) { _, k in applyDefaultCategory(k) }
        }
        Section {
            EntityPicker(title: isIn ? "Recebida de" : "Paga para", type: .contact, selection: $counterpart, allowsClear: false)
                .disabled(fromBill)
            FieldErrorText(message: runner.message(for: "counterpartId"))
            TextField("Descrição", text: $descriptionText, prompt: Text(isIn ? "Ex.: Honorários de outubro" : "Ex.: Aluguel do escritório"))
                .accessibilityIdentifier("financial.descricao")
            FieldErrorText(message: runner.message(for: "description"))
            FinMoneyField(title: "Valor", text: $value, error: runner.message(for: "value"))
                .disabled(fromBill)
            TextField("Número do documento", text: $documentNumber, prompt: Text("NF, recibo ou comprovante"))
        }
        Section {
            Picker("Categoria", selection: $categoryId) {
                Text("Selecione").tag("")
                ForEach(lookups.categories?.entryOptions(current: categoryId) ?? []) { opt in
                    Text(opt.isChild ? "   \(opt.category.name)" : opt.category.name).tag(opt.category.id)
                }
            }
            FieldErrorText(message: runner.message(for: "categoryId"))
            Picker("Centro de custo", selection: $costCenterId) {
                Text("Nenhum").tag("")
                ForEach(lookups.costCenters.filter { $0.isActive || $0.id == costCenterId }) { Text($0.name).tag($0.id) }
            }
            Picker("Conta", selection: $accountId) {
                Text("Selecione").tag("")
                ForEach(lookups.accounts.filter { $0.isActive || $0.id == accountId }) { Text($0.name).tag($0.id) }
            }
            FieldErrorText(message: runner.message(for: "accountId"))
            EntityPicker(title: "Processo", type: .matter, selection: $matter, placeholder: "Opcional")
        }
        if editing == nil {
            Section {
                Toggle("Repetir lançamento mensalmente", isOn: $recurring)
            } footer: {
                if recurring { Text("Serão criadas 12 ocorrências mensais; as próximas são geradas automaticamente.") }
            }
        } else if editing?.recurrenceGroupId != nil {
            Section("Aplicar alteração a") {
                Picker("Aplicar alteração a", selection: $scope) {
                    Text("Somente este lançamento").tag("this")
                    Text("Este e os próximos em aberto").tag("following")
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
        if isIn && !settled && editing == nil {
            Section {
                Button {
                    Task { await save(withCharge: true) }
                } label: {
                    Label("Salvar e emitir boleto", systemImage: "qrcode")
                }
                .disabled(runner.isRunning || account?.isChargeEnabled != true)
                .accessibilityIdentifier("financial.salvarBoleto")
            } footer: {
                if account?.isChargeEnabled != true { Text("Credencie esta conta para emitir boletos.") }
            }
        }
    }

    private func hydrate() {
        guard !hydrated else { return }
        hydrated = true
        let today = session.finAccess.today
        dueDate = today
        settledAt = today
        if let e = editing {
            settled = e.settled
            dueDate = e.dueDate
            settledAt = e.settledAt ?? today
            kind = e.kind
            counterpart = e.counterpart.map { SuggestOption(id: $0.id, label: $0.name) }
            descriptionText = e.description
            value = FinFormat.input(e.value)
            documentNumber = e.documentNumber ?? ""
            categoryId = e.categoryId
            costCenterId = e.costCenterId ?? ""
            accountId = e.accountId
            matter = e.matter.map { SuggestOption(id: $0.id, label: $0.title ?? "Processo") }
        } else {
            accountId = lookups.defaultAccount?.id ?? ""
            applyDefaultCategory(kind)
        }
    }

    private func applyDefaultCategory(_ k: String) {
        guard editing == nil, let df = Self.defaultFor[k], let c = lookups.categories?.flattened.first(where: { $0.defaultFor == df }) else { return }
        categoryId = c.id
    }

    private func input() -> FinEntryInput {
        FinEntryInput(direction: direction, kind: kind, settled: settled, dueDate: dueDate, settledAt: settled ? settledAt : nil,
                      counterpartId: counterpart?.id ?? "", description: descriptionText, value: FinFormat.api(value) ?? "",
                      documentNumber: documentNumber.nilIfBlank, categoryId: categoryId, costCenterId: costCenterId.isEmpty ? nil : costCenterId,
                      accountId: accountId, matterId: matter?.id, recurringMonthly: editing == nil ? recurring : nil,
                      scope: editing?.recurrenceGroupId != nil ? scope : (editing != nil ? "this" : nil))
    }

    private func save(withCharge: Bool) async {
        let svc = session.finService
        var result: FinEntry?
        let ok = await runner.run { _ in
            if let e = editing {
                result = try await svc.updateEntry(e.id, input())
            } else {
                result = try await svc.createEntry(input())
            }
        }
        guard ok, let entry = result else { return }
        onSaved(entry)
        await lookups.reloadAccounts(session)
        if !withCharge {
            toasts.success(editing != nil ? "O lançamento foi alterado." : recurring ? "Os lançamentos mensais foram criados." : "O lançamento foi salvo.")
            dismiss()
            return
        }
        saved = entry
        await emit()
    }

    private func emit() async {
        guard let entry = saved else { return }
        let svc = session.finService
        var result: FinChargeResult?
        let ok = await runner.run { _ in result = try await svc.chargeEntry(entry.id, billingType: "UNDEFINED") }
        if ok, let result {
            chargeError = nil
            toasts.success("Lançamento salvo e cobrança emitida.")
            onSaved(entry)
            charge = result
        } else {
            chargeError = runner.error
            toasts.error("Lançamento salvo, mas o boleto não foi emitido.")
        }
    }
}

/// Transferência entre contas (`TransferForm` do web).
struct FinTransferFormView: View {
    let lookups: FinLookups
    var onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var fromAccountId = ""
    @State private var toAccountId = ""
    @State private var date = LocalDate.today
    @State private var value = ""
    @State private var descriptionText = ""
    @State private var documentNumber = ""
    @State private var responsibleId = ""
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let date: LocalDate
        let texts: [String]
    }

    private var snapshot: Snapshot {
        Snapshot(date: date, texts: [fromAccountId, toAccountId, value, descriptionText, documentNumber, responsibleId])
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    FinFormError(runner: runner)
                    Section {
                        Picker("Conta de origem", selection: $fromAccountId) {
                            Text("Selecione").tag("")
                            ForEach(lookups.activeAccounts) { Text($0.name).tag($0.id) }
                        }
                        FieldErrorText(message: runner.message(for: "fromAccountId"))
                        Picker("Conta de destino", selection: $toAccountId) {
                            Text("Selecione").tag("")
                            ForEach(lookups.activeAccounts) { Text($0.name).tag($0.id) }
                        }
                        FieldErrorText(message: runner.message(for: "toAccountId"))
                    }
                    Section {
                        DatePicker("Data", selection: $date.finDate, displayedComponents: .date)
                        FinMoneyField(title: "Valor", text: $value, error: runner.message(for: "value"))
                        TextField("Descrição", text: $descriptionText, prompt: Text("Ex.: Reforço de caixa"))
                            .accessibilityIdentifier("financial.descricao")
                        FieldErrorText(message: runner.message(for: "description"))
                        TextField("Número do documento", text: $documentNumber)
                        FinMemberPicker(title: "Responsável", members: lookups.members, selection: $responsibleId, fallbackName: session.finAccess.userName)
                        FieldErrorText(message: runner.message(for: "responsibleId"))
                    }
                    Section {
                        Button("Salvar e adicionar outra") { Task { await save(another: true) } }.disabled(runner.isRunning)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Adicionar transferência")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Adicionar transferência", isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await save(another: false) }
            }
            .onAppear {
                if responsibleId.isEmpty { responsibleId = session.finAccess.userId }
                date = session.finAccess.today
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save(another: Bool) async {
        let svc = session.finService
        let input = FinTransferInput(fromAccountId: fromAccountId, toAccountId: toAccountId, date: date, value: FinFormat.api(value) ?? "",
                                     documentNumber: documentNumber.nilIfBlank, description: descriptionText, responsibleId: responsibleId)
        let ok = await runner.run { _ in _ = try await svc.createTransfer(input) }
        guard ok else { return }
        toasts.success("A transferência foi registrada.")
        onSaved()
        await lookups.reloadAccounts(session)
        if another {
            value = ""
            descriptionText = ""
            documentNumber = ""
            date = session.finAccess.today
            // A transferência já foi registrada: o formulário limpo vira o novo ponto de partida.
            baseline.capture(snapshot, force: true)
        } else {
            dismiss()
        }
    }
}
