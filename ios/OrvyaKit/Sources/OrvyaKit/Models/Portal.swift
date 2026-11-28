import Foundation

// Portal do Cliente (`backend/app/Modules/Portal`): sessão `kind=PORTAL`, tudo recortado pelo contato da sessão.

public enum PortalLabels {
    public static func matterType(_ type: String) -> String {
        switch type {
        case "LAWSUIT": "Judicial"
        case "CASE": "Extrajudicial"
        default: type
        }
    }

    public static func matterStatus(_ status: String) -> String {
        switch status {
        case "ACTIVE": "Ativo"
        case "CLOSED": "Encerrado"
        default: status
        }
    }

    /// `BILL_STATUS_LABEL` do pacote shared.
    public static func billStatus(_ status: String) -> String {
        switch status {
        case "OPEN": "Em aberto"
        case "OVERDUE": "Vencida"
        case "PAID": "Paga"
        case "CANCELED": "Cancelada"
        default: status
        }
    }

    /// `MODALITY_LABEL`.
    public static func modality(_ value: String?) -> String? {
        switch value {
        case "PRESENCIAL": "Presencial"
        case "VIRTUAL": "Virtual"
        case "HIBRIDO": "Híbrido"
        case "NAO_SE_APLICA": "Não se aplica"
        case nil: nil
        default: value
        }
    }

    /// `CONTACT_PHONE_TYPE_LABEL`, na ordem do web.
    public static let phoneTypes: [(code: String, label: String)] = [
        ("MOBILE_BUSINESS", "Celular comercial"), ("PHONE_BUSINESS", "Telefone comercial"), ("FAX", "Fax"),
        ("MOBILE_PERSONAL", "Celular pessoal"), ("PHONE_PERSONAL", "Telefone pessoal"), ("WHATSAPP", "WhatsApp"), ("OTHER", "Outro"),
    ]

    /// `CONTACT_EMAIL_TYPE_LABEL` (também dos endereços).
    public static let emailTypes: [(code: String, label: String)] = [("BUSINESS", "Comercial"), ("PERSONAL", "Pessoal")]

    public static let ufs = ["AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI", "RJ", "RN",
                             "RS", "RO", "RR", "SC", "SP", "SE", "TO"]

    /// Juízo como `formatMatterCourt` (vara / comarca / foro, sem repetir).
    public static func court(_ parts: [String?]) -> String {
        var seen: [String] = []
        for p in parts.compactMap({ $0?.trimmingCharacters(in: .whitespacesAndNewlines) }) where !p.isEmpty {
            if !seen.contains(where: { $0.caseInsensitiveCompare(p) == .orderedSame }) { seen.append(p) }
        }
        return seen.joined(separator: " / ")
    }
}

/// `GET portal/me`: cabeçalho do portal.
public struct PortalMe: Decodable, Sendable, Equatable {
    public struct Contact: Decodable, Sendable, Equatable {
        public let id: String
        public let name: String
        public let kind: String?
    }

    public struct Office: Decodable, Sendable, Equatable {
        public let id: String
        public let name: String
    }

    public struct User: Decodable, Sendable, Equatable {
        public let name: String?
        public let email: String?
    }

    public let contact: Contact
    public let office: Office?
    public let user: User?
}

/// Processo do cliente (`GET portal/matters`).
public struct PortalMatter: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let recordNumber: String?
    public let title: String
    public let type: String
    public let status: String
    public let cnjNumber: String?
    public let cnjFormatted: String?
    public let actionType: String?
    public let courtDivision: String?
    public let courtForum: String?
    public let courtBranch: String?
    public let lastMovementAt: Date?
    public let createdAt: Date?
    public let sharedMovements: Int?

    public var court: String { PortalLabels.court([courtDivision, courtBranch, courtForum]) }
    public var isActive: Bool { status == "ACTIVE" }
}

/// Documento compartilhado com o cliente.
public struct PortalDocument: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let kind: String
    public let description: String
    public let fileName: String?
    public let mimeType: String?
    public let sizeBytes: Int?
    public let url: String?
    public let createdAt: Date?

    /// Link externo: o download do backend responde 302 para o endereço (abre no navegador).
    public var isLink: Bool { kind == "LINK" }
}

/// Detalhe do processo (`GET portal/matters/{id}`).
public struct PortalMatterDetail: Decodable, Sendable, Identifiable {
    public struct Movement: Decodable, Sendable, Identifiable, Hashable {
        public struct Explanation: Decodable, Sendable, Hashable {
            public let text: String
            public let publishedAt: Date?
        }

        public let id: String
        public let occurredAt: Date?
        /// Só vem quando o andamento foi compartilhado; o explicado sem compartilhar traz só a explicação.
        public let contentHtml: String?
        public let explanation: Explanation?
    }

    public struct Hearing: Decodable, Sendable, Identifiable, Hashable {
        public let id: String
        public let title: String
        public let startAt: Date?
        public let endAt: Date?
        public let location: String?
        public let modality: String?
        public let courthouse: String?
        public let courtRoom: String?
        public let meetingUrl: String?

        public var place: String {
            [PortalLabels.modality(modality), courthouse, courtRoom, location].compactMap { $0?.nilIfBlank }.joined(separator: " · ")
        }
    }

    public let id: String
    public let recordNumber: String?
    public let title: String
    public let type: String
    public let status: String
    public let cnjNumber: String?
    public let cnjFormatted: String?
    public let actionType: String?
    public let court: String?
    public let subject: String?
    public let distributedAt: Date?
    public let lastMovementAt: Date?
    public let responsibleName: String?
    public let movements: [Movement]
    public let hearings: [Hearing]
    public let documents: [PortalDocument]
}

/// Fatura do escritório ao cliente (`Bill`), com as formas de pagamento.
public struct PortalInvoice: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let number: Int?
    public let issueDate: LocalDate?
    public let dueDate: LocalDate?
    public let netValue: String?
    public let grossValue: String?
    public let status: String
    public let paidAt: Date?
    public let boletoUrl: String?
    public let chargeUrl: String?
    public let pixPayload: String?
    public let identificationField: String?
    public let overdue: Bool?

    public var isPaid: Bool { status == "PAID" || paidAt != nil }
    public var hasPaymentOptions: Bool { boletoUrl != nil || chargeUrl != nil || pixPayload?.isEmpty == false || identificationField?.isEmpty == false }
}

/// Novidade do portal (`portal.news` e `portal.news.<tenantId>`).
public struct PortalNewsItem: Decodable, Sendable, Identifiable, Hashable {
    public let newsId: String?
    public let title: String
    public let body: String?
    public let date: String?
    public let link: String?

    enum CodingKeys: String, CodingKey {
        case newsId = "id", title, body, date, link
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        newsId = c.platformLoose(PlatformText.self, .newsId)?.value
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        body = c.platformLoose(String.self, .body)
        date = c.platformLoose(String.self, .date)
        link = c.platformLoose(String.self, .link)
    }

    public var id: String { newsId ?? "\(title)|\(date ?? "")" }
    public var localDate: LocalDate? { date.flatMap(LocalDate.init(iso:)) }
}

/// Telefone, e-mail e endereço do cadastro (mesmo formato dos contatos).
public struct PortalPhone: Codable, Sendable, Hashable {
    public var type: String
    public var number: String
    public var carrier: String?

    enum CodingKeys: String, CodingKey { case type, number, carrier = "operator" }

    public init(type: String = "MOBILE_PERSONAL", number: String = "", carrier: String? = nil) {
        self.type = type
        self.number = number
        self.carrier = carrier
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = c.platformLoose(String.self, .type) ?? "MOBILE_BUSINESS"
        number = c.platformLoose(String.self, .number) ?? ""
        carrier = c.platformLoose(String.self, .carrier)
    }
}

public struct PortalEmail: Codable, Sendable, Hashable {
    public var type: String
    public var address: String

    public init(type: String = "PERSONAL", address: String = "") {
        self.type = type
        self.address = address
    }

    enum CodingKeys: String, CodingKey { case type, address }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = c.platformLoose(String.self, .type) ?? "BUSINESS"
        address = c.platformLoose(String.self, .address) ?? ""
    }
}

public struct PortalAddress: Codable, Sendable, Hashable {
    public var type: String
    public var zipCode: String
    public var street: String
    public var number: String
    public var district: String
    public var complement: String?
    public var city: String
    public var state: String
    public var country: String

    public init(type: String = "PERSONAL", zipCode: String = "", street: String = "", number: String = "", district: String = "",
                complement: String? = "", city: String = "", state: String = "", country: String = "Brasil") {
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
        type = c.platformLoose(String.self, .type) ?? "BUSINESS"
        zipCode = c.platformLoose(String.self, .zipCode) ?? ""
        street = c.platformLoose(String.self, .street) ?? ""
        number = c.platformLoose(PlatformText.self, .number)?.value ?? ""
        district = c.platformLoose(String.self, .district) ?? ""
        complement = c.platformLoose(String.self, .complement)
        city = c.platformLoose(String.self, .city) ?? ""
        state = c.platformLoose(String.self, .state) ?? ""
        country = c.platformLoose(String.self, .country) ?? "Brasil"
    }
}

/// `GET/PUT portal/profile`.
public struct PortalProfile: Decodable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let kind: String?
    public var phones: [PortalPhone]
    public var emails: [PortalEmail]
    public var addresses: [PortalAddress]

    enum CodingKeys: String, CodingKey { case id, name, kind, phones, emails, addresses }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        kind = c.platformLoose(String.self, .kind)
        phones = c.platformLoose([PortalPhone].self, .phones) ?? []
        emails = c.platformLoose([PortalEmail].self, .emails) ?? []
        addresses = c.platformLoose([PortalAddress].self, .addresses) ?? []
    }
}

/// Corpo do `PUT portal/profile` (até 10 telefones, 10 e-mails e 5 endereços).
public struct PortalProfileUpdate: Encodable, Sendable, Equatable {
    public var phones: [PortalPhone]
    public var emails: [PortalEmail]
    public var addresses: [PortalAddress]

    public init(phones: [PortalPhone], emails: [PortalEmail], addresses: [PortalAddress]) {
        self.phones = phones
        self.emails = emails
        self.addresses = addresses
    }

    public static let maxPhones = 10
    public static let maxEmails = 10
    public static let maxAddresses = 5
}
