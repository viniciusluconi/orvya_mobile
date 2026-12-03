package net.orvya.feature.account

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.MemberPicker
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.feature.account.data.AccountUF
import net.orvya.feature.account.data.OfficeAdminService
import net.orvya.feature.account.data.OfficeHoliday
import net.orvya.feature.account.data.OfficeTeam
import net.orvya.feature.account.data.OfficeTitleItem
import net.orvya.feature.account.data.TitleItemType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.SaoPaulo
import net.orvya.kit.nilIfBlank
import net.orvya.kit.userMessage

// Configurações › Equipe, Tabelas e Feriados. Como no app iOS, saíram da lista das Configurações (decisão do dono do
// produto) e continuam no código, prontas para voltar.

// MARK: - Equipes

private sealed class TeamTarget {
    data object New : TeamTarget()
    data class Edit(val team: OfficeTeam) : TeamTarget()
}

/** Configurações › Equipe: equipes restringem o acesso aos processos (visibilidade "Equipe"). */
@Composable
internal fun AdminTeamsView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { OfficeAdminService(session.client) }
    val readOnly = session.me?.isReadOnly == true
    val runner = rememberActionRunner()
    var form by remember { mutableStateOf<TeamTarget?>(null) }
    var confirmDelete by remember { mutableStateOf<OfficeTeam?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var confirmBulk by remember { mutableStateOf(false) }
    val loader = rememberLoader(Unit) { service.teams() }

    fun delete(ids: List<String>) {
        scope.launch {
            val failures = mutableListOf<String>()
            for (id in ids) {
                val ok = runner.run { service.deleteTeam(id) }
                if (!ok) failures += runner.error?.userMessage ?: ApiError.GENERIC_MESSAGE
            }
            if (ids.size == 1 && failures.isEmpty()) toasts.success("A equipe foi excluída.") else accountBulkToast(toasts, ids.size - failures.size, ids.size, failures.firstOrNull())
            selection = emptySet()
            selecting = false
            loader.load()
        }
    }

    HideTabBar(selecting)
    OrvyaScreen(
        title = "Equipe",
        leading = if (!readOnly && !loader.value.isNullOrEmpty()) ({
            TopBarTextButton(if (selecting) "OK" else "Selecionar") {
                selecting = !selecting
                selection = emptySet()
            }
        }) else null,
        actions = { TopBarIconButton("plus", "Adicionar equipe", Modifier.testTag("account.novo"), enabled = !readOnly) { form = TeamTarget.New } },
        bottomBar = if (selecting) ({
            BottomAction("Excluir equipes (${selection.size})", destructive = true, enabled = selection.isNotEmpty() && !runner.isRunning) { confirmBulk = true }
        }) else null,
    ) {
        LoaderView(loader) { teams ->
            if (teams.isEmpty()) {
                StateMessageView("Nenhuma equipe cadastrada", "Use equipes para restringir o acesso aos processos.", "person.3") {
                    PillButton("Adicionar equipe", Modifier.widthIn(max = 260.dp), enabled = !readOnly) { form = TeamTarget.New }
                }
            } else {
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("account.lista")) {
                    items(teams, key = { it.id }) { t ->
                        val isSelected = t.id in selection
                        ListRow(
                            Modifier.testTag("admin.team.${t.name}"),
                            onClick = when {
                                selecting -> ({ selection = if (isSelected) selection - t.id else selection + t.id })
                                readOnly -> null
                                else -> ({ form = TeamTarget.Edit(t) })
                            },
                            actions = if (readOnly || selecting) emptyList() else listOf(
                                MenuItem("Editar equipe", OrvyaIcon.edit) { form = TeamTarget.Edit(t) },
                                MenuItem("Excluir equipe", OrvyaIcon.delete, destructive = true) { confirmDelete = t },
                            ),
                        ) {
                            if (selecting) {
                                SelectionMark(isSelected)
                                Spacer(Modifier.width(12.dp))
                            }
                            Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(t.name, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                                    Text(if (t.members.size == 1) "1 pessoa" else "${t.members.size} pessoas", style = Orvya.type.caption, color = Orvya.colors.graphite)
                                }
                                Text(t.members.joinToString(", ") { it.name }, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            }
                        }
                        RowDivider()
                    }
                }
            }
        }
    }
    OrvyaSheet(item = form, onDismiss = { form = null }) { target ->
        AdminTeamFormSheet((target as? TeamTarget.Edit)?.team) { scope.launch { loader.load() } }
    }
    OrvyaDialog(
        visible = confirmDelete != null,
        onDismiss = { confirmDelete = null },
        title = "Excluir equipe",
        message = confirmDelete?.let { "Os processos com acesso \"Equipe\" deixarão de estar vinculados a ${it.name}." },
        buttons = listOf(
            DialogButton("Excluir", DialogRole.DESTRUCTIVE) { confirmDelete?.let { delete(listOf(it.id)) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    OrvyaDialog(
        visible = confirmBulk,
        onDismiss = { confirmBulk = false },
        title = "Excluir equipes",
        message = "Processos com acesso por equipe deixarão de estar vinculados às equipes excluídas.",
        buttons = listOf(
            DialogButton("Excluir equipes", DialogRole.DESTRUCTIVE) { delete(selection.toList()) },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/** Nome* (até 80) e Envolvidos* (ao menos uma pessoa). */
@Composable
private fun AdminTeamFormSheet(team: OfficeTeam?, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val navigator = LocalNavigator.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var name by remember { mutableStateOf(team?.name ?: "") }
    var memberIds by remember { mutableStateOf<Set<String>>(team?.members?.map { it.userId }?.toSet() ?: emptySet()) }
    var names by remember { mutableStateOf<Map<String, String>>(team?.members?.associate { it.userId to it.name } ?: emptyMap()) }
    LaunchedEffect(Unit) {
        try {
            names = names + LookupService(session.client).members().associate { it.userId to it.name }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
        }
    }
    OrvyaScreen(
        title = if (team == null) "Adicionar equipe" else "Editar equipe",
        bottomBar = {
            BottomAction(
                if (team == null) "Adicionar equipe" else "Salvar",
                enabled = name.isNotBlank() && memberIds.isNotEmpty(),
                loading = runner.isRunning,
                testTag = "account.salvar",
            ) {
                val svc = OfficeAdminService(session.client)
                val ids = memberIds.toList()
                scope.launch {
                    val ok = runner.perform(toasts, if (team == null) "Equipe adicionada." else "Equipe atualizada.") {
                        if (team != null) svc.updateTeam(team.id, name, ids) else svc.createTeam(name, ids)
                    }
                    if (ok) {
                        onSaved()
                        dismiss()
                    }
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection("Nome") {
                FormTextField("Ex.: Equipe Trabalhista", name, { name = it }, Modifier.testTag("admin.team.name"), error = runner.message("name"))
            }
            FormSection {
                LabeledRow(
                    "Envolvidos",
                    if (memberIds.isEmpty()) "Adicionar pessoa" else memberIds.mapNotNull { names[it] }.sorted().joinToString(", "),
                    Modifier.testTag("admin.team.members"),
                    onClick = { navigator.push { MemberPicker("Envolvidos", memberIds, { memberIds = it }) } },
                )
                runner.message("memberIds")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
            }
        }
    }
}

// MARK: - Tabelas de títulos

/** Configurações › Tabelas: títulos que podem ser escolhidos nas tarefas, eventos, prazos e audiências. */
@Composable
internal fun AdminTablesView() {
    var type by remember { mutableStateOf(TitleItemType.EVENT) }
    val header: @Composable () -> Unit = {
        SegmentedControl(
            TitleItemType.entries.map { ChoiceOption(it, it.tableLabel) },
            type,
            { type = it },
            Modifier.padding(horizontal = OrvyaLayout.margin).padding(bottom = 8.dp).testTag("admin.tables.type"),
        )
    }
    key(type) { AdminTitleItemsList(type, header) }
}

private sealed class TitleTarget {
    data object New : TitleTarget()
    data class Edit(val item: OfficeTitleItem) : TitleTarget()
}

@Composable
private fun AdminTitleItemsList(type: TitleItemType, header: @Composable () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { OfficeAdminService(session.client) }
    val readOnly = session.me?.isReadOnly == true
    val lower = type.tableLabel.lowercase(BR.locale)
    val runner = rememberActionRunner()
    var form by remember { mutableStateOf<TitleTarget?>(null) }
    var confirmDelete by remember { mutableStateOf<OfficeTitleItem?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var confirmBulk by remember { mutableStateOf(false) }
    val loader = rememberLoader(type) { service.titleItems(type) }

    fun delete(ids: List<String>) {
        scope.launch {
            val failures = mutableListOf<String>()
            for (id in ids) {
                val ok = runner.run { service.deleteTitleItem(type, id) }
                if (!ok) failures += runner.error?.userMessage ?: ApiError.GENERIC_MESSAGE
            }
            if (ids.size == 1 && failures.isEmpty()) toasts.success("Item excluído.") else accountBulkToast(toasts, ids.size - failures.size, ids.size, failures.firstOrNull())
            selection = emptySet()
            selecting = false
            loader.load()
        }
    }

    HideTabBar(selecting)
    OrvyaScreen(
        title = "Tabelas",
        leading = if (!readOnly && !loader.value.isNullOrEmpty()) ({
            TopBarTextButton(if (selecting) "OK" else "Selecionar") {
                selecting = !selecting
                selection = emptySet()
            }
        }) else null,
        actions = { TopBarIconButton("plus", "Cadastrar item", Modifier.testTag("account.novo"), enabled = !readOnly) { form = TitleTarget.New } },
        bottomBar = if (selecting) ({
            BottomAction("Excluir itens (${selection.size})", destructive = true, enabled = selection.isNotEmpty() && !runner.isRunning) { confirmBulk = true }
        }) else null,
    ) {
        Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
            header()
            LoaderView(loader) { items ->
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                    if (items.isEmpty()) {
                        item {
                            EmptyStateView("Nenhum item cadastrado", "Cadastre os títulos que poderão ser selecionados em $lower.", icon = "list.bullet.rectangle")
                        }
                    }
                    items(items, key = { it.id }) { item ->
                        val isSelected = item.id in selection
                        ListRow(
                            onClick = when {
                                selecting -> ({ selection = if (isSelected) selection - item.id else selection + item.id })
                                readOnly -> null
                                else -> ({ form = TitleTarget.Edit(item) })
                            },
                            actions = if (readOnly || selecting) emptyList() else listOf(
                                MenuItem("Editar item", OrvyaIcon.edit) { form = TitleTarget.Edit(item) },
                                MenuItem("Excluir item", OrvyaIcon.delete, destructive = true) { confirmDelete = item },
                            ),
                        ) {
                            if (selecting) {
                                SelectionMark(isSelected)
                                Spacer(Modifier.width(12.dp))
                            }
                            Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                                Text(item.name, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                item.defaultDescription.nilIfBlank?.let {
                                    Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                }
                            }
                        }
                        RowDivider()
                    }
                }
            }
        }
    }
    OrvyaSheet(item = form, onDismiss = { form = null }) { target ->
        AdminTitleItemSheet(type, (target as? TitleTarget.Edit)?.item) { scope.launch { loader.load() } }
    }
    OrvyaDialog(
        visible = confirmDelete != null,
        onDismiss = { confirmDelete = null },
        title = "Excluir item",
        message = confirmDelete?.let { "Excluir “${it.name}” da tabela de $lower? Os títulos das atividades já salvas serão preservados." },
        buttons = listOf(
            DialogButton("Excluir", DialogRole.DESTRUCTIVE) { confirmDelete?.let { delete(listOf(it.id)) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    OrvyaDialog(
        visible = confirmBulk,
        onDismiss = { confirmBulk = false },
        title = "Excluir itens",
        message = "Os títulos das atividades já salvas serão preservados.",
        buttons = listOf(
            DialogButton("Excluir itens", DialogRole.DESTRUCTIVE) { delete(selection.toList()) },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun AdminTitleItemSheet(type: TitleItemType, item: OfficeTitleItem?, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var name by remember { mutableStateOf(item?.name ?: "") }
    var description by remember { mutableStateOf(item?.defaultDescription ?: "") }
    OrvyaScreen(
        title = if (item == null) "Cadastrar item" else "Editar item",
        bottomBar = {
            BottomAction(
                if (item == null) "Cadastrar item" else "Salvar",
                enabled = name.isNotBlank() && name.length <= 500 && description.length <= 10000,
                loading = runner.isRunning,
                testTag = "account.salvar",
            ) {
                val svc = OfficeAdminService(session.client)
                scope.launch {
                    val ok = runner.perform(toasts, if (item == null) "Item cadastrado." else "Item atualizado.") {
                        if (item != null) svc.updateTitleItem(type, item.id, name, description) else svc.createTitleItem(type, name, description)
                    }
                    if (ok) {
                        onSaved()
                        dismiss()
                    }
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection("Título", footer = if (item != null) "As atividades já salvas mantêm o título atual." else null) {
                FormTextField("Título", name, { name = it }, Modifier.testTag("admin.titleItem.name"), error = runner.message("name"))
            }
            FormSection("Observação padrão", footer = "Preenchida nas novas atividades deste título.") {
                FormMultilineField("Observação padrão", description, { description = it }, error = runner.message("defaultDescription"))
            }
        }
    }
}

// MARK: - Feriados

/** Configurações › Feriados: os nacionais (calculados) e os do escritório, pulados na contagem dos prazos sugeridos. */
@Composable
internal fun AdminHolidaysView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { OfficeAdminService(session.client) }
    val readOnly = session.me?.isReadOnly == true
    val thisYear = LocalDate.now(SaoPaulo).year
    var year by remember { mutableStateOf(thisYear) }
    var adding by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf<OfficeHoliday?>(null) }
    var place by remember { mutableStateOf(Triple("FORENSE", "", "")) }
    val runner = rememberActionRunner()
    val loader = rememberLoader(year) { service.holidays(year) }
    OrvyaScreen(
        title = "Feriados",
        actions = { TopBarIconButton("plus", "Adicionar feriado", Modifier.testTag("account.novo"), enabled = !readOnly) { adding = true } },
    ) {
        net.orvya.core.ui.RefreshBox(onRefresh = { loader.load() }) {
            OrvyaForm {
                FormSection {
                    FormPicker(
                        "Ano",
                        listOf(thisYear - 1, thisYear, thisYear + 1, thisYear + 2).map { ChoiceOption(it, it.toString()) },
                        year,
                        { year = it },
                        Modifier.testTag("admin.holidays.year"),
                    )
                }
                FormSection(footer = "Sem os feriados forenses, municipais e estaduais, a sugestão de prazo só conhece os feriados nacionais.") {
                    val list = loader.value
                    val error = loader.error
                    when {
                        list != null -> {
                            if (list.isEmpty()) FormText("Nenhum feriado neste ano.", color = Orvya.colors.graphite)
                            list.forEach { h ->
                                ListRow(
                                    actions = if (!h.national && !readOnly) listOf(MenuItem("Remover ${h.name}", OrvyaIcon.delete, destructive = true) { confirmDelete = h }) else emptyList(),
                                ) {
                                    Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                                        Text(h.name, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                        Text(listOfNotNull(h.date?.let { BR.date(it) }, h.place.nilIfBlank).joinToString(" · "), style = Orvya.type.caption, color = Orvya.colors.graphite)
                                    }
                                    Spacer(Modifier.width(8.dp))
                                    StatusBadge(h.scopeLabel, if (h.national) StatusTone.NEUTRAL else StatusTone.INFO)
                                }
                                RowDivider()
                            }
                        }
                        error != null -> InlineRetryRow(error) { loader.load() }
                        else -> LoadingRow()
                    }
                }
            }
        }
    }
    OrvyaSheet(visible = adding, onDismiss = { adding = false }) {
        AdminHolidaySheet(place.first, place.second, place.third, year) { s, uf, city ->
            place = Triple(s, uf, city)
            scope.launch { loader.load() }
        }
    }
    OrvyaDialog(
        visible = confirmDelete != null,
        onDismiss = { confirmDelete = null },
        title = "Remover feriado",
        message = confirmDelete?.let { "${it.name} (${BR.date(it.date)}) deixa de ser pulado nas novas contagens de prazo." },
        buttons = listOf(
            DialogButton("Remover", DialogRole.DESTRUCTIVE) {
                val h = confirmDelete ?: return@DialogButton
                scope.launch {
                    val ok = runner.perform(toasts, "Feriado removido.") { service.deleteHoliday(h.id) }
                    if (ok) loader.load()
                }
            },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun AdminHolidaySheet(initialScope: String, initialUf: String, initialCity: String, year: Int, onSaved: (String, String, String) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val today = LocalDate.now(SaoPaulo)
    var name by remember { mutableStateOf("") }
    var date by remember { mutableStateOf<LocalDate?>(if (year != today.year) LocalDate.of(year, 1, 1) else today) }
    var holidayScope by remember { mutableStateOf(initialScope) }
    var uf by remember { mutableStateOf(initialUf) }
    var city by remember { mutableStateOf(initialCity) }
    OrvyaScreen(
        title = "Adicionar feriado",
        bottomBar = {
            BottomAction("Adicionar feriado", enabled = name.isNotBlank(), loading = runner.isRunning, testTag = "account.salvar") {
                val d = date ?: today
                scope.launch {
                    val ok = runner.perform(toasts, "Feriado cadastrado.") { OfficeAdminService(session.client).createHoliday(d, name, holidayScope, uf, city) }
                    if (ok) {
                        onSaved(holidayScope, uf, city)
                        dismiss()
                    }
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection {
                FormTextField("Ex.: Aniversário da cidade", name, { name = it }, Modifier.testTag("admin.holiday.name"), error = runner.message("name"))
                FormDateField("Data", date, { date = it })
                runner.message("date")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
            }
            FormSection {
                FormPicker("Abrangência", OfficeHoliday.scopes.map { ChoiceOption(it.first, it.second) }, holidayScope, { holidayScope = it })
                FormPicker("Estado", listOf(ChoiceOption("", "UF")) + AccountUF.all.map { ChoiceOption(it, it) }, uf, { uf = it })
                FormTextField("Cidade", city, { city = it })
            }
        }
    }
}
