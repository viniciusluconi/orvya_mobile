package net.orvya.feature.platform.data

import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint

/** Portal do Cliente (`backend/app/Modules/Portal/routes.php`): as 9 rotas da sessão `PORTAL`. */
class PortalService(private val client: ApiClient) {
    suspend fun me(): PortalMe = client.send(Endpoint.get("/portal/me"))

    suspend fun matters(): List<PortalMatter> = client.send(Endpoint.get("/portal/matters"))

    suspend fun matter(id: String): PortalMatterDetail = client.send(Endpoint.get("/portal/matters/$id"))

    /** Documentos compartilhados fora de um processo do cliente. */
    suspend fun documents(): List<PortalDocument> = client.send(Endpoint.get("/portal/documents"))

    suspend fun invoices(): List<PortalInvoice> = client.send(Endpoint.get("/portal/invoices"))

    suspend fun news(): List<PortalNewsItem> = client.send(Endpoint.get("/portal/news"))

    suspend fun profile(): PortalProfile = client.send(Endpoint.get("/portal/profile"))

    suspend fun updateProfile(update: PortalProfileUpdate): PortalProfile = client.send(Endpoint.put("/portal/profile", update))

    /** Arquivo do documento (o padrão sai em PDF). Documento do tipo link: abrir `PortalDocument.url`. */
    suspend fun download(documentId: String, fallbackName: String = "documento"): DownloadedFile =
        client.download(Endpoint.get("/portal/documents/$documentId/download"), fallbackName)
}
