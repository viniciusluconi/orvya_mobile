@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.contacts.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.BR
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.Query
import net.orvya.kit.nilIfBlank

// Modelos do módulo Documentos (`backend/app/Modules/Documents`, `frontend/apps/web/src/modules/documents/types.ts`).

/** Documento do escritório (`DocumentItem` do web): arquivo, link ou documento padrão (HTML ou gerado de modelo). */
@Serializable
internal data class DocumentRecord(
    val id: String,
    val kind: String = "FILE",
    val description: String = "",
    val url: String? = null,
    val fileName: String? = null,
    val mimeType: String? = null,
    @Serializable(with = FlexIntSerializer::class) val sizeBytes: Int? = null,
    val templateId: String? = null,
    @Serializable(with = TolerantTemplateLink::class) val template: TemplateLink? = null,
    /** Só em `GET /documents/{id}` e nas respostas das mutações. */
    val contentHtml: String? = null,
    val matterId: String? = null,
    @Serializable(with = TolerantMatterLink::class) val matter: MatterLink? = null,
    val consultationId: String? = null,
    @Serializable(with = TolerantConsultationLink::class) val consultation: ConsultationLink? = null,
    val contactId: String? = null,
    @Serializable(with = TolerantContactLink::class) val contact: ContactLink? = null,
    val responsibleId: String? = null,
    val createdById: String? = null,
    @Serializable(with = FlexBoolSerializer::class) val shareWithClient: Boolean = false,
    @Serializable(with = FlexBoolSerializer::class) val canEdit: Boolean = false,
    val createdAt: Instant? = null,
    val updatedAt: Instant? = null,
) {
    @Serializable
    data class MatterLink(val id: String, val title: String = "", val type: String? = null)

    @Serializable
    data class ConsultationLink(val id: String, val subject: String = "")

    @Serializable
    data class ContactLink(val id: String, val name: String = "")

    @Serializable
    data class TemplateLink(val id: String, val title: String = "")

    val isLink: Boolean get() = kind == "LINK"

    /** Documento padrão em HTML (sem arquivo): baixa como PDF/DOCX gerado na hora. */
    val isStandardHTML: Boolean get() = kind == "STANDARD" && fileName == null
    val isPDF: Boolean get() = mimeType == "application/pdf" || (fileName?.lowercase()?.endsWith(".pdf") ?: false)

    /** "Arquivo", "Link", "Documento padrão" (`DOCUMENT_KIND_LABEL`). */
    val kindLabel: String get() = DocumentLabels.kind(kind)

    /** Linha de apoio da lista: arquivo e tamanho, link ou modelo. */
    val subtitle: String
        get() = when (kind) {
            "FILE" -> (fileName ?: "") + (sizeBytes?.let { " · ${BR.fileSize(it)}" } ?: "")
            "LINK" -> url ?: ""
            else -> template?.let { "Modelo: ${it.title}" } ?: "Documento padrão"
        }

    /** URL abrível de um documento LINK (o servidor aceita "www…" e grava com https://). */
    val linkURL: String?
        get() {
            if (!isLink) return null
            val raw = url?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            return if (raw.contains("://")) raw else "https://$raw"
        }
}

internal object TolerantTemplateLink : TolerantSerializer<DocumentRecord.TemplateLink>(DocumentRecord.TemplateLink.serializer())
internal object TolerantMatterLink : TolerantSerializer<DocumentRecord.MatterLink>(DocumentRecord.MatterLink.serializer())
internal object TolerantConsultationLink : TolerantSerializer<DocumentRecord.ConsultationLink>(DocumentRecord.ConsultationLink.serializer())
internal object TolerantContactLink : TolerantSerializer<DocumentRecord.ContactLink>(DocumentRecord.ContactLink.serializer())

internal object DocumentLabels {
    val kinds = listOf("FILE" to "Arquivo", "LINK" to "Link", "STANDARD" to "Documento padrão")
    fun kind(k: String): String = kinds.firstOrNull { it.first == k }?.second ?: k
    const val DESCRIPTION_MAX = 500
}

/** Ordenação da lista (`sort`; sem valor = criação, mais recentes primeiro). */
internal enum class DocumentSort(val raw: String, val label: String) {
    UPDATED_DESC("UPDATED_DESC", "Última edição: mais recentes"),
    UPDATED_ASC("UPDATED_ASC", "Última edição: mais antigos"),
}

/** Filtros da lista (`documentListQuery`). */
internal data class DocumentFilters(
    val q: String = "",
    val sort: DocumentSort = DocumentSort.UPDATED_DESC,
    val kind: String = "",
    val responsibleId: String = "",
    val contactId: String? = null,
    val matterId: String? = null,
    val consultationId: String? = null,
    val period: Period = Period.UPDATED,
    val from: LocalDate? = null,
    val to: LocalDate? = null,
) {
    enum class Period(val raw: String) { CREATED("created"), UPDATED("updated") }

    val isFiltering: Boolean
        get() = q.isNotBlank() || kind.isNotEmpty() || responsibleId.isNotEmpty() || contactId != null || matterId != null ||
            consultationId != null || from != null || to != null

    val query: Query
        get() = Query()
            .add("q", q.trim())
            .add("sort", sort.raw)
            .add("kind", kind)
            .add("responsibleId", responsibleId)
            .add("contactId", contactId)
            .add("matterId", matterId)
            .add("consultationId", consultationId)
            .add("${period.raw}From", from)
            .add("${period.raw}To", to)
}

/** Vínculos de um documento (processo/caso **ou** atendimento, pessoa e responsável). */
internal data class DocumentLinks(
    val matterId: String? = null,
    val consultationId: String? = null,
    val contactId: String? = null,
    val responsibleId: String? = null,
    val shareWithClient: Boolean? = null,
)

/** Valor opcional de um campo de edição: ausente (não enviar), `null` (desvincular) ou um valor. */
internal sealed class Patch<out T> {
    data object Absent : Patch<Nothing>()
    data class Value<T>(val value: T?) : Patch<T>()
}

/** Corpo de `PUT /documents/{id}`: chave ausente mantém; `null` desvincula (processo, atendimento, pessoa). */
internal data class DocumentUpdate(
    val description: String? = null,
    val url: String? = null,
    val matterId: Patch<String> = Patch.Absent,
    val consultationId: Patch<String> = Patch.Absent,
    val contactId: Patch<String> = Patch.Absent,
    val responsibleId: String? = null,
    val contentHtml: String? = null,
    val shareWithClient: Boolean? = null,
) {
    companion object {
        /** Edição completa dos vínculos (o formulário do web sempre envia os três). */
        fun withLinks(description: String?, links: DocumentLinks, url: String? = null) = DocumentUpdate(
            description = description,
            url = url,
            matterId = Patch.Value(links.matterId),
            consultationId = Patch.Value(links.consultationId),
            contactId = Patch.Value(links.contactId),
            responsibleId = links.responsibleId,
            shareWithClient = links.shareWithClient,
        )
    }

    fun toJson(): JsonObject {
        val out = LinkedHashMap<String, JsonElement>()
        description?.let { out["description"] = JsonPrimitive(it) }
        url?.let { out["url"] = JsonPrimitive(it) }
        (matterId as? Patch.Value)?.let { out["matterId"] = it.value?.let(::JsonPrimitive) ?: JsonNull }
        (consultationId as? Patch.Value)?.let { out["consultationId"] = it.value?.let(::JsonPrimitive) ?: JsonNull }
        (contactId as? Patch.Value)?.let { out["contactId"] = it.value?.let(::JsonPrimitive) ?: JsonNull }
        responsibleId?.let { out["responsibleId"] = JsonPrimitive(it) }
        contentHtml?.let { out["contentHtml"] = JsonPrimitive(it) }
        shareWithClient?.let { out["shareWithClient"] = JsonPrimitive(it) }
        return JsonObject(out)
    }

    /** Campos de texto do multipart de "Substituir arquivo" (`''` desvincula, como no web). */
    val multipartFields: List<Pair<String, String>>
        get() {
            val out = mutableListOf<Pair<String, String>>()
            description?.let { out += "description" to it }
            (matterId as? Patch.Value)?.let { out += "matterId" to (it.value ?: "") }
            (consultationId as? Patch.Value)?.let { out += "consultationId" to (it.value ?: "") }
            (contactId as? Patch.Value)?.let { out += "contactId" to (it.value ?: "") }
            responsibleId?.let { out += "responsibleId" to it }
            shareWithClient?.let { out += "shareWithClient" to (if (it) "true" else "false") }
            return out
        }
}

internal enum class DocumentBatchAction(val raw: String) { DELETE("DELETE"), RESPONSIBLE("RESPONSIBLE"), SHARE("SHARE"), UNSHARE("UNSHARE") }

@Serializable
internal data class DocumentBatchResult(val updated: List<String> = emptyList(), val failed: List<String> = emptyList())

// MARK: - Modelos de documento

@Serializable
internal data class DocumentTemplate(
    val id: String,
    val title: String = "",
    val contentHtml: String? = null,
    val fileName: String? = null,
    val storageKey: String? = null,
    val sourceName: String? = null,
    val customVariables: List<CustomVariable> = emptyList(),
    @Serializable(with = FlexIntSerializer::class) val position: Int? = null,
    val authorId: String? = null,
    val authorName: String? = null,
    @Serializable(with = FlexIntSerializer::class) val sizeBytes: Int? = null,
    val createdAt: Instant? = null,
    val updatedAt: Instant? = null,
) {
    @Serializable
    data class CustomVariable(val name: String = "", val label: String = "")

    /** Modelo Word (.docx com `${Variavel}`); sem arquivo, é um modelo HTML (`{{grupo.campo}}`). */
    val isDocx: Boolean get() = !storageKey.isNullOrEmpty()

    /** Título-base do documento gerado (`fileName` do modelo, que pode ter `${variáveis}`). */
    val baseTitle: String get() = fileName.nilIfBlank ?: title
    val hasTitleVariables: Boolean get() = Regex("""\$\{[^{}]*\}""").containsMatchIn(baseTitle)
}

/** Grupo de variáveis dos modelos HTML (`GET /document-templates/variables`). */
@Serializable
internal data class DocumentTemplateVariableGroup(val group: String = "", val items: List<Item> = emptyList()) {
    @Serializable
    data class Item(val key: String = "", val label: String = "")
}

/** Grupo de variáveis dos modelos Word (`GET /document-templates/docx-variables`). */
@Serializable
internal data class DocumentDocxVariableGroup(val title: String = "", val variables: List<Variable> = emptyList()) {
    @Serializable
    data class Variable(val label: String = "", val name: String = "", val hint: String? = null) {
        val token: String get() = "\${$name}"
    }
}

@Serializable
internal data class DocumentCapabilities(@Serializable(with = FlexBoolSerializer::class) val pdfAvailable: Boolean = false)

/** Resultado de `POST /document-templates/validate` (variáveis encontradas no .docx). */
@Serializable
internal data class DocumentDocxInspection(val variables: List<String> = emptyList(), val custom: List<String> = emptyList())

/** `POST /document-templates/{id}/render` — HTML do modelo preenchido. */
@Serializable
internal data class DocumentRendered(val templateId: String = "", val title: String = "", val contentHtml: String = "")

/** Corpo de `POST /documents/generated` e `POST /document-templates/generated-title`. */
internal data class DocumentGenerateInput(
    val templateId: String,
    val title: String,
    val matterId: String? = null,
    val consultationId: String? = null,
    val contactId: String? = null,
    val responsibleId: String,
    val format: Format = Format.DOCX,
    val customValues: Map<String, String> = emptyMap(),
) {
    enum class Format(val raw: String) { DOCX("DOCX"), PDF("PDF") }

    fun toJson(): JsonObject = jsonOf(
        "templateId" to JsonPrimitive(templateId),
        "title" to JsonPrimitive(title),
        "matterId" to orNull(matterId),
        "consultationId" to orNull(consultationId),
        "contactId" to orNull(contactId),
        "responsibleId" to JsonPrimitive(responsibleId),
        "format" to JsonPrimitive(format.raw),
        "customValues" to JsonObject(customValues.mapValues { JsonPrimitive(it.value) }),
    )
}

/** Corpo de `POST /documents/link`. */
internal data class DocumentLinkInput(val url: String, val description: String, val links: DocumentLinks = DocumentLinks())

/** Arquivo a enviar nos multipart de documentos. */
internal class DocumentUploadFile(val data: ByteArray, val fileName: String, mimeType: String? = null) {
    val mimeType: String = mimeType ?: net.orvya.kit.MultipartForm.mimeType(fileName.substringAfterLast('.', ""))
}
