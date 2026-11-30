package net.orvya.feature.calculations.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.sfIcon
import net.orvya.feature.calculations.data.ReportCatalog
import net.orvya.feature.calculations.data.ReportCount
import net.orvya.feature.calculations.data.ReportExportTarget
import net.orvya.feature.calculations.data.ReportFilters
import net.orvya.feature.calculations.data.ReportGroup
import net.orvya.feature.calculations.data.ReportLookup
import net.orvya.feature.calculations.data.ReportType
import net.orvya.feature.calculations.data.ReportsService
import net.orvya.feature.calculations.data.RgpsOption
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.OfficeAction
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.TeamLookup
import net.orvya.kit.can
import net.orvya.kit.get
import net.orvya.kit.iso
import net.orvya.kit.parseLocalDate
import net.orvya.kit.stringValue

/** Central de relatórios: os relatórios por grupo (rotina, processos, financeiro), conforme o plano e o acesso. */
@Composable
internal fun ReportsHomeScreen() {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val available = ReportType.entries.filter { type ->
        (!type.isFinancial || session.member?.can(OfficeAction.FINANCIAL_ACCESS) == true) && (type != ReportType.CASH_FLOW || session.me?.feature("financial") == true)
    }
    OrvyaScreen(title = "Relatórios") {
        if (session.me?.feature("reports") == false) {
            CalcPlanUnavailable()
        } else {
            OrvyaForm(Modifier.testTag("reports.lista")) {
                ReportGroup.entries.forEach { group ->
                    val types = group.types.filter { it in available }
                    if (types.isNotEmpty()) {
                        FormSection(group.label) {
                            types.forEach { type ->
                                FormNavRow(type.label, Modifier.testTag("reports.${type.raw}"), icon = type.systemImage) { navigator.push { ReportDetailView(type) } }
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun pairs(list: List<Pair<String, String>>): List<RgpsOption> = list.map { RgpsOption(it.first, it.second) }

/** Um relatório: filtros (rascunho até "Aplicar filtros"), a quantidade e os arquivos (PDF e planilha/CSV). */
@Composable
private fun ReportDetailView(type: ReportType) {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { ReportsService(session.client) }
    val previewer = rememberFilePreviewer()
    var draft by remember { mutableStateOf(ReportFilters.defaults(type)) }
    var applied by remember { mutableStateOf(draft) }
    var labels by remember { mutableStateOf(mapOf<String, String>()) }
    var count by remember { mutableStateOf<ReportCount?>(null) }
    var countError by remember { mutableStateOf<Throwable?>(null) }
    var counting by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var members by remember { mutableStateOf<List<MemberLookup>>(emptyList()) }
    var teams by remember { mutableStateOf<List<TeamLookup>>(emptyList()) }
    var accounts by remember { mutableStateOf<List<ReportLookup>>(emptyList()) }
    var costCenters by remember { mutableStateOf<List<ReportLookup>>(emptyList()) }
    var accountsError by remember { mutableStateOf<Throwable?>(null) }
    var showMore by remember { mutableStateOf(false) }
    var customPeriod by remember { mutableStateOf(setOf<String>()) }

    val effectiveApplied = applied.effective(type)
    val dirty = draft.effective(type) != effectiveApplied
    val selection = effectiveApplied.missingSelection(type)
    val draftSelection = draft.missingSelection(type)
    val badRange = draft.hasInvertedPeriod(type)
    val target = ReportExportTarget.target(type, effectiveApplied)
    val disabled = busy || dirty || badRange || selection != null || counting || countError != null || (count?.count ?: 0) == 0

    suspend fun loadLookups() {
        val lookup = LookupService(session.client)
        when (type) {
            ReportType.ACTIVITIES -> members = runCatching { lookup.members() }.getOrDefault(emptyList())
            ReportType.MATTERS -> {
                members = runCatching { lookup.members() }.getOrDefault(emptyList())
                teams = runCatching { lookup.teams() }.getOrDefault(emptyList())
            }
            ReportType.CASH_FLOW, ReportType.CHARGES, ReportType.STATEMENT -> {
                try {
                    accounts = service.accounts()
                    accountsError = null
                } catch (e: kotlinx.coroutines.CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    accountsError = e
                }
                if (type == ReportType.CASH_FLOW) costCenters = runCatching { service.costCenters() }.getOrDefault(emptyList())
            }
            else -> Unit
        }
    }

    suspend fun loadCount() {
        val filters = applied.effective(type)
        if (filters.missingSelection(type) != null) {
            count = null
            countError = null
            return
        }
        counting = true
        try {
            count = service.count(type, filters)
            countError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            countError = e
            count = null
        } finally {
            counting = false
        }
    }

    LaunchedEffect(Unit) { loadLookups() }
    LaunchedEffect(effectiveApplied) { loadCount() }

    // Apoio aos filtros (rascunho).
    fun str(key: String): String = draft.string(key) ?: ""
    fun setStr(key: String, v: String) {
        draft = draft.set(key, v.ifEmpty { null })
    }

    fun periodValues(key: String?): Pair<LocalDate?, LocalDate?> {
        val holder: JsonElement? = if (key != null) draft[key] else JsonObject(draft.values)
        return parseLocalDate(holder["from"].stringValue) to parseLocalDate(holder["to"].stringValue)
    }

    fun setPeriod(key: String?, from: LocalDate?, to: LocalDate?) {
        if (key != null) {
            val obj = ((draft[key] as? JsonObject) ?: emptyMap()).toMutableMap()
            if (from != null) obj["from"] = JsonPrimitive(from.iso) else obj.remove("from")
            if (to != null) obj["to"] = JsonPrimitive(to.iso) else obj.remove("to")
            draft = draft.with(key, JsonObject(obj))
        } else {
            draft = draft.set("from", from?.iso).set("to", to?.iso)
        }
    }

    @Composable
    fun Picker(key: String, label: String, options: List<Pair<String, String>>, allowAll: Boolean = true, modifier: Modifier = Modifier) {
        val choices = (if (allowAll) listOf(ChoiceOption("", "Todos")) else emptyList()) + options.map { ChoiceOption(it.first, it.second) }
        FormPicker(label, choices, str(key), { setStr(key, it) }, modifier)
    }

    @Composable
    fun Lookup(key: String, label: String, suggest: SuggestType) {
        val current = draft.string(key)?.let { SuggestOption(it, labels["${suggest.raw}:$it"] ?: "Selecionado") }
        EntityPicker(label, suggest, current, { option ->
            if (option != null) labels = labels + ("${suggest.raw}:${option.id}" to option.label)
            draft = draft.set(key, option?.id)
        }, placeholder = "Buscar para filtrar")
    }

    @Composable
    fun SearchField() {
        FormTextField("Pesquisar", str("q"), { setStr("q", it) }, Modifier.testTag("reports.pesquisa"))
    }

    @Composable
    fun Multi(title: String, options: List<RgpsOption>, key: String) {
        CalcMultiSelect(title, options, draft.strings(key)) { draft = draft.set(key, it) }
    }

    @Composable
    fun Period(label: String, key: String? = null) {
        val (from, to) = periodValues(key)
        val preset = ReportCatalog.matchingPreset(from, to)
        val custom = preset == ReportCatalog.Preset.CUSTOM || (key ?: "") in customPeriod
        FormPicker(
            label, ReportCatalog.Preset.entries.map { ChoiceOption(it, it.label) },
            if (custom) ReportCatalog.Preset.CUSTOM else preset,
            { p ->
                if (p == ReportCatalog.Preset.CUSTOM) {
                    customPeriod = customPeriod + (key ?: "")
                } else {
                    customPeriod = customPeriod - (key ?: "")
                    val r = ReportCatalog.range(p)
                    setPeriod(key, r.first, r.second)
                }
            },
        )
        if (custom) {
            CalcDateField("Data inicial", from, { setPeriod(key, it, periodValues(key).second) })
            CalcDateField("Data final", to, { setPeriod(key, periodValues(key).first, it) })
        } else if (from != null && to != null) {
            CalcNote("${BR.date(from)} a ${BR.date(to)}")
        }
    }

    @Composable
    fun MoreFilters(content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit) {
        FormSection { CalcDisclosure("Mais filtros", expanded = showMore, onExpandedChange = { showMore = it }, content = content) }
    }

    val memberOptions = members.filter { it.status == null || it.status == "ACTIVE" }.map { RgpsOption(it.userId, it.name) }

    OrvyaScreen(title = type.label, modifier = Modifier.testTag("reports.detalhe")) {
        RefreshBox(onRefresh = { loadCount() }) {
            OrvyaForm(Modifier.calcDisabled(busy)) {
                // Filtros por relatório
                when (type) {
                    ReportType.ACTIVITIES -> {
                        FormSection("Filtros") {
                            SearchField()
                            Picker("status", "Situação", ReportCatalog.activityStatus, allowAll = false)
                            Multi("Tipos de atividade", pairs(ReportCatalog.activityTypes), "types")
                            Multi("Pessoas", memberOptions, "people")
                            Period("Período das atividades")
                        }
                        MoreFilters {
                            Multi("Atribuições das pessoas", pairs(ReportCatalog.activityRoles), "roles")
                            Lookup("matterId", "Processo ou caso", SuggestType.MATTER)
                            Lookup("consultationId", "Atendimento", SuggestType.CONSULTATION)
                            Picker("priority", "Prioridade", ReportCatalog.activityPriority)
                            Picker("sort", "Ordenação", ReportCatalog.activitySort, allowAll = false)
                            FormToggle("Incluir atrasadas anteriores ao período", draft.bool("includeOverdue"), { draft = draft.setBool("includeOverdue", if (it) true else null) })
                        }
                    }
                    ReportType.MATTERS -> {
                        val detail = draft.string("model") == "DETAIL"
                        val lastMovement = draft["lastMovement"]["kind"].stringValue
                        FormSection("Filtros") {
                            Picker("model", "Modelo do relatório", ReportCatalog.matterModels, allowAll = false)
                            if (detail) {
                                Lookup("matterId", "Processo", SuggestType.MATTER)
                            } else {
                                SearchField()
                                Picker("status", "Situação", ReportCatalog.matterStatus, allowAll = false)
                                Picker("type", "Tipo de processo", ReportCatalog.matterTypes, allowAll = false)
                                Multi("Responsáveis", memberOptions, "responsibleIds")
                                FormPicker(
                                    "Filtrar por data de",
                                    listOf(ChoiceOption("", "Sem filtro de data")) + ReportCatalog.lastMovementKinds.map { ChoiceOption(it.first, it.second) },
                                    lastMovement ?: "",
                                    { kind ->
                                        draft = if (kind.isEmpty()) draft.with("lastMovement", null)
                                        else draft.with("lastMovement", JsonObject(((draft["lastMovement"] as? JsonObject) ?: emptyMap()) + ("kind" to JsonPrimitive(kind))))
                                    },
                                )
                                if (lastMovement != null) Period("Período dos processos", "lastMovement")
                            }
                        }
                        if (!detail) {
                            CalcMultiEntityPicker("Clientes", SuggestType.CLIENT, draft.strings("clientIds"), labels) { ids, l ->
                                draft = draft.set("clientIds", ids)
                                labels = l
                            }
                            MoreFilters {
                                Picker("teamId", "Equipe", teams.map { it.id to it.name })
                                FormPicker(
                                    "Importância",
                                    listOf(ChoiceOption("", "Todos"), ChoiceOption("true", "Importantes"), ChoiceOption("false", "Sem marcação de importante")),
                                    draft.string("important") ?: "",
                                    { draft = draft.setBool("important", if (it.isEmpty()) null else it == "true") },
                                )
                                Multi("Vínculo com o tribunal", pairs(ReportCatalog.monitorStatus), "monitorStatus")
                                Multi("Grau do processo", pairs(ReportCatalog.instances), "instances")
                                Picker("sort", "Ordenação", ReportCatalog.matterSort, allowAll = false)
                            }
                        }
                    }
                    ReportType.CONTACTS -> {
                        FormSection("Filtros") {
                            SearchField()
                            Picker("isClient", "Perfil", ReportCatalog.contactProfile)
                        }
                        MoreFilters {
                            Picker("letter", "Inicial do nome", "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { it.toString() to it.toString() })
                            Picker("notifications", "Notificações", ReportCatalog.contactNotifications)
                            Picker("notificationType", "Tipo de notificação", ReportCatalog.contactNotificationTypes)
                        }
                        CalcMultiEntityPicker("Contatos específicos", SuggestType.CONTACT, draft.strings("ids"), labels) { ids, l ->
                            draft = draft.set("ids", ids)
                            labels = l
                        }
                    }
                    ReportType.CONSULTATIONS -> {
                        FormSection("Filtros") {
                            SearchField()
                            Picker("status", "Situação", ReportCatalog.matterStatus, allowAll = false)
                            Lookup("clientId", "Cliente", SuggestType.CONTACT)
                            Period("Período de criação")
                        }
                        MoreFilters { Lookup("matterId", "Processo ou caso", SuggestType.MATTER) }
                    }
                    ReportType.PARTIES, ReportType.VALUES -> FormSection("Filtros") { Lookup("matterId", "Processo", SuggestType.MATTER) }
                    ReportType.CASH_FLOW -> FormSection("Filtros") {
                        CalcIntegerField("Ano", draft.string("year")?.toIntOrNull(), { draft = draft.with("year", it?.let { y -> JsonPrimitive(y) }) })
                        Multi("Contas", accounts.map { RgpsOption(it.id, it.name) }, "accountIds")
                        Multi("Centros de custo", costCenters.map { RgpsOption(it.id, it.name) }, "costCenterIds")
                    }
                    ReportType.CHARGES, ReportType.STATEMENT -> {
                        val credentialed = accounts.filter { it.chargeEnabled && (type != ReportType.STATEMENT || it.chargeProvider == "EFI") }
                        FormSection("Filtros") {
                            FormPicker(
                                if (type == ReportType.STATEMENT) "Conta Efí" else "Conta de cobrança",
                                listOf(ChoiceOption("", "Selecione a conta")) + credentialed.map { ChoiceOption(it.id, it.name) },
                                str("accountId"), { setStr("accountId", it) }, Modifier.testTag("reports.conta"),
                            )
                            val ae = accountsError
                            if (ae != null) {
                                Box(Modifier.fillMaxWidth().heightIn(min = 220.dp)) { ErrorStateView(ae) { loadLookups() } }
                            } else if (credentialed.isEmpty()) {
                                CalcNote(
                                    if (type == ReportType.STATEMENT) "Nenhuma conta Efí habilitada. Configure uma conta no Financeiro."
                                    else "Nenhuma conta habilitada para cobranças. Configure uma conta no Financeiro.",
                                )
                            }
                            if (type == ReportType.CHARGES) Picker("status", "Situação", ReportCatalog.chargeGroups)
                            else Picker("direction", "Tipo de movimentação", ReportCatalog.statementDirection)
                            Period(if (type == ReportType.CHARGES) "Período de vencimento" else "Período do extrato")
                        }
                        MoreFilters {
                            SearchField()
                            if (type == ReportType.CHARGES) {
                                Picker("billingType", "Forma de pagamento", ReportCatalog.chargeBillingTypes)
                                Picker("source", "Origem", ReportCatalog.chargeSources)
                                Picker("sort", "Ordenar por", ReportCatalog.chargeSort, allowAll = false)
                                Picker("dir", "Ordem", ReportCatalog.sortDir, allowAll = false)
                            }
                        }
                    }
                }

                if (badRange) {
                    FormSection { FieldErrorText("A data inicial deve ser anterior ou igual à data final.", Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp)) }
                }
                FormSection {
                    FormButton(
                        "Aplicar filtros", Modifier.testTag("reports.aplicar"), icon = "line.3.horizontal.decrease",
                        enabled = !busy && !badRange && draftSelection == null && dirty,
                    ) { applied = draft }
                    FormButton("Restaurar padrão", enabled = !busy && (dirty || draft != ReportFilters.defaults(type))) {
                        draft = ReportFilters.defaults(type)
                        applied = draft
                    }
                }

                // Resultado
                FormSection("Resultado") {
                    val ce = countError
                    val c = count
                    when {
                        dirty -> FormRow {
                            Icon(sfIcon("info"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(20.dp))
                            Spacer(Modifier.width(10.dp))
                            Column {
                                Text("Alterações pendentes", style = Orvya.type.body, color = Orvya.colors.ink)
                                Text(
                                    draftSelection ?: if (badRange) "Revise as datas antes de aplicar os filtros." else "Aplique os filtros para atualizar o resultado.",
                                    style = Orvya.type.footnote, color = Orvya.colors.graphite,
                                )
                            }
                        }
                        selection != null -> FormRow {
                            Icon(sfIcon("info"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(20.dp))
                            Spacer(Modifier.width(10.dp))
                            Text(selection, style = Orvya.type.body, color = Orvya.colors.graphite)
                        }
                        counting -> FormRow {
                            ProgressSpinner()
                            Spacer(Modifier.width(10.dp))
                            Text("Consultando…", style = Orvya.type.body, color = Orvya.colors.graphite)
                        }
                        ce != null -> Box(Modifier.fillMaxWidth().heightIn(min = 220.dp)) { ErrorStateView(ce) { loadCount() } }
                        c != null -> if (c.count == 0) {
                            FormRow(Modifier.testTag("reports.contagem")) { Text("Nenhum registro encontrado", style = Orvya.type.body, color = Orvya.colors.ink) }
                        } else {
                            FormRow(Modifier.testTag("reports.contagem")) {
                                Text(BR.integer(c.count), style = Orvya.type.title2.w(FontWeight.SemiBold).monospacedDigits(), color = Orvya.colors.ink)
                                Spacer(Modifier.width(8.dp))
                                Text(c.text, style = Orvya.type.body, color = Orvya.colors.graphite)
                            }
                        }
                    }
                    FormButton("Gerar PDF", Modifier.testTag("reports.pdf"), icon = "doc.richtext", enabled = !disabled) {
                        if (!disabled) {
                            busy = true
                            scope.launch {
                                previewer.open { service.pdf(type, effectiveApplied) }
                                busy = false
                            }
                        }
                    }
                    if (target != null) {
                        FormButton(if (target.isCSV) "Exportar CSV" else "Exportar planilha", Modifier.testTag("reports.exportar"), icon = "tablecells", enabled = !disabled) {
                            if (!disabled) {
                                busy = true
                                scope.launch {
                                    previewer.open { service.export(target) }
                                    busy = false
                                }
                            }
                        }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }
}
