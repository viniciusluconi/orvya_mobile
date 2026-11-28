import Foundation

// Modelos do módulo Contatos (`backend/app/Modules/Contacts`, `frontend/apps/web/src/modules/contacts/types.ts`).

// MARK: - Decodificação tolerante (compartilhada pelos modelos de contatos, atendimentos e documentos)

extension KeyedDecodingContainer {
    /// Valor opcional que não derruba o registro inteiro quando chega em outro formato.
    func cgLenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }

    /// Lista que pode vir ausente, nula ou em formato inesperado (vira vazia).
    func cgList<T: Decodable>(_ type: T.Type, _ key: Key) -> [T] {
        ((try? decodeIfPresent([T].self, forKey: key)) ?? nil) ?? []
    }

    /// Valor decimal da API: string ("123.45") ou número; devolvido sempre como string decimal.
    func cgDecimal(_ key: Key) -> String? {
        if let s = (try? decodeIfPresent(String.self, forKey: key)) ?? nil { return s }
        if let d = (try? decodeIfPresent(Double.self, forKey: key)) ?? nil { return BR.decimalString(Decimal(d)) }
        return nil
    }

    func cgBool(_ key: Key, default value: Bool = false) -> Bool {
        if let b = (try? decodeIfPresent(Bool.self, forKey: key)) ?? nil { return b }
        if let i = (try? decodeIfPresent(Int.self, forKey: key)) ?? nil { return i != 0 }
        return value
    }

    /// Data civil que chega como "YYYY-MM-DD" ou como instante "YYYY-MM-DDT00:00:00.000Z".
    func cgLocalDate(_ key: Key) -> LocalDate? {
        guard let s = (try? decodeIfPresent(String.self, forKey: key)) ?? nil else { return nil }
        return LocalDate(iso: s)
    }

    /// Inteiro que pode vir como número ou string (BigInt do Postgres).
    func cgInt(_ key: Key) -> Int? {
        if let i = (try? decodeIfPresent(Int.self, forKey: key)) ?? nil { return i }
        if let s = (try? decodeIfPresent(String.self, forKey: key)) ?? nil { return Int(s) }
        if let d = (try? decodeIfPresent(Double.self, forKey: key)) ?? nil { return Int(d) }
        return nil
    }
}

extension KeyedEncodingContainer {
    /// Codifica `nil` como `null` (o esquema do backend lê todas as chaves do contato).
    mutating func cgEncodeOrNull<T: Encodable>(_ value: T?, _ key: Key) throws {
        if let value { try encode(value, forKey: key) } else { try encodeNil(forKey: key) }
    }
}

// MARK: - Rótulos (packages/shared/src/schemas/contacts.ts)

public enum ContactLabels {
    public static let phoneTypes: [(String, String)] = [
        ("MOBILE_BUSINESS", "Celular comercial"), ("PHONE_BUSINESS", "Telefone comercial"), ("FAX", "Fax"),
        ("MOBILE_PERSONAL", "Celular pessoal"), ("PHONE_PERSONAL", "Telefone pessoal"), ("WHATSAPP", "WhatsApp"), ("OTHER", "Outro"),
    ]
    /// Tipos de e-mail e de endereço (`CONTACT_EMAIL_TYPE_LABEL` = `CONTACT_ADDRESS_TYPE_LABEL`).
    public static let emailTypes: [(String, String)] = [("BUSINESS", "Comercial"), ("PERSONAL", "Pessoal")]
    public static let treatments: [(String, String)] = [
        ("SR", "Sr."), ("SRA", "Sra."), ("DR", "Dr."), ("DRA", "Dra."), ("EXMO", "Exmo."), ("EXMA", "Exma."), ("MM", "MM."),
    ]
    public static let maritalStatuses: [(String, String)] = [
        ("SINGLE", "Solteiro(a)"), ("MARRIED", "Casado(a)"), ("STABLE_UNION", "União estável"),
        ("DIVORCED", "Divorciado(a)"), ("SEPARATED", "Separado(a)"), ("WIDOWED", "Viúvo(a)"),
    ]
    public static let genders: [(String, String)] = [("F", "Feminino"), ("M", "Masculino"), ("O", "Outro / prefiro não informar")]
    public static let notificationTypes: [(String, String)] = [
        ("MOVEMENTS", "Andamentos dos processos"), ("HEARINGS", "Audiências agendadas"), ("BILLS", "Faturas emitidas"),
    ]
    public static let ufs = ["AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI",
                             "RJ", "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO"]
    /// Campos da mesclagem (`CONTACT_MERGE_FIELDS`).
    public static let mergeFields: [(String, String)] = [
        ("name", "Nome"), ("nickname", "Apelido"), ("kind", "Tipo de pessoa"), ("isClient", "Perfil"), ("birthDate", "Nascimento"),
        ("maritalStatus", "Estado civil"), ("profession", "Profissão"), ("company", "Empresa"), ("origin", "Origem"), ("code", "Código"),
        ("documents", "Documentação"), ("bankAccount", "Conta bancária"), ("comments", "Comentários"),
    ]
    /// Situações de honorários e despesas (aba Honorários/Despesas do contato).
    public static let billingStatuses: [String: String] = [
        "TO_BILL": "A faturar", "BILLED": "Faturado", "RECEIVED": "Recebido", "CANCELED": "Cancelado",
        "TO_REIMBURSE": "A reembolsar", "REIMBURSED": "Reembolsado",
    ]

    public static func label(_ table: [(String, String)], _ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return table.first { $0.0 == value }?.1 ?? value
    }

    public static func notificationType(_ value: String) -> String { label(notificationTypes, value) ?? value }
}

// MARK: - Partes do contato

public struct ContactPhone: Codable, Sendable, Hashable {
    public var type: String?
    public var number: String
    /// `operator` na API (palavra reservada no Swift).
    public var carrier: String?

    enum CodingKeys: String, CodingKey { case type, number, carrier = "operator" }

    public init(type: String? = "MOBILE_BUSINESS", number: String = "", carrier: String? = nil) {
        self.type = type
        self.number = number
        self.carrier = carrier
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = c.cgLenient(String.self, .type)
        number = c.cgLenient(String.self, .number) ?? ""
        carrier = c.cgLenient(String.self, .carrier)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type ?? "MOBILE_BUSINESS", forKey: .type)
        try c.encode(number, forKey: .number)
        try c.cgEncodeOrNull(carrier?.nilIfBlank, .carrier)
    }

    /// "(11) 98888-7777 · Celular comercial".
    public var label: String {
        let t = ContactLabels.label(ContactLabels.phoneTypes, type)
        return t.map { "\(number) · \($0)" } ?? number
    }
}

public struct ContactEmail: Codable, Sendable, Hashable {
    public var type: String?
    public var address: String

    public init(type: String? = "BUSINESS", address: String = "") {
        self.type = type
        self.address = address
    }

    enum CodingKeys: String, CodingKey { case type, address }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = c.cgLenient(String.self, .type)
        address = c.cgLenient(String.self, .address) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type ?? "BUSINESS", forKey: .type)
        try c.encode(address, forKey: .address)
    }
}

public struct ContactWebsite: Codable, Sendable, Hashable {
    public var url: String
    public init(url: String = "") { self.url = url }

    enum CodingKeys: String, CodingKey { case url }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.cgLenient(String.self, .url) ?? ""
    }

    /// Link abrível (o cadastro aceita "www.exemplo.com.br").
    public var openableURL: URL? {
        let raw = url.trimmingCharacters(in: .whitespaces)
        let full = raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://") ? raw : "https://\(raw)"
        return URL(string: full)
    }
}

public struct ContactAddress: Codable, Sendable, Hashable {
    public var type: String?
    public var zipCode: String
    public var street: String
    public var number: String
    public var district: String
    public var complement: String?
    public var city: String
    public var state: String
    public var country: String

    public init(type: String? = "BUSINESS", zipCode: String = "", street: String = "", number: String = "", district: String = "",
                complement: String? = nil, city: String = "", state: String = "", country: String = "Brasil") {
        self.type = type
        self.zipCode = zipCode
        self.street = street
        self.number = number
        self.district = district
        self.complement = complement
        self.city = city
        self.state = state
        self.country = country
    }

    enum CodingKeys: String, CodingKey { case type, zipCode, street, number, district, complement, city, state, country }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = c.cgLenient(String.self, .type)
        zipCode = c.cgLenient(String.self, .zipCode) ?? ""
        street = c.cgLenient(String.self, .street) ?? ""
        number = c.cgLenient(String.self, .number) ?? ""
        district = c.cgLenient(String.self, .district) ?? ""
        complement = c.cgLenient(String.self, .complement)
        city = c.cgLenient(String.self, .city) ?? ""
        state = c.cgLenient(String.self, .state) ?? ""
        country = c.cgLenient(String.self, .country) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type ?? "BUSINESS", forKey: .type)
        try c.encode(zipCode, forKey: .zipCode)
        try c.encode(street, forKey: .street)
        try c.encode(number, forKey: .number)
        try c.encode(district, forKey: .district)
        try c.cgEncodeOrNull(complement?.nilIfBlank, .complement)
        try c.encode(city, forKey: .city)
        try c.encode(state, forKey: .state)
        try c.encode(country, forKey: .country)
    }

    /// Mesmo texto do `addressLabel` do web.
    public var label: String {
        var first = street
        if !number.isEmpty { first += ", \(number)" }
        if let complement, !complement.isEmpty { first += " - \(complement)" }
        let cityUF = state.isEmpty ? city : "\(city)/\(state)"
        return [first, district, cityUF, zipCode.isEmpty ? "" : "CEP \(zipCode)", country == "Brasil" ? "" : country]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// Documentos da pessoa (`documents` em JSON livre no banco).
public struct ContactDocuments: Codable, Sendable, Hashable {
    public struct RG: Codable, Sendable, Hashable { public var number: String?; public var issuedAt: String?; public var issuer: String?; public init() {} }
    public struct CTPS: Codable, Sendable, Hashable { public var number: String?; public var series: String?; public var issuedAt: String?; public var uf: String?; public init() {} }
    public struct Voter: Codable, Sendable, Hashable { public var number: String?; public var zone: String?; public var section: String?; public init() {} }
    public struct CNH: Codable, Sendable, Hashable { public var number: String?; public var category: String?; public var expiresAt: String?; public init() {} }
    public struct Passport: Codable, Sendable, Hashable {
        public var number: String?; public var type: String?; public var issuer: String?; public var authority: String?; public var expiresAt: String?
        public init() {}
    }
    public struct Reservist: Codable, Sendable, Hashable { public var number: String?; public var kind: String?; public var category: String?; public init() {} }

    public var cpf: String?
    public var cnpj: String?
    public var rg: RG?
    public var ctps: CTPS?
    public var pis: String?
    public var voter: Voter?
    public var cnh: CNH?
    public var passport: Passport?
    public var reservist: Reservist?
    public var stateRegistration: String?

    public init() {}

    enum CodingKeys: String, CodingKey { case cpf, cnpj, rg, ctps, pis, voter, cnh, passport, reservist, stateRegistration }

    public init(from decoder: Decoder) throws {
        // `{}` (ou `[]`, lista vazia do PHP) quando o contato não tem documentos.
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        cpf = c.cgLenient(String.self, .cpf)
        cnpj = c.cgLenient(String.self, .cnpj)
        rg = c.cgLenient(RG.self, .rg)
        ctps = c.cgLenient(CTPS.self, .ctps)
        pis = c.cgLenient(String.self, .pis)
        voter = c.cgLenient(Voter.self, .voter)
        cnh = c.cgLenient(CNH.self, .cnh)
        passport = c.cgLenient(Passport.self, .passport)
        reservist = c.cgLenient(Reservist.self, .reservist)
        stateRegistration = c.cgLenient(String.self, .stateRegistration)
    }

    /// CPF ou CNPJ formatado (`docLabel` do web).
    public var mainDocumentLabel: String {
        if let cpf, !cpf.isEmpty { return BR.document(cpf) }
        if let cnpj, !cnpj.isEmpty { return BR.document(cnpj) }
        return ""
    }
}

public struct ContactBankAccount: Codable, Sendable, Hashable {
    public var type: String?
    public var bank: String?
    public var agency: String?
    public var account: String?
    public var pix: String?

    public init(type: String? = nil, bank: String? = nil, agency: String? = nil, account: String? = nil, pix: String? = nil) {
        self.type = type
        self.bank = bank
        self.agency = agency
        self.account = account
        self.pix = pix
    }

    public var isEmpty: Bool { [type, bank, agency, account, pix].allSatisfy { ($0 ?? "").isEmpty } }

    public var typeLabel: String? {
        switch type {
        case "SAVINGS": "Conta poupança"
        case "CHECKING": "Conta corrente"
        default: nil
        }
    }
}

// MARK: - Contato

/// Contato (item da lista `GET /contacts` ou detalhe `GET /contacts/{id}`; a lista traz só parte dos campos).
public struct Contact: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public var kind: String
    public var isClient: Bool
    public var name: String
    public var nickname: String?
    public var phones: [ContactPhone]
    public var emails: [ContactEmail]
    public var documents: ContactDocuments
    public var createdAt: Date?
    public var notificationsCount: Int?
    public var canEdit: Bool?
    public var canDelete: Bool?
    // Detalhe
    public var code: String?
    public var origin: String?
    public var treatment: String?
    public var birthDate: LocalDate?
    public var deathDate: LocalDate?
    public var isDeceased: Bool
    public var gender: String?
    public var maritalStatus: String?
    public var profession: String?
    public var company: String?
    public var economicActivity: String?
    public var fatherName: String?
    public var motherName: String?
    public var birthplaceCity: String?
    public var birthplaceCountry: String?
    public var nationality: String?
    public var contactPerson: String?
    public var contactRole: String?
    public var simplesNacional: Bool
    public var aiOptOut: Bool?
    public var comments: String?
    public var websites: [ContactWebsite]
    public var addresses: [ContactAddress]
    public var bankAccount: ContactBankAccount?
    public var createdByName: String?
    public var updatedAt: Date?

    public var isPerson: Bool { kind != "COMPANY" }
    public var kindLabel: String { isPerson ? "Pessoa física" : "Pessoa jurídica" }
    public var profileLabel: String { isClient ? "Cliente" : "Contato" }

    enum CodingKeys: String, CodingKey {
        case id, kind, isClient, name, nickname, phones, emails, documents, createdAt, notificationsCount, canEdit, canDelete
        case code, origin, treatment, birthDate, deathDate, isDeceased, gender, maritalStatus, profession, company, economicActivity
        case fatherName, motherName, birthplaceCity, birthplaceCountry, nationality, contactPerson, contactRole, simplesNacional
        case aiOptOut, comments, websites, addresses, bankAccount, createdByName, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = c.cgLenient(String.self, .kind) ?? "PERSON"
        isClient = c.cgBool(.isClient)
        name = c.cgLenient(String.self, .name) ?? ""
        nickname = c.cgLenient(String.self, .nickname)
        phones = c.cgList(ContactPhone.self, .phones)
        emails = c.cgList(ContactEmail.self, .emails)
        documents = c.cgLenient(ContactDocuments.self, .documents) ?? ContactDocuments()
        createdAt = c.cgLenient(Date.self, .createdAt)
        notificationsCount = c.cgInt(.notificationsCount)
        canEdit = c.cgLenient(Bool.self, .canEdit)
        canDelete = c.cgLenient(Bool.self, .canDelete)
        code = c.cgLenient(String.self, .code)
        origin = c.cgLenient(String.self, .origin)
        treatment = c.cgLenient(String.self, .treatment)
        birthDate = c.cgLocalDate(.birthDate)
        deathDate = c.cgLocalDate(.deathDate)
        isDeceased = c.cgBool(.isDeceased)
        gender = c.cgLenient(String.self, .gender)
        maritalStatus = c.cgLenient(String.self, .maritalStatus)
        profession = c.cgLenient(String.self, .profession)
        company = c.cgLenient(String.self, .company)
        economicActivity = c.cgLenient(String.self, .economicActivity)
        fatherName = c.cgLenient(String.self, .fatherName)
        motherName = c.cgLenient(String.self, .motherName)
        birthplaceCity = c.cgLenient(String.self, .birthplaceCity)
        birthplaceCountry = c.cgLenient(String.self, .birthplaceCountry)
        nationality = c.cgLenient(String.self, .nationality)
        contactPerson = c.cgLenient(String.self, .contactPerson)
        contactRole = c.cgLenient(String.self, .contactRole)
        simplesNacional = c.cgBool(.simplesNacional)
        aiOptOut = c.cgLenient(Bool.self, .aiOptOut)
        comments = c.cgLenient(String.self, .comments)
        websites = c.cgList(ContactWebsite.self, .websites)
        addresses = c.cgList(ContactAddress.self, .addresses)
        bankAccount = c.cgLenient(ContactBankAccount.self, .bankAccount)
        createdByName = c.cgLenient(String.self, .createdByName)
        updatedAt = c.cgLenient(Date.self, .updatedAt)
    }

    /// Valor exibido na comparação da mesclagem (`show` de ContactMergePage).
    public func mergeDisplay(_ field: String) -> String {
        switch field {
        case "name": return name
        case "nickname": return nickname ?? ""
        case "kind": return kindLabel
        case "isClient": return profileLabel
        case "birthDate": return BR.date(birthDate)
        case "maritalStatus": return ContactLabels.label(ContactLabels.maritalStatuses, maritalStatus) ?? ""
        case "profession": return profession ?? ""
        case "company": return company ?? ""
        case "origin": return origin ?? ""
        case "code": return code ?? ""
        case "documents": return documents.mainDocumentLabel
        case "bankAccount":
            guard let b = bankAccount else { return "" }
            return [b.bank, b.agency, b.account, b.pix].compactMap { $0?.nilIfBlank }.joined(separator: " · ")
        case "comments": return comments ?? ""
        default: return ""
        }
    }
}

/// Corpo de `POST /contacts` e `PUT /contacts/{id}` (`Contacts/Schemas::contact`): todas as chaves vão no corpo.
public struct ContactInput: Encodable, Sendable, Hashable {
    public var kind = "PERSON"
    public var isClient = false
    public var name = ""
    public var nickname: String?
    public var code: String?
    public var origin: String?
    public var treatment: String?
    public var birthDate: LocalDate?
    public var deathDate: LocalDate?
    public var isDeceased = false
    public var gender: String?
    public var maritalStatus: String?
    public var profession: String?
    public var company: String?
    public var economicActivity: String?
    public var fatherName: String?
    public var motherName: String?
    public var birthplaceCity: String?
    public var birthplaceCountry: String?
    public var nationality: String?
    public var contactPerson: String?
    public var contactRole: String?
    public var simplesNacional = false
    /// Ausente = mantém (só vai no corpo quando a IA é oferecida ao escritório).
    public var aiOptOut: Bool?
    public var comments: String?
    public var phones: [ContactPhone] = []
    public var emails: [ContactEmail] = []
    public var websites: [ContactWebsite] = []
    public var addresses: [ContactAddress] = []
    public var documents = ContactDocuments()
    public var bankAccount = ContactBankAccount()

    public init() {}

    /// Preenche o formulário a partir do detalhe (`toForm` do web).
    public init(_ c: Contact) {
        kind = c.kind
        isClient = c.isClient
        name = c.name
        nickname = c.nickname
        code = c.code
        origin = c.origin
        treatment = c.treatment
        birthDate = c.birthDate
        deathDate = c.deathDate
        isDeceased = c.isDeceased
        gender = c.gender
        maritalStatus = c.maritalStatus
        profession = c.profession
        company = c.company
        economicActivity = c.economicActivity
        fatherName = c.fatherName
        motherName = c.motherName
        birthplaceCity = c.birthplaceCity
        birthplaceCountry = c.birthplaceCountry
        nationality = c.nationality
        contactPerson = c.contactPerson
        contactRole = c.contactRole
        simplesNacional = c.simplesNacional
        aiOptOut = c.aiOptOut
        comments = c.comments
        phones = c.phones
        emails = c.emails
        websites = c.websites
        addresses = c.addresses
        documents = c.documents
        bankAccount = c.bankAccount ?? ContactBankAccount()
    }

    enum CodingKeys: String, CodingKey {
        case kind, isClient, name, nickname, code, origin, treatment, birthDate, deathDate, isDeceased, gender, maritalStatus
        case profession, company, economicActivity, fatherName, motherName, birthplaceCity, birthplaceCountry, nationality
        case contactPerson, contactRole, simplesNacional, aiOptOut, comments, phones, emails, websites, addresses, documents, bankAccount
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(isClient, forKey: .isClient)
        try c.encode(name.trimmingCharacters(in: .whitespacesAndNewlines), forKey: .name)
        let texts: [(String?, CodingKeys)] = [
            (nickname, .nickname), (code, .code), (origin, .origin), (treatment, .treatment), (gender, .gender), (maritalStatus, .maritalStatus),
            (profession, .profession), (company, .company), (economicActivity, .economicActivity), (fatherName, .fatherName),
            (motherName, .motherName), (birthplaceCity, .birthplaceCity), (birthplaceCountry, .birthplaceCountry), (nationality, .nationality),
            (contactPerson, .contactPerson), (contactRole, .contactRole),
        ]
        for (value, key) in texts { try c.cgEncodeOrNull(value?.nilIfBlank, key) }
        try c.cgEncodeOrNull(birthDate, .birthDate)
        try c.cgEncodeOrNull(isDeceased ? deathDate : nil, .deathDate)
        try c.encode(isDeceased, forKey: .isDeceased)
        try c.encode(simplesNacional, forKey: .simplesNacional)
        if let aiOptOut { try c.encode(aiOptOut, forKey: .aiOptOut) }
        try c.cgEncodeOrNull(comments?.nilIfBlank, .comments)
        try c.encode(phones, forKey: .phones)
        try c.encode(emails.map { ContactEmail(type: $0.type, address: $0.address.trimmingCharacters(in: .whitespaces).lowercased()) }, forKey: .emails)
        try c.encode(websites, forKey: .websites)
        try c.encode(addresses, forKey: .addresses)
        try c.encode(ContactDocumentsBody(documents), forKey: .documents)
        if bankAccount.isEmpty { try c.encodeNil(forKey: .bankAccount) } else { try c.encode(ContactBankBody(bankAccount), forKey: .bankAccount) }
    }
}

/// Documentos enviados: CPF/CNPJ só com dígitos, blocos vazios como `null`.
struct ContactDocumentsBody: Encodable {
    let d: ContactDocuments
    init(_ d: ContactDocuments) { self.d = d }

    enum K: String, CodingKey { case cpf, cnpj, rg, ctps, pis, voter, cnh, passport, reservist, stateRegistration, number, issuedAt, issuer, series, uf, zone, section, category, expiresAt, type, authority, kind }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        let digits = { (s: String?) -> String? in s.map { $0.filter(\.isNumber) }?.nilIfBlank }
        try c.cgEncodeOrNull(digits(d.cpf), .cpf)
        try c.cgEncodeOrNull(digits(d.cnpj), .cnpj)
        try c.cgEncodeOrNull(d.pis?.nilIfBlank, .pis)
        try c.cgEncodeOrNull(d.stateRegistration?.nilIfBlank, .stateRegistration)
        func block(_ key: K, _ fields: [(K, String?)]) throws {
            let filled = fields.filter { ($0.1 ?? "").nilIfBlank != nil }
            if filled.isEmpty { try c.encodeNil(forKey: key); return }
            var nested = c.nestedContainer(keyedBy: K.self, forKey: key)
            for (k, v) in fields { try nested.cgEncodeOrNull(v?.nilIfBlank, k) }
        }
        try block(.rg, [(.number, d.rg?.number), (.issuedAt, d.rg?.issuedAt), (.issuer, d.rg?.issuer)])
        try block(.ctps, [(.number, d.ctps?.number), (.series, d.ctps?.series), (.issuedAt, d.ctps?.issuedAt), (.uf, d.ctps?.uf)])
        try block(.voter, [(.number, d.voter?.number), (.zone, d.voter?.zone), (.section, d.voter?.section)])
        try block(.cnh, [(.number, d.cnh?.number), (.category, d.cnh?.category), (.expiresAt, d.cnh?.expiresAt)])
        try block(.passport, [(.number, d.passport?.number), (.type, d.passport?.type), (.issuer, d.passport?.issuer),
                              (.authority, d.passport?.authority), (.expiresAt, d.passport?.expiresAt)])
        try block(.reservist, [(.number, d.reservist?.number), (.kind, d.reservist?.kind), (.category, d.reservist?.category)])
    }
}

struct ContactBankBody: Encodable {
    let b: ContactBankAccount
    init(_ b: ContactBankAccount) { self.b = b }
    enum K: String, CodingKey { case type, bank, agency, account, pix }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        try c.cgEncodeOrNull(b.type?.nilIfBlank, .type)
        try c.cgEncodeOrNull(b.bank?.nilIfBlank, .bank)
        try c.cgEncodeOrNull(b.agency?.nilIfBlank, .agency)
        try c.cgEncodeOrNull(b.account?.nilIfBlank, .account)
        try c.cgEncodeOrNull(b.pix?.nilIfBlank, .pix)
    }
}

// MARK: - Lista, lote, mesclagem e importação

public struct ContactsPage: Decodable, Sendable {
    public let items: [Contact]
    public let nextCursor: String?
    public let total: Int?
    public let totalAll: Int?

    public var page: Page<Contact> { Page(items: items, nextCursor: nextCursor, total: total) }
}

/// Filtros da lista (`Contacts/Schemas::query`).
public struct ContactFilters: Sendable, Hashable {
    public enum ClientFilter: String, Sendable, CaseIterable { case all = "", client = "true", contact = "false" }
    public enum NotificationFilter: String, Sendable, CaseIterable { case all = "", with = "WITH", without = "WITHOUT" }

    public var q = ""
    public var isClient: ClientFilter = .all
    public var notifications: NotificationFilter = .all
    public var notificationType = ""
    public var letter = ""
    public var ids: [String] = []

    public init() {}

    public var isFiltering: Bool { !q.trimmingCharacters(in: .whitespaces).isEmpty || isClient != .all || notifications != .all || !notificationType.isEmpty || !letter.isEmpty || !ids.isEmpty }

    public var query: Query {
        var query = Query()
        query.add("q", q.trimmingCharacters(in: .whitespaces))
        query.add("isClient", isClient.rawValue)
        query.add("notifications", notifications.rawValue)
        query.add("notificationType", notificationType)
        query.add("letter", letter)
        query.add("ids", ids)
        return query
    }
}

public enum ContactBatchAction: String, Sendable, Encodable {
    case delete = "DELETE", setClient = "SET_CLIENT", setContact = "SET_CONTACT"
}

public struct ContactBatchResult: Decodable, Sendable {
    public struct Failure: Decodable, Sendable, Hashable {
        public let id: String
        public let message: String?
    }
    public let updated: [String]
    public let failed: [Failure]
}

public struct ContactMergeResult: Decodable, Sendable {
    public let contact: Contact
    public let moved: [String: Int]?

    enum CodingKeys: String, CodingKey { case contact, moved }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        contact = try c.decode(Contact.self, forKey: .contact)
        moved = c.cgLenient([String: Int].self, .moved)
    }
}

public struct ContactImportResult: Decodable, Sendable, Hashable {
    public struct LineError: Decodable, Sendable, Hashable {
        public let line: Int
        public let message: String
    }
    public let created: Int
    public let errors: [LineError]
    public let rejectedCsv: String

    public init(created: Int, errors: [LineError], rejectedCsv: String) {
        self.created = created
        self.errors = errors
        self.rejectedCsv = rejectedCsv
    }

    enum CodingKeys: String, CodingKey { case created, errors, rejectedCsv }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        created = c.cgInt(.created) ?? 0
        errors = c.cgList(LineError.self, .errors)
        rejectedCsv = c.cgLenient(String.self, .rejectedCsv) ?? ""
    }

    /// Planilha modelo, gerada no cliente como no web (`TEMPLATE` de ImportModal).
    public static let templateCSV = "nome,tipo,cliente,cpf_cnpj,email,telefone\nMaria Souza,PF,sim,123.456.789-09,maria@exemplo.com.br,(11) 98888-7777\nEmpresa Exemplo Ltda.,PJ,não,,contato@exemplo.com.br,(11) 3333-4444\n"
}

// MARK: - Resumo e abas

public struct ContactSummary: Decodable, Sendable, Hashable {
    public struct Counts: Decodable, Sendable, Hashable {
        public let documents: Int
        public let consultations: Int
        public let matters: Int
        public let activeMatters: Int
        public let expenses: Int?
        public let honoraries: Int?
        public let notifications: Int
    }
    public struct Expenses: Decodable, Sendable, Hashable {
        public let advanced: String
        public let used: String
        public let balance: String

        enum CodingKeys: String, CodingKey { case advanced, used, balance }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            advanced = c.cgDecimal(.advanced) ?? "0.00"
            used = c.cgDecimal(.used) ?? "0.00"
            balance = c.cgDecimal(.balance) ?? "0.00"
        }
    }
    public struct Honoraries: Decodable, Sendable, Hashable {
        public let gross: String
        public let billedReceived: String
        public let toBill: String

        enum CodingKeys: String, CodingKey { case gross, billedReceived, toBill }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            gross = c.cgDecimal(.gross) ?? "0.00"
            billedReceived = c.cgDecimal(.billedReceived) ?? "0.00"
            toBill = c.cgDecimal(.toBill) ?? "0.00"
        }
    }
    public let counts: Counts
    public let expenses: Expenses?
    public let honoraries: Honoraries?
}

public struct ContactMatterRow: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let title: String
    public let type: String
    public let status: String
    public let cnjNumber: String?
    public let isClient: Bool
    public let responsibleName: String?
    public let lastMovementAt: Date?

    enum CodingKeys: String, CodingKey { case id, title, type, status, cnjNumber, isClient, responsibleName, lastMovementAt }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = c.cgLenient(String.self, .title) ?? ""
        type = c.cgLenient(String.self, .type) ?? "LAWSUIT"
        status = c.cgLenient(String.self, .status) ?? "ACTIVE"
        cnjNumber = c.cgLenient(String.self, .cnjNumber)
        isClient = c.cgBool(.isClient)
        responsibleName = c.cgLenient(String.self, .responsibleName)
        lastMovementAt = c.cgLenient(Date.self, .lastMovementAt)
    }

    /// `MATTER_TYPE_LABEL`: Judicial / Extrajudicial.
    public var typeLabel: String { type == "CASE" ? "Extrajudicial" : "Judicial" }
    public var statusLabel: String { status == "ACTIVE" ? "Ativo" : "Encerrado" }
}

public struct ContactConsultationRow: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let subject: String
    public let status: String
    public let responsibleName: String?
    public let lastNoteAt: Date?
    public let createdAt: Date?

    enum CodingKeys: String, CodingKey { case id, subject, status, responsibleName, lastNoteAt, createdAt }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        subject = c.cgLenient(String.self, .subject) ?? ""
        status = c.cgLenient(String.self, .status) ?? "ACTIVE"
        responsibleName = c.cgLenient(String.self, .responsibleName)
        lastNoteAt = c.cgLenient(Date.self, .lastNoteAt)
        createdAt = c.cgLenient(Date.self, .createdAt)
    }
}

public struct ContactDocumentRow: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let kind: String
    public let description: String
    public let fileName: String?
    public let url: String?
    public let mimeType: String?
    public let sizeBytes: Int?
    public let createdAt: Date?
    public let responsibleName: String?

    enum CodingKeys: String, CodingKey { case id, kind, description, fileName, url, mimeType, sizeBytes, createdAt, responsibleName }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = c.cgLenient(String.self, .kind) ?? "FILE"
        description = c.cgLenient(String.self, .description) ?? ""
        fileName = c.cgLenient(String.self, .fileName)
        url = c.cgLenient(String.self, .url)
        mimeType = c.cgLenient(String.self, .mimeType)
        sizeBytes = c.cgInt(.sizeBytes)
        createdAt = c.cgLenient(Date.self, .createdAt)
        responsibleName = c.cgLenient(String.self, .responsibleName)
    }

    public var typeLabel: String { url != nil ? "Link" : fileName != nil ? "Arquivo" : "Documento" }
}

public struct ContactExpenseRow: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let kind: String
    public let date: LocalDate?
    public let description: String
    public let status: String?
    public let value: String
    public let billNumber: Int?
    public let matterTitle: String?
    public let clientBalance: String

    enum CodingKeys: String, CodingKey { case id, kind, date, description, status, value, billNumber, matterTitle, clientBalance }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = c.cgLenient(String.self, .kind) ?? "CLIENT_EXPENSE"
        date = c.cgLocalDate(.date)
        description = c.cgLenient(String.self, .description) ?? ""
        status = c.cgLenient(String.self, .status)
        value = c.cgDecimal(.value) ?? "0.00"
        billNumber = c.cgInt(.billNumber)
        matterTitle = c.cgLenient(String.self, .matterTitle)
        clientBalance = c.cgDecimal(.clientBalance) ?? "0.00"
    }

    public var isAdvance: Bool { kind == "ADVANCE" }
}

public struct ContactHonoraryRow: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let kind: String?
    public let status: String
    public let dueDate: LocalDate?
    public let description: String
    public let value: String?
    public let receivedValue: String?
    public let matterTitle: String?
    public let responsibleName: String?

    enum CodingKeys: String, CodingKey { case id, kind, status, dueDate, description, value, receivedValue, matterTitle, responsibleName }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = c.cgLenient(String.self, .kind)
        status = c.cgLenient(String.self, .status) ?? ""
        dueDate = c.cgLocalDate(.dueDate)
        description = c.cgLenient(String.self, .description) ?? ""
        value = c.cgDecimal(.value)
        receivedValue = c.cgDecimal(.receivedValue)
        matterTitle = c.cgLenient(String.self, .matterTitle)
        responsibleName = c.cgLenient(String.self, .responsibleName)
    }
}

public struct ContactNotification: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let contactId: String?
    public let type: String
    public let email: String
    public let isActive: Bool
    public let lastSentAt: Date?
    public let createdAt: Date?

    enum CodingKeys: String, CodingKey { case id, contactId, type, email, isActive, lastSentAt, createdAt }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        contactId = c.cgLenient(String.self, .contactId)
        type = c.cgLenient(String.self, .type) ?? ""
        email = c.cgLenient(String.self, .email) ?? ""
        isActive = c.cgBool(.isActive, default: true)
        lastSentAt = c.cgLenient(Date.self, .lastSentAt)
        createdAt = c.cgLenient(Date.self, .createdAt)
    }

    public var typeLabel: String { ContactLabels.notificationType(type) }
}

/// Endereço sugerido pelo ViaCEP (o web consulta direto do navegador; o app repete, sem dados além do CEP).
public struct ContactCEPResult: Sendable, Hashable {
    public let street: String
    public let district: String
    public let city: String
    public let state: String
}
