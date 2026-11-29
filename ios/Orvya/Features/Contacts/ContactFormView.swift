import OrvyaKit
import SwiftUI

/// Formulário de contato PF/PJ (`ContactFormPage` do web), em folha, no padrão do Astrea: o nome em destaque, Tipo e
/// Perfil lado a lado e as seções com o ícone azul separadas por divisórias grossas (identificação, telefones, e-mails,
/// sites, endereços com CEP pelo ViaCEP, dados complementares, outros documentos, conta bancária, comentários e "não usar
/// IA"). Fecha pelo X à esquerda e salva pelo botão azul fixo embaixo.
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

    /// Seções do formulário, na ordem da tela (o erro abre a seção recolhida e a rolagem vai até a primeira com erro).
    private enum FormSection: Int {
        case header, identification, contactPerson, phones, emails, websites, addresses, complementary, otherDocuments, bank, comments, ai
    }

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
    @State private var showAddresses = false
    @State private var showComplementary = false
    @State private var showOtherDocs = false
    @State private var showBank = false
    @State private var showComments = false
    /// Seção com o primeiro erro depois de "Salvar", para a rolagem ir até ela.
    @State private var scrollTarget: FormSection?
    /// Largura do seletor de UF ao lado da cidade (acompanha o Dynamic Type).
    @ScaledMetric(relativeTo: .body) private var stateFieldWidth: CGFloat = 112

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
                // Fechar só com o ícone, como nas folhas do Astrea; o "Salvar" fica fixo embaixo.
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Fechar") { if dirty { showDiscard = true } else { dismiss() } }
                        .disabled(runner.isRunning)
                        .accessibilityIdentifier("contacts.cancelar")
                }.orvyaHeaderTint() }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // Carregando ou com erro de carga, o "Salvar" (desabilitado) não aparece.
                if !loading && loadError == nil { saveBar }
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

    /// "Salvar" azul em largura total, fixo embaixo, com o indicador enquanto salva.
    private var saveBar: some View {
        Button {
            Task { await save() }
        } label: {
            HStack(spacing: 8) {
                if runner.isRunning { ProgressView() }
                Text(runner.isRunning ? "Salvando…" : "Salvar")
            }
        }
        .buttonStyle(.orvyaPrimary)
        .disabled(runner.isRunning || loading || loadError != nil || session.contactsReadOnly)
        .accessibilityIdentifier("contacts.salvar")
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orvyaCanvas, ignoresSafeAreaEdges: .bottom)
    }

    // MARK: Formulário

    private var form: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        if hasErrors {
                            BannerView(text: "Revise os campos indicados", tone: .danger, systemImage: "exclamationmark.triangle")
                                .padding(.top, 12)
                        }
                        header
                    }
                    .id(FormSection.header)
                    sectionDivider
                    identification
                        .id(FormSection.identification)
                    if !isPerson {
                        sectionDivider
                        contactPerson
                            .id(FormSection.contactPerson)
                    }
                    sectionDivider
                    phones
                        .id(FormSection.phones)
                    sectionDivider
                    emails
                        .id(FormSection.emails)
                    sectionDivider
                    websites
                        .id(FormSection.websites)
                    sectionDivider
                    collapsible("Endereços", systemImage: "mappin.and.ellipse", isExpanded: $showAddresses) { addresses }
                        .id(FormSection.addresses)
                    if isPerson {
                        sectionDivider
                        collapsible("Dados complementares", systemImage: "person.crop.rectangle", isExpanded: $showComplementary) { complementary }
                            .id(FormSection.complementary)
                        sectionDivider
                        collapsible("Outros documentos", systemImage: "doc.text", isExpanded: $showOtherDocs) { otherDocuments }
                            .id(FormSection.otherDocuments)
                    }
                    sectionDivider
                    collapsible("Conta bancária", systemImage: "building.columns", isExpanded: $showBank) { bankAccount }
                        .id(FormSection.bank)
                    sectionDivider
                    collapsible("Comentários", systemImage: "text.bubble", isExpanded: $showComments) { comments }
                        .id(FormSection.comments)
                    if session.me?.flag("aiAnalysisSetup") == true {
                        sectionDivider
                        aiSection
                            .id(FormSection.ai)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .onChange(of: scrollTarget) { _, target in
                // Depois de "Salvar" com erro: leva à primeira seção com campo inválido (já aberta).
                guard let target else { return }
                scrollTarget = nil
                withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(target, anchor: .top) }
            }
        }
    }

    /// Divisória grossa entre as seções.
    private var sectionDivider: some View {
        OrvyaDivider(thickness: 6)
    }

    /// O nome em destaque e, lado a lado, Tipo (pessoa física ou jurídica) e Perfil (contato ou cliente).
    private var header: some View {
        VStack(alignment: .leading, spacing: 24) {
            // Uma linha só, como o campo do web: a quebra de linha do teclado não entra no nome.
            TitleField(label: isPerson ? "Nome" : "Empresa",
                       placeholder: isPerson ? "Digite o nome do contato" : "Digite o nome da empresa",
                       text: Binding(get: { input.name }, set: { input.name = $0.components(separatedBy: .newlines).joined() }),
                       error: err("name"))
                .textInputAutocapitalization(.words)
                .textContentType(isPerson ? UITextContentType.name : UITextContentType.organizationName)
                .accessibilityIdentifier("contacts.form.name")
            HStack(alignment: .top, spacing: 12) {
                ContactMenuPicker(title: "Tipo", selection: $input.kind, valueText: isPerson ? "Pessoa física" : "Pessoa jurídica",
                                  identifier: "contacts.form.kind") {
                    Text("Pessoa física").tag("PERSON")
                    Text("Pessoa jurídica").tag("COMPANY")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ContactMenuPicker(title: "Perfil", selection: $input.isClient, valueText: input.isClient ? "Cliente" : "Contato",
                                  identifier: "contacts.form.profile") {
                    Text("Contato").tag(false)
                    Text("Cliente").tag(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 28)
    }

    /// Apelido ou nome fantasia, documento e, na pessoa física, RG, nascimento e dados pessoais; na jurídica, inscrição
    /// estadual, atividade, código, origem e Simples Nacional.
    private var identification: some View {
        VStack(alignment: .leading, spacing: 20) {
            ContactSectionHeader(title: "Identificação", systemImage: "person.text.rectangle")
            ContactOptionalField(title: isPerson ? "Apelido" : "Nome fantasia", text: $input.nickname, capitalization: .words,
                                 identifier: "contacts.form.nickname")
            if isPerson {
                FieldBlock(label: "Documento") {
                    SegmentedChoice(options: [ChoiceOption(value: DocKind.cpf, title: "CPF"), ChoiceOption(value: DocKind.cnpj, title: "CNPJ")],
                                    selection: $docKind)
                }
            }
            if docKind == .cpf && isPerson {
                ContactOptionalField(title: "CPF", text: $input.documents.cpf, prompt: "000.000.000-00", error: err("documents.cpf"),
                                     mask: ContactsMasks.cpf, keyboard: .numberPad, identifier: "contacts.form.cpf")
            } else {
                ContactOptionalField(title: "CNPJ", text: $input.documents.cnpj, prompt: "00.000.000/0000-00", error: err("documents.cnpj"),
                                     mask: ContactsMasks.cnpj, keyboard: .numberPad, identifier: "contacts.form.cnpj")
            }
            if isPerson {
                HStack(alignment: .top, spacing: 12) {
                    ContactOptionalField(title: "RG", text: doc(\.rg, \.number, empty: ContactDocuments.RG()))
                    ContactOptionalField(title: "Órgão emissor", text: doc(\.rg, \.issuer, empty: ContactDocuments.RG()), prompt: "Ex.: SSP/SP",
                                         capitalization: .characters)
                }
                ContactDateField(title: "Emissão do RG", date: doc(\.rg, \.issuedAt, empty: ContactDocuments.RG()).contactsLocalDate)
                ContactDateField(title: "Nascimento", date: $input.birthDate, error: err("birthDate"))
                optionalPicker("Tratamento", selection: $input.treatment, options: ContactLabels.treatments)
                optionalPicker("Gênero", selection: $input.gender, options: ContactLabels.genders)
                optionalPicker("Estado civil", selection: $input.maritalStatus, options: ContactLabels.maritalStatuses)
            } else {
                ContactOptionalField(title: "Inscrição estadual", text: $input.documents.stateRegistration, prompt: "Ou ISENTO",
                                     capitalization: .characters)
                ContactOptionalField(title: "Atividade econômica", text: $input.economicActivity, prompt: "Código CNAE")
                ContactOptionalField(title: "Código", text: $input.code, prompt: "Código interno")
                ContactOptionalField(title: "Origem", text: $input.origin, prompt: "Ex.: indicação, site")
                Toggle("Optante pelo Simples Nacional", isOn: $input.simplesNacional)
            }
        }
        .padding(.vertical, 24)
    }

    /// Pessoa de contato da empresa (só na pessoa jurídica).
    private var contactPerson: some View {
        VStack(alignment: .leading, spacing: 20) {
            ContactSectionHeader(title: "Contato", systemImage: "person.crop.circle")
            ContactOptionalField(title: "Pessoa de contato", text: $input.contactPerson, capitalization: .words)
            ContactOptionalField(title: "Cargo", text: $input.contactRole)
        }
        .padding(.vertical, 24)
    }

    private var phones: some View {
        VStack(alignment: .leading, spacing: 20) {
            ContactSectionHeader(title: "Telefones", systemImage: "phone") {
                addButton("Adicionar telefone", identifier: "contacts.form.addPhone", enabled: input.phones.count < 20) {
                    input.phones.append(ContactPhone())
                }
            }
            ForEach(Array(input.phones.indices), id: \.self) { i in
                if i > 0 { OrvyaDivider() }
                phoneItem(i)
            }
        }
        .padding(.vertical, 24)
    }

    /// Um telefone: tipo (com o remover ao lado), número com máscara e operadora.
    private func phoneItem(_ i: Int) -> some View {
        let phoneType = phoneBinding(i, \.type, fallback: "MOBILE_BUSINESS")
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom, spacing: 8) {
                ContactMenuPicker(title: "Tipo", selection: phoneType, valueText: ContactLabels.label(ContactLabels.phoneTypes, phoneType.wrappedValue)) {
                    ForEach(ContactsOption.list(ContactLabels.phoneTypes)) { Text($0.label).tag(Optional($0.value)) }
                }
                removeButton("Remover telefone") { if i < input.phones.count { input.phones.remove(at: i) } }
                    .padding(.bottom, 4)
            }
            ContactPlainField(title: "Número",
                              text: Binding(get: { i < input.phones.count ? input.phones[i].number : "" },
                                            set: { v in if i < input.phones.count { input.phones[i].number = ContactsMasks.phone(v) } }),
                              prompt: "(00) 00000-0000", required: true, error: err("phones.\(i).number"),
                              keyboard: .phonePad, contentType: .telephoneNumber, identifier: "contacts.form.phone.\(i)")
            ContactPlainField(title: "Operadora",
                              text: Binding(get: { i < input.phones.count ? (input.phones[i].carrier ?? "") : "" },
                                            set: { v in if i < input.phones.count { input.phones[i].carrier = v.isEmpty ? nil : v } }))
        }
    }

    private var emails: some View {
        VStack(alignment: .leading, spacing: 20) {
            ContactSectionHeader(title: "E-mails", systemImage: "envelope") {
                addButton("Adicionar e-mail", identifier: "contacts.form.addEmail", enabled: input.emails.count < 20) {
                    input.emails.append(ContactEmail())
                }
            }
            ForEach(Array(input.emails.indices), id: \.self) { i in
                if i > 0 { OrvyaDivider() }
                emailItem(i)
            }
        }
        .padding(.vertical, 24)
    }

    /// Um e-mail: tipo (com o remover ao lado) e endereço.
    private func emailItem(_ i: Int) -> some View {
        let emailType = Binding<String>(get: { i < input.emails.count ? (input.emails[i].type ?? "BUSINESS") : "BUSINESS" },
                                        set: { v in if i < input.emails.count { input.emails[i].type = v } })
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom, spacing: 8) {
                ContactMenuPicker(title: "Tipo", selection: emailType, valueText: ContactLabels.label(ContactLabels.emailTypes, emailType.wrappedValue)) {
                    ForEach(ContactsOption.list(ContactLabels.emailTypes)) { Text($0.label).tag($0.value) }
                }
                removeButton("Remover e-mail") { if i < input.emails.count { input.emails.remove(at: i) } }
                    .padding(.bottom, 4)
            }
            ContactPlainField(title: "E-mail",
                              text: Binding(get: { i < input.emails.count ? input.emails[i].address : "" },
                                            set: { v in if i < input.emails.count { input.emails[i].address = v } }),
                              prompt: "email@exemplo.com.br", required: true, error: err("emails.\(i).address"),
                              keyboard: .emailAddress, capitalization: .never, contentType: .emailAddress, autocorrection: false,
                              identifier: "contacts.form.email.\(i)")
        }
    }

    private var websites: some View {
        VStack(alignment: .leading, spacing: 20) {
            ContactSectionHeader(title: "Sites", systemImage: "globe") {
                addButton("Adicionar site", identifier: "contacts.form.addWebsite", enabled: input.websites.count < 10) {
                    input.websites.append(ContactWebsite())
                }
            }
            ForEach(Array(input.websites.indices), id: \.self) { i in
                websiteItem(i)
            }
        }
        .padding(.vertical, 24)
    }

    /// Um site, com o remover ao lado do campo.
    private func websiteItem(_ i: Int) -> some View {
        FieldBlock(label: "Site", required: true, error: err("websites.\(i).url")) {
            HStack(spacing: 8) {
                TextField("Site", text: Binding(get: { i < input.websites.count ? input.websites[i].url : "" },
                                                set: { v in if i < input.websites.count { input.websites[i].url = v } }),
                          prompt: Text("www.exemplo.com.br"))
                    .font(.orvya(.body))
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .orvyaFieldBackground(error: err("websites.\(i).url") != nil)
                removeButton("Remover site") { if i < input.websites.count { input.websites.remove(at: i) } }
            }
        }
    }

    /// Endereços (na seção recolhível), cada um com o CEP que preenche o resto pelo ViaCEP.
    @ViewBuilder
    private var addresses: some View {
        ForEach(Array(input.addresses.indices), id: \.self) { i in
            if i > 0 { OrvyaDivider() }
            addressBlock(i)
        }
        Button {
            input.addresses.append(ContactAddress())
        } label: {
            Label("Adicionar endereço", systemImage: "plus")
        }
        .buttonStyle(.orvyaSecondary)
        .disabled(input.addresses.count >= 10)
        .opacity(input.addresses.count >= 10 ? 0.5 : 1)
        .accessibilityIdentifier("contacts.form.addAddress")
    }

    /// Um endereço: tipo, CEP, rua, número e complemento, bairro, cidade e UF, país e o remover.
    private func addressBlock(_ i: Int) -> some View {
        let addressType = addressBinding(i, \.type, fallback: "BUSINESS")
        let state = Binding<String>(get: { i < input.addresses.count ? input.addresses[i].state : "" },
                                    set: { v in if i < input.addresses.count { input.addresses[i].state = v } })
        let heading = input.addresses.count > 1 ? "Endereço \(i + 1)" : "Endereço"
        return VStack(alignment: .leading, spacing: 16) {
            Text(heading)
                .font(.orvya(.body, weight: .semibold))
                .foregroundStyle(Color.orvyaInk)
                .accessibilityAddTraits(.isHeader)
            ContactMenuPicker(title: "Tipo", selection: addressType, valueText: ContactLabels.label(ContactLabels.emailTypes, addressType.wrappedValue)) {
                ForEach(ContactsOption.list(ContactLabels.emailTypes)) { Text($0.label).tag(Optional($0.value)) }
            }
            ContactPlainField(title: "CEP", text: cepBinding(i), prompt: "00000-000", required: true, error: err("addresses.\(i).zipCode"),
                              keyboard: .numberPad, contentType: .postalCode, identifier: "contacts.form.cep.\(i)")
            addressField(i, "Rua", \.street, "street")
            HStack(alignment: .top, spacing: 12) {
                addressField(i, "Número", \.number, "number")
                ContactPlainField(title: "Complemento",
                                  text: Binding(get: { i < input.addresses.count ? (input.addresses[i].complement ?? "") : "" },
                                                set: { v in if i < input.addresses.count { input.addresses[i].complement = v.isEmpty ? nil : v } }))
            }
            addressField(i, "Bairro", \.district, "district")
            HStack(alignment: .top, spacing: 12) {
                addressField(i, "Cidade", \.city, "city")
                ContactMenuPicker(title: "Estado", selection: state, valueText: state.wrappedValue.isEmpty ? nil : state.wrappedValue,
                                  placeholder: "UF", required: true, error: err("addresses.\(i).state")) {
                    Text("UF").tag("")
                    ForEach(ContactLabels.ufs, id: \.self) { Text($0).tag($0) }
                }
                .frame(width: stateFieldWidth)
            }
            addressField(i, "País", \.country, "country")
            Button(role: .destructive) {
                if i < input.addresses.count { input.addresses.remove(at: i) }
            } label: {
                Label("Remover endereço", systemImage: OrvyaIcon.delete)
                    .font(.orvya(.body))
                    .foregroundStyle(Color.statusDanger)
            }
            .buttonStyle(.borderless)
        }
    }

    @ViewBuilder
    private var complementary: some View {
        ContactOptionalField(title: "Nome do pai", text: $input.fatherName, capitalization: .words)
        ContactOptionalField(title: "Nome da mãe", text: $input.motherName, capitalization: .words)
        ContactOptionalField(title: "Nacionalidade", text: $input.nationality, prompt: "Ex.: brasileira")
        ContactOptionalField(title: "Naturalidade (cidade)", text: $input.birthplaceCity, capitalization: .words)
        ContactOptionalField(title: "Naturalidade (país)", text: $input.birthplaceCountry, capitalization: .words)
        ContactOptionalField(title: "Origem", text: $input.origin, prompt: "Ex.: indicação, site")
        ContactOptionalField(title: "Empresa", text: $input.company)
        ContactOptionalField(title: "Profissão", text: $input.profession)
        ContactOptionalField(title: "Atividade econômica", text: $input.economicActivity, prompt: "Código CNAE")
        ContactOptionalField(title: "Código", text: $input.code, prompt: "Código interno")
        Toggle("Falecido", isOn: $input.isDeceased)
        if input.isDeceased {
            ContactDateField(title: "Data do óbito", date: $input.deathDate, error: err("deathDate"))
        }
    }

    @ViewBuilder
    private var otherDocuments: some View {
        docTitle("CTPS")
        ContactOptionalField(title: "Número da CTPS", text: doc(\.ctps, \.number, empty: ContactDocuments.CTPS()))
        ContactOptionalField(title: "Série", text: doc(\.ctps, \.series, empty: ContactDocuments.CTPS()))
        ContactDateField(title: "Emissão da CTPS", date: doc(\.ctps, \.issuedAt, empty: ContactDocuments.CTPS()).contactsLocalDate)
        ContactMenuPicker(title: "UF da CTPS", selection: doc(\.ctps, \.uf, empty: ContactDocuments.CTPS()), valueText: input.documents.ctps?.uf,
                          placeholder: "UF") {
            Text("UF").tag(String?.none)
            ForEach(ContactLabels.ufs, id: \.self) { Text($0).tag(Optional($0)) }
        }
        docTitle("Título de eleitor")
        ContactOptionalField(title: "Número do título", text: doc(\.voter, \.number, empty: ContactDocuments.Voter()), keyboard: .numberPad)
        ContactOptionalField(title: "Zona", text: doc(\.voter, \.zone, empty: ContactDocuments.Voter()), keyboard: .numberPad)
        ContactOptionalField(title: "Seção", text: doc(\.voter, \.section, empty: ContactDocuments.Voter()), keyboard: .numberPad)
        ContactOptionalField(title: "PIS", text: $input.documents.pis, keyboard: .numbersAndPunctuation)
        docTitle("CNH")
        ContactOptionalField(title: "Número da CNH", text: doc(\.cnh, \.number, empty: ContactDocuments.CNH()), keyboard: .numberPad)
        ContactOptionalField(title: "Categoria", text: doc(\.cnh, \.category, empty: ContactDocuments.CNH()), prompt: "Ex.: AB", capitalization: .characters)
        ContactDateField(title: "Vencimento da CNH", date: doc(\.cnh, \.expiresAt, empty: ContactDocuments.CNH()).contactsLocalDate)
        docTitle("Certidão de reservista")
        ContactOptionalField(title: "Número da certidão", text: doc(\.reservist, \.number, empty: ContactDocuments.Reservist()))
        ContactOptionalField(title: "Espécie", text: doc(\.reservist, \.kind, empty: ContactDocuments.Reservist()))
        ContactOptionalField(title: "Categoria da certidão", text: doc(\.reservist, \.category, empty: ContactDocuments.Reservist()))
        docTitle("Passaporte")
        ContactOptionalField(title: "Número do passaporte", text: doc(\.passport, \.number, empty: ContactDocuments.Passport()), capitalization: .characters)
        ContactOptionalField(title: "Tipo", text: doc(\.passport, \.type, empty: ContactDocuments.Passport()))
        ContactOptionalField(title: "País emissor", text: doc(\.passport, \.issuer, empty: ContactDocuments.Passport()))
        ContactOptionalField(title: "Autoridade", text: doc(\.passport, \.authority, empty: ContactDocuments.Passport()))
        ContactDateField(title: "Vencimento do passaporte", date: doc(\.passport, \.expiresAt, empty: ContactDocuments.Passport()).contactsLocalDate)
    }

    @ViewBuilder
    private var bankAccount: some View {
        ContactMenuPicker(title: "Tipo de conta", selection: $input.bankAccount.type, valueText: input.bankAccount.typeLabel,
                          placeholder: "Não informado") {
            Text("Não informado").tag(String?.none)
            Text("Conta corrente").tag(Optional("CHECKING"))
            Text("Conta poupança").tag(Optional("SAVINGS"))
        }
        ContactOptionalField(title: "Banco", text: $input.bankAccount.bank, prompt: "Código ou nome")
        HStack(alignment: .top, spacing: 12) {
            ContactOptionalField(title: "Agência", text: $input.bankAccount.agency, keyboard: .numbersAndPunctuation)
            ContactOptionalField(title: "Conta", text: $input.bankAccount.account, prompt: "Com dígito", keyboard: .numbersAndPunctuation)
        }
        ContactOptionalField(title: "Chave PIX", text: $input.bankAccount.pix, capitalization: .never)
    }

    @ViewBuilder
    private var comments: some View {
        TextField("Comentários", text: Binding(get: { input.comments ?? "" }, set: { input.comments = $0 }), axis: .vertical)
            .lineLimit(3...10)
            .font(.orvya(.body))
            .padding(.vertical, 14)
            .orvyaFieldBackground(error: err("comments") != nil)
            .accessibilityIdentifier("contacts.form.comments")
        FieldErrorText(message: err("comments"))
    }

    /// "Não usar IA" (quando o escritório tem a análise com IA configurada).
    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            ContactSectionHeader(title: "Análise com IA", systemImage: "sparkles")
            Toggle("O cliente pediu para não usar IA nos dados dele", isOn: Binding(get: { input.aiOptOut ?? false }, set: { input.aiOptOut = $0 }))
            Text("Marcado, a análise com IA fica desligada nos processos, publicações, andamentos e documentos deste cliente.")
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
        }
        .padding(.vertical, 24)
    }

    // MARK: Apoio

    /// Seção recolhível do Astrea: o cabeçalho com o chevron azul abre e fecha o conteúdo.
    private func collapsible<Content: View>(_ title: String, systemImage: String, isExpanded: Binding<Bool>,
                                            @ViewBuilder content: () -> Content) -> some View {
        let inner = content()
        return VStack(alignment: .leading, spacing: 20) {
            ContactCollapsibleHeader(title: title, systemImage: systemImage, isExpanded: isExpanded)
            if isExpanded.wrappedValue {
                inner
            }
        }
        .padding(.vertical, 24)
    }

    /// Subtítulo dos blocos de "Outros documentos".
    private func docTitle(_ text: String) -> some View {
        Text(text)
            .font(.orvya(.body, weight: .semibold))
            .foregroundStyle(Color.orvyaInk)
            .padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func optionalPicker(_ title: String, selection: Binding<String?>, options: [(String, String)]) -> some View {
        ContactMenuPicker(title: title, selection: selection, valueText: ContactLabels.label(options, selection.wrappedValue)) {
            Text("Selecione").tag(String?.none)
            ForEach(ContactsOption.list(options)) { Text($0.label).tag(Optional($0.value)) }
        }
    }

    /// "+" azul do cabeçalho das seções com itens (telefones, e-mails e sites).
    private func addButton(_ label: String, identifier: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.orvya(.title2))
                .foregroundStyle(enabled ? Color.brandPrimary : Color.orvyaIcon.opacity(0.4))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDimStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func removeButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            Image(systemName: "minus.circle.fill")
                .font(.orvya(.title3))
                .foregroundStyle(Color.statusDanger)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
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
        ContactPlainField(title: title,
                          text: Binding(get: { i < input.addresses.count ? input.addresses[i][keyPath: field] : "" },
                                        set: { v in if i < input.addresses.count { input.addresses[i][keyPath: field] = v } }),
                          required: true, error: err("addresses.\(i).\(path)"), identifier: "contacts.form.\(path).\(i)")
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
            showAddresses = !c.addresses.isEmpty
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

    /// Seção da tela em que fica o campo do erro (`path` do servidor, ex. `addresses.0.city` ou `documents.ctps.number`).
    private func section(for path: String) -> FormSection {
        let parts = path.split(separator: ".").map(String.init)
        switch parts.first ?? "" {
        case "name", "kind", "isClient": return .header
        case "nickname", "birthDate", "treatment", "gender", "maritalStatus", "simplesNacional": return .identification
        case "contactPerson", "contactRole": return isPerson ? .identification : .contactPerson
        case "phones": return .phones
        case "emails": return .emails
        case "websites": return .websites
        case "addresses": return .addresses
        // Na pessoa física ficam em "Dados complementares"; na jurídica, os que aparecem ficam na identificação.
        case "origin", "economicActivity", "code", "fatherName", "motherName", "nationality", "birthplaceCity", "birthplaceCountry",
             "company", "profession", "isDeceased", "deathDate":
            return isPerson ? .complementary : .identification
        case "documents":
            let block = parts.count > 1 ? parts[1] : ""
            return !isPerson || ["cpf", "cnpj", "rg", "stateRegistration"].contains(block) ? .identification : .otherDocuments
        case "bankAccount": return .bank
        case "comments": return .comments
        case "aiOptOut": return .ai
        default: return .header
        }
    }

    /// Abre as seções recolhidas que têm campo inválido e leva a rolagem até a primeira delas.
    private func revealErrors() {
        let keys = Array(localErrors.keys) + Array((runner.error?.fieldMessages ?? [:]).keys)
        let sections = Set(keys.map { section(for: $0) })
        if sections.contains(.addresses) { showAddresses = true }
        if sections.contains(.complementary) { showComplementary = true }
        if sections.contains(.otherDocuments) { showOtherDocs = true }
        if sections.contains(.bank) { showBank = true }
        if sections.contains(.comments) { showComments = true }
        if keys.contains("documents.cnpj") { docKind = .cnpj } else if keys.contains("documents.cpf") { docKind = .cpf }
        scrollTarget = sections.min { $0.rawValue < $1.rawValue }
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

// MARK: - Componentes do formulário

/// Cabeçalho de seção no padrão do Astrea: ícone azul, título em seminegrito e, à direita, o "+" azul das seções com
/// itens ou o chevron das recolhíveis.
private struct ContactSectionHeader<Trailing: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.orvya(.title3))
                .foregroundStyle(Color.brandPrimary)
                .frame(minWidth: 28)
                .accessibilityHidden(true)
            Text(title)
                .font(.orvya(.title3, weight: .semibold))
                .foregroundStyle(Color.orvyaInk)
                .multilineTextAlignment(.leading)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing()
        }
        .frame(minHeight: 44)
    }
}

extension ContactSectionHeader where Trailing == EmptyView {
    init(title: String, systemImage: String) {
        self.init(title: title, systemImage: systemImage) { EmptyView() }
    }
}

/// Cabeçalho das seções recolhíveis (Endereços, Dados complementares...): tocar nele abre ou fecha a seção.
private struct ContactCollapsibleHeader: View {
    let title: String
    let systemImage: String
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
        } label: {
            ContactSectionHeader(title: title, systemImage: systemImage) {
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.orvya(.body, weight: .semibold))
                    .foregroundStyle(Color.brandPrimary)
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDimStyle())
        .accessibilityValue(isExpanded ? "Expandida" : "Recolhida")
    }
}

/// Seletor rotulado no padrão do Astrea: o valor no campo preenchido, com o triângulo, abre o menu com as opções.
private struct ContactMenuPicker<Value: Hashable, Options: View>: View {
    let title: String
    @Binding var selection: Value
    let valueText: String?
    var placeholder = "Selecione"
    var required = false
    var error: String?
    var identifier: String?
    @ViewBuilder var options: () -> Options

    var body: some View {
        FieldBlock(label: title, required: required, error: error) {
            Menu {
                Picker(title, selection: $selection) {
                    options()
                }
            } label: {
                FilledValueLabel(text: valueText, placeholder: placeholder)
                    .overlay {
                        if error != nil {
                            RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous)
                                .strokeBorder(Color.statusDanger, lineWidth: 1)
                        }
                    }
            }
            .accessibilityLabel(title)
            .accessibilityValue(valueText ?? placeholder)
            .accessibilityIdentifier(identifier ?? title)
        }
    }
}

/// Campo de texto rotulado e preenchido: o rótulo em cima, o fundo cinza névoa e o erro do campo embaixo.
private struct ContactPlainField: View {
    let title: String
    @Binding var text: String
    var prompt: String?
    var required = false
    var error: String?
    var keyboard: UIKeyboardType = .default
    var capitalization: TextInputAutocapitalization = .sentences
    var contentType: UITextContentType?
    var autocorrection = true
    var identifier: String?

    var body: some View {
        FieldBlock(label: title, required: required, error: error) {
            TextField(title, text: $text, prompt: prompt.map { Text($0) })
                .font(.orvya(.body))
                .keyboardType(keyboard)
                .textContentType(contentType)
                .textInputAutocapitalization(capitalization)
                .autocorrectionDisabled(!autocorrection)
                .orvyaFieldBackground(error: error != nil)
                .accessibilityIdentifier(identifier ?? title)
        }
    }
}

/// Campo de texto opcional (`String?`): vazio vira `nil`, com a máscara de dígitos quando houver.
private struct ContactOptionalField: View {
    let title: String
    @Binding var text: String?
    var prompt: String?
    var error: String?
    var mask: ((String) -> String)?
    var keyboard: UIKeyboardType = .default
    var capitalization: TextInputAutocapitalization = .sentences
    var contentType: UITextContentType?
    var identifier: String?

    var body: some View {
        ContactPlainField(title: title, text: Binding(get: { text ?? "" }, set: { value in
            let masked = mask?(value) ?? value
            text = masked.isEmpty ? nil : masked
        }), prompt: prompt, error: error, keyboard: keyboard, capitalization: capitalization, contentType: contentType, identifier: identifier)
    }
}

/// Data civil opcional no campo preenchido: "Adicionar" quando vazia; o seletor e o limpar quando preenchida.
private struct ContactDateField: View {
    let title: String
    @Binding var date: LocalDate?
    var error: String?

    var body: some View {
        FieldBlock(label: title, error: error) {
            if let current = date {
                HStack(spacing: 8) {
                    DatePicker(title, selection: Binding(get: { current.localDate }, set: { date = LocalDate($0) }), displayedComponents: .date)
                        .labelsHidden()
                        .environment(\.locale, BR.locale)
                    Spacer(minLength: 0)
                    Button {
                        date = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.orvyaIcon)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Limpar \(title.lowercased())")
                }
                .padding(.trailing, -10)
                .orvyaFieldBackground(error: error != nil)
            } else {
                Button {
                    date = LocalDate.today
                } label: {
                    FilledValueLabel(text: nil, placeholder: "Adicionar", systemImage: "calendar", showsDisclosure: false)
                        .overlay {
                            if error != nil {
                                RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous)
                                    .strokeBorder(Color.statusDanger, lineWidth: 1)
                            }
                        }
                }
                .buttonStyle(PressDimStyle())
                .accessibilityLabel(title)
                .accessibilityValue("Adicionar")
            }
        }
    }
}
