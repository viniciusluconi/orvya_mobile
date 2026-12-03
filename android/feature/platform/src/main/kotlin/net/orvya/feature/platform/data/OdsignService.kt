package net.orvya.feature.platform.data

import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.MultipartForm
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Page
import net.orvya.kit.arrayValue
import net.orvya.kit.get
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.nilIfBlank
import net.orvya.kit.query
import net.orvya.kit.stringValue

/**
 * Valor de vínculo num PATCH parcial (o `PlatformNullable` do iOS): `null` no parâmetro deixa o campo como está; um
 * [linkValue] com `null` desvincula (manda `null` explícito).
 */
fun linkValue(id: String?): JsonElement = id?.let { JsonPrimitive(it) } ?: JsonNull

/** Assinaturas eletrônicas ODSign do escritório (`backend/app/Modules/Odsign/routes.php`). */
class OdsignService(private val client: ApiClient) {
    private fun envelopePath(id: String, suffix: String = "") = "/odsign/envelopes/$id$suffix"

    // MARK: - Conexão

    /** `refresh`: relê o plano no ODSign (no máximo a cada 5 min), como as configurações abertas no web. */
    suspend fun connection(refresh: Boolean = false): OdsignConnection =
        client.send(Endpoint.get("/odsign/connection", if (refresh) listOf("atualizar" to "1") else emptyList()))

    /** Arquivamento automático do PDF assinado (administradores). */
    suspend fun saveConnection(autoArchive: Boolean): OdsignConnection =
        client.send(Endpoint.put("/odsign/connection", jsonObjectOf("autoArchive" to autoArchive)))

    /** "Atualizar dados": relê a conta, o plano e o uso no ODSign. */
    suspend fun refreshConnection(): OdsignConnection = client.send(Endpoint.post("/odsign/connection/test"))

    suspend fun disconnect(): OdsignConnection = client.send(Endpoint.delete("/odsign/connection"))

    // MARK: - Conectar com ODSign (OAuth 2.0 + PKCE)

    /** `mode`: connect, signup ou switch. A volta (`odsign/oauth/callback`) exige o cookie da mesma sessão no navegador. */
    suspend fun oauthStart(mode: String = "connect"): OdsignOAuthStart =
        client.send(Endpoint.post("/odsign/oauth/start", jsonObjectOf("mode" to mode)))

    suspend fun oauthAttempt(id: String): OdsignOAuthAttempt = client.send(Endpoint.get("/odsign/oauth/attempts/$id"))

    suspend fun oauthConfirm(id: String): OdsignOAuthAttempt = client.send(Endpoint.post("/odsign/oauth/attempts/$id/confirm"))

    suspend fun oauthCancel(id: String): OdsignOAuthAttempt = client.send(Endpoint.post("/odsign/oauth/attempts/$id/cancel"))

    // MARK: - Envelopes

    suspend fun envelopes(query: OdsignListQuery, cursor: String? = null): Page<OdsignEnvelope> =
        client.send(Endpoint.get("/odsign/envelopes", query.items(cursor)))

    suspend fun counts(): OdsignCounts = client.send(Endpoint.get("/odsign/envelopes/counts"))

    /** CSV da lista filtrada (até 5.000 envelopes). */
    suspend fun exportCSV(query: OdsignListQuery): DownloadedFile {
        val items = query.items().filter { it.first != "limit" && it.first != "cursor" }
        return client.download(Endpoint.get("/odsign/envelopes/export", items), "envelopes-odsign.csv")
    }

    /** Conferência com o ODSign (puxar a lista). */
    suspend fun sync(): OdsignSyncResult = client.send(Endpoint.post("/odsign/sync"))

    suspend fun envelope(id: String): OdsignEnvelopeDetail = client.send(Endpoint.get(envelopePath(id)))

    /** Cria no ODSign: `send` envia para assinatura; sem ele, salva como rascunho lá. */
    suspend fun create(draft: OdsignEnvelopeDraft, uploads: List<OdsignUpload>): OdsignEnvelopeDetail {
        val form = MultipartForm()
        form.add("payload", OrvyaJson.encodeToString(draft))
        uploads.forEach { form.addFile("files[]", it.data, it.fileName, it.mimeType) }
        return client.send(Endpoint.multipart(HttpMethod.POST, "/odsign/envelopes", form))
    }

    /** Vínculos no Orvya: parâmetro `null` fica como está; [linkValue] com `null` desvincula. */
    suspend fun link(id: String, contactId: JsonElement?, matterId: JsonElement?, autoArchive: Boolean?): OdsignEnvelopeDetail =
        client.send(Endpoint.patch(envelopePath(id), jsonObjectOf("contactId" to contactId, "matterId" to matterId, "autoArchive" to autoArchive)))

    suspend fun send(id: String): OdsignEnvelopeDetail = client.send(Endpoint.post(envelopePath(id, "/send")))

    suspend fun resend(id: String): OdsignEnvelopeDetail = client.send(Endpoint.post(envelopePath(id, "/resend")))

    suspend fun void(id: String, reason: String): OdsignEnvelopeDetail =
        client.send(Endpoint.post(envelopePath(id, "/void"), jsonObjectOf("reason" to reason)))

    /** Exclui do Orvya (vai para Excluídos). Em curso, exige `reason`: anula no ODSign antes. */
    suspend fun delete(id: String, reason: String? = null): OdsignDeleteResult =
        client.send(Endpoint.delete(envelopePath(id), jsonObjectOf("reason" to reason)))

    suspend fun restore(id: String): OdsignEnvelopeDetail = client.send(Endpoint.post(envelopePath(id, "/restore")))

    /** Trilha de auditoria do ODSign. */
    suspend fun events(id: String): List<OdsignAuditEvent> =
        client.send<OdsignEventsPage>(Endpoint.get(envelopePath(id, "/events"))).items

    /** Arquivos do envelope concluído: signed, original, package, final, certificate, timestamp. */
    suspend fun download(id: String, kind: String, fallbackName: String = "documento.pdf"): DownloadedFile =
        client.download(Endpoint.get(envelopePath(id, "/documents/$kind")), fallbackName)

    /** Guarda o documento assinado (ou a trilha completa) nos documentos do Orvya. */
    suspend fun archive(id: String, kind: String = "signed", description: String? = null): OdsignArchiveResult =
        client.send(Endpoint.post(envelopePath(id, "/archive"), jsonObjectOf("kind" to kind, "description" to description)))

    // MARK: - Apoio do Configurar envelope

    /** Documentos do Orvya (arquivos e documentos padrão) para incluir no envelope. */
    suspend fun orvyaDocuments(search: String?, limit: Int = 30): List<OdsignOrvyaDocument> {
        val page: Page<OdsignOrvyaDocument> = client.send(Endpoint.get("/documents", query { add("q", search.nilIfBlank); add("limit", limit) }))
        return page.items.filter { it.kind != "LINK" }
    }

    /** Nome, primeiro e-mail e primeiro telefone do contato (`GET /contacts/{id}`), para o destinatário. */
    suspend fun contactPrefill(id: String): OdsignContactPrefill {
        val c: JsonElement = client.send(Endpoint.get("/contacts/$id"))
        return OdsignContactPrefill(
            id = id,
            name = c["name"].stringValue ?: "",
            email = c["emails"].arrayValue?.firstOrNull()?.get("address").stringValue,
            phone = c["phones"].arrayValue?.firstOrNull()?.get("number").stringValue,
        )
    }
}
