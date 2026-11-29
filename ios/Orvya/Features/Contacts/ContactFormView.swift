import OrvyaKit
import SwiftUI

/// Formulário de contato PF/PJ (`ContactFormPage` do web), em sheet: identificação, telefones, e-mails, sites, endereços
/// com CEP pelo ViaCEP, dados complementares, outros documentos, conta bancária, comentários e "não usar IA".
struct ContactFormView: View {
    let contactId: String?
    let initialName: String?
    let initialIsClient: Bool
    let onSaved: (Contact) -> Void

    init(contactId: String?, initialName: String? = nil, initialIsClient: Bool = false, onSaved: @escaping (Contact) -> Void) {
        self.contactId = contactId
        self.initialName = initialName
        self.initialIsClient = initialIsClient
        self.onSaved = onSaved
        _loading = State(initialValue: contactId != nil)
    }

    private enum DocKind: String { case cpf, cnpj }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var input = ContactInput()
    @State private var original = ContactInput()
    @State private var didInit = false
    @State private var loading: Bool
    @State private var loadError: Error?
    @State private var docKind: DocKind = .cpf
    @State private var runner = ActionRunner()
    @State private var localErrors: [String: String] = [:]
    @State private var showDiscard = false
    @State private var showComplementary = false
    @State private var showOtherDocs = false
    @State private var showBank = false
    @State private var showComments = false

    private static let cepLookup = ContactsCEPLookup()
    private var service: ContactsService { ContactsService(client: session.client) }
    private var isPerson: Bool { input.kind != "COMPANY" }
    private var dirty: Bool { input != original }

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    LoadingStateView()
                } else if let loadError {
                    ErrorStateView(error: loadError) { await load() }
                } else {
                    form
                }
            }
            .navigationTitle(contactId == nil ? "Adicionar contato" : "Editar contato")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { if dirty { showDiscard = true } else { dismiss() } }
                        .disabled(runner.isRunning)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if runner.isRunning {
                        ProgressView()
                    } else {
                        Button("Salvar") { Task { await save() } }
                            .disabled(loading || loadError != nil || session.contactsReadOnly)
                            .accessibilityIdentifier("contacts.salvar")
                    }
                }
            }
            .confirmationDialog("Descartar alterações?", isPresented: $showDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            }
            .interactiveDismissDisabled(dirty || runner.isRunning)
            .task { await load() }
            .onChange(of: input.kind) { _, kind in docKind = kind == "COMPANY" ? .cnpj : .cpf }
        }
    }

    // MARK: Formulário

    private var form: some View {
        Form {
            if hasErrors {
                Section {
                    BannerView(text: "Revise os campos indicados", tone: .danger, systemImage: "exclamationmark.triangle")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                Picker("Tipo de pessoa", selection: $input.kind) {
                    Text("Pessoa física").tag("PERSON")
                    Text("Pessoa jurídica").tag("COMPANY")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("contacts.form.kind")
            }
            identification
            if !isPerson {
                Section("Contato") {
                    ContactsTextField(title: "Pessoa de contato", text: $input.contactPerson, capitalization: .words)
                    ContactsTextField(title: "Cargo", text: $input.contactRole)
                }
            }
            phones
            emails
            websites
            addresses
            if isPerson {
                Section {
                    DisclosureGroup("Dados complementares", isExpanded: $showComplementary) { complementary }
                }
                Section {
                    DisclosureGroup("Outros documentos", isExpanded: $showOtherDocs) { otherDocuments }
                }
            }
            Section {
                DisclosureGroup("Conta bancária", isExpanded: $showBank) {
                    Picker("Tipo de conta", selection: $input.bankAccount.type) {
                        Text("Não informado").tag(String?.none)
                        Text("Conta corrente").tag(Optional("CHECKING"))
                        Text("Conta poupança").tag(Optional("SAVINGS"))
                    }
                    ContactsTextField(title: "Banco", text: $input.bankAccount.bank, prompt: "Código ou nome")
                    ContactsTextField(title: "Agência", text: $input.bankAccount.agency, keyboard: .numbersAndPunctuation)
                    ContactsTextField(title: "Conta", text: $input.bankAccount.account, prompt: "Com dígito", keyboard: .numbersAndPunctuation)
                    ContactsTextField(title: "Chave PIX", text: $input.bankAccount.pix, capitalization: .never)
                }
            }
            Section {
                DisclosureGroup("Comentários", isExpanded: $showComments) {
                    TextField("Comentários", text: Binding(get: { input.comments ?? "" }, set: { input.comments = $0 }), axis: .vertical)
                        .lineLimit(3...10)
                        .accessibilityIdentifier("contacts.form.comments")
                    FieldErrorText(message: err("comments"))
                }
            }
            if session.me?.flag("aiAnalysisSetup") == true {
                Section {
                    Toggle("O cliente pediu para não usar IA nos dados dele", isOn: Binding(get: { input.aiOptOut ?? false }, set: { input.aiOptOut = $0 }))
                } header: {
                    Text("Análise com IA")
                } footer: {
                    Text("Marcado, a análise com IA fica desligada nos processos, publicações, andamentos e documentos deste cliente.")
                }
            }
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .disabled(runner.isRunning)
    }

    @ViewBuilder
    private var identification: some View {
        Section("Identificação") {
            TextField(isPerson ? "Nome" : "Empresa", text: $input.name,
                      prompt: Text(isPerson ? "Digite o nome do contato" : "Digite o nome da empresa"))
                .textInputAutocapitalization(.words)
                .textContentType(isPerson ? UITextContentType.name : UITextContentType.organizationName)
                .accessibilityIdentifier("contacts.form.name")
            FieldErrorText(message: err("name"))
            ContactsTextField(title: isPerson ? "Apelido" : "Nome fantasia", text: $input.nickname, capitalization: .words, identifier: "contacts.form.nickname")
            Picker("Perfil", selection: $input.isClient) {
                Text("Contato").tag(false)
                Text("Cliente").tag(true)
            }
            .accessibilityIdentifier("contacts.form.profile")
            if isPerson {
                Picker("Documento", selection: Binding(get: { docKind }, set: { docKind = $0 })) {
                    Text("CPF").tag(DocKind.cpf)
                    Text("CNPJ").tag(DocKind.cnpj)
                }
                .pickerStyle(.segmented)
            }
            if docKind == .cpf && isPerson {
                ContactsTextField(title: "CPF", text: $input.documents.cpf, prompt: "000.000.000-00", mask: ContactsMasks.cpf, keyboard: .numberPad, identifier: "contacts.form.cpf")
                FieldErrorText(message: err("documents.cpf"))
            } else {
                ContactsTextField(title: "CNPJ", text: $input.documents.cnpj, prompt: "00.000.000/0000-00", mask: ContactsMasks.cnpj, keyboard: .numberPad, identifier: "contacts.form.cnpj")
                FieldErrorText(message: err("documents.cnpj"))
            }
            if isPerson {
                ContactsTextField(title: "RG", text: doc(\.rg, \.number, empty: ContactDocuments.RG()))
                ContactsTextField(title: "Órgão emissor", text: doc(\.rg, \.issuer, empty: ContactDocuments.RG()), prompt: "Ex.: SSP/SP", capitalization: .characters)
                ContactsOptionalDateField(title: "Emissão do RG", date: doc(\.rg, \.issuedAt, empty: ContactDocuments.RG()).contactsLocalDate)
                ContactsOptionalDateField(title: "Nascimento", date: $input.birthDate)
                optionalPicker("Tratamento", selection: $input.treatment, options: ContactLabels.treatments)
                optionalPicker("Gênero", selection: $input.gender, options: ContactLabels.genders)
                optionalPicker("Estado civil", selection: $input.maritalStatus, options: ContactLabels.maritalStatuses)
            } else {
                ContactsTextField(title: "Inscrição estadual", text: $input.documents.stateRegistration, prompt: "Ou ISENTO", capitalization: .characters)
                ContactsTextField(title: "Atividade econômica", text: $input.economicActivity, prompt: "Código CNAE")
                ContactsTextField(title: "Código", text: $input.code, prompt: "Código interno")
                ContactsTextField(title: "Origem", text: $input.origin, prompt: "Ex.: indicação, site")
                Toggle("Optante pelo Simples Nacional", isOn: $input.simplesNacional)
            }
        }
    }

    private var phones: some View {
        Section("Telefones") {
            ForEach(Array(input.phones.indices), id: \.self) { i in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("Tipo", selection: phoneBinding(i, \.type, fallback: "MOBILE_BUSINESS")) {
                            ForEach(ContactsOption.list(ContactLabels.phoneTypes)) { Text($0.label).tag(Optional($0.value)) }
                        }
                        .labelsHidden()
                        Spacer()
                        removeButton("Remover telefone") { if i < input.phones.count { input.phones.remove(at: i) } }
                    }
                    TextField("Número", text: Binding(get: { i < input.phones.count ? input.phones[i].number : "" },
                                                      set: { v in if i < input.phones.count { input.phones[i].number = ContactsMasks.phone(v) } }),
                              prompt: Text("(00) 00000-0000"))
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .accessibilityIdentifier("contacts.form.phone.\(i)")
                    FieldErrorText(message: err("phones.\(i).number"))
                    TextField("Operadora", text: Binding(get: { i < input.phones.count ? (input.phones[i].carrier ?? "") : "" },
                                                         set: { v in if i < input.phones.count { input.phones[i].carrier = v.isEmpty ? nil : v } }))
                }
            }
            Button {
                input.phones.append(ContactPhone())
            } label: { Label("Adicionar telefone", systemImage: "plus") }
            .disabled(input.phones.count >= 20)
            .accessibilityIdentifier("contacts.form.addPhone")
        }
    }

    private var emails: some View {
        Section("E-mails") {
            ForEach(Array(input.emails.indices), id: \.self) { i in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("Tipo", selection: Binding(get: { i < input.emails.count ? (input.emails[i].type ?? "BUSINESS") : "BUSINESS" },
                                                          set: { v in if i < input.emails.count { input.emails[i].type = v } })) {
                            ForEach(ContactsOption.list(ContactLabels.emailTypes)) { Text($0.label).tag($0.value) }
                        }
                        .labelsHidden()
                        Spacer()
                        removeButton("Remover e-mail") { if i < input.emails.count { input.emails.remove(at: i) } }
                    }
                    TextField("E-mail", text: Binding(get: { i < input.emails.count ? input.emails[i].address : "" },
                                                      set: { v in if i < input.emails.count { input.emails[i].address = v } }),
                              prompt: Text("email@exemplo.com.br"))
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("contacts.form.email.\(i)")
                    FieldErrorText(message: err("emails.\(i).address"))
                }
            }
            Button {
                input.emails.append(ContactEmail())
            } label: { Label("Adicionar e-mail", systemImage: "plus") }
            .disabled(input.emails.count >= 20)
            .accessibilityIdentifier("contacts.form.addEmail")
        }
    }

    private var websites: some View {
        Section("Sites") {
            ForEach(Array(input.websites.indices), id: \.self) { i in
                HStack {
                    TextField("Site", text: Binding(get: { i < input.websites.count ? input.websites[i].url : "" },
                                                    set: { v in if i < input.websites.count { input.websites[i].url = v } }),
                              prompt: Text("www.exemplo.com.br"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    removeButton("Remover site") { if i < input.websites.count { input.websites.remove(at: i) } }
                }
                FieldErrorText(message: err("websites.\(i).url"))
            }
            Button {
                input.websites.append(ContactWebsite())
            } label: { Label("Adicionar site", systemImage: "plus") }
            .disabled(input.websites.count >= 10)
        }
    }

    @ViewBuilder
    private var addresses: some View {
        ForEach(Array(input.addresses.indices), id: \.self) { i in
            Section(input.addresses.count > 1 ? "Endereço \(i + 1)" : "Endereço") {
                Picker("Tipo", selection: addressBinding(i, \.type, fallback: "BUSINESS")) {
                    ForEach(ContactsOption.list(ContactLabels.emailTypes)) { Text($0.label).tag(Optional($0.value)) }
                }
                TextField("CEP", text: cepBinding(i), prompt: Text("00000-000"))
                    .keyboardType(.numberPad)
                    .textContentType(.postalCode)
                    .accessibilityIdentifier("contacts.form.cep.\(i)")
                FieldErrorText(message: err("addresses.\(i).zipCode"))
                addressField(i, "Rua", \.street, "street")
                addressField(i, "Número", \.number, "number")
                addressField(i, "Bairro", \.district, "district")
                TextField("Complemento", text: Binding(get: { i < input.addresses.count ? (input.addresses[i].complement ?? "") : "" },
                                                       set: { v in if i < input.addresses.count { input.addresses[i].complement = v.isEmpty ? nil : v } }))
                addressField(i, "Cidade", \.city, "city")
                Picker("Estado", selection: Binding(get: { i < input.addresses.count ? input.addresses[i].state : "" },
                                                    set: { v in if i < input.addresses.count { input.addresses[i].state = v } })) {
                    Text("UF").tag("")
                    ForEach(ContactLabels.ufs, id: \.self) { Text($0).tag($0) }
                }
                FieldErrorText(message: err("addresses.\(i).state"))
                addressField(i, "País", \.country, "country")
                Button(role: .destructive) {
                    if i < input.addresses.count { input.addresses.remove(at: i) }
                } label: { DestructiveLabel("Remover endereço", systemImage: "trash") }
            }
        }
        Section {
            Button {
                input.addresses.append(ContactAddress())
            } label: { Label("Adicionar endereço", systemImage: "plus") }
            .disabled(input.addresses.count >= 10)
            .accessibilityIdentifier("contacts.form.addAddress")
        }
    }

    @ViewBuilder
    private var complementary: some View {
        ContactsTextField(title: "Nome do pai", text: $input.fatherName, capitalization: .words)
        ContactsTextField(title: "Nome da mãe", text: $input.motherName, capitalization: .words)
        ContactsTextField(title: "Nacionalidade", text: $input.nationality, prompt: "Ex.: brasileira")
        ContactsTextField(title: "Naturalidade (cidade)", text: $input.birthplaceCity, capitalization: .words)
        ContactsTextField(title: "Naturalidade (país)", text: $input.birthplaceCountry, capitalization: .words)
        ContactsTextField(title: "Origem", text: $input.origin, prompt: "Ex.: indicação, site")
        ContactsTextField(title: "Empresa", text: $input.company)
        ContactsTextField(title: "Profissão", text: $input.profession)
        ContactsTextField(title: "Atividade econômica", text: $input.economicActivity, prompt: "Código CNAE")
        ContactsTextField(title: "Código", text: $input.code, prompt: "Código interno")
        Toggle("Falecido", isOn: $input.isDeceased)
        if input.isDeceased {
            ContactsOptionalDateField(title: "Data do óbito", date: $input.deathDate)
            FieldErrorText(message: err("deathDate"))
        }
    }

    @ViewBuilder
    private var otherDocuments: some View {
        Text("CTPS").font(.subheadline.weight(.semibold))
        ContactsTextField(title: "Número da CTPS", text: doc(\.ctps, \.number, empty: ContactDocuments.CTPS()))
        ContactsTextField(title: "Série", text: doc(\.ctps, \.series, empty: ContactDocuments.CTPS()))
        ContactsOptionalDateField(title: "Emissão da CTPS", date: doc(\.ctps, \.issuedAt, empty: ContactDocuments.CTPS()).contactsLocalDate)
        Picker("UF da CTPS", selection: doc(\.ctps, \.uf, empty: ContactDocuments.CTPS())) {
            Text("UF").tag(String?.none)
            ForEach(ContactLabels.ufs, id: \.self) { Text($0).tag(Optional($0)) }
        }
        Text("Título de eleitor").font(.subheadline.weight(.semibold))
        ContactsTextField(title: "Número do título", text: doc(\.voter, \.number, empty: ContactDocuments.Voter()), keyboard: .numberPad)
        ContactsTextField(title: "Zona", text: doc(\.voter, \.zone, empty: ContactDocuments.Voter()), keyboard: .numberPad)
        ContactsTextField(title: "Seção", text: doc(\.voter, \.section, empty: ContactDocuments.Voter()), keyboard: .numberPad)
        ContactsTextField(title: "PIS", text: $input.documents.pis, keyboard: .numbersAndPunctuation)
        Text("CNH").font(.subheadline.weight(.semibold))
        ContactsTextField(title: "Número da CNH", text: doc(\.cnh, \.number, empty: ContactDocuments.CNH()), keyboard: .numberPad)
        ContactsTextField(title: "Categoria", text: doc(\.cnh, \.category, empty: ContactDocuments.CNH()), prompt: "Ex.: AB", capitalization: .characters)
        ContactsOptionalDateField(title: "Vencimento da CNH", date: doc(\.cnh, \.expiresAt, empty: ContactDocuments.CNH()).contactsLocalDate)
        Text("Certidão de reservista").font(.subheadline.weight(.semibold))
        ContactsTextField(title: "Número da certidão", text: doc(\.reservist, \.number, empty: ContactDocuments.Reservist()))
        ContactsTextField(title: "Espécie", text: doc(\.reservist, \.kind, empty: ContactDocuments.Reservist()))
        ContactsTextField(title: "Categoria da certidão", text: doc(\.reservist, \.category, empty: ContactDocuments.Reservist()))
        Text("Passaporte").font(.subheadline.weight(.semibold))
        ContactsTextField(title: "Número do passaporte", text: doc(\.passport, \.number, empty: ContactDocuments.Passport()), capitalization: .characters)
        ContactsTextField(title: "Tipo", text: doc(\.passport, \.type, empty: ContactDocuments.Passport()))
        ContactsTextField(title: "País emissor", text: doc(\.passport, \.issuer, empty: ContactDocuments.Passport()))
        ContactsTextField(title: "Autoridade", text: doc(\.passport, \.authority, empty: ContactDocuments.Passport()))
        ContactsOptionalDateField(title: "Vencimento do passaporte", date: doc(\.passport, \.expiresAt, empty: ContactDocuments.Passport()).contactsLocalDate)
    }

    // MARK: Apoio

    private func optionalPicker(_ title: String, selection: Binding<String?>, options: [(String, String)]) -> some View {
        Picker(title, selection: selection) {
            Text("Selecione").tag(String?.none)
            ForEach(ContactsOption.list(options)) { Text($0.label).tag(Optional($0.value)) }
        }
    }

    private func removeButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            Image(systemName: "minus.circle.fill")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    private func doc<Block>(_ block: WritableKeyPath<ContactDocuments, Block?>, _ field: WritableKeyPath<Block, String?>, empty: Block) -> Binding<String?> {
        Binding(get: { input.documents[keyPath: block]?[keyPath: field] }, set: { value in
            var current = input.documents[keyPath: block] ?? empty
            current[keyPath: field] = value
            input.documents[keyPath: block] = current
        })
    }

    private func phoneBinding(_ i: Int, _ field: WritableKeyPath<ContactPhone, String?>, fallback: String) -> Binding<String?> {
        Binding(get: { i < input.phones.count ? (input.phones[i][keyPath: field] ?? fallback) : fallback },
                set: { v in if i < input.phones.count { input.phones[i][keyPath: field] = v } })
    }

    private func addressBinding(_ i: Int, _ field: WritableKeyPath<ContactAddress, String?>, fallback: String) -> Binding<String?> {
        Binding(get: { i < input.addresses.count ? (input.addresses[i][keyPath: field] ?? fallback) : fallback },
                set: { v in if i < input.addresses.count { input.addresses[i][keyPath: field] = v } })
    }

    private func addressField(_ i: Int, _ title: String, _ field: WritableKeyPath<ContactAddress, String>, _ path: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(title, text: Binding(get: { i < input.addresses.count ? input.addresses[i][keyPath: field] : "" },
                                           set: { v in if i < input.addresses.count { input.addresses[i][keyPath: field] = v } }))
                .accessibilityIdentifier("contacts.form.\(path).\(i)")
            FieldErrorText(message: err("addresses.\(i).\(path)"))
        }
    }

    /// CEP com máscara; com 8 dígitos, preenche rua, bairro, cidade e estado vazios pelo ViaCEP (falha silenciosa).
    private func cepBinding(_ i: Int) -> Binding<String> {
        Binding(get: { i < input.addresses.count ? input.addresses[i].zipCode : "" }, set: { v in
            guard i < input.addresses.count else { return }
            let masked = ContactsMasks.cep(v)
            let changed = ContactsMasks.digits(masked) != ContactsMasks.digits(input.addresses[i].zipCode)
            input.addresses[i].zipCode = masked
            if changed, ContactsMasks.digits(masked).count == 8 {
                Task { await fillAddress(index: i, cep: masked) }
            }
        })
    }

    private func fillAddress(index i: Int, cep: String) async {
        guard let found = await Self.cepLookup.lookup(cep) else { return }
        guard i < input.addresses.count, ContactsMasks.digits(input.addresses[i].zipCode) == ContactsMasks.digits(cep) else { return }
        var a = input.addresses[i]
        if a.street.isEmpty { a.street = found.street }
        if a.district.isEmpty { a.district = found.district }
        if a.city.isEmpty { a.city = found.city }
        if a.state.isEmpty { a.state = found.state }
        if a.country.isEmpty { a.country = "Brasil" }
        input.addresses[i] = a
    }

    private func err(_ path: String) -> String? { localErrors[path] ?? runner.message(for: path) }

    private var hasErrors: Bool { !localErrors.isEmpty || !(runner.error?.fieldMessages.isEmpty ?? true) }

    // MARK: Carregar e salvar

    private func load() async {
        guard !didInit else { return }
        guard let id = contactId else {
            input.name = initialName ?? ""
            input.isClient = initialIsClient
            original = input
            didInit = true
            return
        }
        loading = true
        defer { loading = false }
        do {
            let c = try await service.get(id)
            input = ContactInput(c)
            original = input
            docKind = (c.documents.cnpj ?? "").isEmpty || !(c.documents.cpf ?? "").isEmpty ? (c.isPerson ? .cpf : .cnpj) : .cnpj
            showComments = !(c.comments ?? "").isEmpty
            didInit = true
            loadError = nil
        } catch {
            loadError = error
        }
    }

    private func validateLocally() {
        var e: [String: String] = [:]
        if input.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { e["name"] = "Obrigatório" }
        for (i, p) in input.phones.enumerated() where p.number.trimmingCharacters(in: .whitespaces).isEmpty { e["phones.\(i).number"] = "Obrigatório" }
        for (i, m) in input.emails.enumerated() where m.address.trimmingCharacters(in: .whitespaces).isEmpty { e["emails.\(i).address"] = "Obrigatório" }
        for (i, w) in input.websites.enumerated() where w.url.trimmingCharacters(in: .whitespaces).isEmpty { e["websites.\(i).url"] = "Obrigatório" }
        for (i, a) in input.addresses.enumerated() {
            let required: [(String, String)] = [("zipCode", a.zipCode), ("street", a.street), ("number", a.number), ("district", a.district),
                                                ("city", a.city), ("state", a.state), ("country", a.country)]
            for (key, value) in required where value.trimmingCharacters(in: .whitespaces).isEmpty { e["addresses.\(i).\(key)"] = "Obrigatório" }
        }
        localErrors = e
    }

    /// Abre as seções recolhidas que têm campo inválido.
    private func revealErrors() {
        let keys = Array(localErrors.keys) + Array((runner.error?.fieldMessages ?? [:]).keys)
        if keys.contains(where: { $0.hasPrefix("documents.") && !$0.hasPrefix("documents.cpf") && !$0.hasPrefix("documents.cnpj") && !$0.hasPrefix("documents.rg") }) { showOtherDocs = true }
        if keys.contains(where: { $0 == "deathDate" || $0 == "birthDate" }) { showComplementary = true }
        if keys.contains(where: { $0.hasPrefix("bankAccount") }) { showBank = true }
        if keys.contains("comments") { showComments = true }
        if keys.contains("documents.cnpj") { docKind = .cnpj } else if keys.contains("documents.cpf") { docKind = .cpf }
    }

    private func save() async {
        validateLocally()
        guard localErrors.isEmpty else {
            revealErrors()
            toasts.error("Revise os campos indicados")
            return
        }
        let svc = service
        let body = input
        var saved: Contact?
        let ok = await runner.run { key in
            if let id = contactId {
                _ = try await svc.update(id, body)
                saved = try await svc.get(id)
            } else {
                saved = try await svc.create(body, idempotencyKey: key)
            }
        }
        if ok, let saved {
            original = input
            toasts.success(contactId == nil ? "Contato salvo." : "Contato atualizado.")
            onSaved(saved)
            dismiss()
        } else if let error = runner.error {
            revealErrors()
            toasts.error(error.fieldMessages.isEmpty ? error.userMessage : APIError.validationMessage)
        }
    }
}
