import OrvyaKit
import SwiftUI

/// Nova cobrança ou edição (`ChargeFormModal` do web): cliente, forma, valor, parcelas, vencimento, juros, multa,
/// desconto, descrição e envio pelos Correios. Os campos seguem o que o provedor da conta oferece.
struct FinChargeFormSheet: View {
    let accountId: String
    let provider: FinChargeProvider?
    let editing: FinChargeRow?
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var client: PickedEntity?
    @State private var billingType: String
    @State private var value: String
    @State private var installments = 1
    @State private var dueDate: Date
    @State private var interest: String
    @State private var fineType: String
    @State private var finePct: String
    @State private var fineMoney: String
    @State private var discountType: String
    @State private var discountPct: String
    @State private var discountMoney: String
    @State private var discountDays: Int
    @State private var descriptionText: String
    @State private var postal: Bool

    init(accountId: String, provider: FinChargeProvider?, editing: FinChargeRow?) {
        self.accountId = accountId
        self.provider = provider
        self.editing = editing
        let settings = provider?.settings
        let fine = editing?.fine
        _billingType = State(initialValue: editing?.billingType.flatMap { FinChargeLabels.billingTypeOrder.contains($0) ? $0 : nil } ?? "")
        _value = State(initialValue: editing?.value ?? "")
        _dueDate = State(initialValue: editing?.due?.localDate ?? Date())
        let interestValue = editing != nil ? (editing?.interestPct ?? 0) : (settings?.interestPct?.double ?? 0)
        _interest = State(initialValue: FinFmt.numberText(interestValue))
        let fineKind = fine?.type ?? "PERCENTAGE"
        _fineType = State(initialValue: fineKind)
        let fineNumber = fine?.value?.double ?? (editing == nil ? settings?.finePct?.double ?? 0 : 0)
        _finePct = State(initialValue: fineKind == "FIXED" ? "0" : FinFmt.numberText(fineNumber))
        _fineMoney = State(initialValue: fineKind == "FIXED" ? BR.decimalString(Decimal(fineNumber)) : "")
        var discountKind = "PERCENTAGE"
        var discountNumber = 0.0
        var discountLimit = 0
        if let d = editing?.discount {
            discountKind = d.type ?? "PERCENTAGE"
            discountNumber = d.value?.double ?? 0
            discountLimit = d.dueDateLimitDays ?? 0
        } else if editing == nil, let d = settings?.discount {
            discountKind = d.type ?? "PERCENTAGE"
            discountNumber = d.value?.double ?? 0
            discountLimit = d.dueDateLimitDays ?? 0
        }
        _discountType = State(initialValue: discountKind)
        _discountPct = State(initialValue: discountKind == "FIXED" ? "0" : FinFmt.numberText(discountNumber))
        _discountMoney = State(initialValue: discountKind == "FIXED" ? BR.decimalString(Decimal(discountNumber)) : "")
        _discountDays = State(initialValue: discountLimit)
        _descriptionText = State(initialValue: editing?.description ?? "")
        _postal = State(initialValue: editing?.postalService ?? false)
    }

    private var caps: FinChargeCapabilities { provider?.capabilities ?? .full }
    private var isEditing: Bool { editing != nil }
    private var isCarnet: Bool { billingType == "CARNET" }
    private var parcelable: Bool { !billingType.isEmpty && caps.parcelable(billingType) }
    private var amount: Decimal { Decimal(finAPI: value) }
    private var providerName: String { FinChargeLabels.provider(provider?.provider) }

    private func locked(_ field: String) -> Bool { isEditing && !caps.editable.contains(field) }

    private var canSave: Bool {
        (isEditing || client != nil) && !billingType.isEmpty && amount > 0
    }

    private var typeOptions: [(String, String)] {
        let types = FinChargeLabels.billingTypeOrder.filter { caps.types.contains($0) || $0 == billingType }
        return [("", "Selecione")] + types.map { ($0, FinChargeLabels.billingTypes[$0] ?? $0) }
    }

    private var installmentOptions: [(Int, String)] {
        (1...12).map { n in
            let each = n > 0 ? amount / Decimal(n) : amount
            return (n, n == 1 && !isCarnet ? "À vista (\(BR.money(amount)))" : "\(n)x de \(BR.money(each))")
        }
    }

    private static let discountDayOptions = [0, 1, 2, 3, 5, 7, 10, 15, 20, 30]

    var body: some View {
        OFormSheet(isEditing ? "Editar cobrança" : "Adicionar cobrança", confirmTitle: isEditing ? "Salvar" : "Emitir",
                   isSaving: runner.isRunning, canConfirm: canSave, error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            customerSection
            dataSection
            feesSection
            discountSection
            extraSection
        }
        .accessibilityIdentifier("charges.form")
    }

    @ViewBuilder
    private var customerSection: some View {
        if let editing {
            OFormSection("Cliente") {
                Text(editing.customerName).font(.oHeadline).foregroundStyle(Color.oText)
                Text("O cliente recebe a cobrança atualizada.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        } else {
            OFormSection("Cliente") {
                OEntityField("Cliente", type: .client, selection: $client, required: true,
                             error: runner.message(for: "contactId"), identifier: "charges.form.client")
                if runner.error?.code == "CONTACT_MISSING_DOCUMENT" {
                    OBanner("Cadastre o CPF ou CNPJ do cliente antes de emitir a cobrança.", tone: .warning)
                }
            }
        }
    }

    private var dataSection: some View {
        OFormSection("Dados da cobrança") {
            OSelectField("Forma de pagamento", selection: $billingType, options: typeOptions, required: true,
                         error: runner.message(for: "billingType"))
                .disabled(locked("billingType"))
                .onChange(of: billingType) { _, _ in if !parcelable { installments = 1 } }
            OMoneyField(installments > 1 ? "Valor total" : "Valor", value: $value, required: true, error: runner.message(for: "value"))
                .disabled(locked("value"))
            if !isEditing && parcelable {
                OSelectField("Parcelas", selection: $installments, options: installmentOptions, error: runner.message(for: "installmentCount"))
                    .disabled(amount <= 0)
            }
            ODateField(installments > 1 ? "Vencimento da 1ª parcela" : "Vencimento", date: $dueDate, required: true,
                       error: runner.message(for: "dueDate") ?? dueDateWarning)
                .disabled(locked("dueDate"))
        }
    }

    private var dueDateWarning: String? {
        let today = session.finPerms.today
        let chosen = dueDate.finLocal
        guard chosen < today else { return nil }
        if let original = editing?.due, original == chosen { return nil }
        return "A data de vencimento deve ser hoje ou futura."
    }

    private var feesSection: some View {
        OFormSection("Juros e multa") {
            FinPercentField(label: "Juros ao mês", text: $interest, error: runner.message(for: "interestPct"))
                .disabled(locked("interest"))
            OSelectField("Multa por atraso", selection: $fineType, options: caps.allowsFixedFine
                ? [("PERCENTAGE", "Percentual"), ("FIXED", "Valor fixo")] : [("PERCENTAGE", "Percentual")])
                .disabled(locked("fine"))
            if fineType == "FIXED" {
                OMoneyField("Valor da multa", value: $fineMoney, error: runner.message(for: "fine.value")).disabled(locked("fine"))
            } else {
                FinPercentField(label: "Valor da multa", text: $finePct, error: runner.message(for: "fine.value")).disabled(locked("fine"))
            }
            if provider?.isEfi == true {
                Text("A Efí aplica juros diários: o valor é convertido (1% ao mês ≈ 0,033% ao dia).").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        }
    }

    private var discountSection: some View {
        OFormSection("Desconto") {
            if isCarnet {
                Text("O carnê não aceita desconto para pagamento antecipado.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            } else {
                OSelectField("Tipo de desconto", selection: $discountType, options: [("PERCENTAGE", "Percentual"), ("FIXED", "Valor fixo")])
                    .disabled(locked("discount"))
                if discountType == "FIXED" {
                    OMoneyField("Valor do desconto", value: $discountMoney, error: runner.message(for: "discount.value")).disabled(locked("discount"))
                } else {
                    FinPercentField(label: "Valor do desconto", text: $discountPct, error: runner.message(for: "discount.value")).disabled(locked("discount"))
                }
                OSelectField("Prazo do desconto", selection: $discountDays, options: Self.discountDayOptions.map { d in
                    (d, d == 0 ? "Até o dia do vencimento" : "Até \(d) dia\(d > 1 ? "s" : "") antes do vencimento")
                })
                .disabled(locked("discount") || discountValue == 0)
            }
        }
    }

    private var extraSection: some View {
        OFormSection("Descrição") {
            OTextArea("Descrição", text: $descriptionText, placeholder: "Impressa no boleto (até 500 caracteres)", minHeight: 72,
                      error: runner.message(for: "description"), identifier: "charges.form.description")
                .disabled(locked("description"))
                .onChange(of: descriptionText) { _, text in
                    if text.count > 500 { descriptionText = String(text.prefix(500)) }
                }
            if caps.allowsPostalService {
                OToggleRow("Enviar via Correios", subtitle: "O \(providerName) imprime e envia o boleto ao endereço do cliente, mediante tarifa.",
                           isOn: $postal)
                    .disabled(locked("postalService"))
            }
        }
    }

    private var fineValue: Double {
        fineType == "FIXED" ? FinFmt.double(fineMoney) : FinFmt.number(finePct)
    }

    private var discountValue: Double {
        if isCarnet { return 0 }
        return discountType == "FIXED" ? FinFmt.double(discountMoney) : FinFmt.number(discountPct)
    }

    private func save() async {
        let service = FinancialChargesService(client: session.client)
        let input = FinChargeInput(accountId: accountId, contactId: isEditing ? nil : client?.id, billingType: billingType, value: value,
                                   dueDate: dueDate.finLocal, interestPct: FinFmt.number(interest),
                                   fine: FinChargeAdjustInput(type: fineType, value: fineValue),
                                   discount: FinChargeAdjustInput(type: discountType, value: discountValue, dueDateLimitDays: isCarnet ? 0 : discountDays),
                                   description: descriptionText.nilIfBlank, postalService: postal,
                                   installmentCount: isEditing ? nil : (parcelable ? installments : 1))
        let editingId = editing?.id
        let ok = await runner.run { _ in
            if let editingId { _ = try await service.update(editingId, input) } else { _ = try await service.create(input) }
        }
        guard ok else { return }
        toasts.success(isEditing ? "Cobrança atualizada." : (installments > 1 ? "Parcelamento em \(installments)x criado." : "Cobrança criada."))
        ChangeFeed.shared.bump(.charges)
        dismiss()
    }
}

// MARK: - Ações do provedor (Efí): vencimento, e-mail e anotação

enum FinChargeActionKind: String, Identifiable {
    case dueDate, email, note
    var id: String { rawValue }
}

struct FinChargeActionSheet: View {
    let kind: FinChargeActionKind
    let accountId: String
    /// Id da cobrança ou do carnê (sem o prefixo `carnet:`).
    let targetId: String
    var isCarnet = false
    var initialEmail: String?
    var onDone: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var dueDate = Date()
    @State private var email = ""
    @State private var note = ""
    @State private var ready = false

    private var title: String {
        switch kind {
        case .dueDate: "Alterar vencimento"
        case .email: isCarnet ? "Enviar carnê por e-mail" : "Enviar por e-mail"
        case .note: "Adicionar anotação"
        }
    }

    private var canSave: Bool {
        switch kind {
        case .dueDate: dueDate.finLocal > session.finPerms.today
        case .email: email.contains("@")
        case .note: !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        OFormSheet(title, confirmTitle: kind == .email ? "Enviar" : "Salvar", isSaving: runner.isRunning, canConfirm: canSave,
                   error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            switch kind {
            case .dueDate:
                ODateField("Novo vencimento", date: $dueDate, required: true, error: runner.message(for: "dueDate"))
                Text("O novo vencimento deve ser posterior a hoje.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            case .email:
                OTextField("E-mail", text: $email, placeholder: "cliente@exemplo.com.br", required: true, error: runner.message(for: "email"),
                           keyboard: .emailAddress, contentType: .emailAddress, autocapitalization: .never)
            case .note:
                OTextArea("Anotação", text: $note, placeholder: "Registrada no histórico da cobrança", error: runner.message(for: "description"))
            }
        }
        .onAppear {
            guard !ready else { return }
            ready = true
            dueDate = session.finPerms.today.adding(days: 1).localDate
            email = initialEmail ?? ""
        }
    }

    private func save() async {
        let service = FinancialChargesService(client: session.client)
        let account = accountId
        let target = targetId
        let carnet = isCarnet
        let action = kind
        let day = dueDate.finLocal
        let address = email.trimmingCharacters(in: .whitespaces)
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let ok = await runner.run { _ in
            switch action {
            case .dueDate:
                try await service.changeDueDate(target, accountId: account, dueDate: day)
            case .email:
                if carnet { try await service.resendCarnet(target, accountId: account, email: address) } else { try await service.resend(target, accountId: account, email: address) }
            case .note:
                if carnet { try await service.addCarnetNote(target, accountId: account, text: text) } else { try await service.addNote(target, accountId: account, text: text) }
            }
        }
        guard ok else { return }
        switch kind {
        case .dueDate: toasts.success("Vencimento alterado.")
        case .email: toasts.success("Cobrança enviada para \(address).")
        case .note: toasts.success("Anotação adicionada.")
        }
        ChangeFeed.shared.bump(.charges)
        onDone()
        dismiss()
    }
}

// MARK: - Vínculo com o cadastro de contatos

struct FinChargeLinkContactSheet: View {
    let accountId: String
    let chargeId: String
    var onDone: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var loader: Loader<FinChargeContactCandidates>?
    @State private var picked: PickedEntity?
    @State private var runner = ActionRunner()

    var body: some View {
        OFormSheet("Vincular ao contato", confirmTitle: "Vincular", isSaving: runner.isRunning, canConfirm: picked != nil,
                   error: runner.error?.userMessage) {
            if let picked { Task { await link(picked.id) } }
        } content: {
            if let loader {
                OAsyncContent(loader) { data in content(data) }
            } else {
                OLoadingView()
            }
        }
        .task {
            if loader == nil {
                let service = FinancialChargesService(client: session.client)
                let account = accountId
                let id = chargeId
                let newLoader = Loader { try await service.contactCandidates(id, accountId: account) }
                loader = newLoader
                await newLoader.load()
            }
        }
    }

    @ViewBuilder
    private func content(_ data: FinChargeContactCandidates) -> some View {
        OSectionCard("Pagador no provedor", icon: .user) {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OInfoRow("Nome", data.payer.name)
                OInfoRow("CPF/CNPJ", data.payer.document.map { BR.document($0) })
                OInfoRow("E-mail", data.payer.email)
                if let linked = data.linked { OInfoRow("Vinculado a", linked.name) }
            }
        }
        if !data.candidates.isEmpty {
            OFormSection("Contatos encontrados") {
                ForEach(data.candidates) { candidate in
                    Button { picked = PickedEntity(id: candidate.id, label: candidate.name, sublabel: candidate.email) } label: {
                        HStack(spacing: OSpace.md) {
                            IconView(picked?.id == candidate.id ? .checkCircle : .circle, size: 20)
                                .foregroundStyle(picked?.id == candidate.id ? Color.oPrimary : Color.oTextMuted)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.name).font(.oCallout).foregroundStyle(Color.oText)
                                if let email = candidate.email { Text(email).font(.oFootnote).foregroundStyle(Color.oTextMuted) }
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        OEntityField("Outro contato", type: .contact, selection: $picked, placeholder: "Pesquisar contato")
        if !data.duplicate {
            OButton("Cadastrar o pagador como contato", icon: .userPlus, variant: .secondary, fullWidth: true) {
                Task { await createFromPayer() }
            }
        }
    }

    private func link(_ contactId: String) async {
        let service = FinancialChargesService(client: session.client)
        let account = accountId
        let id = chargeId
        var result: FinChargeContactLinked?
        let ok = await runner.run { _ in result = try await service.linkContact(id, accountId: account, contactId: contactId) }
        guard ok, let result else { return }
        finish(result)
    }

    private func createFromPayer() async {
        let service = FinancialChargesService(client: session.client)
        let account = accountId
        let id = chargeId
        var result: FinChargeContactLinked?
        let ok = await runner.run { _ in result = try await service.createContactFromPayer(id, accountId: account) }
        guard ok, let result else { return }
        finish(result)
    }

    private func finish(_ result: FinChargeContactLinked) {
        let others = result.linked > 1 ? " (\(result.linked) cobranças)" : ""
        toasts.success("Vinculada a \(result.contact.name)\(others).")
        ChangeFeed.shared.bump(.charges)
        onDone()
        dismiss()
    }
}
