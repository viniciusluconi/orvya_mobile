@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.calculations.data

import java.time.Instant
import java.util.UUID
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import net.orvya.kit.ApiClient
import net.orvya.kit.Endpoint
import net.orvya.kit.FlexibleDoubleSerializer
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.Query

// Business Intelligence (`/dashboards/...`): números limitados pela visibilidade do membro.

/** Contagem por tipo de atividade (`Totals`). */
@Serializable
data class DashboardTotals(
    @SerialName("TASK") @Serializable(with = FlexIntSerializer::class) val task: Int = 0,
    @SerialName("EVENT") @Serializable(with = FlexIntSerializer::class) val event: Int = 0,
    @SerialName("DEADLINE") @Serializable(with = FlexIntSerializer::class) val deadline: Int = 0,
    @SerialName("HEARING") @Serializable(with = FlexIntSerializer::class) val hearing: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val total: Int = 0,
) {
    /** Valor por tipo, na ordem do web (prazos, audiências, eventos, tarefas). */
    fun value(type: DashboardActivityType): Int = when (type) {
        DashboardActivityType.DEADLINE -> deadline
        DashboardActivityType.HEARING -> hearing
        DashboardActivityType.EVENT -> event
        DashboardActivityType.TASK -> task
    }
}

enum class DashboardActivityType(val raw: String, val plural: String, val singular: String) {
    DEADLINE("DEADLINE", "Prazos", "Prazo"),
    HEARING("HEARING", "Audiências", "Audiência"),
    EVENT("EVENT", "Eventos", "Evento"),
    TASK("TASK", "Tarefas", "Tarefa"),
}

/** Atividades por responsável e tipo (`ByResp`): as contagens vêm no mesmo objeto. */
@Serializable
data class DashboardByResponsible(
    val userId: String = UUID.randomUUID().toString(),
    val name: String = "",
    @SerialName("TASK") @Serializable(with = FlexIntSerializer::class) val task: Int = 0,
    @SerialName("EVENT") @Serializable(with = FlexIntSerializer::class) val event: Int = 0,
    @SerialName("DEADLINE") @Serializable(with = FlexIntSerializer::class) val deadline: Int = 0,
    @SerialName("HEARING") @Serializable(with = FlexIntSerializer::class) val hearing: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val total: Int = 0,
) {
    val id: String get() = userId
    val totals: DashboardTotals get() = DashboardTotals(task, event, deadline, hearing, total)
}

@Serializable
data class DashboardBucket(
    val key: String = UUID.randomUUID().toString(),
    val label: String = "",
    @Serializable(with = FlexIntSerializer::class) val count: Int = 0,
)

@Serializable
data class DashboardMonthVariation(
    val key: String = UUID.randomUUID().toString(),
    val label: String = "",
    @Serializable(with = FlexIntSerializer::class) val count: Int = 0,
    /** Variação percentual sobre o mês anterior. */
    @Serializable(with = FlexibleDoubleSerializer::class) val variation: Double = 0.0,
)

/** `GET /dashboards/overview?period=30|60|90&clientId=`. */
@Serializable
data class DashboardOverview(
    val updatedAt: Instant? = null,
    val overdue: Overdue = Overdue(),
    val movement: Movement = Movement(),
    val matters: Matters = Matters(),
) {
    @Serializable
    data class Overdue(val totals: DashboardTotals = DashboardTotals(), val byResponsible: List<DashboardByResponsible> = emptyList())

    @Serializable
    data class Movement(
        @Serializable(with = FlexIntSerializer::class) val periodDays: Int = 30,
        @Serializable(with = FlexIntSerializer::class) val active: Int = 0,
        @Serializable(with = FlexIntSerializer::class) val withMovement: Int = 0,
        @Serializable(with = FlexIntSerializer::class) val withoutMovement: Int = 0,
        val weekly: List<DashboardBucket> = emptyList(),
        val monthly: List<DashboardBucket> = emptyList(),
    )

    @Serializable
    data class Matters(
        val months: List<DashboardMonthVariation> = emptyList(),
        @Serializable(with = FlexIntSerializer::class) val current: Int = 0,
        @Serializable(with = FlexibleDoubleSerializer::class) val variation: Double = 0.0,
        @Serializable(with = FlexIntSerializer::class) val lawsuits: Int = 0,
        @Serializable(with = FlexIntSerializer::class) val cases: Int = 0,
    )
}

@Serializable
data class DashboardPeriodLabel(val label: String = "")

@Serializable
data class DashboardPersonCount(
    val userId: String = UUID.randomUUID().toString(),
    val name: String = "",
    @Serializable(with = FlexIntSerializer::class) val count: Int = 0,
    @Serializable(with = FlexibleDoubleSerializer::class) val pct: Double? = null,
) {
    val id: String get() = userId
}

@Serializable
data class DashboardCreatedClosed(
    val key: String = UUID.randomUUID().toString(),
    val label: String = "",
    @Serializable(with = FlexIntSerializer::class) val created: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val closed: Int = 0,
)

/** `GET /dashboards/strategic?period=&responsibleIds=a,b`. */
@Serializable
data class DashboardStrategic(
    val updatedAt: Instant? = null,
    val period: DashboardPeriodLabel = DashboardPeriodLabel(),
    val movementByResponsible: MovementByResponsible = MovementByResponsible(),
    val toDoByResponsible: ByResponsibleBlock = ByResponsibleBlock(),
    val activeMattersByResponsible: ActiveMatters = ActiveMatters(),
    val doneByResponsible: ByResponsibleBlock = ByResponsibleBlock(),
    val mattersCreatedClosed: List<DashboardCreatedClosed> = emptyList(),
) {
    @Serializable
    data class MovementByResponsible(
        val insufficient: Boolean = false,
        @Serializable(with = FlexIntSerializer::class) val minimum: Int = 0,
        val items: List<DashboardPersonCount> = emptyList(),
    )

    @Serializable
    data class ByResponsibleBlock(val totals: DashboardTotals = DashboardTotals(), val items: List<DashboardByResponsible> = emptyList())

    @Serializable
    data class ActiveMatters(@Serializable(with = FlexIntSerializer::class) val total: Int = 0, val items: List<DashboardPersonCount> = emptyList())
}

@Serializable
data class DashboardPersonalMonth(
    val key: String = UUID.randomUUID().toString(),
    val label: String = "",
    @SerialName("TASK") @Serializable(with = FlexIntSerializer::class) val task: Int = 0,
    @SerialName("EVENT") @Serializable(with = FlexIntSerializer::class) val event: Int = 0,
    @SerialName("DEADLINE") @Serializable(with = FlexIntSerializer::class) val deadline: Int = 0,
    @SerialName("HEARING") @Serializable(with = FlexIntSerializer::class) val hearing: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val total: Int = 0,
) {
    val totals: DashboardTotals get() = DashboardTotals(task, event, deadline, hearing, total)
}

/** `GET /dashboards/personal`. */
@Serializable
data class DashboardPersonal(
    val updatedAt: Instant? = null,
    val months: List<DashboardPersonalMonth> = emptyList(),
    val totals: DashboardTotals = DashboardTotals(),
)

/** `GET /dashboards/activities?period=&responsibleIds=`. */
@Serializable
data class DashboardActivities(
    val updatedAt: Instant? = null,
    val period: DashboardPeriodLabel = DashboardPeriodLabel(),
    val toDo: Block = Block(),
    val done: Block = Block(),
) {
    @Serializable
    data class Block(val totals: DashboardTotals = DashboardTotals(), val byResponsible: List<DashboardByResponsible> = emptyList())
}

enum class DashboardPeriod(val raw: String, val label: String) {
    WEEK("week", "Esta semana"),
    MONTH("month", "Este mês"),
    NEXT30("next30", "Próximos 30 dias"),
    LAST30("last30", "Últimos 30 dias"),
    LAST90("last90", "Últimos 90 dias"),
    YEAR("year", "Este ano"),
}

/** Business Intelligence: visão geral, gestão estratégica, estatísticas pessoais e análise de atividades. */
class DashboardsService(private val client: ApiClient) {
    /** `period` em dias (30, 60 ou 90) para a movimentação; `clientId` filtra os processos do cliente. */
    suspend fun overview(periodDays: Int = 30, clientId: String? = null): DashboardOverview =
        client.send(Endpoint.get("/dashboards/overview", Query().add("clientId", clientId).add("period", periodDays)))

    suspend fun strategic(period: DashboardPeriod = DashboardPeriod.MONTH, responsibleIds: List<String> = emptyList()): DashboardStrategic =
        client.send(Endpoint.get("/dashboards/strategic", Query().add("period", period.raw).add("responsibleIds", responsibleIds.ifEmpty { null }?.joinToString(","))))

    suspend fun personal(): DashboardPersonal = client.send(Endpoint.get("/dashboards/personal"))

    suspend fun activities(period: DashboardPeriod = DashboardPeriod.WEEK, responsibleIds: List<String> = emptyList()): DashboardActivities =
        client.send(Endpoint.get("/dashboards/activities", Query().add("period", period.raw).add("responsibleIds", responsibleIds.ifEmpty { null }?.joinToString(","))))
}
