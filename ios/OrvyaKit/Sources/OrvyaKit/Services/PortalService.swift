import Foundation

/// Portal do Cliente (`backend/app/Modules/Portal/routes.php`): as 9 rotas da sessão `PORTAL`.
public struct PortalService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func me() async throws -> PortalMe {
        try await client.send(.get("/portal/me"))
    }

    public func matters() async throws -> [PortalMatter] {
        try await client.send(.get("/portal/matters"))
    }

    public func matter(id: String) async throws -> PortalMatterDetail {
        try await client.send(.get("/portal/matters/\(PlatformPath.segment(id))"))
    }

    /// Documentos compartilhados fora de um processo do cliente.
    public func documents() async throws -> [PortalDocument] {
        try await client.send(.get("/portal/documents"))
    }

    public func invoices() async throws -> [PortalInvoice] {
        try await client.send(.get("/portal/invoices"))
    }

    public func news() async throws -> [PortalNewsItem] {
        try await client.send(.get("/portal/news"))
    }

    public func profile() async throws -> PortalProfile {
        try await client.send(.get("/portal/profile"))
    }

    public func updateProfile(_ update: PortalProfileUpdate) async throws -> PortalProfile {
        try await client.send(.put("/portal/profile", update))
    }

    /// Arquivo do documento (o padrão sai em PDF). Documento do tipo link: abrir `PortalDocument.url`.
    public func download(documentId: String, fallbackName: String = "documento") async throws -> DownloadedFile {
        try await client.download(.get("/portal/documents/\(PlatformPath.segment(documentId))/download"), fallbackName: fallbackName)
    }
}
