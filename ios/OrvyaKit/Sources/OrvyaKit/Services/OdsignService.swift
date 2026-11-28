import Foundation

/// Assinaturas eletrônicas ODSign do escritório (`backend/app/Modules/Odsign/routes.php`).
public struct OdsignService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    private func envelopePath(_ id: String, _ suffix: String = "") -> String {
        "/odsign/envelopes/\(PlatformPath.segment(id))\(suffix)"
    }

    // MARK: - Conexão

    /// `refresh`: relê o plano no ODSign (no máximo a cada 5 min), como as configurações abertas no web.
    public func connection(refresh: Bool = false) async throws -> OdsignConnection {
        try await client.send(.get("/odsign/connection", query: refresh ? [URLQueryItem(name: "atualizar", value: "1")] : []))
    }

    /// Arquivamento automático do PDF assinado (administradores).
    public func saveConnection(autoArchive: Bool) async throws -> OdsignConnection {
        struct Body: Encodable { let autoArchive: Bool }
        return try await client.send(.put("/odsign/connection", Body(autoArchive: autoArchive)))
    }

    /// "Atualizar dados": relê a conta, o plano e o uso no ODSign.
    public func refreshConnection() async throws -> OdsignConnection {
        try await client.send(.post("/odsign/connection/test"))
    }

    public func disconnect() async throws -> OdsignConnection {
        try await client.send(.delete("/odsign/connection"))
    }

    // MARK: - Conectar com ODSign (OAuth 2.0 + PKCE)

    /// `mode`: connect, signup ou switch. A volta (`odsign/oauth/callback`) exige o cookie da mesma sessão no navegador.
    public func oauthStart(mode: String = "connect") async throws -> OdsignOAuthStart {
        struct Body: Encodable { let mode: String }
        return try await client.send(.post("/odsign/oauth/start", Body(mode: mode)))
    }

    public func oauthAttempt(id: String) async throws -> OdsignOAuthAttempt {
        try await client.send(.get("/odsign/oauth/attempts/\(PlatformPath.segment(id))"))
    }

    public func oauthConfirm(id: String) async throws -> OdsignOAuthAttempt {
        try await client.send(.post("/odsign/oauth/attempts/\(PlatformPath.segment(id))/confirm"))
    }

    public func oauthCancel(id: String) async throws -> OdsignOAuthAttempt {
        try await client.send(.post("/odsign/oauth/attempts/\(PlatformPath.segment(id))/cancel"))
    }

    // MARK: - Envelopes

    public func envelopes(_ query: OdsignListQuery, cursor: String? = nil) async throws -> Page<OdsignEnvelope> {
        try await client.send(.get("/odsign/envelopes", query: query.items(cursor: cursor)))
    }

    public func counts() async throws -> OdsignCounts {
        try await client.send(.get("/odsign/envelopes/counts"))
    }

    /// CSV da lista filtrada (até 5.000 envelopes).
    public func exportCSV(_ query: OdsignListQuery) async throws -> DownloadedFile {
        var items = query.items()
        items.removeAll { $0.name == "limit" || $0.name == "cursor" }
        return try await client.download(.get("/odsign/envelopes/export", query: items), fallbackName: "envelopes-odsign.csv")
    }

    /// Conferência com o ODSign (botão Atualizar).
    public func sync() async throws -> OdsignSyncResult {
        try await client.send(.post("/odsign/sync"))
    }

    public func envelope(id: String) async throws -> OdsignEnvelopeDetail {
        try await client.send(.get(envelopePath(id)))
    }

    /// Cria no ODSign: `send` envia para assinatura; sem ele, salva como rascunho lá.
    public func create(_ draft: OdsignEnvelopeDraft, uploads: [OdsignUpload]) async throws -> OdsignEnvelopeDetail {
        var form = MultipartForm()
        let payload = (try? OrvyaJSON.encoder().encode(draft)) ?? Data("{}".utf8)
        form.add("payload", String(decoding: payload, as: UTF8.self))
        for u in uploads { form.addFile("files[]", data: u.data, fileName: u.fileName, mimeType: u.mimeType) }
        return try await client.send(Endpoint(.post, "/odsign/envelopes", body: .multipart(form)))
    }

    /// Vínculos no Orvya: campo `nil` fica como está; `PlatformNullable(nil)` desvincula.
    public func link(id: String, contactId: PlatformNullable<String>?, matterId: PlatformNullable<String>?, autoArchive: Bool?) async throws -> OdsignEnvelopeDetail {
        struct Body: Encodable {
            let contactId: PlatformNullable<String>?
            let matterId: PlatformNullable<String>?
            let autoArchive: Bool?
        }
        return try await client.send(.patch(envelopePath(id), Body(contactId: contactId, matterId: matterId, autoArchive: autoArchive)))
    }

    public func send(id: String) async throws -> OdsignEnvelopeDetail {
        try await client.send(.post(envelopePath(id, "/send")))
    }

    public func resend(id: String) async throws -> OdsignEnvelopeDetail {
        try await client.send(.post(envelopePath(id, "/resend")))
    }

    public func void(id: String, reason: String) async throws -> OdsignEnvelopeDetail {
        struct Body: Encodable { let reason: String }
        return try await client.send(.post(envelopePath(id, "/void"), Body(reason: reason)))
    }

    /// Exclui do Orvya (vai para Excluídos). Em curso, exige `reason`: anula no ODSign antes.
    public func delete(id: String, reason: String? = nil) async throws -> OdsignDeleteResult {
        struct Body: Encodable { let reason: String? }
        return try await client.send(Endpoint(.delete, envelopePath(id), body: .encode(Body(reason: reason))))
    }

    public func restore(id: String) async throws -> OdsignEnvelopeDetail {
        try await client.send(.post(envelopePath(id, "/restore")))
    }

    /// Trilha de auditoria do ODSign.
    public func events(id: String) async throws -> [OdsignAuditEvent] {
        let page: OdsignEventsPage = try await client.send(.get(envelopePath(id, "/events")))
        return page.items
    }

    /// Arquivos do envelope concluído: signed, original, package, final, certificate, timestamp.
    public func download(id: String, kind: String, fallbackName: String = "documento.pdf") async throws -> DownloadedFile {
        try await client.download(.get(envelopePath(id, "/documents/\(PlatformPath.segment(kind))")), fallbackName: fallbackName)
    }

    /// Guarda o documento assinado (ou a trilha completa) nos documentos do Orvya.
    public func archive(id: String, kind: String = "signed", description: String? = nil) async throws -> OdsignArchiveResult {
        struct Body: Encodable { let kind: String; let description: String? }
        return try await client.send(.post(envelopePath(id, "/archive"), Body(kind: kind, description: description)))
    }

    // MARK: - Apoio do Configurar envelope

    /// Documentos do Orvya (arquivos e documentos padrão) para incluir no envelope.
    public func orvyaDocuments(search: String?, limit: Int = 30) async throws -> [OdsignOrvyaDocument] {
        var q = Query()
        q.add("q", search?.nilIfBlank)
        q.add("limit", limit)
        let page: Page<OdsignOrvyaDocument> = try await client.send(.get("/documents", query: q.items))
        return page.items.filter { $0.kind != "LINK" }
    }

    /// Nome, primeiro e-mail e primeiro telefone do contato (`GET /contacts/{id}`), para o destinatário.
    public func contactPrefill(id: String) async throws -> OdsignContactPrefill {
        let c: JSONValue = try await client.send(.get("/contacts/\(PlatformPath.segment(id))"))
        return OdsignContactPrefill(
            id: id, name: c["name"]?.stringValue ?? "",
            email: c["emails"]?.arrayValue?.first?["address"]?.stringValue,
            phone: c["phones"]?.arrayValue?.first?["number"]?.stringValue)
    }
}
