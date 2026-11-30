@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.activities.data

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import net.orvya.kit.ActivityRef
import net.orvya.kit.ActivityType
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Query
import net.orvya.kit.iso
import net.orvya.kit.toLocalDate

// Atividades (tarefas, eventos, prazos, audiências e registros): `backend/app/Modules/Activities`.

/** Situação da atividade (`ACTIVITY_STATUSES`). Mantida como texto para não quebrar com valores novos. */
object ActivityStatus {
    const val OPEN = "OPEN"
    const val DONE = "DONE"
    const val CANCELED = "CANCELED"

    /** "A concluir", "Concluída", "Cancelada" (`ACTIVITY_STATUS_LABEL`). */
    fun label(status: String): String = when (status) {
        OPEN -> "A concluir"
        DONE -> "Concluída"
        CANCELED -> "Cancelada"
        else -> status
    }
}

/** Prioridade 0–3 (`PRIORITY_LABEL`): 0 sem prioridade, 1 baixa, 2 média, 3 alta. */
object ActivityPriority {
    /** Na ordem das listas de escolha: da mais alta para "sem prioridade". */
    val levels = listOf(3, 2, 1, 0)

    fun label(value: Int): String = when (value) {
        1 -> "Baixa"
        2 -> "Média"
        3 -> "Alta"
        else -> "Sem prioridade"
    }

    /** "Prioridade alta" ou "Sem prioridade". */
    fun text(value: Int): String = if (value in 1..3) "Prioridade ${label(value).lowercase()}" else label(0)
}

object ActivityModality {
    val all = listOf("PRESENCIAL", "VIRTUAL", "HIBRIDO", "NAO_SE_APLICA")

    fun label(value: String): String = when (value) {
        "PRESENCIAL" -> "Presencial"
        "VIRTUAL" -> "Virtual"
        "HIBRIDO" -> "Híbrido"
        "NAO_SE_APLICA" -> "Não se aplica"
        else -> value
    }

    /** Virtual ou Híbrida: fórum, sala e endereço dão lugar ao link da sala virtual. */
    fun isOnline(value: String?): Boolean = value == "VIRTUAL" || value == "HIBRIDO"
}

object ActivityRecurrence {
    val all = listOf("DAILY", "WEEKDAYS", "WEEKLY", "MONTHLY", "YEARLY", "BIWEEKLY", "QUARTERLY", "SEMIANNUAL")

    fun label(rule: String): String = when (rule) {
        "DAILY" -> "Todos os dias"
        "WEEKDAYS" -> "De segunda a sexta"
        "WEEKLY" -> "Toda semana"
        "MONTHLY" -> "Todo mês"
        "YEARLY" -> "Todo ano"
        "BIWEEKLY" -> "A cada 2 semanas"
        "QUARTERLY" -> "A cada 3 meses"
        "SEMIANNUAL" -> "A cada 6 meses"
        else -> rule
    }
}

/** Artigo e nome em minúsculas ("a tarefa", "o evento"), como `TYPE_NOUN` do web. */
val ActivityType.noun: String
    get() = when (this) {
        ActivityType.TASK -> "tarefa"
        ActivityType.EVENT -> "evento"
        ActivityType.DEADLINE -> "prazo"
        ActivityType.HEARING -> "audiência"
        ActivityType.RECORD -> "registro"
    }

val ActivityType.article: String get() = if (this == ActivityType.TASK || this == ActivityType.HEARING) "a" else "o"
val ActivityType.addTitle: String get() = "Adicionar $noun"
val ActivityType.editTitle: String get() = "Editar $noun"

/** "Tarefas", "Eventos"… (filtros da agenda). */
val ActivityType.plural: String
    get() = when (this) {
        ActivityType.TASK -> "Tarefas"
        ActivityType.EVENT -> "Eventos"
        ActivityType.DEADLINE -> "Prazos"
        ActivityType.HEARING -> "Audiências"
        ActivityType.RECORD -> "Registros"
    }

@Serializable
data class ActivityTeamRef(val id: String, val name: String = "")

/** Processo ou caso vinculado (`matter:id,title,type,cnjNumber`). */
@Serializable
data class ActivityMatterRef(
    val id: String,
    val title: String = "",
    /** `LAWSUIT` (judicial) ou `CASE` (extrajudicial). */
    val type: String? = null,
    val cnjNumber: String? = null,
)

@Serializable
data class ActivityConsultationRef(val id: String, val subject: String = "")

/** Permissões calculadas pelo servidor (detalhe e subatividades). */
@Serializable
data class ActivityPermissions(val canEdit: Boolean = false, val canDelete: Boolean = false, val canComplete: Boolean = false) {
    companion object {
        val none = ActivityPermissions()
    }
}

/** Atividade como sai nas listas (`ActivitiesService::out`). */
@Serializable
data class Activity(
    val id: String,
    val type: ActivityType = ActivityType.TASK,
    val title: String = "",
    val titleItemId: String? = null,
    val description: String? = null,
    val status: String = ActivityStatus.OPEN,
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
    val alertAmount: Int? = null,
    val alertUnit: String? = null,
    val alertAt: Instant? = null,
    val externalEmails: List<String> = emptyList(),
    val responsibleId: String? = null,
    val responsibleTeamId: String? = null,
    val responsibleTeam: ActivityTeamRef? = null,
    val createdById: String = "",
    val participantIds: List<String> = emptyList(),
    val taskListId: String? = null,
    val matterId: String? = null,
    val matter: ActivityMatterRef? = null,
    val consultationId: String? = null,
    val consultation: ActivityConsultationRef? = null,
    val parentActivityId: String? = null,
    val recurrenceRule: String? = null,
    val recurrenceUntil: LocalDate? = null,
    val recurrenceParentId: String? = null,
    val sourcePublicationId: String? = null,
    val sourceMovementId: String? = null,
    val completedAt: Instant? = null,
    val completedById: String? = null,
    val completionResult: String? = null,
    val version: Int = 0,
    val createdAt: Instant = Instant.EPOCH,
    val updatedAt: Instant? = null,
    val deletedAt: Instant? = null,
    val overdue: Boolean = false,
    val commentCount: Int = 0,
    val checklistCount: Int = 0,
    /** Só no detalhe e nas subatividades. */
    val permissions: ActivityPermissions? = null,
    /** Só na lixeira: quando a atividade será removida definitivamente. */
    val purgeAt: Instant? = null,
) {
    val isOpen: Boolean get() = status == ActivityStatus.OPEN
    val isDone: Boolean get() = status == ActivityStatus.DONE
    val isCanceled: Boolean get() = status == ActivityStatus.CANCELED
    val isRecord: Boolean get() = type == ActivityType.RECORD
    /** Ocorrência de série recorrente (a raiz tem `recurrenceRule`; as demais, `recurrenceParentId`). */
    val isRecurring: Boolean get() = recurrenceParentId != null || recurrenceRule != null
    /** Evento ou audiência com horário (não "dia inteiro"). */
    val hasScheduledTime: Boolean get() = (type == ActivityType.EVENT || type == ActivityType.HEARING) && !allDay
    /** Atrasada: aberta com data anterior a hoje (o servidor calcula no fuso de São Paulo). */
    val isLate: Boolean get() = overdue && isOpen

    /** Dados usados pela matriz de permissões (`MemberContext.canEditActivity` etc.). */
    val ref: ActivityRef get() = ActivityRef(type, createdById, responsibleId, responsibleTeamId, participantIds)

    /** Dia da agenda: o `dueDate` (que o servidor deriva do início em eventos e audiências). */
    fun scheduleDay(zone: ZoneId): LocalDate? {
        val start = startAt
        if (hasScheduledTime && start != null) return start.toLocalDate(zone)
        if (dueDate != null) return dueDate
        return start?.toLocalDate(zone)
    }
}

/** Parte do processo no detalhe da atividade (para o lembrete por WhatsApp). */
@Serializable
data class ActivityMatterParty(val contactName: String = "", val roleName: String? = null)

@Serializable
data class ActivityDetailMatter(
    val id: String,
    val title: String = "",
    val type: String? = null,
    val cnjNumber: String? = null,
    val parties: List<ActivityMatterParty>? = null,
)

/** Vínculo do cabeçalho: processo (`LAWSUIT`/`CASE`), atendimento (`CONSULTATION`) ou atividade-pai (tipo dela). */
@Serializable
data class ActivityBreadcrumb(val id: String, val title: String = "", val type: String = "")

@Serializable
data class ActivityAttachment(
    val id: String,
    val fileName: String = "arquivo",
    val mimeType: String? = null,
    val sizeBytes: Int? = null,
    val createdAt: Instant? = null,
)

@Serializable
data class ActivityChecklistItem(val id: String = "", val text: String = "", val done: Boolean = false) {
    /** Item novo vai sem id: o servidor gera o UUID. */
    fun toJson(): JsonObject = buildJsonObject {
        if (id.isNotEmpty()) put("id", id)
        put("text", text)
        put("done", done)
    }
}

@Serializable
data class ActivityChecklist(
    val id: String,
    val activityId: String? = null,
    val title: String = "",
    val items: List<ActivityChecklistItem> = emptyList(),
    val createdAt: Instant? = null,
) {
    val doneCount: Int get() = items.count { it.done }
}

/** Partes do detalhe que não estão na atividade (decodificadas do mesmo objeto). */
@Serializable
internal data class ActivityDetailExtras(
    val matter: ActivityDetailMatter? = null,
    val breadcrumbs: List<ActivityBreadcrumb> = emptyList(),
    val attachments: List<ActivityAttachment> = emptyList(),
    val permissions: ActivityPermissions = ActivityPermissions(),
    val checklists: List<ActivityChecklist> = emptyList(),
    val children: List<Activity> = emptyList(),
    val seriesId: String? = null,
)

/** Detalhe (`GET /activities/{id}` e respostas das mutações): a atividade e o que só o detalhe traz. */
@Serializable(with = ActivityDetailSerializer::class)
data class ActivityDetail(
    val activity: Activity,
    val matterDetail: ActivityDetailMatter? = null,
    val breadcrumbs: List<ActivityBreadcrumb> = emptyList(),
    val attachments: List<ActivityAttachment> = emptyList(),
    val permissions: ActivityPermissions = ActivityPermissions(),
    val checklists: List<ActivityChecklist> = emptyList(),
    val children: List<Activity> = emptyList(),
    val seriesId: String? = null,
) {
    val id: String get() = activity.id
}

/** O detalhe vem num objeto só: os campos da atividade e, junto, o processo, os vínculos, os anexos e as permissões. */
object ActivityDetailSerializer : KSerializer<ActivityDetail> {
    override val descriptor: SerialDescriptor = JsonObject.serializer().descriptor

    override fun deserialize(decoder: Decoder): ActivityDetail {
        val el = (decoder as JsonDecoder).decodeJsonElement()
        val activity = OrvyaJson.decodeFromJsonElement(Activity.serializer(), el)
        val extras = OrvyaJson.decodeFromJsonElement(ActivityDetailExtras.serializer(), el)
        return ActivityDetail(
            activity, extras.matter, extras.breadcrumbs, extras.attachments, extras.permissions, extras.checklists,
            extras.children, extras.seriesId,
        )
    }

    override fun serialize(encoder: Encoder, value: ActivityDetail) {
        val base = OrvyaJson.encodeToJsonElement(Activity.serializer(), value.activity) as JsonObject
        (encoder as JsonEncoder).encodeJsonElement(base)
    }
}

/** Resposta de `GET /activities?view=calendar`: até 3.000 itens, sem paginação. */
@Serializable
data class ActivityCalendarPage(val items: List<Activity> = emptyList(), val total: Int? = null, val truncated: Boolean? = null)

/** Comentário manual ou registro automático do histórico. */
@Serializable
data class ActivityComment(
    val id: String,
    val activityId: String? = null,
    val authorId: String? = null,
    val authorName: String? = null,
    val kind: String = "MANUAL",
    val text: String = "",
    val mentions: List<String> = emptyList(),
    val createdAt: Instant = Instant.EPOCH,
)

/** Comentário recente do painel do cabeçalho (`GET /comments/recent`). */
@Serializable
data class ActivityRecentComment(
    val id: String,
    val text: String = "",
    val authorName: String? = null,
    val mentioned: Boolean = false,
    val mentions: List<String>? = null,
    val createdAt: Instant = Instant.EPOCH,
    val activity: ActivitySummary = ActivitySummary(""),
) {
    @Serializable
    data class ActivitySummary(val id: String, val title: String = "", val type: ActivityType = ActivityType.TASK)
}

@Serializable
data class ActivityTaskList(
    val id: String,
    val ownerId: String? = null,
    val name: String = "",
    val isDefault: Boolean = false,
    val sortOrder: Int? = null,
    val openCount: Int? = null,
)

@Serializable
data class ActivityTitleCatalogItem(
    val id: String,
    val type: String = "",
    val name: String = "",
    val defaultDescription: String? = null,
)

@Serializable
data class ActivityHoliday(
    val id: String,
    val date: LocalDate = LocalDate.of(1970, 1, 1),
    val name: String = "",
    /** NACIONAL, FORENSE, MUNICIPAL ou ESTADUAL. */
    val scope: String = "",
    val uf: String? = null,
    val city: String? = null,
    val isNational: Boolean? = null,
)

/** Link do feed iCal pessoal (`GET /me/ical-url`). */
@Serializable
data class ActivityIcalFeed(val url: String = "", val webcalUrl: String = "")

@Serializable
data class ActivityDeleteResult(val deleted: Int = 0)

@Serializable
data class ActivityWorkflowResult(val created: Int = 0, val ids: List<String> = emptyList(), val dates: List<String>? = null)

// MARK: - Consultas e corpos

/** Filtros de `GET /activities` (e de `/activities/export` e `/activities/print`). */
data class ActivityListQuery(
    val types: List<ActivityType> = emptyList(),
    /** OPEN, DONE, CANCELED, ALL ou OVERDUE; `null` = todos. */
    val status: String? = null,
    val from: LocalDate? = null,
    val to: LocalDate? = null,
    val includeOverdue: Boolean? = null,
    val responsibleIds: List<String> = emptyList(),
    val responsibleTeamIds: List<String> = emptyList(),
    val participantIds: List<String> = emptyList(),
    val createdByIds: List<String> = emptyList(),
    val people: List<String> = emptyList(),
    /** RESPONSIBLE, PARTICIPANT, CREATOR (só com `people`). */
    val roles: List<String> = emptyList(),
    val matterId: String? = null,
    val consultationId: String? = null,
    val taskListId: String? = null,
    val parentActivityId: String? = null,
    val q: String? = null,
    val mine: Boolean? = null,
    val priority: Int? = null,
    /** `list` ou `calendar`. */
    val view: String? = null,
    /** `dueDate|priority|title|createdAt` + `:asc|:desc`. */
    val sort: String? = null,
    val limit: Int? = null,
    val cursor: String? = null,
) {
    val queryItems: List<Pair<String, String>>
        get() = Query().apply {
            add("types", types.joinToString(",") { it.raw })
            add("status", status)
            add("from", from)
            add("to", to)
            add("includeOverdue", includeOverdue)
            add("responsibleIds", responsibleIds.joinToString(","))
            add("responsibleTeamIds", responsibleTeamIds.joinToString(","))
            add("participantIds", participantIds.joinToString(","))
            add("createdByIds", createdByIds.joinToString(","))
            add("people", people.joinToString(","))
            add("roles", roles.joinToString(","))
            add("matterId", matterId)
            add("consultationId", consultationId)
            add("taskListId", taskListId)
            add("parentActivityId", parentActivityId)
            add("q", q?.trim())
            add("mine", mine)
            add("priority", priority)
            add("view", view)
            add("sort", sort)
            add("limit", limit)
            add("cursor", cursor)
        }.items
}

/**
 * Campos de criação e edição (`activityFields`). Na edição vai o formulário inteiro, com `null` explícito, como o web: o
 * servidor mescla com o registro e revalida por tipo.
 */
data class ActivityInput(
    /** Só na criação. */
    val type: ActivityType? = null,
    val title: String = "",
    val titleItemId: String? = null,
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
    val alertAmount: Int? = null,
    val alertUnit: String? = null,
    val externalEmails: List<String> = emptyList(),
    val responsibleId: String? = null,
    val responsibleTeamId: String? = null,
    val participantIds: List<String> = emptyList(),
    val taskListId: String? = null,
    val matterId: String? = null,
    val consultationId: String? = null,
    val parentActivityId: String? = null,
    val recurrenceRule: String? = null,
    val recurrenceUntil: LocalDate? = null,
    /** Só na criação (origem em publicação ou andamento); ausentes não são enviados. */
    val sourcePublicationId: String? = null,
    val sourceMovementId: String? = null,
) {
    /** Corpo JSON: os campos do formulário sempre presentes (com `null` explícito); tipo e origens só quando houver. */
    fun toJson(): JsonObject {
        fun s(v: String?): JsonElement = v?.let { JsonPrimitive(it) } ?: JsonNull
        fun i(v: Int?): JsonElement = v?.let { JsonPrimitive(it) } ?: JsonNull
        val map = LinkedHashMap<String, JsonElement>()
        type?.let { map["type"] = JsonPrimitive(it.raw) }
        map["title"] = JsonPrimitive(title)
        map["titleItemId"] = s(titleItemId)
        map["description"] = s(description)
        map["priority"] = JsonPrimitive(priority)
        map["startAt"] = s(startAt?.let { OrvyaInstant.format(it) })
        map["endAt"] = s(endAt?.let { OrvyaInstant.format(it) })
        map["allDay"] = JsonPrimitive(allDay)
        map["dueDate"] = s(dueDate?.iso)
        map["location"] = s(location)
        map["modality"] = s(modality)
        map["courthouse"] = s(courthouse)
        map["courtRoom"] = s(courtRoom)
        map["meetingUrl"] = s(meetingUrl)
        map["alertAmount"] = i(alertAmount)
        map["alertUnit"] = s(alertUnit)
        map["externalEmails"] = JsonArray(externalEmails.map { JsonPrimitive(it) })
        map["responsibleId"] = s(responsibleId)
        map["responsibleTeamId"] = s(responsibleTeamId)
        map["participantIds"] = JsonArray(participantIds.map { JsonPrimitive(it) })
        map["taskListId"] = s(taskListId)
        map["matterId"] = s(matterId)
        map["consultationId"] = s(consultationId)
        map["parentActivityId"] = s(parentActivityId)
        map["recurrenceRule"] = s(recurrenceRule)
        map["recurrenceUntil"] = s(recurrenceUntil?.iso)
        sourcePublicationId?.let { map["sourcePublicationId"] = JsonPrimitive(it) }
        sourceMovementId?.let { map["sourceMovementId"] = JsonPrimitive(it) }
        return JsonObject(map)
    }

    companion object {
        /** O formulário de edição preenchido com o registro atual (o PUT leva todos os campos). */
        fun editing(a: Activity) = ActivityInput(
            type = null, title = a.title, titleItemId = a.titleItemId, description = a.description, priority = a.priority,
            startAt = a.startAt, endAt = a.endAt, allDay = a.allDay, dueDate = a.dueDate, location = a.location,
            modality = a.modality, courthouse = a.courthouse, courtRoom = a.courtRoom, meetingUrl = a.meetingUrl,
            alertAmount = a.alertAmount, alertUnit = a.alertUnit, externalEmails = a.externalEmails,
            responsibleId = a.responsibleId, responsibleTeamId = a.responsibleTeamId, participantIds = a.participantIds,
            taskListId = a.taskListId, matterId = a.matterId, consultationId = a.consultationId,
            parentActivityId = a.parentActivityId, recurrenceRule = a.recurrenceRule, recurrenceUntil = a.recurrenceUntil,
        )
    }
}

/** Valor de um campo que pode ser alterado ou apagado (o `Patch` do iOS): `Clear` manda `null` explícito. */
sealed class Patch<out T> {
    data class Set<T>(val value: T) : Patch<T>()
    data object Clear : Patch<Nothing>()
}

/** Ações rápidas (`PATCH /activities/{id}/quick`): campo ausente não muda nada; `Patch.Clear` apaga a data. */
data class ActivityQuickPatch(
    val responsibleId: String? = null,
    val responsibleTeamId: String? = null,
    val dueDate: Patch<LocalDate>? = null,
    val startAt: Instant? = null,
    val priority: Int? = null,
) {
    fun toJson(): JsonObject {
        val map = LinkedHashMap<String, JsonElement>()
        responsibleId?.let { map["responsibleId"] = JsonPrimitive(it) }
        responsibleTeamId?.let { map["responsibleTeamId"] = JsonPrimitive(it) }
        when (val d = dueDate) {
            is Patch.Set -> map["dueDate"] = JsonPrimitive(d.value.iso)
            Patch.Clear -> map["dueDate"] = JsonNull
            null -> Unit
        }
        startAt?.let { map["startAt"] = JsonPrimitive(OrvyaInstant.format(it)) }
        priority?.let { map["priority"] = JsonPrimitive(it) }
        return JsonObject(map)
    }
}

/** Reagendamento (`POST /activities/{id}/reschedule`). */
sealed class ActivityReschedulePreset {
    data object Tomorrow : ActivityReschedulePreset()
    data object NextMonday : ActivityReschedulePreset()
    data object None : ActivityReschedulePreset()
    data class Date(val date: LocalDate) : ActivityReschedulePreset()
}

/** Registro de processo (`POST/PUT /activities/records`). */
data class ActivityRecordInput(
    val contentHtml: String,
    val matterId: String,
    val responsibleId: String?,
    val date: LocalDate,
    /** "HH:mm" ou `null` (registro sem hora). */
    val time: String?,
) {
    fun toJson(): JsonObject = JsonObject(
        mapOf(
            "contentHtml" to JsonPrimitive(contentHtml),
            "matterId" to JsonPrimitive(matterId),
            "responsibleId" to (responsibleId?.let { JsonPrimitive(it) } ?: JsonNull),
            "date" to JsonPrimitive(date.iso),
            "time" to (time?.let { JsonPrimitive(it) } ?: JsonNull),
        ),
    )
}

/** Arquivo enviado na conclusão, no cancelamento ou na aba Documentos. */
class ActivityUploadFile(val name: String, val data: ByteArray, val mimeType: String)
