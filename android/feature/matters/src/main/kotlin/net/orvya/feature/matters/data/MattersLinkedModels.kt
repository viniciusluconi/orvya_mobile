@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.matters.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import net.orvya.kit.ActivityRef
import net.orvya.kit.ActivityType
import net.orvya.kit.BR
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.arrayValue
import net.orvya.kit.get
import net.orvya.kit.nilIfBlank
import net.orvya.kit.parseLocalDate
import net.orvya.kit.stringValue

// Itens de outros módulos exibidos dentro do processo (abas Atividades, Documentos e Financeiro, atendimentos,
// sugestões de audiência). Só os campos que as telas do processo usam (cópias locais do módulo).

// MARK: - Atividades do processo (GET /activities?matterId=)

@Serializable
data class MatterActivityRow(
    val id: String,
    val type: String = "",
    val title: String = "",
    val description: String? = null,
    val status: String = "OPEN",
    val priority: Int? = null,
    val startAt: Instant? = null,
    val endAt: Instant? = null,
    val allDay: Boolean? = null,
    val dueDate: LocalDate? = null,
    val location: String? = null,
    val responsibleId: String? = null,
    val responsibleTeamId: String? = null,
    val responsibleTeam: Team? = null,
    val createdById: String? = null,
    val participantIds: List<String>? = null,
    val overdue: Boolean? = null,
    val completedAt: Instant? = null,
    val sourceMovementId: String? = null,
) {
    @Serializable
    data class Team(val id: String, val name: String = "")

    val activityType: ActivityType? get() = ActivityType.from(type)

    val ref: ActivityRef?
        get() {
            val t = activityType ?: return null
            return ActivityRef(t, createdById ?: "", responsibleId, responsibleTeamId, participantIds ?: emptyList())
        }
}

object MatterActivityLabels {
    val statuses = listOf("ALL" to "Todas", "OPEN" to "Em aberto", "OVERDUE" to "Vencidas", "DONE" to "Concluídas", "CANCELED" to "Canceladas")
    val priorities = listOf(3 to "Alta", 2 to "Média", 1 to "Baixa", 0 to "Sem prioridade")
    val sorts = listOf("dueDate:asc" to "Data: próximas primeiro", "priority:desc" to "Prioridade: alta primeiro", "createdAt:desc" to "Mais recentes")
    val modalities = listOf("PRESENCIAL" to "Presencial", "VIRTUAL" to "Virtual", "HIBRIDO" to "Híbrido", "NAO_SE_APLICA" to "Não se aplica")

    fun status(v: String): String = when (v) {
        "OPEN" -> "Em aberto"
        "DONE" -> "Concluída"
        "CANCELED" -> "Cancelada"
        else -> v
    }

    fun type(v: String): String = ActivityType.from(v)?.label ?: v
}

/** Filtros da aba Atividades do processo. */
data class MatterActivityQuery(
    val status: String = "ALL",
    val type: String? = null,
    val priority: Int? = null,
    val from: LocalDate? = null,
    val to: LocalDate? = null,
    val q: String = "",
    val sort: String = "dueDate:asc",
) {
    val isFiltering: Boolean get() = status != "ALL" || type != null || priority != null || from != null || to != null || q.isNotBlank()
}

/** Título tabelado das atividades (`GET /activity-title-items/{type}`). */
@Serializable
data class MatterActivityTitleItem(val id: String, val type: String? = null, val name: String = "", val defaultDescription: String? = null)

/** Lista de tarefas do usuário (`GET /task-lists`). */
@Serializable
data class MatterTaskList(val id: String, val name: String = "", val isDefault: Boolean? = null)

/** Corpo de `POST /activities` com o processo (e o andamento de origem) já vinculados. */
data class MatterActivityInput(
    val type: String,
    val title: String,
    val titleItemId: String,
    val description: String? = null,
    val priority: Int = 0,
    val startAt: Instant? = null,
    val endAt: Instant? = null,
    val allDay: Boolean = false,
    val dueDate: LocalDate? = null,
    val location: String? = null,
    val modality: String? = null,
    val courthouse: String? = null,
    val courtRoom: String? = null,
    val meetingUrl: String? = null,
    val responsibleId: String? = null,
    val responsibleTeamId: String? = null,
    val participantIds: List<String> = emptyList(),
    val taskListId: String? = null,
    val matterId: String,
    val sourceMovementId: String? = null,
) {
    fun toJson(): JsonObject {
        val m = linkedMapOf<String, Any?>("type" to type, "title" to title, "titleItemId" to titleItemId)
        description.nilIfBlank?.let { m["description"] = it }
        m += mapOf(
            "priority" to priority, "startAt" to startAt, "endAt" to endAt, "allDay" to allDay, "dueDate" to dueDate,
            "location" to location.nilIfBlank, "modality" to modality, "courthouse" to courthouse.nilIfBlank, "courtRoom" to courtRoom.nilIfBlank,
            "meetingUrl" to meetingUrl.nilIfBlank, "responsibleId" to responsibleId, "responsibleTeamId" to responsibleTeamId,
            "participantIds" to participantIds, "taskListId" to taskListId, "matterId" to matterId, "sourceMovementId" to sourceMovementId,
        )
        return JsonObject(m.mapValues { net.orvya.kit.toJsonElement(it.value) })
    }
}

/** Registro (RECORD) do processo: `POST /activities/records`. */
data class MatterRecordInput(val contentHtml: String, val matterId: String, val responsibleId: String?, val date: LocalDate, val time: String?) {
    fun toJson(): JsonObject = jsonWithNulls(
        "contentHtml" to contentHtml, "matterId" to matterId, "responsibleId" to responsibleId, "date" to date, "time" to time,
    )
}

/** Resposta mínima das mutações de atividade (detalhe completo fica com o módulo de Atividades). */
@Serializable
data class MatterActivityCreated(val id: String, val type: String = "", val title: String = "")

// MARK: - Documentos do processo

@Serializable
data class MatterDocumentRow(
    val id: String,
    /** `FILE`, `LINK` ou `STANDARD`. */
    val kind: String = "FILE",
    val description: String = "",
    val url: String? = null,
    val fileName: String? = null,
    val mimeType: String? = null,
    val sizeBytes: Long? = null,
    val template: TemplateRef? = null,
    val responsibleId: String? = null,
    val createdById: String? = null,
    val shareWithClient: Boolean? = null,
    val canEdit: Boolean? = null,
    val createdAt: Instant? = null,
    val updatedAt: Instant? = null,
) {
    @Serializable
    data class TemplateRef(val id: String, val title: String = "")

    val isLink: Boolean get() = kind == "LINK"
}

object MatterDocumentLabels {
    val kinds = listOf("FILE" to "Arquivo", "LINK" to "Link", "STANDARD" to "Documento padrão")
    fun kind(v: String): String = kinds.firstOrNull { it.first == v }?.second ?: v
}

/** Modelo de documento (`GET /document-templates`). */
@Serializable
data class MatterDocumentTemplate(
    val id: String,
    val title: String = "",
    val fileName: String? = null,
    val storageKey: String? = null,
    /** A coluna é JSON livre: só os pares nome/rótulo válidos contam (`readCustomVariables`). */
    @kotlinx.serialization.SerialName("customVariables") val rawCustomVariables: JsonElement? = null,
) {
    data class Variable(val name: String, val label: String)

    val customVariables: List<Variable>?
        get() {
            val list = rawCustomVariables.arrayValue ?: return null
            val vars = list.mapNotNull { el ->
                val name = el["name"].stringValue
                val label = el["label"].stringValue
                if (name != null && label != null) Variable(name, label) else null
            }
            return if (vars.size == list.size) vars else null
        }

    val isWord: Boolean get() = !storageKey.isNullOrEmpty()
}

@Serializable
data class MatterDocumentCapabilities(val pdfAvailable: Boolean = false)

/** Corpo de `POST /documents/generated`. */
data class MatterGenerateDocumentInput(
    val templateId: String,
    val title: String,
    val matterId: String,
    val contactId: String?,
    val responsibleId: String,
    val format: String,
    val customValues: Map<String, String>,
) {
    fun toJson(): JsonObject = net.orvya.kit.jsonObjectOf(
        "templateId" to templateId, "title" to title, "matterId" to matterId, "contactId" to contactId,
        "responsibleId" to responsibleId, "format" to format, "customValues" to customValues,
    )
}

// MARK: - Atendimentos do processo

@Serializable
data class MatterConsultationRow(
    val id: String,
    val subject: String = "",
    val status: String? = null,
    val lastNoteAt: Instant? = null,
    val notesCount: Int? = null,
    val createdAt: Instant? = null,
)

/** Corpo de `POST /consultations` vinculado ao processo. */
data class MatterConsultationInput(
    val clientIds: List<String>,
    val subject: String,
    val matterId: String,
    val responsibleId: String?,
    val noteHtml: String,
) {
    fun toJson(): JsonObject = net.orvya.kit.jsonObjectOf(
        "clientIds" to clientIds, "subject" to subject, "matterId" to matterId, "responsibleId" to responsibleId, "noteHtml" to noteHtml,
    )
}

@Serializable
data class MatterCreatedRef(val id: String)

/** Pré-preenchimento de "Transformar em processo" (`POST /consultations/{id}/convert`). */
@Serializable
data class MatterConsultationPrefill(
    val title: String = "",
    val fromConsultationId: String? = null,
    val responsibleId: String? = null,
    val clients: List<Client> = emptyList(),
    val notes: String? = null,
) {
    @Serializable
    data class Client(val id: String, val name: String = "")
}

// MARK: - Honorários e despesas do processo

@Serializable
data class MatterHonoraryRow(
    val id: String,
    /** `FIXED` ou `SUCCESS_PERCENTAGE`. */
    val kind: String? = null,
    val description: String? = null,
    val value: String? = null,
    val successPct: String? = null,
    val dueDate: LocalDate? = null,
    val status: String = "",
    val billId: String? = null,
    val clientId: String? = null,
    val responsibleId: String? = null,
    val alertOnClose: Boolean? = null,
) {
    /** Só a faturar (ou aguardando êxito) e sem fatura: editar e excluir. */
    val isEditable: Boolean get() = (status == "TO_BILL" || status == "PENDING_SUCCESS") && billId == null
}

@Serializable
data class MatterExpenseRow(
    val id: String,
    /** `CLIENT_EXPENSE` ou `ADVANCE`. */
    val kind: String? = null,
    val description: String = "",
    val value: String = "0",
    val date: LocalDate? = null,
    val status: String = "",
    val billId: String? = null,
    val clientId: String? = null,
    val responsibleId: String? = null,
) {
    val isEditable: Boolean get() = (status == "TO_REIMBURSE" || status == "ADVANCED") && billId == null
}

object MatterBillingLabels {
    fun honoraryStatus(v: String): String =
        mapOf("TO_BILL" to "A faturar", "BILLED" to "Faturado", "RECEIVED" to "Recebido", "PENDING_SUCCESS" to "Aguardando êxito")[v] ?: v

    fun expenseStatus(v: String): String =
        mapOf("TO_REIMBURSE" to "A reembolsar", "BILLED" to "Faturada", "REIMBURSED" to "Reembolsada", "ADVANCED" to "Adiantado")[v] ?: v

    val expenseKinds = listOf("CLIENT_EXPENSE" to "Despesa", "ADVANCE" to "Adiantamento")
}

/** Honorário: `POST /honoraries` (uma linha fixa ou % no êxito). */
data class MatterHonoraryInput(
    val kind: String,
    val items: List<Row>,
    val successPct: String?,
    val alertOnClose: Boolean,
    val description: String?,
    val matterId: String,
    val clientId: String,
    val responsibleId: String,
) {
    data class Row(val dueDate: LocalDate, val value: String, val description: String, val recurringMonthly: Boolean)

    fun toJson(): JsonObject = net.orvya.kit.jsonObjectOf(
        "kind" to kind,
        "items" to items.map {
            mapOf("dueDate" to it.dueDate, "value" to it.value, "description" to it.description, "recurringMonthly" to it.recurringMonthly)
        },
        "successPct" to successPct, "alertOnClose" to alertOnClose, "description" to description, "matterId" to matterId,
        "clientId" to clientId, "responsibleId" to responsibleId,
    )
}

/** Edição de honorário: `PUT /honoraries/{id}`. */
data class MatterHonoraryUpdate(val dueDate: LocalDate?, val value: String?, val description: String, val successPct: String?) {
    fun toJson(): JsonObject = net.orvya.kit.jsonObjectOf(
        "dueDate" to dueDate, "value" to value, "description" to description, "successPct" to successPct,
    )
}

/** Despesa: `POST /expenses` (JSON, uma linha). */
data class MatterExpenseInput(val kind: String, val items: List<Row>, val matterId: String, val clientId: String, val responsibleId: String) {
    data class Row(val date: LocalDate, val value: String, val description: String)

    fun toJson(): JsonObject = net.orvya.kit.jsonObjectOf(
        "kind" to kind,
        "items" to items.map { mapOf("date" to it.date, "value" to it.value, "description" to it.description) },
        "matterId" to matterId, "clientId" to clientId, "responsibleId" to responsibleId,
    )
}

/** Edição de despesa: `PUT /expenses/{id}`. */
data class MatterExpenseUpdate(val kind: String, val date: LocalDate, val value: String, val description: String) {
    fun toJson(): JsonObject = net.orvya.kit.jsonObjectOf("kind" to kind, "date" to date, "value" to value, "description" to description)
}

// MARK: - Sugestões de audiência (GET /matters/{id}/hearing-suggestions)

@Serializable
data class MatterHearingSuggestion(
    val movementId: String,
    val excerpt: String? = null,
    /** `CREATE`, `RESCHEDULE` ou `CANCEL`. */
    val action: String = "CREATE",
    val activities: List<Candidate> = emptyList(),
    val canApply: Boolean = false,
    val feedback: String? = null,
    /** `SCHEDULED`, `RESCHEDULED` ou `CANCELED`. */
    val event: String = "",
    val title: String = "",
    /** "AAAA-MM-DD" */
    val date: String? = null,
    /** "HH:MM" */
    val time: String? = null,
    val modality: String? = null,
    val location: String? = null,
    val courthouse: String? = null,
    val courtRoom: String? = null,
    val meetingUrl: String? = null,
    val confidence: Double? = null,
) {
    @Serializable
    data class Candidate(val id: String, val title: String = "", val startAt: Instant? = null, val canApply: Boolean = false)

    val id: String get() = movementId

    /** "Criar audiência · 10/12/2026 · 14:00 · Virtual" */
    val label: String
        get() {
            val actionText = mapOf("CREATE" to "Criar audiência", "RESCHEDULE" to "Redesignar audiência", "CANCEL" to "Cancelar audiência")[action] ?: action
            val day = parseLocalDate(date)?.let { BR.date(it) }
            val mod = modality?.let { m -> MatterActivityLabels.modalities.firstOrNull { it.first == m }?.second }
            return listOfNotNull(actionText, day, time, mod).joinToString(" · ")
        }

    /** Abaixo de 0,5 de confiança (sem voto positivo), a sugestão pede conferência. */
    val isLowConfidence: Boolean get() = (confidence ?: 1.0) < 0.5 && feedback != "UP"

    val eventLabel: String
        get() = mapOf("SCHEDULED" to "Audiência agendada", "RESCHEDULED" to "Audiência redesignada", "CANCELED" to "Audiência cancelada")[event] ?: event
}

@Serializable
data class MatterHearingSuggestions(val items: List<MatterHearingSuggestion> = emptyList())

// MARK: - Documentos (CPF/CNPJ) das partes: GET /contacts?ids=

@Serializable
data class MatterContactDocuments(val id: String, val documents: JsonElement? = null) {
    /** CPF ou CNPJ formatado. */
    val label: String
        get() {
            documents["cpf"].stringValue?.takeIf { it.isNotEmpty() }?.let { return BR.document(it) }
            documents["cnpj"].stringValue?.takeIf { it.isNotEmpty() }?.let { return BR.document(it) }
            return ""
        }
}

@Serializable
internal data class MatterContactDocumentsPage(val items: List<MatterContactDocuments> = emptyList())
