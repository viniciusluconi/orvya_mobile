import OrvyaKit
import SwiftUI

/// Adicionar/editar entrada ou saída (`EntryFormModal` do web), com a opção de emitir boleto/Pix ao salvar.
struct FinEntryFormSheet: View {
    let direction: String
    let editing: FinEntry?
    let lookups: FinLookupStore
    var onSaved: (FinEntry) -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var settled = false
    @State private var dueDate = Date()
    @State private var settledAt = Date()
    @State private var kind = "STANDALONE"
    @State private var counterpart: PickedEntity?
    @State private var descriptionText = ""
    @State private var value = ""
    @State private var documentNumber = ""
    @State private var categoryId = ""
    @State private var costCenterId = ""
    @State private var accountId = ""
    @State private var matter: PickedEntity?
    @State private var recurring = false
    @State private var scope = "this"
    @State private var emitCharge = false
    @State private var hydrated = false

    init(direction: String, editing: FinEntry?, lookups: FinLookupStore, onSaved: @escaping (FinEntry) -> Void = { _ in }) {
        self.direction = direction
        self.editing = editing
        self.lookups = lookups
        self.onSaved = onSaved
        if let e = editing {
            _settled = State(initialValue: e.settled)
            _dueDate = State(initialValue: e.dueDate.localDate)
            _settledAt = State(initialValue: e.settledAt?.localDate ?? Date())
            _kind = State(initialValue: e.kind)
            _counterpart = State(initialValue: e.counterpart.map { PickedEntity(id: $0.id, label: $0.name) })
            _descriptionText = State(initialValue: e.description)
            _value = State(initialValue: e.value)
            _documentNumber = State(initialValue: e.documentNumber ?? "")
            _categoryId = State(initialValue: e.categoryId)
            _costCenterId = State(initialValue: e.costCenterId ?? "")
            _accountId = State(initialValue: e.accountId)
            _matter = State(initialValue: e.matter.map { PickedEntity(id: $0.id, label: $0.title ?? "Processo") })
        }
    }

    private static let defaultCategoryFor = ["HONORARY": "HONORARY", "ADVANCE": "ADVANCE_EXPENSE", "CLIENT_EXPENSE": "EXPENSE"]

    private var isIn: Bool { direction == "IN" }
    private var kinds: [FinOption] { isIn ? FinEntry.inKinds : FinEntry.outKinds }
    private var fromBill: Bool { editing?.billId != nil }
    private var isTransfer: Bool { editing?.transfer == true }
    private var account: FinAccount? { lookups.account(accountId) }
    private var canEmitCharge: Bool { isIn && !settled && editing == nil && account?.isChargeEnabled == true }

    private var title: String {
        if editing != nil { return isIn ? "Editar entrada" : "Editar saída" }
        return isIn ? "Adicionar entrada" : "Adicionar saída"
    }

    private var canSave: Bool {
        !isTransfer && counterpart != nil && !descriptionText.trimmingCharacters(in: .whitespaces).isEmpty
            && Decimal(finAPI: value) > 0 && !categoryId.isEmpty && !accountId.isEmpty
    }

    var body: some View {
        OFormSheet(title, confirmTitle: editing == nil ? "Adicionar" : "Salvar", isSaving: runner.isRunning, canConfirm: canSave,
                   error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            banners
            situationSection
            dataSection
            classificationSection
            recurrenceSection
        }
        .onAppear(perform: hydrate)
        .accessibilityIdentifier("financial.entry.form")
    }

    @ViewBuilder
    private var banners: some View {
        if isTransfer {
            OBanner("Lançamentos de transferência não podem ser editados. Exclua a transferência e crie outra.", tone: .warning)
        }
        if fromBill, let number = editing?.bill?.number {
            OBanner("Lançamento gerado pela fatura nº \(number). Valor e contato seguem a fatura.", tone: .neutral)
        }
    }

    private var situationSection: some View {
        OFormSection("Situação") {
            Picker("Situação", selection: $settled) {
                Text(isIn ? "A receber" : "A pagar").tag(false)
                Text(isIn ? "Recebida" : "Paga").tag(true)
            }
            .pickerStyle(.segmented)
            ODateField(isIn ? "A receber em" : "Vencimento", date: $dueDate, required: true, error: runner.message(for: "dueDate"))
            if settled {
                ODateField(isIn ? "Recebida em" : "Paga em", date: $settledAt, required: true, error: runner.message(for: "settledAt"))
            }
            OSelectField("Tipo", selection: $kind, options: kinds.map { ($0.value, $0.label) })
                .disabled(fromBill)
                .onChange(of: kind) { _, newKind in applyDefaultCategory(newKind) }
        }
    }

    private var dataSection: some View {
        OFormSection("Dados") {
            OEntityField(isIn ? "Recebida de" : "Paga para", type: .contact, selection: $counterpart, required: true,
                         error: runner.message(for: "counterpartId"), identifier: "financial.entry.counterpart")
                .disabled(fromBill)
            OTextField("Descrição", text: $descriptionText, placeholder: isIn ? "Ex.: Honorários de outubro" : "Ex.: Aluguel do escritório",
                       required: true, error: runner.message(for: "description"), identifier: "financial.entry.description")
            OMoneyField("Valor", value: $value, required: true, error: runner.message(for: "value"))
                .disabled(fromBill)
            OTextField("Número do documento", text: $documentNumber, placeholder: "NF, recibo ou comprovante")
        }
    }

    private var classificationSection: some View {
        OFormSection("Classificação") {
            OSelectField("Categoria", selection: $categoryId, options: lookups.categoryOptions(current: categoryId), required: true,
                         error: runner.message(for: "categoryId"))
            OSelectField("Centro de custo", selection: $costCenterId, options: lookups.costCenterOptions(current: costCenterId))
            OSelectField("Conta", selection: $accountId, options: lookups.accountOptions(current: accountId), required: true,
                         error: runner.message(for: "accountId"))
            OEntityField("Processo", type: .matter, selection: $matter, placeholder: "Opcional")
        }
    }

    @ViewBuilder
    private var recurrenceSection: some View {
        if editing == nil {
            OFormSection {
                OToggleRow("Repetir lançamento mensalmente",
                           subtitle: recurring ? "Serão criadas 12 ocorrências mensais; as próximas são geradas automaticamente." : nil,
                           isOn: $recurring, identifier: "financial.entry.recurring")
                if isIn && !settled {
                    OToggleRow("Emitir boleto/Pix ao salvar",
                               subtitle: account?.isChargeEnabled == true ? "A cobrança é emitida pelo provedor credenciado na conta." : "Credencie esta conta para emitir boletos.",
                               isOn: $emitCharge, identifier: "financial.entry.charge")
                        .disabled(account?.isChargeEnabled != true)
                }
            }
        } else if editing?.recurrenceGroupId != nil {
            OFormSection("Aplicar alteração a") {
                OSelectField(nil, selection: $scope, options: [("this", "Somente este lançamento"), ("following", "Este e os próximos em aberto")])
            }
        }
    }

    private func hydrate() {
        guard !hydrated else { return }
        hydrated = true
        guard editing == nil else { return }
        let today = session.finPerms.today.localDate
        dueDate = today
        settledAt = today
        accountId = lookups.defaultAccount?.id ?? ""
        applyDefaultCategory(kind)
    }

    private func applyDefaultCategory(_ k: String) {
        guard editing == nil, let target = Self.defaultCategoryFor[k],
              let category = lookups.allCategories.first(where: { $0.defaultFor == target }) else { return }
        categoryId = category.id
    }

    private func input() -> FinEntryInput {
        FinEntryInput(direction: direction, kind: kind, settled: settled, dueDate: dueDate.finLocal,
                      settledAt: settled ? settledAt.finLocal : nil, counterpartId: counterpart?.id ?? "",
                      description: descriptionText.trimmingCharacters(in: .whitespaces), value: value,
                      documentNumber: documentNumber.nilIfBlank, categoryId: categoryId,
                      costCenterId: costCenterId.isEmpty ? nil : costCenterId, accountId: accountId, matterId: matter?.id,
                      recurringMonthly: editing == nil ? recurring : nil,
                      scope: editing == nil ? nil : (editing?.recurrenceGroupId != nil ? scope : "this"))
    }

    private func save() async {
        let service = FinancialService(client: session.client)
        let body = input()
        let editingId = editing?.id
        var saved: FinEntry?
        let ok = await runner.run { _ in
            if let editingId {
                saved = try await service.updateEntry(editingId, body)
            } else {
                saved = try await service.createEntry(body)
            }
        }
        guard ok, let saved else { return }
        if canEmitCharge && emitCharge {
            do {
                _ = try await service.chargeEntry(saved.id, billingType: "UNDEFINED")
                toasts.success("Lançamento salvo e cobrança emitida.")
            } catch {
                toasts.error("Lançamento salvo, mas a cobrança não foi emitida. Tente emitir pelo lançamento.")
            }
        } else if editing != nil {
            toasts.success("O lançamento foi alterado.")
        } else {
            toasts.success(recurring ? "Os lançamentos mensais foram criados." : "O lançamento foi salvo.")
        }
        ChangeFeed.shared.bump(.financial)
        onSaved(saved)
        dismiss()
    }
}

/// Transferência entre contas (`TransferForm` do web).
struct FinTransferFormSheet: View {
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var fromAccountId = ""
    @State private var toAccountId = ""
    @State private var date = Date()
    @State private var value = ""
    @State private var descriptionText = ""
    @State private var documentNumber = ""
    @State private var responsibleId: String?

    private var canSave: Bool {
        !fromAccountId.isEmpty && !toAccountId.isEmpty && fromAccountId != toAccountId && Decimal(finAPI: value) > 0
            && !descriptionText.trimmingCharacters(in: .whitespaces).isEmpty && responsibleId != nil
    }

    var body: some View {
        OFormSheet("Adicionar transferência", confirmTitle: "Adicionar", isSaving: runner.isRunning, canConfirm: canSave,
                   error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            OFormSection("Contas") {
                OSelectField("Conta de origem", selection: $fromAccountId, options: lookups.accountOptions(current: fromAccountId), required: true,
                             error: runner.message(for: "fromAccountId"))
                OSelectField("Conta de destino", selection: $toAccountId, options: lookups.accountOptions(current: toAccountId), required: true,
                             error: runner.message(for: "toAccountId") ?? (sameAccount ? "Escolha uma conta diferente da origem." : nil))
            }
            OFormSection("Dados") {
                ODateField("Data", date: $date, required: true, error: runner.message(for: "date"))
                OMoneyField("Valor", value: $value, required: true, error: runner.message(for: "value"))
                OTextField("Descrição", text: $descriptionText, placeholder: "Ex.: Reforço de caixa", required: true,
                           error: runner.message(for: "description"), identifier: "financial.transfer.description")
                OTextField("Número do documento", text: $documentNumber)
                OMemberField("Responsável", selection: $responsibleId, allowsNone: false, required: true, error: runner.message(for: "responsibleId"))
            }
        }
        .onAppear {
            if responsibleId == nil {
                date = session.finPerms.today.localDate
                responsibleId = session.finPerms.userId
                fromAccountId = lookups.defaultAccount?.id ?? ""
            }
        }
    }

    private var sameAccount: Bool { !fromAccountId.isEmpty && fromAccountId == toAccountId }

    private func save() async {
        let service = FinancialService(client: session.client)
        let body = FinTransferInput(fromAccountId: fromAccountId, toAccountId: toAccountId, date: date.finLocal, value: value,
                                    documentNumber: documentNumber.nilIfBlank, description: descriptionText.trimmingCharacters(in: .whitespaces),
                                    responsibleId: responsibleId ?? "")
        let ok = await runner.run { _ in _ = try await service.createTransfer(body) }
        guard ok else { return }
        toasts.success("A transferência foi salva.")
        ChangeFeed.shared.bump(.financial)
        dismiss()
    }
}
