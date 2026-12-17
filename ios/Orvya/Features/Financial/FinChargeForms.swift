import OrvyaKit
import SwiftUI

/// Nova cobrança pré-preenchida (Replicar carnê da Efí).
struct FinChargeTemplate: Hashable, Identifiable {
    var billingType: String
    var value: String
    var installmentCount: Int
    var description: String?

    var id: String { "\(billingType)|\(value)|\(installmentCount)|\(description ?? "")" }
}

/// Adicionar/editar cobrança no provedor da conta: dados, juros e multa, desconto, descrição e opções de envio.
/// Os campos e formas de pagamento seguem `capabilities` do provedor (Efí: carnê, sem desconto no carnê, multa só %, sem Correios).
struct FinChargeFormView: View {
    let accountId: String
    let provider: FinChargeProvider?
    var editing: FinChargeRow?
    var template: FinChargeTemplate?
    var reviewLabel: String?
    var onStopReview: (() -> Void)?
    var onSaved: (FinChargeRow, Bool) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var client: SuggestOption?
    @State private var missingDocument = false
    @State private var billingType = ""
    @State private var value = ""
    @State private var installments = 1
    @State private var dueDate = LocalDate.today
    @State private var interest = "0"
    @State private var fineType = "PERCENTAGE"
    @State private var fine = "0"
    @State private var discountType = "PERCENTAGE"
    @State private var discount = "0"
    @State private var discountDays = 0
    @State private var descriptionText = ""
    @State private var printAfter = false
    @State private var postal = false
    @State private var hydrated = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let clientId: String?
        let dueDate: LocalDate
        let numbers: [Int]
        let flags: [Bool]
        let texts: [String]
    }

    private var snapshot: Snapshot {
        Snapshot(clientId: client?.id, dueDate: dueDate, numbers: [installments, discountDays], flags: [printAfter, postal],
                 texts: [billingType, value, interest, fineType, fine, discountType, discount, descriptionText])
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    private var caps: FinChargeCapabilities { provider?.capabilities ?? .full }
    private var providerName: String { FinChargeLabels.provider(provider?.provider) }
    private var isEditing: Bool { editing != nil }
    private var locked: Bool { isEditing && !caps.editable.contains("value") }
    private var carnet: Bool { billingType == "CARNET" }
    private var parcelable: Bool { caps.parcelable(billingType) }
    private var printable: Bool { ["BOLETO", "UNDEFINED", "CARNET"].contains(billingType) }
    private var amount: Decimal { Decimal(finAPI: FinFormat.api(value) ?? "0") }
    private static let discountDayOptions = [0, 1, 2, 3, 5, 7, 10, 15, 20, 30]

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let reviewLabel {
                        Section {
                            Text(reviewLabel).font(.orvya(.footnote)).foregroundStyle(.secondary)
                            if let onStopReview { Button("Encerrar revisão", role: .destructive) { onStopReview(); dismiss() } }
                        }
                    }
                    FinFormError(runner: runner)
                    Section {
                        if let e = editing {
                            InfoRow(label: "Cliente", value: e.customerName + (e.installmentNumber.map { " · parcela \($0.raw)" } ?? ""))
                        } else {
                            EntityPicker(title: "Cliente", type: .contact, selection: $client, allowsClear: false, placeholder: "Selecione o cliente")
                            FieldErrorText(message: runner.message(for: "contactId"))
                            if client != nil && missingDocument {
                                Text("O CPF/CNPJ do cliente é obrigatório no \(providerName). Complete o cadastro do contato.").font(.orvya(.footnote)).foregroundStyle(Color.statusWarning)
                                if let id = client?.id {
                                    NavigationLink(value: AppRoute.contact(id: id)) { Text("Abrir o contato") }
                                }
                            }
                        }
                        if locked { Text("Depois de emitida, só o vencimento pode ser alterado.").font(.orvya(.footnote)).foregroundStyle(.secondary) }
                        Picker("Forma de pagamento", selection: $billingType) {
                            Text("Selecione").tag("")
                            ForEach(FinChargeLabels.billingTypeOrder.filter { caps.types.contains($0) || $0 == billingType }, id: \.self) { t in
                                Text(FinChargeLabels.billingTypes[t] ?? t).tag(t)
                            }
                        }
                        .disabled(locked)
                        FieldErrorText(message: runner.message(for: "billingType"))
                        FinMoneyField(title: installments > 1 ? "Valor total" : "Valor", text: $value, error: runner.message(for: "value"))
                            .disabled(locked)
                        if !isEditing && parcelable {
                            Picker("Parcelas", selection: $installments) {
                                ForEach(1...12, id: \.self) { n in
                                    let each = amount / Decimal(n)
                                    Text(n == 1 && !carnet ? "À vista (\(BR.money(amount)))" : "\(n)x de \(BR.money(each))").tag(n)
                                }
                            }
                            .disabled(amount <= 0)
                            FieldErrorText(message: runner.message(for: "installmentCount"))
                        }
                        DatePicker(installments > 1 ? "Vencimento da 1ª parcela" : "Vencimento", selection: $dueDate.finDate, displayedComponents: .date)
                        FieldErrorText(message: runner.message(for: "dueDate") ?? (dueDate < session.finAccess.today && (!isEditing || dueDate != editing?.due) ? "A data de vencimento deve ser hoje ou futura." : nil))
                    } header: { Text("Dados da cobrança") }

                    Section("Juros e multa") {
                        FinPercentField(title: "Juros ao mês", text: $interest, error: runner.message(for: "interestPct")).disabled(locked)
                        Picker("Multa por atraso", selection: $fineType) {
                            Text("Percentual").tag("PERCENTAGE")
                            if caps.allowsFixedFine { Text("Valor fixo").tag("FIXED") }
                        }
                        .disabled(locked)
                        if fineType == "FIXED" {
                            FinMoneyField(title: "Valor da multa", text: $fine, error: runner.message(for: "fine.value"), identifier: "financial.multa").disabled(locked)
                        } else {
                            FinPercentField(title: "Valor da multa", text: $fine, error: runner.message(for: "fine.value")).disabled(locked)
                        }
                    }

                    Section {
                        Picker("Desconto", selection: $discountType) {
                            Text("Percentual").tag("PERCENTAGE")
                            Text("Valor fixo").tag("FIXED")
                        }
                        .disabled(locked || carnet)
                        if discountType == "FIXED" {
                            FinMoneyField(title: "Valor do desconto", text: $discount, error: runner.message(for: "discount.value"), identifier: "financial.desconto").disabled(locked || carnet)
                        } else {
                            FinPercentField(title: "Valor do desconto", text: $discount, error: runner.message(for: "discount.value")).disabled(locked || carnet)
                        }
                        Picker("Prazo do desconto", selection: $discountDays) {
                            ForEach(Self.discountDayOptions, id: \.self) { d in
                                Text(d == 0 ? "Até o dia do vencimento" : "Até \(d) dia\(d > 1 ? "s" : "") antes do vencimento").tag(d)
                            }
                        }
                        .disabled(locked || carnet || FinFormat.number(discount) == 0)
                    } header: {
                        Text("Desconto")
                    } footer: {
                        if carnet { Text("O carnê não aceita desconto para pagamento antecipado.") }
                    }

                    Section {
                        TextField("Descrição", text: $descriptionText, axis: .vertical)
                            .lineLimit(2...5)
                            .disabled(locked)
                            .onChange(of: descriptionText) { _, v in if v.count > 500 { descriptionText = String(v.prefix(500)) } }
                            .accessibilityIdentifier("financial.descricao")
                        FieldErrorText(message: runner.message(for: "description"))
                        if !isEditing {
                            Toggle(printable || billingType.isEmpty ? "Imprimir depois de emitir" : "Imprimir depois de emitir (só boleto e carnê)", isOn: $printAfter)
                                .disabled(!printable)
                        }
                        if caps.allowsPostalService {
                            Toggle("Enviar via Correios", isOn: $postal)
                        }
                    } footer: {
                        if caps.allowsPostalService {
                            Text("Descrição impressa no boleto (até 500 caracteres). Pelos Correios, o \(providerName) imprime e envia o boleto ao endereço do cliente, mediante tarifa.")
                        } else {
                            Text("Descrição impressa no boleto (até 500 caracteres).")
                        }
                    }
                    if isEditing {
                        Section { Text("O cliente recebe a cobrança atualizada.").font(.orvya(.footnote)).foregroundStyle(.secondary) }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isEditing ? "Editar cobrança" : "Adicionar cobrança")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    // Na revisão em lote, "Pular cobrança" continua em texto; fora dela, o X das folhas.
                    if reviewLabel != nil {
                        Button("Pular cobrança") { dismiss() }.disabled(runner.isRunning)
                    } else {
                        SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                    }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(isEditing ? "Salvar" : "Adicionar cobrança", isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await save() }
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
            .onAppear {
                hydrate()
                baseline.capture(snapshot)
            }
            .task(id: client?.id) { await checkDocument() }
            .navigationDestination(for: AppRoute.self) { RouteDestination(route: $0) }
            .onChange(of: billingType) { _, _ in if !isEditing && !parcelable { installments = 1 } }
        }
    }

    private func hydrate() {
        guard !hydrated else { return }
        hydrated = true
        dueDate = session.finAccess.today
        if let e = editing {
            billingType = FinChargeLabels.billingTypeOrder.contains(e.billingType ?? "") ? (e.billingType ?? "") : ""
            value = FinFormat.input(e.value)
            dueDate = e.due ?? dueDate
            interest = FinFormat.numberInput(e.interestPct ?? 0)
            fineType = e.fine?.type ?? "PERCENTAGE"
            fine = fineType == "FIXED" ? FinFormat.input(e.fine?.value?.raw) : FinFormat.numberInput(e.fine?.value?.double ?? 0)
            discountType = e.discount?.type ?? "PERCENTAGE"
            discount = discountType == "FIXED" ? FinFormat.input(e.discount?.value?.raw) : FinFormat.numberInput(e.discount?.value?.double ?? 0)
            discountDays = e.discount?.dueDateLimitDays ?? 0
            descriptionText = e.description ?? ""
            postal = e.postalService ?? false
            return
        }
        if let t = template {
            billingType = t.billingType
            value = FinFormat.input(t.value)
            installments = t.installmentCount
            descriptionText = t.description ?? ""
        }
        // Nova cobrança: juros, multa e desconto partem das configurações de cobrança da conta.
        if let s = provider?.settings {
            interest = FinFormat.numberInput(s.interestPct?.double ?? 0)
            fine = FinFormat.numberInput(s.finePct?.double ?? 0)
            if let d = s.discount {
                discountType = d.type ?? "PERCENTAGE"
                discount = discountType == "FIXED" ? FinFormat.input(d.value?.raw) : FinFormat.numberInput(d.value?.double ?? 0)
                discountDays = d.dueDateLimitDays ?? 0
            }
        }
    }

    /// Avisa quando o contato escolhido não tem CPF/CNPJ (exigido pelo provedor).
    private func checkDocument() async {
        guard let id = client?.id else { missingDocument = false; return }
        let contact = try? await session.client.send(.get("/contacts/\(id)"), as: JSONValue.self)
        let docs = contact?["documents"]
        let cpf = docs?["cpf"]?.stringValue ?? ""
        let cnpj = docs?["cnpj"]?.stringValue ?? ""
        missingDocument = contact != nil && cpf.isEmpty && cnpj.isEmpty
    }

    private func adjustValue(_ type: String, _ text: String) -> Double {
        type == "FIXED" ? Decimal(finAPI: FinFormat.api(text) ?? "0").finDouble : FinFormat.number(text)
    }

    private func save() async {
        let svc = session.finCharges
        let input = FinChargeInput(accountId: accountId, contactId: isEditing ? nil : client?.id ?? "", billingType: billingType, value: FinFormat.api(value) ?? "",
                                   dueDate: dueDate, interestPct: FinFormat.number(interest),
                                   fine: FinChargeAdjustInput(type: fineType, value: adjustValue(fineType, fine)),
                                   discount: FinChargeAdjustInput(type: discountType, value: carnet ? 0 : adjustValue(discountType, discount), dueDateLimitDays: carnet ? 0 : discountDays),
                                   description: descriptionText.nilIfBlank, postalService: postal, installmentCount: isEditing ? nil : installments)
        var saved: FinChargeRow?
        let ok = await runner.run { _ in
            if let e = editing { saved = try await svc.update(e.id, input) } else { saved = try await svc.create(input) }
        }
        guard ok, let saved else {
            if runner.error?.code == "CONTACT_MISSING_DOCUMENT" { missingDocument = true }
            return
        }
        toasts.success(isEditing ? "Cobrança atualizada." : installments > 1 ? "Parcelamento em \(installments)x criado." : "Cobrança criada.")
        onSaved(saved, printAfter && printable)
        dismiss()
    }
}

/// Nota fiscal (NFS-e, Asaas): mostra a nota emitida/agendada ou o formulário de emissão.
struct FinChargeInvoiceSheet: View {
    let accountId: String
    let charge: FinChargeRow
    var reviewLabel: String?
    var onStopReview: (() -> Void)?
    var onSaved: () -> Void

    static let taxKeys = ["iss", "pis", "cofins", "csll", "inss", "ir"]
    static let taxLabels = ["iss": "ISS", "pis": "PIS", "cofins": "COFINS", "csll": "CSLL", "inss": "INSS", "ir": "IR"]

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var view = FinState<FinChargeInvoiceView>()
    @State private var runner = ActionRunner()
    @State private var service: FinMunicipalService?
    @State private var pickingService = false
    @State private var serviceDescription = ""
    @State private var value = ""
    @State private var deductions = ""
    @State private var effectiveDate = LocalDate.today
    @State private var observations = ""
    @State private var retainIss = false
    @State private var taxes: [String: String] = [:]
    @State private var hydrated = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário de emissão, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let service: FinMunicipalService?
        let effectiveDate: LocalDate
        let retainIss: Bool
        let taxes: [String: String]
        let texts: [String]
    }

    private var snapshot: Snapshot {
        Snapshot(service: service, effectiveDate: effectiveDate, retainIss: retainIss, taxes: taxes,
                 texts: [serviceDescription, value, deductions, observations])
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let reviewLabel {
                        Section {
                            Text(reviewLabel).font(.orvya(.footnote)).foregroundStyle(.secondary)
                            if let onStopReview { Button("Encerrar revisão", role: .destructive) { onStopReview(); dismiss() } }
                        }
                    }
                    if let v = view.value {
                        if v.canIssue { form } else { existing(v) }
                    } else if let error = view.error {
                        ErrorStateView(error: error) { await load() }
                    } else {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(view.value?.canIssue == true ? "Emitir nota fiscal" : "Nota fiscal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    if reviewLabel != nil {
                        Button("Pular cobrança") { dismiss() }.disabled(runner.isRunning)
                    } else {
                        SheetCloseButton("Fechar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                    }
                }.orvyaHeaderTint() }
            }
            // "Emitir nota fiscal" fixo embaixo só no formulário de emissão; a nota já emitida é só leitura.
            .orvyaBottomInset {
                if view.value?.canIssue == true {
                    BottomActionBar {
                        Button { Task { await issue() } } label: {
                            if runner.isRunning {
                                ProgressView().accessibilityLabel("Emitir nota fiscal")
                            } else {
                                Text("Emitir nota fiscal")
                            }
                        }
                        .buttonStyle(.orvyaPrimary)
                        .disabled(runner.isRunning)
                        .accessibilityIdentifier("financial.salvar")
                    }
                }
            }
            .task { await load() }
            .sheet(isPresented: $pickingService) {
                FinMunicipalServicePicker(accountId: accountId) { s in
                    service = s
                    if let iss = s.issTax { taxes["iss"] = FinFormat.numberInput(iss) }
                }
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func existing(_ v: FinChargeInvoiceView) -> some View {
        Section {
            InfoRow(label: "Cliente", value: charge.customerName)
            if let inv = v.invoice {
                LabeledContent("Situação") { StatusBadge(text: FinChargeLabels.invoiceStatuses[inv.status] ?? inv.status, tone: inv.status == "AUTHORIZED" ? .success : inv.status == "ERROR" ? .danger : .info) }
                InfoRow(label: "Número", value: inv.number?.raw ?? "—")
                InfoRow(label: "Data de emissão", value: inv.effectiveDate.flatMap { LocalDate(iso: $0) }.map { BR.date($0) } ?? "—")
                InfoRow(label: "Valor", value: inv.value.map { BR.money($0) } ?? "—")
                InfoRow(label: "Observação do provedor", value: inv.statusDescription)
                if let pdf = inv.pdfUrl, let url = URL(string: pdf) { Link(destination: url) { Label("Baixar PDF", systemImage: "arrow.down.doc") } }
                if let xml = inv.xmlUrl, let url = URL(string: xml) { Link(destination: url) { Label("Baixar XML", systemImage: "chevron.left.forwardslash.chevron.right") } }
                if inv.status == "SCHEDULED" { Text("Cancelamentos e alterações são feitos no painel do provedor.").font(.orvya(.footnote)).foregroundStyle(.secondary) }
            } else {
                Text("Esta cobrança não possui nota fiscal e não está disponível para emissão.")
            }
        }
    }

    @ViewBuilder
    private var form: some View {
        FinFormError(runner: runner)
        Section {
            Text("Cobrança de \(charge.customerName) — \(BR.money(charge.value))").font(.orvya(.footnote)).foregroundStyle(.secondary)
            Button { pickingService = true } label: {
                LabeledContent("Serviço municipal") {
                    Text(service?.description ?? "Busque pelo código ou nome").foregroundStyle(service == nil ? Color.secondary : Color.orvyaInk).lineLimit(2)
                }
            }
            .foregroundStyle(Color.orvyaInk)
            FieldErrorText(message: runner.message(for: "municipalServiceName"))
            TextField("Descrição dos serviços", text: $serviceDescription, axis: .vertical).lineLimit(2...5)
            FieldErrorText(message: runner.message(for: "serviceDescription"))
            FinMoneyField(title: "Valor da nota", text: $value, error: runner.message(for: "value"))
            FinMoneyField(title: "Deduções", text: $deductions, error: runner.message(for: "deductions"), identifier: "financial.deducoes")
            DatePicker("Data de emissão", selection: $effectiveDate.finDate, displayedComponents: .date)
            FieldErrorText(message: runner.message(for: "effectiveDate"))
        } footer: {
            Text("Deduções alteram apenas a base de cálculo do ISS. Com data futura, a nota fica agendada.")
        }
        Section("Impostos") {
            Toggle("Reter ISS (o tomador recolhe o imposto)", isOn: $retainIss)
            ForEach(Self.taxKeys, id: \.self) { k in
                FinPercentField(title: Self.taxLabels[k] ?? k, text: Binding(get: { taxes[k] ?? "0" }, set: { taxes[k] = $0 }), error: runner.message(for: "taxes.\(k)"))
            }
        }
        Section {
            TextField("Observações", text: $observations, axis: .vertical).lineLimit(2...4)
                .onChange(of: observations) { _, v in if v.count > 1000 { observations = String(v.prefix(1000)) } }
        }
    }

    private func load() async {
        await view.load { try await session.finCharges.invoice(charge.id, accountId: accountId) }
        if let v = view.value, !hydrated {
            hydrated = true
            serviceDescription = v.defaults.serviceDescription
            value = FinFormat.input(v.defaults.value)
            effectiveDate = LocalDate(iso: v.defaults.effectiveDate) ?? session.finAccess.today
            // Só depois de carregar e preencher com os padrões da nota (também quando carrega de novo após um erro).
            baseline.capture(snapshot)
        }
    }

    private func issue() async {
        let svc = session.finCharges
        let t = FinChargeInvoiceTaxes(retainIss: retainIss, iss: FinFormat.number(taxes["iss"] ?? "0"), pis: FinFormat.number(taxes["pis"] ?? "0"),
                                      cofins: FinFormat.number(taxes["cofins"] ?? "0"), csll: FinFormat.number(taxes["csll"] ?? "0"),
                                      inss: FinFormat.number(taxes["inss"] ?? "0"), ir: FinFormat.number(taxes["ir"] ?? "0"))
        let input = FinChargeInvoiceInput(accountId: accountId, serviceDescription: serviceDescription, observations: observations, value: FinFormat.api(value) ?? "",
                                          deductions: FinFormat.api(deductions) ?? "0.00", effectiveDate: effectiveDate, municipalServiceId: service?.id.raw,
                                          municipalServiceName: service?.description ?? "", taxes: t)
        var issued: FinChargeInvoiceIssued?
        let ok = await runner.run { _ in issued = try await svc.issueInvoice(charge.id, input) }
        guard ok else { return }
        if issued?.status == "AUTHORIZED" { toasts.success("Nota fiscal emitida.") } else { toasts.info("Nota fiscal agendada no provedor.") }
        onSaved()
        dismiss()
    }
}

/// Busca de serviço municipal (cadastro fiscal do provedor).
struct FinMunicipalServicePicker: View {
    let accountId: String
    var onSelect: (FinMunicipalService) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @State private var results: [FinMunicipalService] = []
    @State private var error: Error?
    @State private var loading = false

    var body: some View {
        NavigationStack {
            List {
                Group {
                    ForEach(results) { s in
                        Button {
                            onSelect(s)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading) {
                                Text(s.description).foregroundStyle(Color.orvyaInk)
                                if let iss = s.issTax { Text("ISS \(FinFormat.numberInput(iss))%").font(.orvya(.caption)).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .overlay {
                // Estados fora das linhas, como na busca do `EntityPicker`.
                if let error {
                    ErrorStateView(error: error) { await search() }
                } else if results.isEmpty {
                    if loading {
                        ProgressView()
                    } else {
                        EmptyStateView(title: q.isEmpty ? "Digite para buscar" : "Nenhum serviço encontrado", systemImage: "magnifyingglass")
                    }
                }
            }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Código ou nome do serviço")
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Serviço municipal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() } }
            .task(id: q) {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                await search()
            }
        }
    }

    private func search() async {
        loading = true
        defer { loading = false }
        do {
            results = try await session.finCharges.municipalServices(accountId: accountId, q: q)
            error = nil
        } catch APIError.cancelled {
        } catch {
            results = []
            self.error = error
        }
    }
}

/// Vincular a um lançamento de entrada em aberto, da mesma conta e com o mesmo valor (cobrança emitida fora do Orvya).
struct FinLinkEntrySheet: View {
    let accountId: String
    let charge: FinChargeRow
    var reviewLabel: String?
    var onStopReview: (() -> Void)?
    var onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var q = ""
    @State private var entries = FinState<[FinEntry]>()
    @State private var entryId: String?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if let reviewLabel {
                        Section {
                            Text(reviewLabel).font(.orvya(.footnote)).foregroundStyle(.secondary)
                            if let onStopReview { Button("Encerrar revisão", role: .destructive) { onStopReview(); dismiss() } }
                        }
                    }
                    Section {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(charge.customerName)
                            Text("\(BR.money(charge.value)) · vencimento \(BR.date(charge.due)) · Nº \(charge.id)").font(.orvya(.caption)).foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text("O lançamento vinculado recebe a baixa quando o pagamento for confirmado.")
                    }
                    if let error = runner.error { Section { Text(error.userMessage).foregroundStyle(Color.statusDanger) } }
                    Section("Lançamentos em aberto") {
                        if let list = entries.value {
                            let options = list.filter(compatible)
                            if options.isEmpty {
                                Text("Nenhum lançamento compatível. Crie uma entrada em aberto nesta conta, de \(BR.money(charge.value)).").foregroundStyle(.secondary)
                            }
                            ForEach(options) { e in
                                Button { entryId = e.id } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(e.description).foregroundStyle(Color.orvyaInk)
                                            Text("\(e.counterpart?.name ?? "Sem cliente") · vence \(BR.date(e.dueDate)) · \(BR.money(e.value))").font(.orvya(.caption)).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if entryId == e.id { Image(systemName: "checkmark").foregroundStyle(Color.brandPrimary) }
                                    }
                                }
                                .accessibilityAddTraits(entryId == e.id ? .isSelected : [])
                            }
                        } else if let error = entries.error {
                            ErrorStateView(error: error) { await load() }
                        } else {
                            ProgressView()
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .searchable(text: $q, prompt: "Buscar lançamento")
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Vincular a lançamento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    if reviewLabel != nil {
                        Button("Pular cobrança") { dismiss() }.disabled(runner.isRunning)
                    } else {
                        SheetCloseButton("Cancelar") { dismiss() }.disabled(runner.isRunning)
                    }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Vincular ao lançamento", isEnabled: entryId != nil, isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await link() }
            }
            .task(id: q) {
                if !q.isEmpty { try? await Task.sleep(nanoseconds: 300_000_000) }
                guard !Task.isCancelled else { return }
                await load()
            }
        }
    }

    private func compatible(_ e: FinEntry) -> Bool {
        let inactive = ["CANCELED", "DELETED", "REFUNDED"]
        return !e.settled && e.billId == nil && (e.chargeExternalId == nil || inactive.contains(e.chargeStatus ?? "")) && Decimal(finAPI: e.value) == Decimal(finAPI: charge.value)
    }

    private func load() async {
        let f = FinEntryFilters(q: q, accountIds: [accountId], direction: "IN")
        await entries.load { try await session.finService.entries(f, limit: 200).items }
    }

    private func link() async {
        guard let entryId else { return }
        let svc = session.finCharges
        let ok = await runner.run { _ in try await svc.linkEntry(charge.id, accountId: accountId, entryId: entryId) }
        guard ok else { return }
        toasts.success("Cobrança vinculada ao lançamento.")
        onSaved()
        dismiss()
    }
}

/// Vincular ao cadastro de contatos: pagador × contatos com o mesmo CPF/CNPJ, duplicidade e cadastro do pagador.
struct FinLinkContactSheet: View {
    let accountId: String
    let charge: FinChargeRow
    var onSaved: () -> Void = {}

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var state = FinState<FinChargeContactCandidates>()
    @State private var runner = ActionRunner()
    @State private var choice = ""
    @State private var other: SuggestOption?

    private static let otherTag = "__other"

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    FinFormError(runner: runner)
                    if let d = state.value {
                        content(d)
                    } else if let error = state.error {
                        ErrorStateView(error: error) { await load() }
                    } else {
                        HStack { ProgressView(); Text("Procurando contatos com o mesmo CPF/CNPJ…").foregroundStyle(.secondary) }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Vincular contato")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: AppRoute.self) { RouteDestination(route: $0) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(runner.isRunning) }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Vincular contato", isEnabled: !contactId.isEmpty && contactId != state.value?.linked?.id,
                               isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await link() }
            }
            .task { await load() }
        }
    }

    private var contactId: String { choice == Self.otherTag ? (other?.id ?? "") : choice }

    @ViewBuilder
    private func content(_ d: FinChargeContactCandidates) -> some View {
        let document = d.payer.document
        let docLabel = document.map { $0.count == 14 ? "CNPJ" : "CPF" } ?? "CPF/CNPJ"
        Section("Pagador na cobrança") {
            Text([d.payer.name ?? charge.customerName, document.map { "\(docLabel) \(BR.document($0))" }, d.payer.email].compactMap { $0 }.joined(separator: " · "))
        }
        if let linked = d.linked {
            Section {
                NavigationLink(value: AppRoute.contact(id: linked.id)) { Text("Vinculada a \(linked.name)") }
                Text("Escolha outro contato para trocar o vínculo.").font(.orvya(.footnote)).foregroundStyle(.secondary)
            }
        }
        if d.duplicate {
            Section {
                BannerView(text: "\(d.candidates.count) contatos com este \(docLabel). Com cadastros duplicados, as cobranças não são vinculadas sozinhas. Mescle os contatos na web ou escolha abaixo o desta cobrança: a escolha também vale para as próximas cobranças deste pagador.")
            }
        }
        if d.candidates.isEmpty {
            Section {
                Text(document != nil ? "Nenhum contato com o \(docLabel) \(BR.document(document))" : "A cobrança não traz o CPF/CNPJ do pagador").font(.orvya(.footnote))
                if document != nil, let name = d.payer.name {
                    Button { Task { await create() } } label: { Label("Cadastrar \(name) nos contatos", systemImage: "plus") }
                        .orvyaAddField()
                        .disabled(runner.isRunning)
                }
            }
        }
        Section("Contato") {
            Picker("Contato", selection: $choice) {
                ForEach(d.candidates) { c in Text(c.name + (c.email.map { " · \($0)" } ?? "")).tag(c.id) }
                Text(d.candidates.isEmpty ? "Procurar um contato" : "Outro contato").tag(Self.otherTag)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if choice == Self.otherTag {
                EntityPicker(title: "Procurar contato", type: .contact, selection: $other, placeholder: "Nome, CPF ou CNPJ")
            }
        }
    }

    private func load() async {
        await state.load { try await session.finCharges.contactCandidates(charge.id, accountId: accountId) }
        if let d = state.value {
            if let l = d.linked?.id, d.candidates.contains(where: { $0.id == l }) { choice = l }
            else if d.candidates.count == 1 { choice = d.candidates[0].id }
            else if d.candidates.isEmpty { choice = Self.otherTag }
        }
    }

    private func done(_ r: FinChargeContactLinked) {
        toasts.success(r.created == true ? "\(r.contact.name) cadastrado nos contatos e vinculado à cobrança." : "Cobrança vinculada a \(r.contact.name)." + (r.linked > 1 ? " \(r.linked) cobranças do mesmo pagador ficaram com o contato." : ""))
        onSaved()
        dismiss()
    }

    private func link() async {
        let svc = session.finCharges
        let id = contactId
        var result: FinChargeContactLinked?
        let ok = await runner.run { _ in result = try await svc.linkContact(charge.id, accountId: accountId, contactId: id) }
        if ok, let result { done(result) }
    }

    private func create() async {
        let svc = session.finCharges
        var result: FinChargeContactLinked?
        let ok = await runner.run { _ in result = try await svc.createContactFromPayer(charge.id, accountId: accountId) }
        if ok, let result { done(result) }
    }
}

/// Ações simples de uma ou várias cobranças: novo vencimento, e-mail, anotação e baixa manual.
enum FinChargeBulkAction: String, Identifiable {
    case dueDate, email, note, settle
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dueDate: "Alterar vencimentos"
        case .email: "Enviar por e-mail"
        case .note: "Adicionar anotação"
        case .settle: "Marcar como pagas"
        }
    }
}

struct FinChargeActionSheet: View {
    let accountId: String
    let rows: [FinChargeRow]
    let action: FinChargeBulkAction
    var initialEmail: String?
    var onDone: (_ failedIds: [String]) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var dueDate = LocalDate.today.adding(days: 1)
    @State private var email = ""
    @State private var note = ""
    @State private var running = false
    @State private var progress = ""
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche na ação, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let dueDate: LocalDate
        let email: String
        let note: String
    }

    private var snapshot: Snapshot { Snapshot(dueDate: dueDate, email: email, note: note) }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    private var invalid: Bool {
        switch action {
        case .dueDate: dueDate <= session.finAccess.today
        case .note: note.trimmingCharacters(in: .whitespaces).isEmpty
        case .email: rows.count == 1 && !email.contains("@")
        default: false
        }
    }

    /// Texto do botão de baixo: o verbo e o objeto da ação, no singular com uma cobrança só.
    private var confirmTitle: String {
        let one = rows.count == 1
        switch action {
        case .dueDate: return one ? "Alterar vencimento" : "Alterar vencimentos"
        case .email: return "Enviar por e-mail"
        case .note: return "Adicionar anotação"
        case .settle: return one ? "Marcar como paga" : "Marcar como pagas"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section { Text(rows.count == 1 ? rows[0].customerName + " — " + BR.money(rows[0].value) : "\(rows.count) cobrança(s) selecionada(s).") }
                    switch action {
                    case .dueDate:
                        Section {
                            DatePicker("Novo vencimento", selection: $dueDate.finDate, displayedComponents: .date)
                            if rows.count == 1, let d = rows[0].due { Text("Vencimento atual: \(BR.date(d)).").font(.orvya(.footnote)).foregroundStyle(.secondary) }
                        } footer: { Text("Posterior a hoje. Carnês são alterados por parcela.") }
                    case .email:
                        Section {
                            TextField("E-mail de destino", text: $email).keyboardType(.emailAddress).textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        } footer: { if rows.count > 1 { Text("Em branco, usa o e-mail do cliente de cada cobrança.") } }
                    case .note:
                        Section {
                            TextField("Anotação", text: $note, axis: .vertical).lineLimit(2...5)
                                .onChange(of: note) { _, v in if v.count > 255 { note = String(v.prefix(255)) } }
                        } footer: { Text("Fica registrada no histórico da cobrança na Efí.") }
                    case .settle:
                        Section { Text("A baixa manual fica registrada na Efí, sem movimentar valores na conta. Carnês recebem a baixa por parcela.").font(.orvya(.footnote)) }
                    }
                    if running && !progress.isEmpty { Section { HStack { ProgressView(); Text(progress) } } }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(action.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(running)
                }.orvyaHeaderTint() }
            }
            // A ação fixa embaixo.
            .orvyaBottomInset {
                BottomActionBar {
                    Button { Task { await run() } } label: {
                        if running {
                            ProgressView().accessibilityLabel(confirmTitle)
                        } else {
                            Text(confirmTitle)
                        }
                    }
                    .buttonStyle(.orvyaPrimary)
                    .disabled(invalid || running)
                    .accessibilityIdentifier("financial.salvar")
                }
            }
            .onAppear {
                dueDate = session.finAccess.today.adding(days: 1)
                if email.isEmpty { email = initialEmail ?? (rows.count == 1 ? rows[0].customerEmail ?? "" : "") }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
        // Também em tela cheia: com o teclado da anotação ou do e-mail e o texto grande, a metade da tela cortava o
        // formulário.
        .presentationDetents([.medium, .large])
    }

    private func run() async {
        running = true
        defer { running = false }
        let svc = session.finCharges
        var ok = 0
        var failed: [String] = []
        var firstError: String?
        for (i, r) in rows.enumerated() {
            progress = "\(i + 1) de \(rows.count)"
            let carnetId = r.isCarnet ? r.carnet?.id.raw : nil
            do {
                if action != .note && !r.isRemovable { throw APIError.server(status: 409, code: "CHARGE_NOT_EDITABLE", message: "Somente cobranças em aberto aceitam esta ação.", fieldErrors: [], requestId: nil) }
                switch action {
                case .dueDate:
                    if carnetId != nil { throw APIError.server(status: 422, code: "CARNET", message: "Selecione as parcelas para alterar o vencimento.", fieldErrors: [], requestId: nil) }
                    try await svc.changeDueDate(r.id, accountId: accountId, dueDate: dueDate)
                case .settle:
                    if carnetId != nil { throw APIError.server(status: 422, code: "CARNET", message: "Selecione as parcelas para registrar a baixa.", fieldErrors: [], requestId: nil) }
                    try await svc.settle(r.id, accountId: accountId)
                case .note:
                    if let c = carnetId { try await svc.addCarnetNote(c, accountId: accountId, text: note) } else { try await svc.addNote(r.id, accountId: accountId, text: note) }
                case .email:
                    let to = email.trimmingCharacters(in: .whitespaces).isEmpty ? (r.customerEmail ?? "") : email.trimmingCharacters(in: .whitespaces)
                    if !to.contains("@") { throw APIError.server(status: 422, code: "EMAIL", message: "\(r.customerName): informe um e-mail válido.", fieldErrors: [], requestId: nil) }
                    if let c = carnetId { try await svc.resendCarnet(c, accountId: accountId, email: to) } else { try await svc.resend(r.id, accountId: accountId, email: to) }
                }
                ok += 1
            } catch {
                failed.append(r.id)
                firstError = firstError ?? (error as? APIError)?.userMessage ?? APIError.genericMessage
            }
        }
        if failed.isEmpty {
            toasts.success(action == .email ? (ok == 1 ? "E-mail enviado." : "\(ok) e-mails enviados.") : (ok == 1 ? "1 cobrança processada." : "\(ok) cobranças processadas."))
        } else if ok > 0 {
            toasts.error("\(ok) de \(rows.count) cobranças processadas. \(firstError ?? "")")
        } else {
            toasts.error(rows.count == 1 ? (firstError ?? APIError.genericMessage) : "Nenhuma das \(rows.count) cobranças pôde ser processada. \(firstError ?? "")")
        }
        onDone(failed)
        dismiss()
    }
}
