@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.matters.data

import java.time.Instant
import java.time.LocalDate
import java.util.UUID
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import net.orvya.kit.BR
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.MatterRef
import net.orvya.kit.OrvyaJson
import net.orvya.kit.doubleValue
import net.orvya.kit.nilIfBlank
import net.orvya.kit.toJsonElement

// Processos e casos (`backend/app/Modules/Matters`): lista, detalhe, visão geral, andamentos, instâncias e valores.

/** Objeto JSON que mantém os nulos (o `encode` explícito do Swift: nulo limpa a coluna no servidor). */
internal fun jsonWithNulls(vararg pairs: Pair<String, Any?>): JsonObject =
    JsonObject(pairs.associate { (k, v) -> k to toJsonElement(v) })

// MARK: - Rótulos e enums do módulo

object MatterLabels {
    val types = listOf("LAWSUIT" to "Judicial", "CASE" to "Extrajudicial")
    val statuses = listOf("ACTIVE" to "Ativos", "CLOSED" to "Encerrados", "ALL" to "Todos")
    val instances = listOf("FIRST" to "1º Grau", "SECOND" to "2º Grau", "SUPERIOR" to "Superior", "SUPREME" to "Supremo", "OTHER" to "Outra")
    val lastMovementKinds = listOf(
        "LAST_MOVEMENT" to "Último andamento", "NO_MOVEMENT" to "Sem movimento", "CREATED" to "Cadastrados",
        "DISTRIBUTED" to "Distribuídos", "CLOSED" to "Encerrados",
    )
    val monitorStatuses = listOf("LINKED" to "Vinculados", "UNLINKED" to "Não vinculados", "FAILED" to "Com falha de conexão")
    val visibilities = listOf("PUBLIC" to "Todos do escritório", "PRIVATE" to "Acesso privado", "TEAM" to "Equipe selecionada")
    val courtSearchTypes = listOf("CNJ" to "Pelo número do processo (CNJ)", "ORIGIN" to "Pelo número de origem")
    val poles = listOf("ACTIVE" to "Polo ativo", "PASSIVE" to "Polo passivo", "THIRD" to "Terceiros interessados")

    /** Base de juros e multa dos valores do processo (`DEMAND_CHARGE_TYPE_LABEL`). */
    val chargeTypes = listOf(1 to "Original", 2 to "Corrigido")

    fun type(v: String?): String = label(types, v)
    fun instance(v: String?): String = label(instances, v)
    fun lastMovementKind(v: String?): String = label(lastMovementKinds, v)
    fun monitorStatus(v: String?): String = label(monitorStatuses, v)
    fun instanceKind(v: String?): String = when (v) {
        "APPEAL" -> "Recurso"
        "INCIDENT" -> "Desdobramento"
        else -> v ?: ""
    }

    fun matterStatus(v: String?): String = if (v == "CLOSED") "Encerrado" else "Ativo"

    private fun label(list: List<Pair<String, String>>, v: String?): String {
        if (v == null) return ""
        return list.firstOrNull { it.first == v }?.second ?: v
    }

    /** Descrição do vínculo com o tribunal (o ícone de Wi-Fi do web). */
    fun monitorDescription(monitored: Boolean, status: String?): String {
        if (status == "SUSPENDED") return "Monitoramento suspenso pela cota do plano"
        if (status == "PENDING") return "Monitoramento aguardando a primeira coleta"
        if (!monitored) return "Não vinculado ao tribunal"
        if (status == "FAILED") return "A última consulta ao tribunal falhou; nova tentativa automática"
        return "Vinculado ao tribunal (busca automática)"
    }

    /** Situação visual do vínculo: ativo, com problema ou desligado. */
    enum class MonitorState { ACTIVE, PROBLEM, OFF }

    fun monitorState(monitored: Boolean, status: String?): MonitorState {
        val problem = status == "SUSPENDED" || (monitored && status == "FAILED")
        if (monitored && !problem) return MonitorState.ACTIVE
        return if (problem) MonitorState.PROBLEM else MonitorState.OFF
    }

    /** Particípio da ação em lote ("processos encerrados"). */
    val bulkDone: Map<String, String> = mapOf(
        "CHANGE_CLIENT" to "alterados", "CHANGE_RESPONSIBLE" to "alterados", "CLOSE" to "encerrados", "ACTIVATE" to "ativados",
        "DELETE" to "excluídos", "CREATE_MONITORS" to "vinculados ao tribunal", "UNLINK" to "desvinculados do tribunal",
        "MARK_IMPORTANT" to "marcados como importantes", "UNMARK_IMPORTANT" to "desmarcados como importantes",
    )
}

/** Ações em lote de `POST /matters/bulk`. */
enum class MatterBulkAction(val raw: String) {
    CHANGE_CLIENT("CHANGE_CLIENT"), CHANGE_RESPONSIBLE("CHANGE_RESPONSIBLE"), CLOSE("CLOSE"), ACTIVATE("ACTIVATE"),
    DELETE("DELETE"), CREATE_MONITORS("CREATE_MONITORS"), UNLINK("UNLINK"),
    MARK_IMPORTANT("MARK_IMPORTANT"), UNMARK_IMPORTANT("UNMARK_IMPORTANT");

    /** "Encerrando 3 processos…" */
    fun runningMessage(count: Int): String {
        val n = if (count == 1) "1 processo" else "$count processos"
        return when (this) {
            CHANGE_CLIENT -> "Alterando o cliente de $n"
            CHANGE_RESPONSIBLE -> "Alterando o responsável de $n"
            CLOSE -> "Encerrando $n"
            ACTIVATE -> "Ativando $n"
            DELETE -> "Excluindo $n"
            CREATE_MONITORS -> "Vinculando $n ao tribunal"
            UNLINK -> "Desvinculando $n do tribunal"
            MARK_IMPORTANT -> "Marcando $n como ${if (count == 1) "importante" else "importantes"}"
            UNMARK_IMPORTANT -> "Desmarcando $n como ${if (count == 1) "importante" else "importantes"}"
        }
    }

    private val singular: String
        get() = when (this) {
            CHANGE_CLIENT, CHANGE_RESPONSIBLE -> "alterado"
            CLOSE -> "encerrado"
            ACTIVATE -> "ativado"
            DELETE -> "excluído"
            CREATE_MONITORS -> "vinculado ao tribunal"
            UNLINK -> "desvinculado do tribunal"
            MARK_IMPORTANT -> "marcado como importante"
            UNMARK_IMPORTANT -> "desmarcado como importante"
        }

    /** "3 processos encerrados com sucesso." / "2 de 3 processos encerrados; 1 falhou." */
    fun doneMessage(done: Int, failed: Int): String {
        val total = done + failed
        val what = if (done == 1) "processo $singular" else "processos ${MatterLabels.bulkDone[raw] ?: ""}"
        if (failed == 0) return "$done $what com sucesso."
        if (done == 0) return if (total == 1) "Não foi possível concluir a ação no processo." else "Não foi possível concluir a ação nos $total processos."
        return "$done de $total $what; $failed ${if (failed == 1) "falhou" else "falharam"}."
    }
}

// MARK: - Referências simples

@Serializable
data class MatterCourtRef(val id: String, val code: String = "", val name: String? = null)

@Serializable
data class MatterFolderRef(val id: String, val name: String = "", val number: String? = null)

@Serializable
data class MatterNamedRef(val id: String, val name: String = "")

@Serializable
data class MatterRelatedRef(
    val id: String,
    val title: String = "",
    val type: String = "LAWSUIT",
    val status: String = "ACTIVE",
    val cnjNumber: String? = null,
)

@Serializable
data class MatterPermissions(val canEdit: Boolean = false, val canDelete: Boolean = false)

/** Cota de monitoramento (`PlanLimitsService::monitoringQuota` e `GET /lawsuit-monitors/quota`). */
@Serializable
data class MatterMonitoringQuota(
    val limit: Double = 0.0,
    val active: Double = 0.0,
    val suspended: Double = 0.0,
    val available: Double = 0.0,
    val provider: String? = null,
    val sandbox: Boolean? = null,
)

// MARK: - Lista

@Serializable
data class MatterListItem(
    val id: String,
    val recordNumber: String = "",
    val title: String = "",
    val type: String = "LAWSUIT",
    val status: String = "ACTIVE",
    val instance: String? = null,
    val cnjNumber: String? = null,
    val clientNames: List<String> = emptyList(),
    val clientIds: List<String> = emptyList(),
    val subject: String? = null,
    val folder: MatterFolderRef? = null,
    val actionType: String? = null,
    val forum: String? = null,
    val lastMovementAt: Instant? = null,
    val isImportant: Boolean = false,
    val isMonitored: Boolean = false,
    val monitorStatus: String? = null,
    val responsibleId: String? = null,
    val responsibleTeamId: String? = null,
    val responsibleTeamName: String? = null,
    val createdById: String = "",
    val parentMatterId: String? = null,
    val attachedCount: Int = 0,
    val createdAt: Instant? = null,
    val distributedAt: LocalDate? = null,
    val closedAt: Instant? = null,
) {
    val isCase: Boolean get() = type == "CASE"

    /** Número do processo formatado ou "Ficha 0001". */
    val displayNumber: String get() = cnjNumber?.let { BR.cnj(it) } ?: "Ficha $recordNumber"
}

/** Resposta de `POST /matters/search` (`total` com filtros e `grandTotal` só com a visibilidade). */
@Serializable
data class MatterSearchPage(
    val items: List<MatterListItem> = emptyList(),
    val nextCursor: String? = null,
    val total: Int = 0,
    val grandTotal: Int = 0,
) {
    val page: net.orvya.kit.Page<MatterListItem> get() = net.orvya.kit.Page(items, nextCursor, total)
}

/** Período da lista (`lastMovement` dos filtros). */
data class MatterPeriodFilter(val kind: String = "LAST_MOVEMENT", val from: LocalDate? = null, val to: LocalDate? = null) {
    fun toJson(): JsonObject = jsonWithNulls("kind" to kind, "from" to from, "to" to to)
}

/** Filtros da lista de processos (`matterFilters`), também usados na exportação e impressão (`?filters=`). */
data class MatterFilters(
    val status: String = "ACTIVE",
    val lastMovement: MatterPeriodFilter? = null,
    val responsibleIds: List<String> = emptyList(),
    val clientIds: List<String> = emptyList(),
    val teamId: String? = null,
    val type: String = "ALL",
    val important: Boolean? = null,
    val monitorStatus: List<String> = emptyList(),
    val instances: List<String> = emptyList(),
    val q: String? = null,
) {
    /** Quantos filtros estão em vigor (a situação padrão "Ativos" também conta, como no web). */
    val activeCount: Int
        get() {
            var n = if (status != "ALL") 1 else 0
            if (lastMovement != null) n += 1
            n += responsibleIds.size + clientIds.size
            if (teamId != null) n += 1
            if (type != "ALL") n += 1
            if (important == true) n += 1
            n += monitorStatus.size + instances.size
            return n
        }

    /** Há restrição além da situação padrão (decide o estado vazio do módulo). */
    val isFiltering: Boolean get() = copy(q = null) != DEFAULT || !(q ?: "").isBlank()

    /** Objeto dos filtros (`?filters=` da exportação), com os nulos. */
    fun toJson(): JsonObject = jsonWithNulls(
        "status" to status,
        "lastMovement" to lastMovement?.toJson(),
        "responsibleIds" to responsibleIds,
        "clientIds" to clientIds,
        "teamId" to teamId,
        "type" to type,
        "important" to important,
        "monitorStatus" to monitorStatus,
        "instances" to instances,
        "q" to q,
    )

    /** JSON compacto para `?filters=` (exportação e impressão). */
    val json: String get() = OrvyaJson.encodeToString(JsonObject.serializer(), toJson())

    companion object {
        val DEFAULT = MatterFilters()
    }
}

/** Ordenações aceitas pelo backend (`updatedAt` cai no padrão). */
enum class MatterSort(val raw: String, val label: String) {
    LAST_MOVEMENT_DESC("lastMovementAt:desc", "Último andamento: mais recente"),
    LAST_MOVEMENT_ASC("lastMovementAt:asc", "Último andamento: mais antigo"),
    TITLE_ASC("title:asc", "Processo: A a Z"),
    TITLE_DESC("title:desc", "Processo: Z a A"),
    CREATED_DESC("createdAt:desc", "Cadastro: mais recente"),
    CREATED_ASC("createdAt:asc", "Cadastro: mais antigo"),
    DISTRIBUTED_DESC("distributedAt:desc", "Distribuição: mais recente"),
    DISTRIBUTED_ASC("distributedAt:asc", "Distribuição: mais antiga"),
}

// MARK: - Detalhe

@Serializable
data class MatterParty(
    val id: String,
    val contactId: String = "",
    val contactName: String = "",
    val contactKind: String? = null,
    val roleId: String? = null,
    val roleName: String? = null,
    val roleOppositeId: String? = null,
    val pole: String? = null,
    val isClient: Boolean = false,
    val isMainClient: Boolean = false,
) {
    /** Polo efetivo: o gravado ou, nos registros antigos, o da qualificação. */
    val effectivePole: String? get() = pole ?: MatterPoles.pole(roleName)
}

@Serializable
data class MatterInstanceRow(
    val id: String,
    val kind: String = "",
    val parentId: String? = null,
    val instance: String = "",
    val courtId: String? = null,
    val court: MatterCourtRef? = null,
    val cnjNumber: String? = null,
    val searchType: String? = null,
    val status: String = "",
    val isMonitored: Boolean = false,
    val createdAt: Instant? = null,
    /** Só na criação em modo AUTO. */
    val found: Boolean? = null,
    /** Só ao ligar/desligar o monitoramento da instância. */
    val quota: MatterMonitoringQuota? = null,
) {
    /** "Recurso · 2º Grau" */
    val label: String get() = "${MatterLabels.instanceKind(kind)} · ${MatterLabels.instance(instance)}"
}

@Serializable
data class MatterConsultationRef(val id: String, val subject: String = "")

@Serializable
data class MatterDetail(
    val id: String,
    val recordNumber: String = "",
    val type: String = "LAWSUIT",
    val title: String = "",
    val status: String = "ACTIVE",
    val instance: String? = null,
    val instanceLabel: String? = null,
    val cnjNumber: String? = null,
    val cnjFormatted: String? = null,
    val court: MatterCourtRef? = null,
    val courtId: String? = null,
    val courtDivision: String? = null,
    val courtBranch: String? = null,
    val courtForum: String? = null,
    val actionType: String? = null,
    val tribunalUrl: String? = null,
    val subject: String? = null,
    val notes: String? = null,
    val claimValue: String? = null,
    val convictionValue: String? = null,
    val distributedAt: LocalDate? = null,
    val responsibleId: String? = null,
    val responsibleName: String? = null,
    val responsibleTeamId: String? = null,
    val responsibleTeam: MatterNamedRef? = null,
    val createdById: String = "",
    val createdByName: String? = null,
    val visibility: String = "PUBLIC",
    val judicialSecrecy: Boolean? = null,
    val teamId: String? = null,
    val team: MatterNamedRef? = null,
    val isImportant: Boolean = false,
    val isMonitored: Boolean = false,
    val monitorStatus: String? = null,
    val lastMovementAt: Instant? = null,
    val closedAt: Instant? = null,
    val folder: MatterFolderRef? = null,
    val parentMatter: MatterRelatedRef? = null,
    val attached: List<MatterRelatedRef> = emptyList(),
    val instances: List<MatterInstanceRow> = emptyList(),
    val honoraryBannerDismissed: Boolean? = null,
    val fromConsultation: MatterConsultationRef? = null,
    val parties: List<MatterParty> = emptyList(),
    val clientNames: List<String> = emptyList(),
    val version: Int = 0,
    val createdAt: Instant? = null,
    val updatedAt: Instant? = null,
    val permissions: MatterPermissions = MatterPermissions(),
    /** Só na resposta de `POST /matters/{id}/monitor`. */
    val quota: MatterMonitoringQuota? = null,
) {
    val isCase: Boolean get() = type == "CASE"
    val isLawsuit: Boolean get() = type == "LAWSUIT"
    val isActive: Boolean get() = status == "ACTIVE"
    val mainClient: MatterParty? get() = parties.firstOrNull { it.isMainClient } ?: parties.firstOrNull { it.isClient }

    /** Juízo único, como `formatMatterCourt` (sem trechos repetidos). */
    val courtText: String get() = MatterCourtText.format(listOf(courtDivision, courtBranch, courtForum))

    val accessRef: MatterRef
        get() = MatterRef(createdById = createdById, responsibleId = responsibleId ?: "", visibility = visibility, teamId = teamId, participantIds = emptyList())
}

// MARK: - Visão geral

@Serializable
data class MatterInstancesResponse(val root: Root = Root(), val items: List<MatterInstanceRow> = emptyList()) {
    @Serializable
    data class Root(
        val instance: String? = null,
        val status: String? = null,
        val isMonitored: Boolean? = null,
        val monitorStatus: String? = null,
        val cnjNumber: String? = null,
    )
}

@Serializable
data class MatterNextActivity(
    val id: String,
    val type: String = "",
    val title: String = "",
    val dueDate: LocalDate? = null,
    val startAt: Instant? = null,
    val allDay: Boolean? = null,
    val status: String? = null,
    val priority: Int? = null,
    val responsibleId: String? = null,
    val responsibleTeamId: String? = null,
    val responsibleName: String? = null,
)

@Serializable
data class MatterOverviewDocument(
    val id: String,
    val kind: String = "",
    val description: String = "",
    val fileName: String? = null,
    val url: String? = null,
    val mimeType: String? = null,
    val createdAt: Instant? = null,
)

@Serializable
data class MatterOverviewConsultation(
    val id: String,
    val subject: String = "",
    val status: String? = null,
    val lastNoteAt: Instant? = null,
    val createdAt: Instant? = null,
)

@Serializable
data class MatterOverviewHonorary(
    val id: String,
    val kind: String? = null,
    val description: String? = null,
    val value: String? = null,
    val successPct: String? = null,
    val dueDate: LocalDate? = null,
    val status: String = "",
)

@Serializable
data class MatterOverviewExpense(
    val id: String,
    val description: String = "",
    val value: String = "0",
    val date: LocalDate? = null,
    val status: String = "",
)

@Serializable
data class MatterOverview(
    val matter: MatterDetail,
    val honoraryBanner: Boolean = false,
    val movements: Movements = Movements(),
    val instances: MatterInstancesResponse = MatterInstancesResponse(),
    val demands: Demands = Demands(),
    val attachments: Attachments = Attachments(),
    val nextActivities: NextActivities = NextActivities(),
    val documents: Documents = Documents(),
    val consultations: Consultations = Consultations(),
    /** Nulos sem `honoraries.access` ou sem o plano `billing`. */
    val honoraries: Honoraries? = null,
    val expenses: Expenses? = null,
) {
    @Serializable
    data class Movements(val total: Int = 0, val items: List<MatterMovement> = emptyList())

    @Serializable
    data class Demands(
        val count: Int = 0,
        val totals: MatterDemandTotals = MatterDemandTotals(),
        val items: List<MatterDemand> = emptyList(),
        val lastCorrectedAt: Instant? = null,
    )

    @Serializable
    data class Attachments(val parent: MatterRelatedRef? = null, val children: List<MatterRelatedRef> = emptyList())

    @Serializable
    data class NextActivities(
        val open: Int = 0,
        val done: Int = 0,
        val overdue: Int = 0,
        val canceled: Int = 0,
        val items: List<MatterNextActivity> = emptyList(),
    )

    @Serializable
    data class Documents(val total: Int = 0, val items: List<MatterOverviewDocument> = emptyList())

    @Serializable
    data class Consultations(val total: Int = 0, val items: List<MatterOverviewConsultation> = emptyList())

    @Serializable
    data class Honoraries(
        val billed: String = "0",
        val toBill: String = "0",
        val total: String = "0",
        val count: Int = 0,
        val items: List<MatterOverviewHonorary>? = null,
    )

    @Serializable
    data class Expenses(
        val reimbursed: String = "0",
        val toReimburse: String = "0",
        val total: String = "0",
        val count: Int = 0,
        val items: List<MatterOverviewExpense>? = null,
    )

    /** Mesma visão geral com o processo atualizado (depois de uma ação que devolve `MatterDetail`). */
    fun replacing(matter: MatterDetail): MatterOverview = copy(matter = matter)
}

// MARK: - Andamentos

@Serializable
data class MatterMovementActivity(
    val id: String,
    val title: String = "",
    val status: String = "OPEN",
    val startAt: Instant? = null,
    val sourceMovementId: String? = null,
)

@Serializable
data class MatterMovementMatter(val id: String, val title: String = "", val type: String = "LAWSUIT", val cnjNumber: String? = null)

@Serializable
data class MatterMovement(
    val id: String,
    val matterId: String = "",
    val instanceId: String? = null,
    /** `MANUAL`, `AUTOMATIC` ou `PUBLICATION` (gravado ao concluir publicação; não editável). */
    val source: String = "MANUAL",
    val occurredAt: Instant = Instant.EPOCH,
    val contentHtml: String = "",
    val responsibleId: String? = null,
    val responsibleName: String? = null,
    val createdById: String? = null,
    val createdByName: String? = null,
    val shareWithClient: Boolean = false,
    val provenance: JsonElement? = null,
    val createdAt: Instant? = null,
    /** A visão geral não traz as permissões de cada andamento. */
    val permissions: MatterPermissions? = null,
    val linkedActivities: List<MatterMovementActivity>? = null,
    /** Só nos andamentos globais (`GET /movements`). */
    val matter: MatterMovementMatter? = null,
) {
    val isManual: Boolean get() = source == "MANUAL"
    val parsed: MatterMovementText get() = MatterMovementText(contentHtml)

    /** "Movimentado por": o tribunal informa no texto; manuais mostram o responsável. */
    val movedBy: String? get() = if (source == "AUTOMATIC") parsed.by else (responsibleName ?: createdByName)
}

/** Corpo de `POST/PUT /matters/{id}/movements`. */
data class MatterMovementInput(
    val contentHtml: String,
    val responsibleId: String?,
    val date: LocalDate,
    /** "HH:MM" ou nulo. */
    val time: String?,
    val instanceId: String?,
    val shareWithClient: Boolean,
) {
    fun toJson(): JsonObject = jsonWithNulls(
        "contentHtml" to contentHtml, "responsibleId" to responsibleId, "date" to date, "time" to time,
        "instanceId" to instanceId, "shareWithClient" to shareWithClient,
    )
}

// MARK: - Cadastro e edição

/** Parte no corpo do cadastro (`matterParty`): contato existente (`contactId`) ou novo (`contactName`). */
data class MatterPartyInput(
    /** Identidade local da linha (não vai ao servidor). */
    val key: String = UUID.randomUUID().toString(),
    val contactId: String? = null,
    val contactName: String? = null,
    /** Nome exibido do contato existente (não vai ao servidor). */
    val contactLabel: String? = null,
    val roleId: String? = null,
    val roleName: String? = null,
    val roleLabel: String? = null,
    val roleOppositeId: String? = null,
    val pole: String,
    val isClient: Boolean = false,
    val isMainClient: Boolean = false,
) {
    val displayName: String get() = contactLabel ?: contactName ?: ""
    val displayRole: String get() = roleLabel ?: roleName ?: ""
    val hasContact: Boolean get() = !contactId.isNullOrEmpty() || contactName.nilIfBlank != null
    val hasRole: Boolean get() = !roleId.isNullOrEmpty() || roleName.nilIfBlank != null
    val isBlank: Boolean get() = !hasContact && !hasRole

    fun toJson(): JsonObject = jsonWithNulls(
        "contactId" to contactId,
        "contactName" to (if (contactId == null) contactName.nilIfBlank else null),
        "roleId" to roleId,
        "roleName" to (if (roleId == null) roleName.nilIfBlank else null),
        "pole" to pole,
        "isClient" to isClient,
        "isMainClient" to (isClient && isMainClient),
    )

    companion object {
        /** Linha da parte já cadastrada (edição): nomes nulos, como `mergeMatterEdit`. */
        fun from(p: MatterParty) = MatterPartyInput(
            contactId = p.contactId, contactLabel = p.contactName, roleId = p.roleId, roleLabel = p.roleName, roleOppositeId = p.roleOppositeId,
            pole = MatterPoles.editablePole(p.pole, p.roleName, p.isClient), isClient = p.isClient, isMainClient = p.isMainClient,
        )
    }
}

/** Corpo completo de `POST /matters` e `PUT /matters/{id}` (o PUT é sempre completo). */
data class MatterInput(
    val type: String = "LAWSUIT",
    val title: String = "",
    val parties: List<MatterPartyInput> = emptyList(),
    val instance: String? = "FIRST",
    val cnjNumber: String? = null,
    val courtId: String? = null,
    val courtDivision: String? = null,
    val courtBranch: String? = null,
    val courtForum: String? = null,
    val actionType: String? = null,
    val tribunalUrl: String? = null,
    val subject: String? = null,
    val notes: String? = null,
    val claimValue: String? = null,
    val convictionValue: String? = null,
    val distributedAt: LocalDate? = null,
    val responsibleId: String? = null,
    val responsibleTeamId: String? = null,
    val visibility: String = "PUBLIC",
    val teamId: String? = null,
    val fromConsultationId: String? = null,
    val judicialSecrecy: Boolean = false,
) {
    /** Título derivado das partes ("Autor e Outro x Réu"). */
    val generatedTitle: String get() = MatterTitle.make(parties.map { MatterTitlePart(it.displayName, it.displayRole, it.pole) })

    /** Corpo pronto para envio: título das partes, linhas vazias fora, campos judiciais limpos no extrajudicial. */
    fun normalized(): MatterInput {
        val rows = parties.filter { !it.isBlank }
        var b = copy(
            parties = rows,
            title = MatterTitle.make(rows.map { MatterTitlePart(it.displayName, it.displayRole, it.pole) }),
            cnjNumber = cnjNumber?.let { MatterCNJ.digits(it).nilIfBlank },
            tribunalUrl = tribunalUrl.nilIfBlank,
            courtDivision = courtDivision.nilIfBlank,
            actionType = actionType.nilIfBlank,
            subject = subject.nilIfBlank,
            notes = notes.nilIfBlank,
        )
        if (type == "CASE") {
            b = b.copy(cnjNumber = null, tribunalUrl = null, claimValue = null, convictionValue = null, distributedAt = null)
        }
        if (visibility != "TEAM") b = b.copy(teamId = null)
        return b
    }

    fun toJson(): JsonObject {
        val base = linkedMapOf<String, Any?>(
            "type" to type, "title" to title, "parties" to parties.map { it.toJson() }, "instance" to instance, "cnjNumber" to cnjNumber,
            "courtId" to courtId, "courtDivision" to courtDivision, "courtBranch" to courtBranch, "courtForum" to courtForum,
            "actionType" to actionType, "tribunalUrl" to tribunalUrl, "subject" to subject, "notes" to notes,
            // Valores ausentes não alteram a coluna; nulos limpam. O formulário sempre informa os dois.
            "claimValue" to claimValue, "convictionValue" to convictionValue, "distributedAt" to distributedAt,
            "responsibleId" to responsibleId, "responsibleTeamId" to responsibleTeamId, "visibility" to visibility, "teamId" to teamId,
        )
        if (fromConsultationId != null) base["fromConsultationId"] = fromConsultationId
        base["judicialSecrecy"] = judicialSecrecy
        return JsonObject(base.mapValues { toJsonElement(it.value) })
    }

    companion object {
        /** Estado atual do processo, para mesclar só o grupo editado (`mergeMatterEdit`). */
        fun from(m: MatterDetail) = MatterInput(
            type = m.type, title = m.title, parties = m.parties.map { MatterPartyInput.from(it) }, instance = m.instance, cnjNumber = m.cnjNumber,
            courtId = m.courtId, courtDivision = m.courtDivision, courtBranch = m.courtBranch, courtForum = m.courtForum, actionType = m.actionType,
            tribunalUrl = m.tribunalUrl, subject = m.subject, notes = m.notes, claimValue = m.claimValue, convictionValue = m.convictionValue,
            distributedAt = m.distributedAt, responsibleId = if (m.responsibleTeamId == null) m.responsibleId else null,
            responsibleTeamId = m.responsibleTeamId, visibility = m.visibility, teamId = m.teamId, judicialSecrecy = m.judicialSecrecy ?: false,
        )
    }
}

/** Grupos de edição do detalhe (`MATTER_EDIT_GROUPS`): o PUT é completo, mas só os campos do grupo mudam. */
enum class MatterEditGroup(val raw: String) {
    PROCESS("process"), PARTIES("parties"), ACCESS("access"), VALUES("values"), NOTES("notes");

    fun title(isCase: Boolean): String = when (this) {
        PROCESS -> "Dados processuais"
        PARTIES -> "Partes e envolvidos"
        ACCESS -> "Responsável e acesso"
        VALUES -> "Valores cadastrais"
        NOTES -> if (isCase) "Descrição e observações" else "Assunto e observações"
    }

    /** Mescla os campos do grupo editado sobre o processo atual (`mergeMatterEdit`). */
    fun merge(current: MatterDetail, edited: MatterInput): MatterInput {
        val m = current
        val e = edited
        var body = MatterInput.from(m)
        body = when (this) {
            PROCESS -> {
                var b = body.copy(
                    type = e.type, instance = e.instance, cnjNumber = e.cnjNumber, courtId = e.courtId, actionType = e.actionType,
                    tribunalUrl = e.tribunalUrl, distributedAt = e.distributedAt, judicialSecrecy = e.judicialSecrecy,
                )
                if (e.courtDivision.nilIfBlank != m.courtText.nilIfBlank) {
                    b = b.copy(courtDivision = e.courtDivision, courtBranch = null, courtForum = null)
                }
                b
            }
            PARTIES -> body.copy(parties = e.parties)
            ACCESS -> body.copy(
                responsibleId = e.responsibleId, responsibleTeamId = e.responsibleTeamId, visibility = e.visibility, teamId = e.teamId,
                judicialSecrecy = e.judicialSecrecy,
            )
            VALUES -> body.copy(claimValue = e.claimValue, convictionValue = e.convictionValue)
            NOTES -> body.copy(subject = e.subject, notes = e.notes)
        }
        var out = body.normalized()
        // O título só muda quando as partes mudam (o servidor grava o que vier).
        if (this != PARTIES) out = out.copy(title = m.title)
        return out
    }
}

// MARK: - Consulta pelo número (POST /matters/lookup)

@Serializable
data class MatterLookupParty(
    val contactId: String? = null,
    val contactName: String = "",
    val roleId: String? = null,
    val roleName: String? = null,
    val pole: String? = null,
    val isClient: Boolean = false,
)

@Serializable
data class MatterLookupResult(
    val cnjNumber: String = "",
    val court: MatterCourtRef? = null,
    val instance: String? = null,
    val courtDivision: String? = null,
    val actionType: String? = null,
    val subject: String? = null,
    val claimValue: String? = null,
    val distributedAt: LocalDate? = null,
    val parties: List<MatterLookupParty> = emptyList(),
) {
    /** Junta as partes encontradas às já informadas (`mergeLookupParties`). */
    fun mergedParties(into: List<MatterPartyInput>): List<MatterPartyInput> {
        val result = into.filter { !it.isBlank }.toMutableList()
        for (party in parties) {
            val name = party.contactName.trim().lowercase(BR.locale)
            val pole = party.pole ?: MatterPoles.pole(party.roleName) ?: (if (party.isClient) "ACTIVE" else "PASSIVE")
            val i = result.indexOfFirst {
                (party.contactId != null && it.contactId == party.contactId) || it.displayName.trim().lowercase(BR.locale) == name
            }
            if (i >= 0) {
                if (!result[i].hasRole) {
                    result[i] = result[i].copy(
                        roleId = party.roleId,
                        roleName = if (party.roleId == null) party.roleName else null,
                        roleLabel = party.roleName,
                        pole = pole,
                    )
                }
            } else {
                result += MatterPartyInput(
                    contactId = party.contactId, contactName = if (party.contactId == null) party.contactName else null,
                    contactLabel = party.contactName, roleId = party.roleId, roleName = if (party.roleId == null) party.roleName else null,
                    roleLabel = party.roleName, pole = pole, isClient = party.isClient,
                )
            }
        }
        return MatterPoles.withEmptyPoles(result)
    }
}

// MARK: - Recursos e desdobramentos

data class MatterInstanceInput(
    val kind: String,
    val mode: String,
    val parentId: String?,
    val instance: String,
    val courtId: String,
    val searchType: String?,
    val cnjNumber: String?,
    val monitor: Boolean,
) {
    fun toJson(): JsonObject = jsonWithNulls(
        "kind" to kind, "mode" to mode, "parentId" to parentId, "instance" to instance, "courtId" to courtId,
        "searchType" to (if (mode == "AUTO") searchType else null),
        "cnjNumber" to cnjNumber?.let { MatterCNJ.digits(it).nilIfBlank },
        "monitor" to monitor,
    )
}

// MARK: - Valores do processo (demandas)

@Serializable
data class MatterDemandTotals(
    val original: String = "0",
    val corrected: String = "0",
    val provision: String = "0",
    val correctedProvision: String = "0",
)

@Serializable
data class MatterDemand(
    val id: String,
    val subject: String = "",
    val originalValue: String = "0",
    val baseDate: LocalDate = LocalDate.of(1970, 1, 1),
    val indexCode: String? = null,
    val interestType: Int? = null,
    val interestPct: String? = null,
    val penaltyType: Int? = null,
    val penaltyPct: String? = null,
    val risk: Int? = null,
    val riskLabel: String? = null,
    val provisionPct: String? = null,
    val correctedValue: String? = null,
    val correctedAt: Instant? = null,
    val provisionValue: String = "0",
    val correctedProvisionValue: String = "0",
    val indexMissing: Boolean? = null,
    val calc: JsonElement? = null,
)

@Serializable
data class MatterDemandsResponse(
    val matter: MatterInfo,
    val items: List<MatterDemand> = emptyList(),
    val totals: MatterDemandTotals = MatterDemandTotals(),
    val lastCorrectedAt: Instant? = null,
) {
    @Serializable
    data class MatterInfo(val id: String, val title: String = "", val type: String = "LAWSUIT", val canEdit: Boolean? = null)
}

@Serializable
data class MatterDemandRecalc(
    val items: List<MatterDemand> = emptyList(),
    val totals: MatterDemandTotals = MatterDemandTotals(),
    val lastCorrectedAt: Instant? = null,
    val indexMissing: Boolean = false,
)

@Serializable
data class MatterDemandTypes(
    val economicIndexes: List<Index> = emptyList(),
    val riskTypes: List<Option> = emptyList(),
    val chargeTypes: List<Option>? = null,
) {
    @Serializable
    data class Index(val value: String, val label: String = "", val hasSeries: Boolean = false, val lastMonth: String? = null) {
        /** "IPCA (até 10/2026)" */
        val display: String
            get() {
                val m = lastMonth
                if (!hasSeries || m == null) return label
                return "$label (até ${m.split("-").reversed().joinToString("/")})"
            }
    }

    @Serializable
    data class Option(val value: Int, val label: String = "")
}

/** Corpo de `POST/PUT /matters/{id}/demands`. Percentuais como texto (vírgula aceita). */
data class MatterDemandInput(
    val subject: String,
    val originalValue: String,
    val baseDate: LocalDate,
    val indexCode: String?,
    val interestType: Int = 1,
    val interestPct: String?,
    val penaltyType: Int = 1,
    val penaltyPct: String?,
    val risk: Int?,
    val provisionPct: String?,
) {
    fun toJson(): JsonObject = jsonWithNulls(
        "subject" to subject.trim(), "originalValue" to originalValue, "baseDate" to baseDate, "indexCode" to indexCode.nilIfBlank,
        "interestType" to interestType, "interestPct" to interestPct.nilIfBlank, "penaltyType" to penaltyType,
        "penaltyPct" to penaltyPct.nilIfBlank, "risk" to risk, "provisionPct" to provisionPct.nilIfBlank,
    )
}

// MARK: - Tarefas em segundo plano (GET /jobs/{id})

@Serializable
data class MatterBulkResult(
    val action: String? = null,
    val total: Int = 0,
    val done: Int = 0,
    val failed: Int = 0,
    val errors: List<Failure> = emptyList(),
) {
    @Serializable
    data class Failure(val id: String, val title: String? = null, val message: String = "")
}

@Serializable
data class MatterJobStatus(
    val id: String,
    val name: String? = null,
    /** `waiting`, `delayed`, `active`, `completed` ou `failed`. */
    val state: String = "waiting",
    val progress: JsonElement? = null,
    val result: MatterBulkResult? = null,
    val failedReason: String? = null,
) {
    val isFinished: Boolean get() = state == "completed" || state == "failed"
    val progressPercent: Double get() = progress.doubleValue ?: 0.0
}

@Serializable
data class MatterJobRef(val jobId: String = "")
