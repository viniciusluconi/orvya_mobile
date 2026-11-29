import Foundation

/// Meu perfil (`/me/*`, `/me/whatsapp`, `/auth/google/link`, `/public/settings`). Senha, celular, sessões e troca de
/// escritório ficam no `AuthService`.
public struct AccountProfileService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func profile() async throws -> MyProfile {
        try await client.send(.get("/me/profile"))
    }

    public func updateProfile(name: String, nickname: String?) async throws -> MyProfile {
        struct Body: Encodable {
            let name: String
            let nickname: String?
            func encode(to encoder: Encoder) throws {
                enum K: String, CodingKey { case name, nickname }
                var c = encoder.container(keyedBy: K.self)
                try c.encode(name, forKey: .name)
                try c.encode(nickname, forKey: .nickname)
            }
        }
        return try await client.send(.put("/me/profile", Body(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                                             nickname: nickname?.nilIfBlank)))
    }

    /// Foto do perfil: JPG, PNG ou WEBP de até 5 MB (`POST /me/photo`, multipart `file`).
    public func uploadPhoto(data: Data, fileName: String, mimeType: String) async throws {
        var form = MultipartForm()
        form.addFile("file", data: data, fileName: fileName, mimeType: mimeType)
        try await client.execute(Endpoint(.post, "/me/photo", body: .multipart(form)))
    }

    public func removePhoto() async throws {
        try await client.execute(.delete("/me/photo"))
    }

    /// Imagem da própria foto (404 sem foto).
    public func photo() async throws -> DownloadedFile {
        try await client.download(.get("/me/photo"), fallbackName: "foto")
    }

    /// Foto de outro membro do escritório (avatares).
    public func userPhoto(userId: String) async throws -> DownloadedFile {
        try await client.download(.get("/users/\(userId)/photo"), fallbackName: "foto")
    }

    public func preferences() async throws -> AccountPreferences {
        try await client.send(.get("/me/preferences"))
    }

    /// Grava o fuso e/ou as preferências de notificação (o servidor mescla com as gravadas).
    public func updatePreferences(timezone: String? = nil, notificationPrefs: JSONValue? = nil) async throws -> AccountPreferences {
        struct Body: Encodable { let timezone: String?; let notificationPrefs: JSONValue? }
        return try await client.send(.put("/me/preferences", Body(timezone: timezone, notificationPrefs: notificationPrefs)))
    }

    public func privacy() async throws -> PrivacySettings {
        try await client.send(.get("/me/privacy"))
    }

    public func updatePrivacy(adMeasurementOptOut: Bool) async throws -> PrivacySettings {
        struct Body: Encodable { let adMeasurementOptOut: Bool }
        return try await client.send(.put("/me/privacy", Body(adMeasurementOptOut: adMeasurementOptOut)))
    }

    public func whatsApp() async throws -> WhatsAppConsent {
        try await client.send(.get("/me/whatsapp"))
    }

    public func updateWhatsApp(account: Bool? = nil, marketing: Bool? = nil) async throws -> WhatsAppConsent {
        struct Body: Encodable { let account: Bool?; let marketing: Bool? }
        return try await client.send(.put("/me/whatsapp", Body(account: account, marketing: marketing)))
    }

    /// Desconecta a conta Google (pede a senha atual). Conectar depende do navegador com o cookie da sessão e fica no web.
    /// Meu perfil › Segurança › Conectar ID Apple: identity token e authorization code da Apple, com a senha atual.
    public func linkApple(identityToken: String, authorizationCode: String?, password: String) async throws {
        struct Body: Encodable { let identityToken: String; let authorizationCode: String?; let password: String }
        try await client.execute(.post("/auth/apple/link", Body(identityToken: identityToken, authorizationCode: authorizationCode, password: password)))
    }

    public func unlinkApple(password: String) async throws {
        struct Body: Encodable { let password: String }
        try await client.execute(Endpoint(.delete, "/auth/apple/link", body: .encode(Body(password: password))))
    }

    public func unlinkGoogle(password: String) async throws {
        struct Body: Encodable { let password: String }
        try await client.execute(Endpoint(.delete, "/auth/google/link", body: .encode(Body(password: password))))
    }

    public func publicSettings() async throws -> PublicSettings {
        try await client.send(.get("/public/settings"))
    }
}
