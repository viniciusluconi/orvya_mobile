package net.orvya.feature.calculations.data

import java.time.LocalDate
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Query
import net.orvya.kit.boolValue
import net.orvya.kit.get
import net.orvya.kit.iso
import net.orvya.kit.parseLocalDate
import net.orvya.kit.stringValue

// Central de relatórios (`/reports`): filtros num objeto JSON na query (`?filters={...}`), contagem, PDF e a exportação
// de dados de cada módulo. Exige o plano `reports`; os financeiros exigem `financial.access` (e o fluxo de caixa, o
// plano `financial`).

enum class ReportType(val raw: String, val label: String, val systemImage: String) {
    ACTIVITIES("activities", "Atividades", "checklist"),
    MATTERS("matters", "Processos", "briefcase"),
    CONTACTS("contacts", "Contatos", "person.2"),
    CONSULTATIONS("consultations", "Atendimentos", "bubble.left.and.text.bubble.right"),
    PARTIES("parties", "Partes", "person.3"),
    VALUES("values", "Valores dos processos", "dollarsign.circle"),
    CASH_FLOW("cash-flow", "Fluxo de caixa", "chart.line.uptrend.xyaxis"),
    CHARGES("charges", "Cobranças", "qrcode"),
    STATEMENT("statement", "Extrato", "list.bullet.rectangle");

    val group: ReportGroup
        get() = when (this) {
            ACTIVITIES, CONTACTS, CONSULTATIONS -> ReportGroup.OFFICE
            MATTERS, PARTIES, VALUES -> ReportGroup.MATTERS
            CASH_FLOW, CHARGES, STATEMENT -> ReportGroup.FINANCIAL
        }

    val isFinancial: Boolean get() = group == ReportGroup.FINANCIAL
}

enum class ReportGroup(val label: String) {
    OFFICE("Rotina do escritório"),
    MATTERS("Processos e partes"),
    FINANCIAL("Financeiro");

    /** Ordem do seletor: grupos e, dentro deles, a ordem de `REPORT_TABS`. */
    val types: List<ReportType> get() = ReportType.entries.filter { it.group == this }
}

/** Filtros de um relatório (objeto JSON livre, como no web). Valores vazios saem do objeto. Imutável: `set` devolve outro. */
class ReportFilters(initial: Map<String, JsonElement> = emptyMap()) {
    val values: Map<String, JsonElement> = initial.filterValues { !isEmpty(it) }

    operator fun get(key: String): JsonElement? = values[key]

    fun with(key: String, value: JsonElement?): ReportFilters {
        val m = values.toMutableMap()
        if (value != null && !isEmpty(value)) m[key] = value else m.remove(key)
        return ReportFilters(m)
    }

    fun string(key: String): String? {
        val p = values[key] as? JsonPrimitive ?: return null
        if (p is JsonNull) return null
        if (p.isString) return p.content
        p.booleanOrNull?.let { return if (it) "true" else "false" }
        val n = p.doubleOrNull ?: return p.content
        return if (Math.rint(n) == n) n.toLong().toString() else n.toString()
    }

    fun strings(key: String): List<String> = values[key].strings
    fun bool(key: String): Boolean = values[key].boolValue == true

    fun set(key: String, value: String?): ReportFilters = with(key, value?.let { JsonPrimitive(it) })
    fun set(key: String, list: List<String>): ReportFilters = with(key, JsonArray(list.map { JsonPrimitive(it) }))
    fun setBool(key: String, value: Boolean?): ReportFilters = with(key, value?.let { JsonPrimitive(it) })

    /** JSON do parâmetro `filters` (sem os vazios), com as chaves em ordem. */
    val json: String get() = OrvyaJson.encodeToString(JsonObject.serializer(), JsonObject(values.toSortedMap()))

    /** Parâmetros "nativos" das exportações de cada módulo (listas repetidas; objetos aninhados ficam de fora). */
    val flatQuery: List<Pair<String, String>>
        get() {
            val q = Query()
            for (key in values.keys.sorted()) {
                when (val v = values[key]) {
                    is JsonArray -> q.add(key, v.mapNotNull { it.stringValue })
                    is JsonPrimitive -> if (v !is JsonNull) q.add(key, string(key))
                    else -> Unit
                }
            }
            return q.items
        }

    /** Período do relatório (o de processos fica em `lastMovement`). */
    fun period(type: ReportType): Pair<LocalDate?, LocalDate?> {
        val holder: JsonElement? = if (type == ReportType.MATTERS) values["lastMovement"] else JsonObject(values)
        return parseLocalDate(holder["from"].stringValue) to parseLocalDate(holder["to"].stringValue)
    }

    /** Os filtros que de fato valem (o relatório completo de um processo usa só o processo). */
    fun effective(type: ReportType): ReportFilters {
        if (type == ReportType.MATTERS && string("model") == "DETAIL") {
            return ReportFilters(mapOf("model" to JsonPrimitive("DETAIL"))).with("matterId", values["matterId"])
        }
        return this
    }

    /** Mensagem quando falta a seleção obrigatória (processo ou conta). */
    fun missingSelection(type: ReportType): String? {
        val needsMatter = type == ReportType.PARTIES || type == ReportType.VALUES || (type == ReportType.MATTERS && string("model") == "DETAIL")
        if (needsMatter && string("matterId") == null) return "Selecione um processo."
        if ((type == ReportType.CHARGES || type == ReportType.STATEMENT) && string("accountId") == null) return "Selecione uma conta."
        return null
    }

    fun hasInvertedPeriod(type: ReportType): Boolean {
        val (from, to) = period(type)
        return from != null && to != null && from > to
    }

    override fun equals(other: Any?): Boolean = other is ReportFilters && other.values == values
    override fun hashCode(): Int = values.hashCode()

    companion object {
        fun isEmpty(v: JsonElement): Boolean = when (v) {
            is JsonNull -> true
            is JsonPrimitive -> v.isString && v.content.isEmpty()
            is JsonArray -> v.isEmpty()
            else -> false
        }

        /** Padrões de cada relatório (`defaults(type)` do web). */
        fun defaults(type: ReportType, today: LocalDate = CalcDates.todaySP()): ReportFilters = when (type) {
            ReportType.ACTIVITIES -> ReportFilters(mapOf("status" to JsonPrimitive("OPEN"), "sort" to JsonPrimitive("dueDate:asc")))
            ReportType.MATTERS -> ReportFilters(mapOf("status" to JsonPrimitive("ACTIVE"), "type" to JsonPrimitive("ALL"), "model" to JsonPrimitive("LISTA"), "sort" to JsonPrimitive("title:asc")))
            ReportType.CONSULTATIONS -> ReportFilters(mapOf("status" to JsonPrimitive("ACTIVE")))
            ReportType.CASH_FLOW -> ReportFilters(mapOf("year" to JsonPrimitive(today.year)))
            ReportType.CHARGES -> ReportFilters(mapOf("sort" to JsonPrimitive("dueDate"), "dir" to JsonPrimitive("desc")))
            ReportType.STATEMENT -> ReportFilters(mapOf("from" to JsonPrimitive(today.minusDays(29).iso), "to" to JsonPrimitive(today.iso)))
            else -> ReportFilters()
        }
    }
}

/** Contagem do relatório (`{count, unit}`; `unit` = "registros" ou "meses"). */
@Serializable
data class ReportCount(
    @Serializable(with = FlexIntSerializer::class) val count: Int = 0,
    val unit: String = "registros",
) {
    val text: String
        get() {
            if (unit == "meses") return if (count == 1) "mês no relatório" else "meses no relatório"
            return if (count == 1) "registro no relatório" else "registros no relatório"
        }
}

/** Opções de apoio aos filtros (contas, centros de custo, listas de tarefas). */
data class ReportLookup(val id: String, val name: String, val chargeEnabled: Boolean, val chargeProvider: String?)

object ReportCatalog {
    val activityStatus = listOf("ALL" to "Todas", "OPEN" to "A concluir", "OVERDUE" to "Atrasadas", "DONE" to "Concluídas", "CANCELED" to "Canceladas")
    val activityTypes = listOf("TASK" to "Tarefa", "EVENT" to "Evento", "DEADLINE" to "Prazo", "HEARING" to "Audiência")
    val activityRoles = listOf("RESPONSIBLE" to "Responsáveis", "PARTICIPANT" to "Envolvidos", "CREATOR" to "Quem criou")
    val activityPriority = listOf("0" to "Sem prioridade", "1" to "Baixa", "2" to "Média", "3" to "Alta")
    val activitySort = listOf("dueDate:asc" to "Data crescente", "dueDate:desc" to "Data decrescente", "priority:desc" to "Prioridade", "title:asc" to "Título", "createdAt:desc" to "Mais recentes")

    val matterModels = listOf("LISTA" to "Lista de processos", "FICHA" to "Fichas completas", "RESUMO" to "Resumo por tipo, responsável e instância", "DETAIL" to "Relatório completo de um processo")
    val matterStatus = listOf("ACTIVE" to "Ativos", "CLOSED" to "Encerrados", "ALL" to "Todos")
    val matterTypes = listOf("ALL" to "Todos", "LAWSUIT" to "Processo judicial", "CASE" to "Caso extrajudicial")
    val lastMovementKinds = listOf("LAST_MOVEMENT" to "Último andamento", "NO_MOVEMENT" to "Sem movimento", "CREATED" to "Cadastrados", "DISTRIBUTED" to "Distribuídos", "CLOSED" to "Encerrados")
    val monitorStatus = listOf("LINKED" to "Vinculados", "UNLINKED" to "Não vinculados", "FAILED" to "Com falha de conexão")
    val instances = listOf("FIRST" to "1º Grau", "SECOND" to "2º Grau", "SUPERIOR" to "Superior", "SUPREME" to "Supremo", "OTHER" to "Outra")
    val matterSort = listOf(
        "title:asc" to "Título A–Z", "title:desc" to "Título Z–A", "lastMovementAt:desc" to "Movimentação mais recente", "lastMovementAt:asc" to "Movimentação mais antiga",
        "createdAt:desc" to "Cadastros mais recentes", "createdAt:asc" to "Cadastros mais antigos", "distributedAt:desc" to "Distribuição mais recente", "distributedAt:asc" to "Distribuição mais antiga",
    )

    val contactProfile = listOf("true" to "Cliente", "false" to "Contato")
    val contactNotifications = listOf("WITH" to "Com notificação", "WITHOUT" to "Sem notificação")
    val contactNotificationTypes = listOf("MOVEMENTS" to "Andamentos dos processos", "HEARINGS" to "Audiências agendadas", "BILLS" to "Faturas emitidas")

    val chargeGroups = listOf("RECEIVED" to "Recebidas", "CONFIRMED" to "Confirmadas", "PENDING" to "Aguardando pagamento", "OVERDUE" to "Vencidas", "OTHER" to "Outras situações")
    val chargeBillingTypes = listOf(
        "UNDEFINED" to "Pergunte ao cliente", "BOLETO" to "Boleto Bancário", "CREDIT_CARD" to "Cartão de crédito", "PIX" to "Pix",
        "CARNET" to "Carnê", "DEBIT_CARD" to "Cartão de débito", "TRANSFER" to "Transferência", "DEPOSIT" to "Depósito",
    )
    val chargeSources = listOf("ORVYA" to "Emitida pelo Orvya", "PROVIDER" to "Emitida fora do Orvya")
    val chargeSort = listOf("dueDate" to "Vencimento", "name" to "Cliente", "value" to "Valor", "description" to "Descrição", "billingType" to "Forma de pagamento")
    val sortDir = listOf("asc" to "Crescente", "desc" to "Decrescente")
    val statementDirection = listOf("IN" to "Entradas", "OUT" to "Saídas")

    /** Atalhos de período (`PERIOD_PRESETS`). */
    enum class Preset(val label: String) {
        ALL("Todo o período"), TODAY("Hoje"), WEEK("Esta semana"), MONTH("Este mês"), LAST30("Últimos 30 dias"), CUSTOM("Escolher datas"),
    }

    /** Datas de um atalho (semana de segunda a domingo). */
    fun range(preset: Preset, today: LocalDate = CalcDates.todaySP()): Pair<LocalDate?, LocalDate?> = when (preset) {
        Preset.TODAY -> today to today
        Preset.LAST30 -> today.minusDays(29) to today
        Preset.WEEK -> {
            val start = today.minusDays((today.dayOfWeek.value - 1).toLong())
            start to start.plusDays(6)
        }
        Preset.MONTH -> today.withDayOfMonth(1) to today.withDayOfMonth(today.lengthOfMonth())
        Preset.ALL, Preset.CUSTOM -> null to null
    }

    fun matchingPreset(from: LocalDate?, to: LocalDate?, today: LocalDate = CalcDates.todaySP()): Preset {
        if (from == null && to == null) return Preset.ALL
        for (p in listOf(Preset.TODAY, Preset.WEEK, Preset.MONTH, Preset.LAST30)) {
            val r = range(p, today)
            if (r.first == from && r.second == to) return p
        }
        return Preset.CUSTOM
    }
}

/** Destino da exportação de dados de cada relatório (`exportTarget` do web). */
data class ReportExportTarget(val path: String, val query: List<Pair<String, String>>, val fileName: String) {
    val isCSV: Boolean get() = fileName.endsWith(".csv")

    companion object {
        fun target(type: ReportType, f: ReportFilters): ReportExportTarget? = when (type) {
            ReportType.ACTIVITIES -> ReportExportTarget("/activities/export", f.flatQuery, "atividades.xlsx")
            ReportType.MATTERS -> if (f.string("model") == "DETAIL") null
            else ReportExportTarget("/matters/export", Query().add("filters", f.json).add("sort", f.string("sort") ?: "").items, "processos.xlsx")
            ReportType.CONTACTS -> ReportExportTarget("/contacts/export", f.flatQuery, "contatos.xlsx")
            ReportType.CONSULTATIONS -> ReportExportTarget("/reports/consultations/export", Query().add("filters", f.json).items, "atendimentos.xlsx")
            ReportType.PARTIES -> f.string("matterId")?.let { ReportExportTarget("/matters/$it/parties/export", emptyList(), "partes.xlsx") }
            ReportType.VALUES -> f.string("matterId")?.let { ReportExportTarget("/matters/$it/demands/export", emptyList(), "valores.xlsx") }
            ReportType.CASH_FLOW -> ReportExportTarget("/financial/cash-flow/export", f.flatQuery, "fluxo-de-caixa.xlsx")
            ReportType.CHARGES -> ReportExportTarget("/financial/charges/export", f.flatQuery, "cobrancas.csv")
            ReportType.STATEMENT -> f.string("accountId")?.let { ReportExportTarget("/financial/efi/$it/statement/export", f.flatQuery, "extrato.csv") }
        }
    }
}
