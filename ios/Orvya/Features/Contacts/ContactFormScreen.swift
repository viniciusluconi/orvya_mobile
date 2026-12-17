import OrvyaKit
import SwiftUI

/// Criar ou editar contato (web: `ContactFormPage`): tipo PF/PJ e perfil, nome, identificação com CPF/CNPJ e RG,
/// telefones, e-mails, sites, endereços com CEP (ViaCEP), dados complementares, outros documentos, conta bancária e
/// comentários.
struct ContactFormScreen: View {
    let contactId: String?

    init(contactId: String?) {
        self.contactId = contactId
        _loading = State(initialValue: contactId != nil)
    }

    private enum DocKind: Hashable { case cpf, cnpj }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var input = ContactInput()
    @State private var loading: Bool
    @State private var loadError: Error?
    @State private var didLoad = false
    @State private var docKind: DocKind = .cpf
    @State private var runner = ActionRunner()
    @State private var localErrors: [String: String] = [:]
    @State private var showAddresses = false
    @State private var showComplementary = false
    @State private var showOtherDocs = false
    @State private var showBank = false

    private static let cepLookup = ContactsCEPLookup()
    private static let bankTypes: [(String?, String)] = [(nil, "Não informado"), ("CHECKING", "Conta corrente"), ("SAVINGS", "Conta poupança")]
    private static let kinds: [(String, String)] = [("PERSON", "Pessoa física"), ("COMPANY", "Pessoa jurídica")]
    private static let profiles: [(Bool, String)] = [(false, "Contato"), (true, "Cliente")]
    private var isPerson: Bool { input.kind != "COMPANY" }
    private var readOnly: Bool { session.me?.isReadOnly ?? true }

    var body: some View {
        OFormSheet(contactId == nil ? "Adicionar contato" : "Editar contato",
                   confirmTitle: "Salvar",
                   isSaving: runner.isRunning,
                   canConfirm: !loading && loadError == nil && !readOnly,
                   error: bannerError,
                   onConfirm: { Task { await save() } }) {
            formContent
        }
        .task { await load() }
    }

    @ViewBuilder
    private var formContent: some View {
        if loading {
            OLoadingView().frame(minHeight: 320)
        } else if let loadError {
            OErrorState(error: loadError) { await load() }.frame(minHeight: 320)
        } else {
            VStack(alignment: .leading, spacing: OSpace.xxl) {
                headerSection
                identificationSection
                if !isPerson { contactPersonSection }
                phonesSection
                emailsSection
                websitesSection
                addressesSection
                if isPerson {
                    complementarySection
                    otherDocumentsSection
                }
                bankSection
                commentsSection
            }
            .disabled(runner.isRunning)
        }
    }

    private var bannerError: String? {
        if !localErrors.isEmpty { return APIError.validationMessage }
        guard let error = runner.error else { return nil }
        return error.fieldMessages.isEmpty ? error.userMessage : APIError.validationMessage
    }

    // MARK: Cabeçalho

    private var kindBinding: Binding<String> {
        Binding(get: { input.kind }, set: { kind in
            input.kind = kind
            docKind = kind == "COMPANY" ? .cnpj : .cpf
        })
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: OSpace.lg) {
            HStack(alignment: .top, spacing: OSpace.md) {
                OSelectField("Tipo", selection: kindBinding, options: Self.kinds)
                    .accessibilityIdentifier("contact.form.kind")
                OSelectField("Perfil", selection: $input.isClient, options: Self.profiles)
                    .accessibilityIdentifier("contact.form.profile")
            }
            OTextField(isPerson ? "Nome" : "Empresa",
                       text: Binding(get: { input.name }, set: { input.name = $0.components(separatedBy: .newlines).joined() }),
                       placeholder: isPerson ? "Digite o nome do contato" : "Digite o nome da empresa",
                       required: true, error: err("name"),
                       contentType: isPerson ? UITextContentType.name : UITextContentType.organizationName,
                       autocapitalization: .words, identifier: "contact.form.name")
        }
    }

    // MARK: Identificação

    private var identificationSection: some View {
        OFormSection("Identificação") {
            optionalField(isPerson ? "Apelido" : "Nome fantasia", $input.nickname, caps: .words)
            if isPerson {
                OChips(selection: $docKind, options: [(DocKind.cpf, "CPF"), (DocKind.cnpj, "CNPJ")])
                    .padding(.horizontal, -OSpace.page)
            }
            documentField
            if isPerson {
                personIdentification
            } else {
                companyIdentification
            }
        }
    }

    @ViewBuilder
    private var documentField: some View {
        if docKind == .cpf && isPerson {
            OTextField("CPF", text: Binding(get: { input.documents.cpf ?? "" }, set: { input.documents.cpf = ContactsUI.Masks.cpf($0).nilIfBlank }),
                       placeholder: "000.000.000-00", error: err("documents.cpf"), keyboard: .numberPad, identifier: "contact.form.cpf")
        } else {
            OTextField("CNPJ", text: Binding(get: { input.documents.cnpj ?? "" }, set: { input.documents.cnpj = ContactsUI.Masks.cnpj($0).nilIfBlank }),
                       placeholder: "00.000.000/0000-00", error: err("documents.cnpj"), keyboard: .numberPad, identifier: "contact.form.cnpj")
        }
    }

    @ViewBuilder
    private var personIdentification: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            optionalField("RG", doc(\.rg, \.number, empty: ContactDocuments.RG()))
            optionalField("Órgão emissor", doc(\.rg, \.issuer, empty: ContactDocuments.RG()), placeholder: "Ex.: SSP/SP", caps: .characters)
        }
        ContactsUI.ISODateField(label: "Emissão do RG", text: doc(\.rg, \.issuedAt, empty: ContactDocuments.RG()))
        ContactsUI.LocalDateField(label: "Nascimento", date: $input.birthDate)
        optionalSelect("Tratamento", $input.treatment, ContactLabels.treatments)
        optionalSelect("Gênero", $input.gender, ContactLabels.genders)
        optionalSelect("Estado civil", $input.maritalStatus, ContactLabels.maritalStatuses)
    }

    @ViewBuilder
    private var companyIdentification: some View {
        optionalField("Inscrição estadual", $input.documents.stateRegistration, placeholder: "Ou ISENTO", caps: .characters)
        optionalField("Atividade econômica", $input.economicActivity, placeholder: "Código CNAE")
        HStack(alignment: .top, spacing: OSpace.md) {
            optionalField("Código", $input.code, placeholder: "Código interno")
            optionalField("Origem", $input.origin, placeholder: "Ex.: indicação, site")
        }
        OToggleRow("Optante pelo Simples Nacional", isOn: $input.simplesNacional)
    }

    private var contactPersonSection: some View {
        OFormSection("Contato") {
            optionalField("Pessoa de contato", $input.contactPerson, caps: .words)
            optionalField("Cargo", $input.contactRole)
        }
    }

    // MARK: Telefones, e-mails e sites

    private var phonesSection: some View {
        OFormSection("Telefones") {
            ForEach(Array(input.phones.indices), id: \.self) { i in
                phoneItem(i)
            }
            addButton("Adicionar telefone", enabled: input.phones.count < 20) { input.phones.append(ContactPhone()) }
                .accessibilityIdentifier("contact.form.addPhone")
        }
    }

    private func phoneItem(_ i: Int) -> some View {
        let type = Binding<String>(get: { i < input.phones.count ? (input.phones[i].type ?? "MOBILE_BUSINESS") : "MOBILE_BUSINESS" },
                                   set: { v in if i < input.phones.count { input.phones[i].type = v } })
        let number = Binding<String>(get: { i < input.phones.count ? input.phones[i].number : "" },
                                     set: { v in if i < input.phones.count { input.phones[i].number = ContactsUI.Masks.phone(v) } })
        let carrier = Binding<String>(get: { i < input.phones.count ? (input.phones[i].carrier ?? "") : "" },
                                      set: { v in if i < input.phones.count { input.phones[i].carrier = v.isEmpty ? nil : v } })
        return ContactFormItemCard(title: "Telefone \(i + 1)") {
            if i < input.phones.count { input.phones.remove(at: i) }
        } content: {
            OSelectField("Tipo", selection: type, options: ContactLabels.phoneTypes)
            OTextField("Número", text: number, placeholder: "(00) 00000-0000", required: true, error: err("phones.\(i).number"),
                       keyboard: .phonePad, contentType: .telephoneNumber, identifier: "contact.form.phone.\(i)")
            OTextField("Operadora", text: carrier)
        }
    }

    private var emailsSection: some View {
        OFormSection("E-mails") {
            ForEach(Array(input.emails.indices), id: \.self) { i in
                emailItem(i)
            }
            addButton("Adicionar e-mail", enabled: input.emails.count < 20) { input.emails.append(ContactEmail()) }
                .accessibilityIdentifier("contact.form.addEmail")
        }
    }

    private func emailItem(_ i: Int) -> some View {
        let type = Binding<String>(get: { i < input.emails.count ? (input.emails[i].type ?? "BUSINESS") : "BUSINESS" },
                                   set: { v in if i < input.emails.count { input.emails[i].type = v } })
        let address = Binding<String>(get: { i < input.emails.count ? input.emails[i].address : "" },
                                      set: { v in if i < input.emails.count { input.emails[i].address = v } })
        return ContactFormItemCard(title: "E-mail \(i + 1)") {
            if i < input.emails.count { input.emails.remove(at: i) }
        } content: {
            OSelectField("Tipo", selection: type, options: ContactLabels.emailTypes)
            OTextField("E-mail", text: address, placeholder: "email@exemplo.com.br", required: true, error: err("emails.\(i).address"),
                       keyboard: .emailAddress, contentType: .emailAddress, autocapitalization: .never, identifier: "contact.form.email.\(i)")
        }
    }

    private var websitesSection: some View {
        OFormSection("Sites") {
            ForEach(Array(input.websites.indices), id: \.self) { i in
                websiteItem(i)
            }
            addButton("Adicionar site", enabled: input.websites.count < 10) { input.websites.append(ContactWebsite()) }
                .accessibilityIdentifier("contact.form.addWebsite")
        }
    }

    private func websiteItem(_ i: Int) -> some View {
        let url = Binding<String>(get: { i < input.websites.count ? input.websites[i].url : "" },
                                  set: { v in if i < input.websites.count { input.websites[i].url = v } })
        return HStack(alignment: .bottom, spacing: OSpace.sm) {
            OTextField("Site", text: url, placeholder: "www.exemplo.com.br", required: true, error: err("websites.\(i).url"),
                       keyboard: .URL, contentType: .URL, autocapitalization: .never)
            OIconButton(.trashAlt, label: "Remover site", size: 18, tint: .oDanger) {
                if i < input.websites.count { input.websites.remove(at: i) }
            }
        }
    }

    // MARK: Endereços

    private var addressesSection: some View {
        ContactFormCollapsible(title: "Endereços", count: input.addresses.count, isExpanded: $showAddresses) {
            ForEach(Array(input.addresses.indices), id: \.self) { i in
                addressItem(i)
            }
            addButton("Adicionar endereço", enabled: input.addresses.count < 10) { input.addresses.append(ContactAddress()) }
                .accessibilityIdentifier("contact.form.addAddress")
        }
    }

    private func addressItem(_ i: Int) -> some View {
        let type = Binding<String>(get: { i < input.addresses.count ? (input.addresses[i].type ?? "BUSINESS") : "BUSINESS" },
                                   set: { v in if i < input.addresses.count { input.addresses[i].type = v } })
        let state = addressText(i, \.state)
        return ContactFormItemCard(title: input.addresses.count > 1 ? "Endereço \(i + 1)" : "Endereço") {
            if i < input.addresses.count { input.addresses.remove(at: i) }
        } content: {
            OSelectField("Tipo", selection: type, options: ContactLabels.emailTypes)
            OTextField("CEP", text: cepBinding(i), placeholder: "00000-000", required: true, error: err("addresses.\(i).zipCode"),
                       keyboard: .numberPad, contentType: .postalCode, identifier: "contact.form.cep.\(i)")
            addressField(i, "Rua", \.street, "street")
            HStack(alignment: .top, spacing: OSpace.md) {
                addressField(i, "Número", \.number, "number", keyboard: .numbersAndPunctuation)
                OTextField("Complemento", text: complementBinding(i))
            }
            addressField(i, "Bairro", \.district, "district")
            HStack(alignment: .top, spacing: OSpace.md) {
                addressField(i, "Cidade", \.city, "city")
                OSelectField("Estado", selection: state, options: [("", "UF")] + ContactLabels.ufs.map { ($0, $0) },
                             required: true, error: err("addresses.\(i).state"), placeholder: "UF")
                    .frame(width: 112)
            }
            addressField(i, "País", \.country, "country")
        }
    }

    private func addressText(_ i: Int, _ field: WritableKeyPath<ContactAddress, String>) -> Binding<String> {
        Binding(get: { i < input.addresses.count ? input.addresses[i][keyPath: field] : "" },
                set: { v in if i < input.addresses.count { input.addresses[i][keyPath: field] = v } })
    }

    private func complementBinding(_ i: Int) -> Binding<String> {
        Binding(get: { i < input.addresses.count ? (input.addresses[i].complement ?? "") : "" },
                set: { v in if i < input.addresses.count { input.addresses[i].complement = v.isEmpty ? nil : v } })
    }

    private func addressField(_ i: Int, _ label: String, _ field: WritableKeyPath<ContactAddress, String>, _ path: String,
                              keyboard: UIKeyboardType = .default) -> some View {
        OTextField(label, text: addressText(i, field), required: true, error: err("addresses.\(i).\(path)"), keyboard: keyboard,
                   autocapitalization: .words, identifier: "contact.form.\(path).\(i)")
    }

    /// CEP com máscara; com 8 dígitos, preenche rua, bairro, cidade e estado vazios pelo ViaCEP (falha silenciosa).
    private func cepBinding(_ i: Int) -> Binding<String> {
        Binding(get: { i < input.addresses.count ? input.addresses[i].zipCode : "" }, set: { v in
            guard i < input.addresses.count else { return }
            let masked = ContactsUI.Masks.cep(v)
            let changed = ContactsUI.Masks.digits(masked) != ContactsUI.Masks.digits(input.addresses[i].zipCode)
            input.addresses[i].zipCode = masked
            if changed, ContactsUI.Masks.digits(masked).count == 8 {
                Task { await fillAddress(index: i, cep: masked) }
            }
        })
    }

    private func fillAddress(index i: Int, cep: String) async {
        guard let found = await Self.cepLookup.lookup(cep) else { return }
        guard i < input.addresses.count, ContactsUI.Masks.digits(input.addresses[i].zipCode) == ContactsUI.Masks.digits(cep) else { return }
        var a = input.addresses[i]
        if a.street.isEmpty { a.street = found.street }
        if a.district.isEmpty { a.district = found.district }
        if a.city.isEmpty { a.city = found.city }
        if a.state.isEmpty { a.state = found.state }
        if a.country.isEmpty { a.country = "Brasil" }
        input.addresses[i] = a
    }

    // MARK: Seções recolhíveis

    private var complementarySection: some View {
        ContactFormCollapsible(title: "Dados complementares", count: nil, isExpanded: $showComplementary) {
            optionalField("Nome do pai", $input.fatherName, caps: .words)
            optionalField("Nome da mãe", $input.motherName, caps: .words)
            optionalField("Nacionalidade", $input.nationality, placeholder: "Ex.: brasileira")
            HStack(alignment: .top, spacing: OSpace.md) {
                optionalField("Naturalidade (cidade)", $input.birthplaceCity, caps: .words)
                optionalField("Naturalidade (país)", $input.birthplaceCountry, caps: .words)
            }
            optionalField("Origem", $input.origin, placeholder: "Ex.: indicação, site")
            HStack(alignment: .top, spacing: OSpace.md) {
                optionalField("Empresa", $input.company)
                optionalField("Profissão", $input.profession)
            }
            HStack(alignment: .top, spacing: OSpace.md) {
                optionalField("Atividade econômica", $input.economicActivity, placeholder: "Código CNAE")
                optionalField("Código", $input.code, placeholder: "Código interno")
            }
            OToggleRow("Contato falecido?", isOn: $input.isDeceased)
            if input.isDeceased {
                ContactsUI.LocalDateField(label: "Data do óbito", date: $input.deathDate)
            }
        }
    }

    private var otherDocumentsSection: some View {
        ContactFormCollapsible(title: "Outros documentos", count: nil, isExpanded: $showOtherDocs) {
            ctpsFields
            voterFields
            cnhFields
            reservistFields
            passportFields
        }
    }

    @ViewBuilder
    private var ctpsFields: some View {
        Text("CTPS").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
        HStack(alignment: .top, spacing: OSpace.md) {
            optionalField("Número", doc(\.ctps, \.number, empty: ContactDocuments.CTPS()))
            optionalField("Série", doc(\.ctps, \.series, empty: ContactDocuments.CTPS()))
        }
        HStack(alignment: .top, spacing: OSpace.md) {
            ContactsUI.ISODateField(label: "Emissão", text: doc(\.ctps, \.issuedAt, empty: ContactDocuments.CTPS()))
            optionalSelect("UF", doc(\.ctps, \.uf, empty: ContactDocuments.CTPS()), ContactLabels.ufs.map { ($0, $0) })
                .frame(width: 112)
        }
    }

    @ViewBuilder
    private var voterFields: some View {
        Text("Título de eleitor").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
        optionalField("Número do título", doc(\.voter, \.number, empty: ContactDocuments.Voter()), keyboard: .numberPad)
        HStack(alignment: .top, spacing: OSpace.md) {
            optionalField("Zona", doc(\.voter, \.zone, empty: ContactDocuments.Voter()), keyboard: .numberPad)
            optionalField("Seção", doc(\.voter, \.section, empty: ContactDocuments.Voter()), keyboard: .numberPad)
        }
        optionalField("PIS", $input.documents.pis, keyboard: .numbersAndPunctuation)
    }

    @ViewBuilder
    private var cnhFields: some View {
        Text("CNH").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
        HStack(alignment: .top, spacing: OSpace.md) {
            optionalField("Número da CNH", doc(\.cnh, \.number, empty: ContactDocuments.CNH()), keyboard: .numberPad)
            optionalField("Categoria", doc(\.cnh, \.category, empty: ContactDocuments.CNH()), placeholder: "Ex.: AB", caps: .characters)
        }
        ContactsUI.ISODateField(label: "Vencimento da CNH", text: doc(\.cnh, \.expiresAt, empty: ContactDocuments.CNH()))
    }

    @ViewBuilder
    private var reservistFields: some View {
        Text("Certidão de reservista").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
        optionalField("Número da certidão", doc(\.reservist, \.number, empty: ContactDocuments.Reservist()))
        HStack(alignment: .top, spacing: OSpace.md) {
            optionalField("Espécie", doc(\.reservist, \.kind, empty: ContactDocuments.Reservist()))
            optionalField("Categoria", doc(\.reservist, \.category, empty: ContactDocuments.Reservist()))
        }
    }

    @ViewBuilder
    private var passportFields: some View {
        Text("Passaporte").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
        HStack(alignment: .top, spacing: OSpace.md) {
            optionalField("Número", doc(\.passport, \.number, empty: ContactDocuments.Passport()), caps: .characters)
            optionalField("Tipo", doc(\.passport, \.type, empty: ContactDocuments.Passport()))
        }
        HStack(alignment: .top, spacing: OSpace.md) {
            optionalField("País emissor", doc(\.passport, \.issuer, empty: ContactDocuments.Passport()))
            optionalField("Autoridade", doc(\.passport, \.authority, empty: ContactDocuments.Passport()))
        }
        ContactsUI.ISODateField(label: "Vencimento do passaporte", text: doc(\.passport, \.expiresAt, empty: ContactDocuments.Passport()))
    }

    private var bankSection: some View {
        ContactFormCollapsible(title: "Conta bancária", count: nil, isExpanded: $showBank) {
            OSelectField("Tipo de conta", selection: $input.bankAccount.type, options: Self.bankTypes)
            optionalField("Banco", $input.bankAccount.bank, placeholder: "Código ou nome")
            HStack(alignment: .top, spacing: OSpace.md) {
                optionalField("Agência", $input.bankAccount.agency, keyboard: .numbersAndPunctuation)
                optionalField("Conta", $input.bankAccount.account, placeholder: "Com dígito", keyboard: .numbersAndPunctuation)
            }
            optionalField("Chave PIX", $input.bankAccount.pix, caps: .never)
        }
    }

    private var commentsSection: some View {
        OFormSection("Comentários") {
            OTextArea(nil, text: optionalText($input.comments), placeholder: "Anotações sobre o contato", error: err("comments"),
                      identifier: "contact.form.comments")
        }
    }

    // MARK: Apoio

    private func optionalText(_ b: Binding<String?>) -> Binding<String> {
        Binding(get: { b.wrappedValue ?? "" }, set: { b.wrappedValue = $0.isEmpty ? nil : $0 })
    }

    private func optionalField(_ label: String, _ value: Binding<String?>, placeholder: String = "", keyboard: UIKeyboardType = .default,
                               caps: TextInputAutocapitalization = .sentences) -> some View {
        OTextField(label, text: optionalText(value), placeholder: placeholder, keyboard: keyboard, autocapitalization: caps)
    }

    private func optionalSelect(_ label: String, _ value: Binding<String?>, _ table: [(String, String)]) -> some View {
        let options: [(String?, String)] = [(nil, "Selecione")] + table.map { (Optional($0.0), $0.1) }
        return OSelectField(label, selection: value, options: options)
    }

    private func addButton(_ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        OButton(label, icon: .plus, variant: .outline, size: .small, action: action)
            .disabled(!enabled)
    }

    private func doc<Block>(_ block: WritableKeyPath<ContactDocuments, Block?>, _ field: WritableKeyPath<Block, String?>,
                            empty: Block) -> Binding<String?> {
        Binding(get: { input.documents[keyPath: block]?[keyPath: field] }, set: { value in
            var current = input.documents[keyPath: block] ?? empty
            current[keyPath: field] = value
            input.documents[keyPath: block] = current
        })
    }

    private func err(_ path: String) -> String? { localErrors[path] ?? runner.message(for: path) }

    // MARK: Carregar e salvar

    private func load() async {
        guard !didLoad else { return }
        guard let id = contactId else {
            didLoad = true
            return
        }
        loading = true
        defer { loading = false }
        do {
            let c = try await ContactsService(client: session.client).get(id)
            input = ContactInput(c)
            let hasCPF = !(c.documents.cpf ?? "").isEmpty
            let hasCNPJ = !(c.documents.cnpj ?? "").isEmpty
            docKind = c.isPerson && (hasCPF || !hasCNPJ) ? .cpf : .cnpj
            showAddresses = !c.addresses.isEmpty
            showBank = !(c.bankAccount?.isEmpty ?? true)
            didLoad = true
            loadError = nil
        } catch {
            loadError = error
        }
    }

    private func validate() {
        var e: [String: String] = [:]
        if input.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { e["name"] = "Obrigatório" }
        for (i, p) in input.phones.enumerated() where p.number.trimmingCharacters(in: .whitespaces).isEmpty {
            e["phones.\(i).number"] = "Obrigatório"
        }
        for (i, m) in input.emails.enumerated() where m.address.trimmingCharacters(in: .whitespaces).isEmpty {
            e["emails.\(i).address"] = "Obrigatório"
        }
        for (i, w) in input.websites.enumerated() where w.url.trimmingCharacters(in: .whitespaces).isEmpty {
            e["websites.\(i).url"] = "Obrigatório"
        }
        for (i, a) in input.addresses.enumerated() {
            let required: [(String, String)] = [("zipCode", a.zipCode), ("street", a.street), ("number", a.number), ("district", a.district),
                                                ("city", a.city), ("state", a.state), ("country", a.country)]
            for (key, value) in required where value.trimmingCharacters(in: .whitespaces).isEmpty {
                e["addresses.\(i).\(key)"] = "Obrigatório"
            }
        }
        localErrors = e
    }

    /// Abre as seções recolhidas que têm campo inválido.
    private func revealErrors() {
        let keys = Array(localErrors.keys) + Array((runner.error?.fieldMessages ?? [:]).keys)
        if keys.contains(where: { $0.hasPrefix("addresses") }) { showAddresses = true }
        if keys.contains(where: { $0.hasPrefix("bankAccount") }) { showBank = true }
        let complementary = ["origin", "economicActivity", "code", "fatherName", "motherName", "nationality", "birthplaceCity",
                             "birthplaceCountry", "company", "profession", "isDeceased", "deathDate"]
        if isPerson, keys.contains(where: { complementary.contains($0) }) { showComplementary = true }
        let otherDocs = ["documents.ctps", "documents.voter", "documents.cnh", "documents.passport", "documents.reservist", "documents.pis"]
        if keys.contains(where: { key in otherDocs.contains { key.hasPrefix($0) } }) { showOtherDocs = true }
        if keys.contains("documents.cnpj") { docKind = .cnpj } else if keys.contains("documents.cpf") { docKind = .cpf }
    }

    private func save() async {
        validate()
        guard localErrors.isEmpty else {
            revealErrors()
            toasts.error(APIError.validationMessage)
            return
        }
        var body = input
        // Ao criar, o documento que não está à vista não vai junto (CPF ou CNPJ). Ao editar, os dois números já
        // gravados seguem como estão: só some o que a pessoa apagar.
        if contactId == nil {
            if isPerson {
                if docKind == .cpf { body.documents.cnpj = nil } else { body.documents.cpf = nil }
            } else {
                body.documents.cpf = nil
            }
        }
        let service = ContactsService(client: session.client)
        let id = contactId
        let payload = body
        let ok = await runner.run { key in
            if let id {
                _ = try await service.update(id, payload)
            } else {
                _ = try await service.create(payload, idempotencyKey: key)
            }
        }
        if ok {
            toasts.success(contactId == nil ? "Contato salvo." : "Contato atualizado.")
            ChangeFeed.shared.bump(.contacts)
            dismiss()
        } else if let error = runner.error {
            revealErrors()
            toasts.error(error.fieldMessages.isEmpty ? error.userMessage : APIError.validationMessage)
        }
    }
}

// MARK: - Componentes do formulário

/// Item repetível (telefone, e-mail, endereço) num cartão com o título e o "Remover".
private struct ContactFormItemCard<Content: View>: View {
    let title: String
    let onRemove: () -> Void
    @ViewBuilder let content: () -> Content

    init(title: String, onRemove: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.onRemove = onRemove
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            HStack {
                Text(title).font(.oSubheadlineMedium).foregroundStyle(Color.oTextMuted)
                Spacer()
                Button(action: onRemove) {
                    HStack(spacing: 4) {
                        IconView(.trashAlt, size: 14)
                        Text("Remover").font(.oFootnoteMedium)
                    }
                    .foregroundStyle(Color.oDanger)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remover \(title.lowercased())")
            }
            content()
        }
        .oCard(padding: OSpace.md)
    }
}

/// Seção recolhível (Endereços, Dados complementares, Outros documentos, Conta bancária).
private struct ContactFormCollapsible<Content: View>: View {
    let title: String
    let count: Int?
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content

    init(title: String, count: Int?, isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.count = count
        _isExpanded = isExpanded
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: OSpace.sm) {
                    Text(title).oOverlineText()
                    if let count, count > 0 { OCounter(value: count) }
                    Spacer()
                    IconView(.angleDown, size: 16)
                        .foregroundStyle(Color.oTextMuted)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(.top, OSpace.sm)
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(isExpanded ? "Aberta" : "Fechada")
            if isExpanded {
                content()
            }
        }
    }
}
