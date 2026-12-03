@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.contacts.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.Page
import net.orvya.kit.Query
import net.orvya.kit.nilIfBlank

// Modelos do módulo Atendimentos (`backend/app/Modules/Consultations`, `frontend/apps/web/src/modules/consultations/types.ts`).

@Serializable
internal data class ConsultationPermissions(
    @Serializable(with = FlexBoolSerializer::class) val canEdit: Boolean = false,
    @Serializable(with = FlexBoolSerializer::class) val canDelete: Boolean = false,
) {
    companion object {
        val none = ConsultationPermissions(false, false)
    }
}

/** Cliente vinculado (`{id, name}`). */
@Serializable
internal data class ConsultationClientRef(val id: String, val name: String = "")

/** Processo vinculado (`{id, title, type}`). */
@Serializable
internal data class ConsultationMatterRef(val id: String, val title: String = "", val type: String? = null)

internal object TolerantConsultationMatter : TolerantSerializer<ConsultationMatterRef>(ConsultationMatterRef.serializer())
internal object TolerantPermissions : TolerantSerializer<ConsultationPermissions>(ConsultationPermissions.serializer())

/** Item da lista (`GET /consultations`) e campos comuns do detalhe. */
@Serializable
internal data class Consultation(
    val id: String,
    val subject: String = "",
    val status: String = "ACTIVE",
    val clientIds: List<String> = emptyList(),
    val clients: List<ConsultationClientRef> = emptyList(),
    private val matterId: String? = null,
    @Serializable(with = TolerantConsultationMatter::class) val matter: ConsultationMatterRef? = null,
    val responsibleId: String? = null,
    val responsibleName: String? = null,
    val createdById: String? = null,
    val createdByName: String? = null,
    val lastNoteAt: Instant? = null,
    @Serializable(with = FlexIntSerializer::class) val notesCount: Int? = null,
    val closedAt: Instant? = null,
    val createdAt: Instant? = null,
    @SerialName("permissions") @Serializable(with = TolerantPermissions::class) private val permissionsRaw: ConsultationPermissions? = null,
    /** Só no detalhe (`GET /consultations/{id}` e respostas das mutações), em ordem decrescente. */
    val notes: List<ConsultationNote> = emptyList(),
) {
    /** O id vem do processo quando a lista não traz `matterId`. */
    val linkedMatterId: String? get() = matterId ?: matter?.id
    val permissions: ConsultationPermissions get() = permissionsRaw ?: ConsultationPermissions.none
    val isActive: Boolean get() = status == "ACTIVE"
    val statusLabel: String get() = if (isActive) "Ativo" else "Encerrado"
    val clientNames: String get() = clients.joinToString(", ") { it.name }
}

/** Registro do atendimento (texto rico em HTML sanitizado no servidor). */
@Serializable
internal data class ConsultationNote(
    val id: String,
    val contentHtml: String = "",
    val occurredAt: Instant? = null,
    val authorId: String? = null,
    val authorName: String? = null,
    @SerialName("permissions") @Serializable(with = TolerantPermissions::class) private val permissionsRaw: ConsultationPermissions? = null,
) {
    val permissions: ConsultationPermissions get() = permissionsRaw ?: ConsultationPermissions.none

    /** Texto puro do registro (para busca, prévia e edição como texto). */
    val plainText: String get() = ConsultationHTML.plainText(contentHtml)
}

@Serializable
internal data class ConsultationsPage(
    val items: List<Consultation> = emptyList(),
    val nextCursor: String? = null,
    val total: Int? = null,
    val grandTotal: Int? = null,
) {
    val page: Page<Consultation> get() = Page(items, nextCursor, total)
}

/** Filtros da lista (`Consultations/Schemas::listQuery`). */
internal data class ConsultationFilters(
    val q: String = "",
    val status: Status = Status.ACTIVE,
    val clientId: String? = null,
    val matterId: String? = null,
    val from: LocalDate? = null,
    val to: LocalDate? = null,
) {
    enum class Status(val raw: String) { ACTIVE("ACTIVE"), CLOSED("CLOSED"), ALL("ALL") }

    val isFiltering: Boolean
        get() = status != Status.ACTIVE || q.isNotBlank() || clientId != null || matterId != null || from != null || to != null

    val query: Query
        get() = Query()
            .add("q", q.trim())
            .add("status", status.raw)
            .add("clientId", clientId)
            .add("matterId", matterId)
            .add("from", from)
            .add("to", to)
}

/** Corpo de criação/edição (`Consultations/Schemas::create|update`). */
internal data class ConsultationInput(
    val clientIds: List<String>,
    val subject: String,
    val matterId: String? = null,
    val responsibleId: String? = null,
    /** Primeiro registro (HTML), só na criação. */
    val noteHtml: String? = null,
) {
    fun toJson(): JsonObject {
        val out = LinkedHashMap<String, JsonElement>()
        out["clientIds"] = JsonArray(clientIds.map { JsonPrimitive(it) })
        out["subject"] = JsonPrimitive(subject.trim())
        out["matterId"] = orNull(matterId)
        responsibleId?.let { out["responsibleId"] = JsonPrimitive(it) }
        noteHtml?.let { out["noteHtml"] = JsonPrimitive(it) }
        return JsonObject(out)
    }
}

/** Pré-preenchimento de `POST /consultations/{id}/convert` (não cria nada). */
@Serializable
internal data class ConsultationConversion(
    val type: String = "LAWSUIT",
    val title: String = "",
    val fromConsultationId: String = "",
    val responsibleId: String? = null,
    val clients: List<ConsultationClientRef> = emptyList(),
    val notes: String? = null,
)

/** Processo criado a partir de clientes (atendimento convertido ou "Adicionar processo" do contato): `POST /matters`. */
internal data class ConsultationMatterDraft(
    val type: String = "LAWSUIT",
    val parties: List<Party> = emptyList(),
    val cnjNumber: String? = null,
    val responsibleId: String? = null,
    val visibility: String = "PUBLIC",
    val notes: String? = null,
    val fromConsultationId: String? = null,
) {
    data class Party(
        val contactId: String,
        val roleId: String? = null,
        val roleName: String? = null,
        val isClient: Boolean = true,
        val isMainClient: Boolean = false,
    ) {
        fun toJson(): JsonObject {
            val out = LinkedHashMap<String, JsonElement>()
            out["contactId"] = JsonPrimitive(contactId)
            roleId?.let { out["roleId"] = JsonPrimitive(it) }
            roleName?.let { out["roleName"] = JsonPrimitive(it) }
            out["isClient"] = JsonPrimitive(isClient)
            out["isMainClient"] = JsonPrimitive(isMainClient)
            return JsonObject(out)
        }
    }

    fun toJson(): JsonObject = jsonOf(
        "type" to JsonPrimitive(type),
        "parties" to JsonArray(parties.map { it.toJson() }),
        "cnjNumber" to orNull(cnjNumber?.filter { it.isDigit() }.nilIfBlank),
        "responsibleId" to orNull(responsibleId),
        "visibility" to JsonPrimitive(visibility),
        "notes" to orNull(notes.nilIfBlank),
        "fromConsultationId" to orNull(fromConsultationId),
    )
}

/** Referência mínima do registro criado (`{ id, ... }`). */
@Serializable
internal data class ConsultationCreatedRef(val id: String)

/** HTML dos registros: texto puro seguro e montagem de HTML a partir de texto digitado no app. */
internal object ConsultationHTML {
    /** Converte o HTML sanitizado do servidor em texto puro (quebras de bloco viram linhas; entidades decodificadas). */
    fun plainText(html: String): String {
        var s = html
        for (tag in listOf("</p>", "</div>", "</li>", "</h1>", "</h2>", "</h3>", "</h4>", "</blockquote>", "</tr>")) {
            s = s.replace(tag, "\n", ignoreCase = true)
        }
        s = s.replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), "\n")
        s = s.replace(Regex("<li[^>]*>", RegexOption.IGNORE_CASE), "• ")
        s = s.replace(Regex("<[^>]+>"), "")
        s = decodeEntities(s)
        val lines = s.split("\n").map { it.trim(' ', '\t') }
        val out = mutableListOf<String>()
        for (line in lines) {
            if (line.isEmpty() && (out.lastOrNull()?.isEmpty() ?: true)) continue
            out += line
        }
        while (out.lastOrNull()?.isEmpty() == true) out.removeAt(out.lastIndex)
        return out.joinToString("\n")
    }

    /** Texto digitado → HTML com um parágrafo por linha (o servidor sanitiza de novo). */
    fun htmlFromPlainText(text: String): String = text.trim().split("\n").joinToString("") { line ->
        val escaped = escape(line)
        if (escaped.isEmpty()) "<p><br></p>" else "<p>$escaped</p>"
    }

    fun escape(s: String): String =
        s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

    /** O registro tem formatação além de parágrafos (negrito, listas, links…), que a edição em texto simples perderia. */
    fun hasRichFormatting(html: String): Boolean {
        val stripped = html.replace(Regex("</?p>|<br\\s*/?>", RegexOption.IGNORE_CASE), "")
        return Regex("<[a-zA-Z]").containsMatchIn(stripped)
    }

    fun decodeEntities(s: String): String {
        var out = s
        val named = mapOf("&nbsp;" to " ", "&lt;" to "<", "&gt;" to ">", "&quot;" to "\"", "&#39;" to "'", "&apos;" to "'")
        for ((k, v) in named) out = out.replace(k, v)
        // Numéricas (&#233; / &#xE9;).
        out = Regex("&#(x[0-9a-fA-F]+|X[0-9a-fA-F]+|[0-9]+);").replace(out) { m ->
            val body = m.groupValues[1]
            val code = if (body.startsWith("x") || body.startsWith("X")) body.drop(1).toIntOrNull(16) else body.toIntOrNull()
            code?.takeIf { Character.isValidCodePoint(it) }?.let { String(Character.toChars(it)) } ?: ""
        }
        return out.replace("&amp;", "&")
    }
}
