import Foundation

// ODSign: assinatura eletrônica pela conta ODSign do escritório (`backend/app/Modules/Odsign`).

/// Vocabulário da API do ODSign com os rótulos do app de lá (`OdsignCatalog.php` e `modules/odsign/labels.ts`).
public enum OdsignCatalog {
    public static let statusLabel: [String: String] = [
        "created": "Rascunho", "sent": "Em curso", "delivered": "Em curso", "correct": "A corrigir",
        "completed": "Concluído", "declined": "Recusado", "voided": "Anulado", "expired": "Expirado",
    ]

    /// Envio ou visualização em andamento (reenviar, assinar).
    public static func inProgress(_ status: String) -> Bool { status == "sent" || status == "delivered" }
    /// Em curso ou a corrigir: dá para anular e, para sair do Orvya, precisa ser anulado antes.
    public static func voidable(_ status: String) -> Bool { inProgress(status) || status == "correct" }

    /// Filtro de situação da lista (o `folder` da API), sem Todos.
    public static let situations: [(value: String, label: String)] = [
        ("progress", "Em curso"), ("expiring", "Expiram em breve"), ("completed", "Concluídos"), ("drafts", "Rascunhos"),
        ("closed", "Recusados, anulados ou expirados"), ("deleted", "Excluídos"),
    ]

    public static let recipientTypes: [(value: String, label: String, hint: String)] = [
        ("signer", "Assinatura obrigatória", "Recebe o link, lê o documento e assina."),
        ("in_person_signer", "Assinatura presencial", "Funciona como a assinatura obrigatória: a pessoa assina pelo próprio link."),
        ("viewer", "Apenas visualização", "Recebe o link, abre o documento e clica em Concluir. Não assina."),
        ("cc", "Apenas cópia", "Não age no envelope. Recebe o documento concluído quando todos terminarem."),
    ]

    public static func signs(_ type: String) -> Bool { type == "signer" || type == "in_person_signer" }

    public static let channels: [(value: String, label: String)] = [("email", "E-mail"), ("whatsapp", "WhatsApp"), ("sms", "SMS")]

    public static let authMethods: [(value: String, label: String, hint: String)] = [
        ("link", "Link pessoal", "A pessoa abre o link que recebeu, clica em Assinar e confirma."),
        ("signature", "Assinatura manuscrita", "A pessoa desenha a assinatura na tela."),
        ("email", "Token por e-mail", "A pessoa confirma com um código de 6 dígitos enviado por e-mail."),
        ("sms", "Token por SMS", "A pessoa confirma com um código de 6 dígitos enviado por SMS."),
        ("whatsapp", "Token pelo WhatsApp", "A pessoa confirma com um código de 6 dígitos enviado pelo WhatsApp."),
        ("document", "Documento pessoal", "A pessoa fotografa a frente e o verso de um documento oficial com foto (RG, CIN, CNH ou outro)."),
        ("selfie", "Selfie com documento", "A pessoa tira uma selfie segurando um documento oficial com foto."),
    ]

    public static func authLabel(_ value: String?) -> String? { authMethods.first { $0.value == value }?.label }
    public static func channelLabel(_ value: String?) -> String? { channels.first { $0.value == value }?.label }

    /// Campos posicionáveis pela API, com o tamanho padrão (pontos PDF).
    public static let fieldTypes: [(value: String, label: String, width: Double, height: Double)] = [
        ("signature", "Assinatura", 120, 40), ("initials", "Iniciais", 60, 36), ("date_signed", "Data da assinatura", 110, 18),
        ("name", "Nome", 150, 18), ("email", "E-mail", 170, 18), ("company", "Empresa", 150, 18), ("title", "Cargo", 120, 18),
        ("text", "Texto", 140, 20), ("number", "Número", 90, 20), ("checkbox", "Caixa de seleção", 14, 14), ("note", "Nota", 160, 40),
    ]

    /// Downloads do envelope concluído.
    public static let downloads: [(kind: String, label: String, hint: String?, suffix: String)] = [
        ("signed", "Documento assinado", nil, "-assinado.pdf"),
        ("original", "Documento original", nil, "-original.pdf"),
        ("certificate", "Relatório", "Provas de integridade", "-certificado.pdf"),
        ("package", "Trilha completa (.zip)", "Assinado, original, comprovante e carimbo do tempo", "-trilha-completa.zip"),
    ]

    public static let voidReasons = ["Uma ou mais partes recusaram os termos", "É necessário atualizar e reenviar o documento"]

    public static let sourceLabel: [String: String] = ["web": "App ou link de assinatura", "api": "API", "sistema": "Sistema"]

    public static let signAs: [(value: String, label: String, action: Bool)] = [
        ("party", "Parte", false), ("contractor", "Contratante", false), ("contractee", "Contratada", false), ("witness", "Testemunha", false),
        ("surety", "Fiador", false), ("guarantor", "Avalista", false), ("joint_debtor", "Devedor solidário", false),
        ("co_responsible", "Responsável solidário", false), ("lessor", "Locador", false), ("lessee", "Locatário", false),
        ("seller", "Vendedor", false), ("buyer", "Comprador", false), ("transferor", "Cedente", false), ("transferee", "Cessionário", false),
        ("service_provider", "Prestador(a) de serviços", false), ("employer", "Empregador(a)", false), ("employee", "Empregado(a)", false),
        ("legal_representative", "Representante legal", false), ("attorney", "Procurador", false), ("intervening", "Interveniente", false),
        ("consenting_intervenor", "Interveniente anuente", false), ("consenting", "Anuente", false), ("issuer", "Emitente", false),
        ("endorser", "Endossante", false), ("other", "Outro", false),
        ("approve", "Aprovar", true), ("ratify", "Homologar", true), ("receipt", "Acusar recebimento", true),
    ]
    public static let maxSignAs = 3
    public static let signAsActions: Set<String> = ["approve", "ratify", "receipt"]

    public static let attachmentSuggestions = [
        "RG ou CNH (frente e verso)", "CPF", "Comprovante de residência", "Comprovante de renda", "Certidão de casamento ou de nascimento",
        "Carteira de trabalho", "Contrato social ou estatuto", "Cartão do CNPJ", "Procuração",
    ]
    public static let maxAttachmentRequests = 10
    public static let maxRecipients = 50
    public static let fileExtensions = ["pdf", "jpg", "jpeg", "png", "doc", "docx"]
    public static let maxFiles = 10
    public static let maxFileBytes = 25 * 1024 * 1024

    /// O celular só segue quando é usado: envio por WhatsApp/SMS, token pelo celular ou código para abrir.
    public static func phoneNeeded(type: String, channel: String, authMethod: String?, whatsappAuth: Bool, smsAuth: Bool) -> Bool {
        channel != "email" || (signs(type) && (authMethod == "sms" || authMethod == "whatsapp" || whatsappAuth || smsAuth))
    }

    /// Celular com DDD ou com `+` e o código do país (`Schemas::phoneValid`).
    public static func phoneValid(_ phone: String) -> Bool {
        let trimmed = phone.trimmingCharacters(in: .whitespaces)
        let digits = trimmed.filter(\.isNumber)
        if trimmed.hasPrefix("+") { return (8...15).contains(digits.count) }
        return digits.count == 10 || digits.count == 11 || ((12...13).contains(digits.count) && digits.hasPrefix("55"))
    }

    /// Celular devolvido pelo ODSign (dígitos com o código do país) como "+55 11 98765-4321".
    public static func formatPhone(_ phone: String?) -> String {
        guard let phone, !phone.isEmpty else { return "" }
        let d = phone.filter(\.isNumber)
        if d.hasPrefix("55"), d.count == 12 || d.count == 13 {
            let local = String(d.dropFirst(4))
            return "+55 \(d.dropFirst(2).prefix(2)) \(local.dropLast(4))-\(local.suffix(4))"
        }
        return phone.hasPrefix("+") ? phone : "+\(d)"
    }

    public static let emailPattern = #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#
    public static func emailValid(_ email: String) -> Bool {
        email.range(of: emailPattern, options: .regularExpression) != nil
    }
}

/// Uso do mês num item do plano ODSign.
public struct OdsignUsage: Sendable, Hashable {
    public let used: Int
    public let limit: Int?
    public let remaining: Int?

    /// "3 no mês · ilimitado", "Não incluído no plano" ou "3 de 10 no mês".
    public var text: String {
        guard let limit else { return "\(used) no mês · ilimitado" }
        return limit == 0 ? "Não incluído no plano" : "\(used) de \(limit) no mês"
    }
}

/// Plano da conta ODSign (repassado do `GET /api/v1/account` de lá, sem esquema fixo).
public struct OdsignPlan: Decodable, Sendable, Hashable {
    public let raw: JSONValue

    public init(raw: JSONValue) { self.raw = raw }

    public init(from decoder: Decoder) throws {
        raw = try JSONValue(from: decoder)
    }

    private var plan: JSONValue? { raw["plan"] }
    public var name: String? { plan?["name"]?.stringValue }
    public var free: Bool { plan?["free"]?.boolValue ?? false }
    public var status: String? { plan?["status"]?.stringValue }
    public var statusLabel: String? { plan?["status_label"]?.stringValue }
    public var until: LocalDate? { plan?["until"]?.stringValue.flatMap(LocalDate.init(iso:)) }
    public var planLink: URL? { raw["links"]?["plan"]?.stringValue.flatMap(URL.init(string:)) }
    public var fileTypes: [String] { raw["capabilities"]?["file_types"]?.arrayValue?.compactMap { $0.stringValue?.lowercased() } ?? [] }
    public var maxFiles: Int? { raw["capabilities"]?["max_files"]?.intValue }
    public var maxFileMb: Int? { raw["capabilities"]?["max_file_mb"]?.intValue }

    public func usage(_ key: String) -> OdsignUsage? {
        guard let u = raw["usage"]?[key], let used = u["used"]?.intValue else { return nil }
        return OdsignUsage(used: used, limit: u["limit"]?.intValue, remaining: u["remaining"]?.intValue)
    }

    /// Disponibilidade de um canal ou forma de autenticação (`nil`: sem a leitura do plano).
    public func availability(_ kind: String, _ key: String) -> (available: Bool, reason: String?)? {
        guard let list = raw["capabilities"]?[kind]?.arrayValue,
              let item = list.first(where: { $0["key"]?.stringValue == key }) else { return nil }
        return (item["available"]?.boolValue ?? true, item["reason"]?.stringValue)
    }

    /// O que o plano não inclui ("Envio por SMS", "Selfie com documento").
    public var unavailable: [String] {
        let channels = raw["capabilities"]?["channels"]?.arrayValue ?? []
        let auth = raw["capabilities"]?["auth_methods"]?.arrayValue ?? []
        return channels.filter { $0["available"]?.boolValue == false }.compactMap { $0["label"]?.stringValue.map { "Envio por \($0)" } }
            + auth.filter { $0["available"]?.boolValue == false }.compactMap { $0["label"]?.stringValue }
    }
}

/// `GET odsign/connection`.
public struct OdsignConnection: Decodable, Sendable, Equatable {
    public struct Account: Decodable, Sendable, Equatable {
        public let id: String?
        public let name: String
    }

    public struct ConnectedAs: Decodable, Sendable, Equatable {
        public let name: String
        public let email: String?
        public let role: String?
        public let roleLabel: String?
    }

    public let connected: Bool
    /// ACTIVE, RECONNECT_REQUIRED, ACCOUNT_INACTIVE, REVOKED; `nil` sem conexão.
    public let status: String?
    public let statusLabel: String?
    public let canManage: Bool
    public let oauthAvailable: Bool
    public let appUrl: String?
    public let autoArchive: Bool
    public let lastSyncAt: Date?
    public let lastWebhookAt: Date?
    public let account: Account?
    public let plan: OdsignPlan?
    public let reason: String?
    public let connectedAs: ConnectedAs?
    public let connectedBy: PlatformRef?
    public let connectedAt: Date?
    public let lastWebhookEvent: String?
    public let lastCheckedAt: Date?
    public let lastError: String?
    public let message: String?
    public let revokedOnOdsign: Bool?

    enum CodingKeys: String, CodingKey {
        case connected, status, statusLabel, canManage, oauthAvailable, appUrl, autoArchive, lastSyncAt, lastWebhookAt, account, plan, reason
        case connectedAs, connectedBy, connectedAt, lastWebhookEvent, lastCheckedAt, lastError, message, revokedOnOdsign
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connected = (try? c.decode(Bool.self, forKey: .connected)) ?? false
        status = c.platformLoose(String.self, .status)
        statusLabel = c.platformLoose(String.self, .statusLabel)
        canManage = c.platformLoose(Bool.self, .canManage) ?? false
        oauthAvailable = c.platformLoose(Bool.self, .oauthAvailable) ?? false
        appUrl = c.platformLoose(String.self, .appUrl)
        autoArchive = c.platformLoose(Bool.self, .autoArchive) ?? true
        lastSyncAt = c.platformLoose(PlatformInstant.self, .lastSyncAt)?.date
        lastWebhookAt = c.platformLoose(PlatformInstant.self, .lastWebhookAt)?.date
        account = c.platformLoose(Account.self, .account)
        plan = c.platformLoose(OdsignPlan.self, .plan)
        reason = c.platformLoose(String.self, .reason)
        connectedAs = c.platformLoose(ConnectedAs.self, .connectedAs)
        connectedBy = c.platformLoose(PlatformRef.self, .connectedBy)
        connectedAt = c.platformLoose(PlatformInstant.self, .connectedAt)?.date
        lastWebhookEvent = c.platformLoose(String.self, .lastWebhookEvent)
        lastCheckedAt = c.platformLoose(PlatformInstant.self, .lastCheckedAt)?.date
        lastError = c.platformLoose(String.self, .lastError)
        message = c.platformLoose(String.self, .message)
        revokedOnOdsign = c.platformLoose(Bool.self, .revokedOnOdsign)
    }

    /// Com o espelho (mesmo com a conexão parada), a lista abre com o aviso.
    public var hasMirror: Bool { connected || status != nil }
}

/// Tentativa do "Conectar com ODSign" (`POST odsign/oauth/start` e `GET odsign/oauth/attempts/{id}`).
public struct OdsignOAuthStart: Decodable, Sendable, Equatable {
    public let attemptId: String
    public let authorizeUrl: String
    public let expiresIn: Int?
}

public struct OdsignOAuthAttempt: Decodable, Sendable, Equatable {
    public let id: String
    /// PENDING, CONFIRM, CONNECTED, CANCELED, FAILED.
    public let status: String
    public let mode: String?
    public let code: String?
    public let message: String?
    public let result: JSONValue?
}

/// Envelope na lista (`decorate` do serviço).
public struct OdsignEnvelope: Decodable, Sendable, Identifiable, Hashable {
    public struct MatterLink: Decodable, Sendable, Hashable {
        public let id: String
        public let title: String
        public let cnjNumber: String?
    }

    public let id: String
    public let odsignId: String
    public let subject: String
    public let status: String
    public let statusLabel: String?
    public let progress: Int
    /// Nome de quem está na vez, `me` quando é o remetente do ODSign, ou nulo fora de curso.
    public let waitingFor: String?
    public let recipientsText: String
    public let senderName: String?
    public let origin: String?
    public let createdBy: PlatformRef?
    public let contact: PlatformRef?
    public let matter: MatterLink?
    public let matterRestricted: Bool
    public let signedDocumentId: String?
    public let expiresAt: Date?
    public let completedAt: Date?
    public let updatedAt: Date?
    public let deletedAt: Date?
    public let deletedBy: PlatformRef?

    enum CodingKeys: String, CodingKey {
        case id, odsignId, subject, status, statusLabel, progress, waitingFor, recipientsText, senderName, origin, createdBy, contact, matter
        case matterRestricted, signedDocumentId, expiresAt, completedAt, updatedAt, deletedAt, deletedBy
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        odsignId = c.platformLoose(PlatformText.self, .odsignId)?.value ?? ""
        subject = c.platformLoose(String.self, .subject) ?? ""
        status = c.platformLoose(String.self, .status) ?? "created"
        statusLabel = c.platformLoose(String.self, .statusLabel)
        progress = c.platformLoose(PlatformText.self, .progress)?.int ?? 0
        waitingFor = c.platformLoose(String.self, .waitingFor)
        recipientsText = c.platformLoose(String.self, .recipientsText) ?? ""
        senderName = c.platformLoose(String.self, .senderName)
        origin = c.platformLoose(String.self, .origin)
        createdBy = c.platformLoose(PlatformRef.self, .createdBy)
        contact = c.platformLoose(PlatformRef.self, .contact)
        matter = c.platformLoose(MatterLink.self, .matter)
        matterRestricted = c.platformLoose(Bool.self, .matterRestricted) ?? false
        signedDocumentId = c.platformLoose(String.self, .signedDocumentId)
        expiresAt = c.platformLoose(PlatformInstant.self, .expiresAt)?.date
        completedAt = c.platformLoose(PlatformInstant.self, .completedAt)?.date
        updatedAt = c.platformLoose(PlatformInstant.self, .updatedAt)?.date
        deletedAt = c.platformLoose(PlatformInstant.self, .deletedAt)?.date
        deletedBy = c.platformLoose(PlatformRef.self, .deletedBy)
    }

    public var label: String { (statusLabel?.isEmpty == false ? statusLabel : nil) ?? OdsignCatalog.statusLabel[status] ?? status }
    public var isActive: Bool { deletedAt == nil }
    public var inProgress: Bool { OdsignCatalog.inProgress(status) }
    public var voidable: Bool { OdsignCatalog.voidable(status) }

    /// "Aguardando Fulano" (o remetente aparece pelo nome, como no web).
    public var waitingText: String {
        if waitingFor == "me" { return senderName.map { "Aguardando \($0)" } ?? "Aguardando o remetente" }
        return waitingFor.map { "Aguardando \($0)" } ?? "Aguardando os destinatários"
    }
}

/// Destinatário nos detalhes do envelope.
public struct OdsignRecipient: Decodable, Sendable, Identifiable, Hashable {
    public struct AttachmentRequest: Decodable, Sendable, Hashable {
        public let name: String
        public let help: String?
        public let required: Bool
    }

    public let recipientId: String?
    public let type: String
    public let typeLabel: String?
    public let roleName: String?
    public let name: String
    public let email: String?
    public let phone: String?
    public let channel: String?
    public let authMethod: String?
    public let authLabel: String?
    public let requireTaxId: Bool?
    public let taxId: String?
    public let hasAccessCode: Bool
    public let whatsappAuth: Bool
    public let smsAuth: Bool
    public let privateMessage: String?
    public let routingOrder: Int
    public let status: String?
    public let statusLabel: String?
    public let current: Bool
    public let sentAt: Date?
    public let deliveredAt: Date?
    public let signedAt: Date?
    public let declinedAt: Date?
    public let declineReason: String?
    public let signAs: [String]
    public let signAsLabel: String?
    public let signAsText: String?
    public let initials: Bool
    public let attachmentRequests: [AttachmentRequest]
    public let contact: PlatformRef?
    private let index: Int

    enum CodingKeys: String, CodingKey {
        case recipientId = "id", type, typeLabel, roleName, name, email, phone, channel, authMethod, authLabel, requireTaxId, taxId
        case hasAccessCode, whatsappAuth, smsAuth, privateMessage, routingOrder, status, statusLabel, current, sentAt, deliveredAt
        case signedAt, declinedAt, declineReason, signAs, signAsLabel, signAsText, initials, attachmentRequests, contact
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recipientId = c.platformLoose(PlatformText.self, .recipientId)?.value
        type = c.platformLoose(String.self, .type) ?? "signer"
        typeLabel = c.platformLoose(String.self, .typeLabel)
        roleName = c.platformLoose(String.self, .roleName)
        name = c.platformLoose(String.self, .name) ?? ""
        email = c.platformLoose(String.self, .email)
        phone = c.platformLoose(PlatformText.self, .phone)?.value
        channel = c.platformLoose(String.self, .channel)
        authMethod = c.platformLoose(String.self, .authMethod)
        authLabel = c.platformLoose(String.self, .authLabel)
        requireTaxId = c.platformLoose(Bool.self, .requireTaxId)
        taxId = c.platformLoose(PlatformText.self, .taxId)?.value
        hasAccessCode = c.platformLoose(Bool.self, .hasAccessCode) ?? false
        whatsappAuth = c.platformLoose(Bool.self, .whatsappAuth) ?? false
        smsAuth = c.platformLoose(Bool.self, .smsAuth) ?? false
        privateMessage = c.platformLoose(String.self, .privateMessage)
        routingOrder = c.platformLoose(PlatformText.self, .routingOrder)?.int ?? 1
        status = c.platformLoose(String.self, .status)
        statusLabel = c.platformLoose(String.self, .statusLabel)
        current = c.platformLoose(Bool.self, .current) ?? false
        sentAt = c.platformLoose(PlatformInstant.self, .sentAt)?.date
        deliveredAt = c.platformLoose(PlatformInstant.self, .deliveredAt)?.date
        signedAt = c.platformLoose(PlatformInstant.self, .signedAt)?.date
        declinedAt = c.platformLoose(PlatformInstant.self, .declinedAt)?.date
        declineReason = c.platformLoose(String.self, .declineReason)
        signAs = c.platformLoose([String].self, .signAs) ?? []
        signAsLabel = c.platformLoose(String.self, .signAsLabel)
        signAsText = c.platformLoose(String.self, .signAsText)
        initials = c.platformLoose(Bool.self, .initials) ?? false
        attachmentRequests = c.platformLoose([AttachmentRequest].self, .attachmentRequests) ?? []
        contact = c.platformLoose(PlatformRef.self, .contact)
        index = c.codingPath.last?.intValue ?? 0
    }

    public var id: String { recipientId ?? "r\(index)-\(name)" }
}

/// Carimbo do tempo e selo ICP-Brasil do envelope concluído.
public struct OdsignProof: Decodable, Sendable, Hashable {
    public let status: String?
    public let issued: Bool
    public let issuedAt: Date?
    public let lastError: String?
    public let nextAttemptAt: Date?
    public let authority: String?
    public let issuerName: String?
    public let serial: String?

    enum CodingKeys: String, CodingKey { case status, issued, issuedAt, lastError, nextAttemptAt, authority, issuerName, serial }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.platformLoose(String.self, .status)
        issued = c.platformLoose(Bool.self, .issued) ?? false
        issuedAt = c.platformLoose(PlatformInstant.self, .issuedAt)?.date
        lastError = c.platformLoose(String.self, .lastError)
        nextAttemptAt = c.platformLoose(PlatformInstant.self, .nextAttemptAt)?.date
        authority = c.platformLoose(String.self, .authority)
        issuerName = c.platformLoose(String.self, .issuerName)
        serial = c.platformLoose(PlatformText.self, .serial)?.value
    }
}

/// Detalhes do envelope (`GET odsign/envelopes/{id}`): o item da lista e o que o ODSign devolve.
public struct OdsignEnvelopeDetail: Decodable, Sendable, Identifiable {
    public struct Sender: Decodable, Sendable, Hashable {
        public let name: String?
        public let email: String?
    }

    public struct Document: Decodable, Sendable, Hashable, Identifiable {
        public let docId: String?
        public let name: String
        public let pages: Int?
        public let size: Int?

        enum CodingKeys: String, CodingKey { case docId = "id", name, pages, size }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            docId = c.platformLoose(PlatformText.self, .docId)?.value
            name = c.platformLoose(String.self, .name) ?? ""
            pages = c.platformLoose(PlatformText.self, .pages)?.int
            size = c.platformLoose(PlatformText.self, .size)?.int
        }

        public var id: String { docId ?? name }
    }

    public struct Actions: Decodable, Sendable, Hashable {
        public let send: Bool
        public let resend: Bool
        public let void: Bool
        public let download: Bool
        public let archive: Bool
        public let sign: Bool
        public let delete: Bool
        public let restore: Bool

        enum CodingKeys: String, CodingKey { case send, resend, void, download, archive, sign, delete, restore }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            send = c.platformLoose(Bool.self, .send) ?? false
            resend = c.platformLoose(Bool.self, .resend) ?? false
            void = c.platformLoose(Bool.self, .void) ?? false
            download = c.platformLoose(Bool.self, .download) ?? false
            archive = c.platformLoose(Bool.self, .archive) ?? false
            sign = c.platformLoose(Bool.self, .sign) ?? false
            delete = c.platformLoose(Bool.self, .delete) ?? false
            restore = c.platformLoose(Bool.self, .restore) ?? false
        }
    }

    public struct SignedDocument: Decodable, Sendable, Hashable {
        public let id: String
        public let description: String
        public let fileName: String?
    }

    public let summary: OdsignEnvelope
    public let message: String?
    public let editable: Bool
    public let signingOrder: Bool
    public let currentRoutingOrder: Int
    public let sender: Sender?
    public let voidReason: String?
    public let remindersEnabled: Bool
    public let reminderDelayDays: String?
    public let reminderFrequencyDays: String?
    public let expirationEnabled: Bool
    public let expireAfterDays: String?
    public let expireWarnDays: String?
    public let originalSha256: String?
    public let finalSha256: String?
    public let hasFinal: Bool
    public let hasCertificate: Bool
    public let timestampProof: OdsignProof?
    public let sealProof: OdsignProof?
    public let packageProof: Bool
    public let createdAt: Date?
    public let sentAt: Date?
    public let voidedAt: Date?
    public let declinedAt: Date?
    public let documents: [Document]
    public let recipients: [OdsignRecipient]
    public let signedDocument: SignedDocument?
    public let autoArchive: Bool
    public let autoArchiveOverride: Bool?
    public let actions: Actions?
    public let appUrl: String?
    public let stale: Bool
    public let staleReason: String?
    public let missing: Bool
    public let lastSyncedAt: Date?
    public let notice: String?

    enum CodingKeys: String, CodingKey {
        case message, editable, signingOrder, currentRoutingOrder, sender, voidReason, reminders, expiration, originalSha256, finalSha256
        case hasFinal, hasCertificate, proofs, createdAt, sentAt, voidedAt, declinedAt, documents, recipients, signedDocument
        case autoArchive, autoArchiveOverride, actions, appUrl, stale, staleReason, missing, lastSyncedAt, notice
    }

    enum NestedKeys: String, CodingKey { case enabled, delayDays, frequencyDays, afterDays, warnDays, timestamp, seal, package }

    public init(from decoder: Decoder) throws {
        summary = try OdsignEnvelope(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        message = c.platformLoose(String.self, .message)
        editable = c.platformLoose(Bool.self, .editable) ?? false
        signingOrder = c.platformLoose(Bool.self, .signingOrder) ?? false
        currentRoutingOrder = c.platformLoose(PlatformText.self, .currentRoutingOrder)?.int ?? 1
        sender = c.platformLoose(Sender.self, .sender)
        voidReason = c.platformLoose(String.self, .voidReason)
        let reminders = try? c.nestedContainer(keyedBy: NestedKeys.self, forKey: .reminders)
        remindersEnabled = reminders?.platformLoose(Bool.self, .enabled) ?? false
        reminderDelayDays = reminders?.platformLoose(PlatformText.self, .delayDays)?.value
        reminderFrequencyDays = reminders?.platformLoose(PlatformText.self, .frequencyDays)?.value
        let expiration = try? c.nestedContainer(keyedBy: NestedKeys.self, forKey: .expiration)
        expirationEnabled = expiration?.platformLoose(Bool.self, .enabled) ?? false
        expireAfterDays = expiration?.platformLoose(PlatformText.self, .afterDays)?.value
        expireWarnDays = expiration?.platformLoose(PlatformText.self, .warnDays)?.value
        originalSha256 = c.platformLoose(String.self, .originalSha256)
        finalSha256 = c.platformLoose(String.self, .finalSha256)
        hasFinal = c.platformLoose(Bool.self, .hasFinal) ?? false
        hasCertificate = c.platformLoose(Bool.self, .hasCertificate) ?? false
        let proofs = try? c.nestedContainer(keyedBy: NestedKeys.self, forKey: .proofs)
        timestampProof = proofs?.platformLoose(OdsignProof.self, .timestamp)
        sealProof = proofs?.platformLoose(OdsignProof.self, .seal)
        packageProof = proofs?.platformLoose(Bool.self, .package) ?? false
        createdAt = c.platformLoose(PlatformInstant.self, .createdAt)?.date
        sentAt = c.platformLoose(PlatformInstant.self, .sentAt)?.date
        voidedAt = c.platformLoose(PlatformInstant.self, .voidedAt)?.date
        declinedAt = c.platformLoose(PlatformInstant.self, .declinedAt)?.date
        documents = c.platformLoose([Document].self, .documents) ?? []
        recipients = c.platformLoose([OdsignRecipient].self, .recipients) ?? []
        signedDocument = c.platformLoose(SignedDocument.self, .signedDocument)
        autoArchive = c.platformLoose(Bool.self, .autoArchive) ?? true
        autoArchiveOverride = c.platformLoose(Bool.self, .autoArchiveOverride)
        actions = c.platformLoose(Actions.self, .actions)
        appUrl = c.platformLoose(String.self, .appUrl)
        stale = c.platformLoose(Bool.self, .stale) ?? false
        staleReason = c.platformLoose(String.self, .staleReason)
        missing = c.platformLoose(Bool.self, .missing) ?? false
        lastSyncedAt = c.platformLoose(PlatformInstant.self, .lastSyncedAt)?.date
        notice = c.platformLoose(String.self, .notice)
    }

    public var id: String { summary.id }
}

/// Evento da trilha de auditoria do ODSign.
public struct OdsignAuditEvent: Decodable, Sendable, Identifiable, Hashable {
    public let eventId: String?
    public let action: String?
    public let actionLabel: String?
    public let description: String?
    public let actorName: String?
    public let actorEmail: String?
    public let source: String?
    public let ip: String?
    public let envelopeStatus: String?
    public let documentSha256: String?
    public let createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case eventId = "id", action, actionLabel, description, actorName, actorEmail, source, ip, envelopeStatus, documentSha256, createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        eventId = c.platformLoose(PlatformText.self, .eventId)?.value
        action = c.platformLoose(String.self, .action)
        actionLabel = c.platformLoose(String.self, .actionLabel)
        description = c.platformLoose(String.self, .description)
        actorName = c.platformLoose(String.self, .actorName)
        actorEmail = c.platformLoose(String.self, .actorEmail)
        source = c.platformLoose(String.self, .source)
        ip = c.platformLoose(String.self, .ip)
        envelopeStatus = c.platformLoose(String.self, .envelopeStatus)
        documentSha256 = c.platformLoose(String.self, .documentSha256)
        createdAt = c.platformLoose(PlatformInstant.self, .createdAt)?.date
    }

    public var id: String { eventId ?? "\(action ?? "evento")-\(createdAt?.timeIntervalSince1970 ?? 0)" }
}

public struct OdsignEventsPage: Decodable, Sendable {
    public let items: [OdsignAuditEvent]
}

/// Contadores das situações, Excluídos e `unseen` (avisos de envelopes não abertos).
public struct OdsignCounts: Decodable, Sendable, Equatable {
    public let all: Int
    public let action: Int
    public let drafts: Int
    public let progress: Int
    public let completed: Int
    public let expiring: Int
    public let closed: Int
    public let deleted: Int
    public let unseen: Int

    enum CodingKeys: String, CodingKey { case all, action, drafts, progress, completed, expiring, closed, deleted, unseen }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func n(_ k: CodingKeys) -> Int { c.platformLoose(PlatformText.self, k)?.int ?? 0 }
        all = n(.all)
        action = n(.action)
        drafts = n(.drafts)
        progress = n(.progress)
        completed = n(.completed)
        expiring = n(.expiring)
        closed = n(.closed)
        deleted = n(.deleted)
        unseen = n(.unseen)
    }

    public func count(for situation: String) -> Int {
        switch situation {
        case "progress": progress
        case "expiring": expiring
        case "completed": completed
        case "drafts": drafts
        case "closed": closed
        case "deleted": deleted
        case "action": action
        default: all
        }
    }
}

public struct OdsignSyncResult: Decodable, Sendable, Equatable {
    public let imported: Int
    public let updated: Int

    enum CodingKeys: String, CodingKey { case imported, updated }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        imported = c.platformLoose(PlatformText.self, .imported)?.int ?? 0
        updated = c.platformLoose(PlatformText.self, .updated)?.int ?? 0
    }
}

public struct OdsignDeleteResult: Decodable, Sendable, Equatable {
    public let ok: Bool
    public let voided: Bool
    public let notice: String?
}

public struct OdsignArchiveResult: Decodable, Sendable {
    public struct Doc: Decodable, Sendable, Hashable {
        public let id: String
        public let description: String
        public let fileName: String?
    }

    public let document: Doc
    public let envelope: OdsignEnvelopeDetail
}

/// Filtros da lista (`Schemas::listQuery`).
public struct OdsignListQuery: Sendable, Equatable {
    public var folder = "all"
    public var q: String?
    public var status: [String] = []
    public var period = "all"
    public var sender = "all"
    public var contactId: String?
    public var matterId: String?
    public var sort = "updated"
    public var dir = "desc"
    public var limit = 30

    public init() {}

    public func items(cursor: String? = nil) -> [URLQueryItem] {
        var q = Query()
        q.add("folder", folder)
        q.add("q", self.q?.nilIfBlank)
        q.add("status", status.isEmpty ? nil : status.joined(separator: ","))
        q.add("period", period)
        q.add("sender", sender)
        q.add("contactId", contactId)
        q.add("matterId", matterId)
        q.add("sort", sort)
        q.add("dir", dir)
        q.add("limit", limit)
        q.add("cursor", cursor)
        return q.items
    }
}

/// Destinatário montado no Configurar envelope (o formato que `Schemas::envelope` valida).
public struct OdsignRecipientInput: Encodable, Sendable, Hashable {
    public struct AttachmentRequest: Encodable, Sendable, Hashable {
        public var name: String
        public var help: String?
        public var required: Bool

        public init(name: String, help: String?, required: Bool) {
            self.name = name
            self.help = help
            self.required = required
        }
    }

    public var name: String
    public var email: String?
    public var type: String
    public var routingOrder: Int?
    public var channel: String
    public var phone: String?
    public var authMethod: String?
    public var requireTaxId: Bool
    public var whatsappAuth: Bool
    public var smsAuth: Bool
    public var signAs: [String]
    public var signAsLabel: String?
    public var initials: Bool
    public var attachmentRequests: [AttachmentRequest]
    public var contactId: String?

    public init(name: String, email: String?, type: String, routingOrder: Int?, channel: String, phone: String?, authMethod: String?,
                requireTaxId: Bool, whatsappAuth: Bool, smsAuth: Bool, signAs: [String], signAsLabel: String?, initials: Bool,
                attachmentRequests: [AttachmentRequest], contactId: String?) {
        self.name = name
        self.email = email
        self.type = type
        self.routingOrder = routingOrder
        self.channel = channel
        self.phone = phone
        self.authMethod = authMethod
        self.requireTaxId = requireTaxId
        self.whatsappAuth = whatsappAuth
        self.smsAuth = smsAuth
        self.signAs = signAs
        self.signAsLabel = signAsLabel
        self.initials = initials
        self.attachmentRequests = attachmentRequests
        self.contactId = contactId
    }
}

/// Campo posicionado no documento (pontos PDF a partir do canto superior esquerdo).
public struct OdsignFieldInput: Encodable, Sendable, Hashable {
    public var recipientIndex: Int
    public var documentIndex: Int
    public var type: String
    public var page: Int
    public var x: Double
    public var y: Double
    public var width: Double?
    public var height: Double?
    public var required: Bool

    public init(recipientIndex: Int, documentIndex: Int, type: String, page: Int, x: Double, y: Double, width: Double?, height: Double?, required: Bool) {
        self.recipientIndex = recipientIndex
        self.documentIndex = documentIndex
        self.type = type
        self.page = page
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.required = required
    }
}

/// `payload` do `POST odsign/envelopes`. `documents`: `upload:<n>`, `document:<id>` ou `odsign:<id>` na ordem do envelope.
public struct OdsignEnvelopeDraft: Encodable, Sendable, Hashable {
    public var subject: String
    public var message: String?
    public var signingOrder: Bool
    public var send: Bool
    public var documents: [String]
    public var recipients: [OdsignRecipientInput]
    public var fields: [OdsignFieldInput]
    public var contactId: String?
    public var matterId: String?
    public var autoArchive: Bool?

    public init(subject: String, message: String?, signingOrder: Bool, send: Bool, documents: [String], recipients: [OdsignRecipientInput],
                fields: [OdsignFieldInput], contactId: String?, matterId: String?, autoArchive: Bool?) {
        self.subject = subject
        self.message = message
        self.signingOrder = signingOrder
        self.send = send
        self.documents = documents
        self.recipients = recipients
        self.fields = fields
        self.contactId = contactId
        self.matterId = matterId
        self.autoArchive = autoArchive
    }
}

/// Arquivo novo do envelope (multipart `files[]`).
public struct OdsignUpload: Sendable, Hashable {
    public var fileName: String
    public var data: Data
    public var mimeType: String

    public init(fileName: String, data: Data, mimeType: String) {
        self.fileName = fileName
        self.data = data
        self.mimeType = mimeType
    }
}

/// Documento já guardado no Orvya para incluir no envelope (`GET /documents`; links não entram).
public struct OdsignOrvyaDocument: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let description: String
    public let fileName: String?
    public let sizeBytes: Int?
    public let kind: String?

    enum CodingKeys: String, CodingKey { case id, description, fileName, sizeBytes, kind }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        description = c.platformLoose(String.self, .description) ?? ""
        fileName = c.platformLoose(String.self, .fileName)
        sizeBytes = c.platformLoose(PlatformText.self, .sizeBytes)?.int
        kind = c.platformLoose(String.self, .kind)
    }

    /// Nome no envelope: o arquivo, ou o documento padrão em PDF.
    public var name: String { fileName ?? "\(description).pdf" }
    public var fileExtension: String { (name as NSString).pathExtension.lowercased() }
}

/// Dados do contato para preencher um destinatário.
public struct OdsignContactPrefill: Sendable, Hashable {
    public let id: String
    public let name: String
    public let email: String?
    public let phone: String?
}
