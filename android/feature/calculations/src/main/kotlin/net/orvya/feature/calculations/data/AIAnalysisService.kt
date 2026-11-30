package net.orvya.feature.calculations.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import net.orvya.kit.ApiClient
import net.orvya.kit.BR
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.Query
import net.orvya.kit.SaoPaulo
import net.orvya.kit.get
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.nilIfBlank
import net.orvya.kit.stringValue

/** Análise com IA (`/ai-analyses`), configurações da IA do escritório e o saldo de créditos (somente leitura). */
class AIAnalysisService(private val client: ApiClient) {

    /** Opções da minuta (`DRAFT`) e da pesquisa (`CASE_LAW`). */
    data class Options(
        val type: String? = null,
        val instructions: String? = null,
        val documentIds: List<String>? = null,
        val templateId: String? = null,
        val question: String? = null,
    ) {
        fun toJson(): JsonObject = jsonObjectOf(
            "type" to type,
            "instructions" to instructions,
            "documentIds" to documentIds,
            // A minuta envia `templateId: null` quando não há modelo (como o web).
            "templateId" to if (type != null) (templateId ?: JsonNull) else null,
            "question" to question,
        )
    }

    /** Pede a análise (ou recebe a em andamento / a pronta sem mudança). `refresh` pede outra e cobra de novo. */
    suspend fun request(kind: AIKind, subjectId: String, refresh: Boolean = false, options: Options? = null): AIAnalysis =
        client.send(Endpoint.post("/ai-analyses", jsonObjectOf("kind" to kind.raw, "id" to subjectId, "refresh" to refresh, "options" to options?.toJson())))

    /** A mais recente do item e o motivo do bloqueio; consulte a cada 2 s enquanto estiver pendente. */
    suspend fun latest(kind: AIKind, subjectId: String): AILatest =
        client.send(Endpoint.get("/ai-analyses/latest", Query().add("kind", kind.raw).add("id", subjectId)))

    suspend fun get(id: String): AIAnalysis = client.send(Endpoint.get("/ai-analyses/$id"))

    /** Avaliação (`UP`, `DOWN` ou `null` para retirar). */
    suspend fun feedback(id: String, value: String?): AIAnalysis =
        client.send(Endpoint.put("/ai-analyses/$id/feedback", jsonObjectOf("value" to (value ?: JsonNull))))

    /** Explicação do andamento: grava o texto revisado e, com `publish`, publica no Portal do Cliente. */
    suspend fun saveClientText(id: String, text: String, publish: Boolean): AIAnalysis =
        client.send(Endpoint.put("/ai-analyses/$id/client-text", jsonObjectOf("text" to text, "publish" to publish)))

    /** Tira a explicação do Portal do Cliente. */
    suspend fun unpublish(id: String): AIAnalysis = client.send(Endpoint(HttpMethod.DELETE, "/ai-analyses/$id/publication"))

    /** Salva a minuta pronta como documento do processo. */
    suspend fun saveDraftDocument(id: String): AIDraftSaved = client.send(Endpoint.post("/ai-analyses/$id/document"))

    suspend fun officeSettings(): AIOfficeSettings = client.send(Endpoint.get("/office/ai-analysis"))

    /** Saldo e extrato de créditos (`{active:false}` sem a cobrança por créditos). */
    suspend fun credits(): AICreditsSummary = client.send(Endpoint.get("/office/ai-credits"))

    // MARK: - Itens para analisar

    @Serializable
    private data class CursorPage(val items: List<JsonElement> = emptyList(), val nextCursor: String? = null)

    /** Documentos que a pessoa vê (`GET /documents`), para a leitura/revisão ou como base da minuta. */
    suspend fun documents(query: String?, matterId: String? = null, limit: Int = 30): List<AISubjectItem> {
        val q = Query().add("q", query.nilIfBlank).add("matterId", matterId).add("limit", limit)
        val page = client.send<CursorPage>(Endpoint.get("/documents", q))
        return page.items.mapNotNull { d ->
            val id = d["id"].stringValue ?: return@mapNotNull null
            val kind = d["kind"].stringValue
            val file = d["fileName"].stringValue
            AISubjectItem(
                id, AISubjectKind.DOCUMENT, d["description"].stringValue ?: file ?: "Documento",
                d["matter"]["title"].stringValue ?: file,
                AISubjectItem.isReadable(kind, file, d["mimeType"].stringValue),
            )
        }
    }

    /** Publicações recebidas (`GET /publications`), com o plano `publications` e o acesso do perfil. */
    suspend fun publications(query: String?, limit: Int = 30): List<AISubjectItem> {
        val q = Query().add("q", query.nilIfBlank).add("limit", limit)
        val page = client.send<CursorPage>(Endpoint.get("/publications", q))
        return page.items.mapNotNull { p ->
            val id = p["id"].stringValue ?: return@mapNotNull null
            val date = p["publishedAt"].stringValue?.let { OrvyaInstant.parse(it) }?.let { BR.date(it, SaoPaulo) }
            val title = p["cnjNumber"].stringValue?.let { BR.cnj(it) } ?: p["source"].stringValue ?: "Publicação"
            val content = (p["content"].stringValue ?: "").take(120)
            AISubjectItem(id, AISubjectKind.PUBLICATION, listOfNotNull(date, title).joinToString(" · "), content.ifEmpty { null })
        }
    }

    /** Andamentos do processo (`GET /matters/{id}/movements`), para a explicação ao cliente. */
    suspend fun movements(matterId: String, query: String? = null, limit: Int = 30): List<AISubjectItem> {
        val q = Query().add("q", query.nilIfBlank).add("limit", limit)
        val page = client.send<CursorPage>(Endpoint.get("/matters/$matterId/movements", q))
        return page.items.mapNotNull { m ->
            val id = m["id"].stringValue ?: return@mapNotNull null
            val whenText = m["occurredAt"].stringValue?.let { OrvyaInstant.parse(it) }?.let { BR.dateTime(it, SaoPaulo) }
            val text = AIText.plain(m["description"].stringValue ?: m["title"].stringValue ?: m["contentHtml"].stringValue ?: "")
            AISubjectItem(id, AISubjectKind.MOVEMENT, whenText ?: "Andamento", text.ifEmpty { null }?.take(160))
        }
    }

    data class Template(val id: String, val title: String)

    /** Modelos do escritório para a minuta (`GET /document-templates`). */
    suspend fun templates(): List<Template> {
        val raw = client.send<JsonElement>(Endpoint.get("/document-templates"))
        val list = (raw as? JsonArray) ?: (raw["items"] as? JsonArray) ?: emptyList()
        return list.mapNotNull { t ->
            val id = t["id"].stringValue ?: return@mapNotNull null
            Template(id, t["title"].stringValue ?: "Modelo")
        }
    }
}
