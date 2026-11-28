import Foundation

/// Configurações do escritório (`/office/*` com `admin.access`), tabelas de títulos, feriados e o cartão da IA.
public struct OfficeAdminService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: Escritório

    public func office() async throws -> OfficeData {
        try await client.send(.get("/office"))
    }

    public func updateOffice(_ input: OfficeUpdate) async throws -> OfficeData {
        try await client.send(.put("/office", input))
    }

    public func logo() async throws -> DownloadedFile {
        try await client.download(.get("/office/logo"), fallbackName: "logotipo")
    }

    /// PNG, JPG ou GIF de até 1 MB.
    public func uploadLogo(data: Data, fileName: String, mimeType: String) async throws {
        var form = MultipartForm()
        form.addFile("file", data: data, fileName: fileName, mimeType: mimeType)
        try await client.execute(Endpoint(.post, "/office/logo", body: .multipart(form)))
    }

    public func removeLogo() async throws {
        try await client.execute(.delete("/office/logo"))
    }

    public func usage() async throws -> OfficeUsage {
        try await client.send(.get("/office/usage"))
    }

    // MARK: Usuários

    public func members(query: String? = nil, activeOnly: Bool = false) async throws -> [OfficeMember] {
        var q = Query()
        q.add("q", query?.nilIfBlank)
        if activeOnly { q.add("activeOnly", true) }
        return try await client.send(.get("/office/members", query: q.items))
    }

    public func invite(_ input: MemberInvite) async throws -> OfficeMember {
        try await client.send(.post("/office/members", input))
    }

    public func updateMember(id: String, _ input: MemberUpdate) async throws -> OfficeMember {
        try await client.send(.patch("/office/members/\(id)", input))
    }

    /// Remove o vínculo; os registros ficam e as responsabilidades vão para um administrador.
    public func removeMember(id: String) async throws {
        try await client.execute(.delete("/office/members/\(id)"))
    }

    public func resendInvite(memberId: String) async throws {
        try await client.execute(.post("/office/members/\(memberId)/resend-invite"))
    }

    // MARK: Clientes do portal (plano `customerPortal`)

    public func portalClients(query: String? = nil) async throws -> [OfficeMember] {
        var q = Query()
        q.add("q", query?.nilIfBlank)
        return try await client.send(.get("/office/portal-clients", query: q.items))
    }

    public func invitePortalClient(contactId: String, email: String) async throws -> OfficeMember {
        struct Body: Encodable { let contactId: String; let email: String }
        return try await client.send(.post("/office/portal-clients", Body(contactId: contactId, email: email.trimmingCharacters(in: .whitespaces))))
    }

    public func setPortalClientStatus(id: String, _ status: MemberStatus) async throws {
        struct Body: Encodable { let status: String }
        try await client.execute(.patch("/office/portal-clients/\(id)", Body(status: status.rawValue)))
    }

    public func resendPortalInvite(id: String) async throws {
        try await client.execute(.post("/office/portal-clients/\(id)/resend-invite"))
    }

    /// Primeiro e-mail do contato, para preencher o convite do portal (`GET /contacts/{id}`).
    public func contactFirstEmail(contactId: String) async throws -> String? {
        let contact: JSONValue = try await client.send(.get("/contacts/\(contactId)"))
        return contact["emails"]?.arrayValue?.first?["address"]?.stringValue
    }

    // MARK: Equipes

    public func teams() async throws -> [OfficeTeam] {
        try await client.send(.get("/office/teams"))
    }

    public func team(id: String) async throws -> OfficeTeam {
        try await client.send(.get("/office/teams/\(id)"))
    }

    public func createTeam(name: String, memberIds: [String]) async throws -> OfficeTeam {
        struct Body: Encodable { let name: String; let memberIds: [String] }
        return try await client.send(.post("/office/teams", Body(name: name.trimmingCharacters(in: .whitespacesAndNewlines), memberIds: memberIds)))
    }

    public func updateTeam(id: String, name: String, memberIds: [String]) async throws -> OfficeTeam {
        struct Body: Encodable { let name: String; let memberIds: [String] }
        return try await client.send(.put("/office/teams/\(id)", Body(name: name.trimmingCharacters(in: .whitespacesAndNewlines), memberIds: memberIds)))
    }

    public func deleteTeam(id: String) async throws {
        try await client.execute(.delete("/office/teams/\(id)"))
    }

    // MARK: Segurança

    public func officeSessions() async throws -> [OfficeSession] {
        try await client.send(.get("/office/security/sessions"))
    }

    /// Encerra as sessões de todos os membros, menos a atual.
    public func logoutAll() async throws -> Int {
        struct R: Decodable { let revoked: Int }
        let r: R = try await client.send(.post("/office/security/logout-all"))
        return r.revoked
    }

    // MARK: Zona de perigo

    /// Exclui lançamentos, transferências e faturas (`confirm: "LIMPAR"`).
    public func cleanupFinancial() async throws -> JSONValue {
        struct Body: Encodable { let confirm: String }
        return try await client.send(.post("/office/maintenance/cleanup-financial", Body(confirm: "LIMPAR")))
    }

    /// Exclui processos, contatos, atividades, documentos e financeiro (`confirm`: o nome do escritório).
    public func cleanupAccount(officeName: String) async throws -> JSONValue {
        struct Body: Encodable { let confirm: String }
        return try await client.send(.post("/office/maintenance/cleanup-account", Body(confirm: officeName)))
    }

    // MARK: Tabelas de títulos

    public func titleItems(_ type: TitleItemType) async throws -> [OfficeTitleItem] {
        try await client.send(.get("/activity-title-items/\(type.rawValue)"))
    }

    public func createTitleItem(_ type: TitleItemType, name: String, defaultDescription: String?) async throws -> OfficeTitleItem {
        try await client.send(.post("/activity-title-items/\(type.rawValue)", TitleItemBody(name: name, defaultDescription: defaultDescription)))
    }

    public func updateTitleItem(_ type: TitleItemType, id: String, name: String, defaultDescription: String?) async throws -> OfficeTitleItem {
        try await client.send(.put("/activity-title-items/\(type.rawValue)/\(id)", TitleItemBody(name: name, defaultDescription: defaultDescription)))
    }

    public func deleteTitleItem(_ type: TitleItemType, id: String) async throws {
        try await client.execute(.delete("/activity-title-items/\(type.rawValue)/\(id)"))
    }

    struct TitleItemBody: Encodable {
        let name: String
        let defaultDescription: String?

        init(name: String, defaultDescription: String?) {
            self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            self.defaultDescription = defaultDescription?.nilIfBlank
        }

        func encode(to encoder: Encoder) throws {
            enum K: String, CodingKey { case name, defaultDescription }
            var c = encoder.container(keyedBy: K.self)
            try c.encode(name, forKey: .name)
            try c.encode(defaultDescription, forKey: .defaultDescription)
        }
    }

    // MARK: Feriados

    public func holidays(year: Int) async throws -> [OfficeHoliday] {
        var q = Query()
        q.add("year", year)
        return try await client.send(.get("/holidays", query: q.items))
    }

    public func createHoliday(_ input: HolidayInput) async throws {
        try await client.execute(.post("/holidays", input))
    }

    public func deleteHoliday(id: String) async throws {
        try await client.execute(.delete("/holidays/\(id)"))
    }

    // MARK: Análise com IA

    public func aiSettings() async throws -> OfficeAiSettings {
        try await client.send(.get("/office/ai-analysis"))
    }

    public func aiCredits() async throws -> OfficeAiCredits {
        try await client.send(.get("/office/ai-credits"))
    }
}
