package net.orvya.feature.publications

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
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
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.AvatarView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.dividedItems
import net.orvya.core.ui.sectionHeader
import net.orvya.core.ui.sfIcon
import net.orvya.feature.publications.data.PublicationSearch
import net.orvya.feature.publications.data.PublicationSearchInput
import net.orvya.feature.publications.data.PublicationSearchList
import net.orvya.feature.publications.data.PublicationSearchScope
import net.orvya.feature.publications.data.PublicationUF
import net.orvya.feature.publications.data.PublicationsService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.SaoPaulo
import net.orvya.kit.nilIfBlank
import net.orvya.kit.userMessage

/** Formulário aberto: nova pesquisa (`search == null`) ou edição. */
private data class PubSearchFormItem(val search: PublicationSearch?, val token: Long = System.nanoTime())

/** Configurar publicações: nomes pesquisados nos diários oficiais, uso do limite do plano, provedor e falhas de captura. */
@Composable
internal fun PublicationSettingsView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { PublicationsService(session.client) }
    val zone: ZoneId = session.me?.timeZone ?: SaoPaulo
    val readOnly = session.me?.isReadOnly == true

    var data by remember { mutableStateOf<PublicationSearchList?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var members by remember { mutableStateOf<List<MemberLookup>>(emptyList()) }
    var form by remember { mutableStateOf<PubSearchFormItem?>(null) }
    var formLocked by remember { mutableStateOf(false) }
    var toDelete by remember { mutableStateOf<PublicationSearch?>(null) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var selecting by remember { mutableStateOf(false) }
    var confirmBulkDelete by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }

    suspend fun load() {
        try {
            val list = service.searches()
            val people = runCatching { LookupService(session.client).members() }.getOrNull()
            data = list
            members = people ?: members
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (data == null) error = e else toasts.error(e)
        }
    }

    suspend fun delete(ids: List<String>) {
        if (busy) return
        busy = true
        val failed = mutableListOf<String>()
        var message: String? = null
        for (id in ids) {
            try {
                service.deleteSearch(id)
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Throwable) {
                failed += id
                if (message == null) message = e.userMessage
            }
        }
        busy = false
        if (failed.isEmpty()) {
            toasts.success(if (ids.size == 1) "Pesquisa excluída." else "${ids.size} pesquisas excluídas.")
            selecting = false
        } else {
            toasts.error(message ?: ApiError.GENERIC_MESSAGE)
        }
        selection = failed.toSet()
        toDelete = null
        load()
        session.refresh()
    }

    LaunchedEffect(session.contextVersion) { load() }
    HideTabBar(selecting)

    val current = data
    OrvyaScreen(
        title = "Configurar publicações",
        actions = {
            if (current != null && current.items.isNotEmpty()) {
                if (!readOnly) {
                    TopBarTextButton(if (selecting) "OK" else "Selecionar") {
                        selecting = !selecting
                        if (!selecting) selection = emptySet()
                    }
                }
                TopBarIconButton("plus", "Cadastrar nome", Modifier.testTag("publications.pesquisas.novo"), enabled = !readOnly && !current.isFull) {
                    form = PubSearchFormItem(null)
                }
            }
        },
        bottomBar = if (selecting) ({
            BottomAction("Excluir pesquisas (${selection.size})", enabled = selection.isNotEmpty() && !busy, destructive = true) { confirmBulkDelete = true }
        }) else null,
    ) {
        val e = error
        when {
            current != null -> RefreshBox({ load() }) {
                LazyColumn(Modifier.fillMaxSize().testTag("publications.pesquisas.lista")) {
                    item(key = "__usage") {
                        Column {
                            LabeledRow("Nomes do plano em uso", "${current.used} de ${current.limitCount}")
                            if (current.limitCount == 0) {
                                PubNoteRow("Seu plano não inclui nomes para pesquisa de publicações.", color = StatusTone.WARNING.color(), icon = "exclamationmark.triangle")
                            }
                            if (!current.provider.automatic) {
                                PubNoteRow("A captura automática ainda não está disponível. Use Importar em Publicações (CSV ou JSON).", icon = "info.circle")
                            }
                            if (current.captureFailures > 0) {
                                PubNoteRow(
                                    (if (current.captureFailures == 1) "A última captura falhou para 1 nome. " else "A última captura falhou para ${current.captureFailures} nomes. ") +
                                        "O diário oficial não respondeu; a próxima captura relê o período, sem perder publicações.",
                                    color = StatusTone.WARNING.color(),
                                    icon = "exclamationmark.triangle",
                                )
                            }
                        }
                    }
                    if (current.items.isEmpty()) {
                        item(key = "__empty") {
                            Box(Modifier.fillParentMaxHeight(0.7f)) {
                                StateMessageView("Nenhum nome cadastrado", "Cadastre o nome e a OAB a acompanhar nos diários oficiais.", "newspaper") {
                                    PillButton(
                                        "Cadastrar nome",
                                        Modifier.widthIn(max = 260.dp).testTag("publications.pesquisas.novo"),
                                        enabled = !readOnly && !current.isFull,
                                    ) { form = PubSearchFormItem(null) }
                                }
                            }
                        }
                    } else {
                        sectionHeader("Nomes pesquisados")
                        dividedItems(current.items, key = { it.id }) { s ->
                            ListRow(
                                onClick = {
                                    if (selecting) {
                                        selection = if (s.id in selection) selection - s.id else selection + s.id
                                    } else if (!readOnly) {
                                        form = PubSearchFormItem(s)
                                    }
                                },
                                actions = if (readOnly || selecting) emptyList() else listOf(
                                    MenuItem("Editar", icon = OrvyaIcon.edit) { form = PubSearchFormItem(s) },
                                    MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { toDelete = s },
                                ),
                            ) {
                                if (selecting) {
                                    SelectionMark(s.id in selection)
                                    Spacer(Modifier.width(12.dp))
                                }
                                SearchRow(s, members, zone, Modifier.weight(1f))
                            }
                        }
                    }
                }
            }
            e != null -> ErrorStateView(e) { load() }
            else -> LoadingStateView()
        }
    }

    OrvyaSheet(item = form, onDismiss = { form = null }, dismissEnabled = !formLocked) { item ->
        PublicationSearchFormSheet(item.search, members, onLockChange = { formLocked = it }, onClose = { form = null; formLocked = false }) {
            scope.launch {
                load()
                session.refresh()
            }
        }
    }
    ConfirmDeleteDialog(toDelete != null, { toDelete = null }, "Excluir pesquisa?", "Você deixará de receber publicações para este nome.") {
        toDelete?.let { s -> scope.launch { delete(listOf(s.id)) } }
    }
    OrvyaDialog(
        confirmBulkDelete, { confirmBulkDelete = false },
        "Excluir ${PubText.count(selection.size, "pesquisa", "pesquisas")}?",
        "Você deixará de receber publicações para estes nomes.",
        listOf(
            DialogButton("Excluir mesmo assim", DialogRole.DESTRUCTIVE) { scope.launch { delete(selection.toList()) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun SearchRow(s: PublicationSearch, members: List<MemberLookup>, zone: ZoneId, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(s.name, style = Orvya.type.headline, color = c.ink, modifier = Modifier.weight(1f))
            Spacer(Modifier.width(8.dp))
            when (val situation = s.situation()) {
                PublicationSearch.Situation.Inactive -> StatusBadge("Inativa", StatusTone.NEUTRAL)
                is PublicationSearch.Situation.Scheduled -> StatusBadge("Ativa a partir de ${BR.dateTime(situation.from, zone)}", StatusTone.WARNING)
                is PublicationSearch.Situation.Failed -> StatusBadge("Falha na captura", StatusTone.DANGER)
                PublicationSearch.Situation.Active -> StatusBadge("Ativa", StatusTone.SUCCESS)
            }
        }
        Text(
            (if (s.isPerson) "Pessoa física" else "Pessoa jurídica") + if (s.homonymRisk) " · possui homônimos" else "",
            style = Orvya.type.footnote,
            color = c.graphite,
        )
        s.oabNumber?.let { Text("OAB $it/${s.oabUf ?: ""}", style = Orvya.type.footnote, color = c.ink) }
        Text(
            (s.scopeValue?.label ?: s.scope) + if (s.states.isEmpty()) "" else ": ${s.states.joinToString(", ")}",
            style = Orvya.type.footnote,
            color = c.ink,
        )
        val names = s.recipientIds.map { id -> members.firstOrNull { it.userId == id }?.name ?: "Usuário removido" }
        if (names.isNotEmpty()) Text("Quem recebe: ${names.joinToString(", ")}", style = Orvya.type.footnote, color = c.graphite)
        s.lastSyncAt?.let { Text("Última captura: ${BR.dateTime(it, zone)}", style = Orvya.type.caption, color = c.graphite) }
    }
}

/** Adicionar/editar pesquisa em diários oficiais. */
@Composable
private fun PublicationSearchFormSheet(
    initial: PublicationSearch?,
    members: List<MemberLookup>,
    onLockChange: (Boolean) -> Unit,
    onClose: () -> Unit,
    onSaved: () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()

    var personKind by remember { mutableStateOf(initial?.personKind ?: "PF") }
    var name by remember { mutableStateOf(initial?.name ?: "") }
    // -1 = não respondido; 1 = sim; 0 = não.
    var homonym by remember { mutableStateOf(initial?.let { if (it.homonymRisk) 1 else 0 } ?: -1) }
    var oabNumber by remember { mutableStateOf(initial?.oabNumber ?: "") }
    var oabUf by remember { mutableStateOf(initial?.oabUf ?: "") }
    var cpf by remember { mutableStateOf(initial?.cpf?.let { BR.document(it) } ?: "") }
    var scopeValue by remember { mutableStateOf(initial?.scopeValue ?: PublicationSearchScope.ALL) }
    var states by remember { mutableStateOf(initial?.states ?: emptyList()) }
    var recipients by remember { mutableStateOf(initial?.recipientIds?.toSet() ?: emptySet()) }
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var loadedMembers by remember { mutableStateOf<List<MemberLookup>>(emptyList()) }

    LaunchedEffect(runner.isRunning) { onLockChange(runner.isRunning) }
    LaunchedEffect(Unit) {
        if (members.isEmpty()) loadedMembers = runCatching { LookupService(session.client).members() }.getOrDefault(emptyList())
    }

    val active = (if (members.isEmpty()) loadedMembers else members).filter { it.status == null || it.status == "ACTIVE" }
    fun error(field: String): String? = localErrors[field] ?: runner.message(field)

    fun toggleState(uf: String) {
        states = when {
            scopeValue == PublicationSearchScope.ONE_STATE -> if (uf in states) emptyList() else listOf(uf)
            uf in states -> states - uf
            else -> states + uf
        }
    }

    /** As regras do formulário do web (`publicationSearchSchema`) antes de enviar; o servidor confere de novo. */
    fun validate(): Boolean {
        val e = mutableMapOf<String, String>()
        val trimmed = name.trim()
        if (trimmed.length < 3) e["name"] = "Informe o nome completo" else if (trimmed.length > 200) e["name"] = "Máximo de 200 caracteres"
        if (homonym < 0) e["homonymRisk"] = "Obrigatório"
        if (personKind == "PF") {
            if (oabNumber.none { it.isDigit() }) e["oabNumber"] = "Obrigatório"
            if (oabUf.isEmpty()) e["oabUf"] = "Obrigatório"
        }
        if (scopeValue == PublicationSearchScope.ONE_STATE && states.size != 1) e["states"] = "Selecione um estado"
        if (scopeValue == PublicationSearchScope.MANY_STATES && states.size < 2) e["states"] = "Selecione ao menos dois estados"
        if (recipients.isEmpty()) e["recipientIds"] = "Informe quem recebe as publicações"
        localErrors = e
        return e.isEmpty()
    }

    suspend fun save() {
        if (!validate()) {
            toasts.error(ApiError.VALIDATION_MESSAGE)
            return
        }
        // Quem saiu do escritório não aparece entre as opções e seria recusado: deixa de receber ao salvar.
        val activeIds = active.map { it.userId }.toSet()
        val recipientIds = if (active.isEmpty()) recipients.toList() else recipients.filter { it in activeIds }.sorted()
        val digitsCpf = cpf.filter { it.isDigit() }
        val input = PublicationSearchInput(
            personKind = personKind,
            name = name.trim(),
            homonymRisk = homonym == 1,
            oabNumber = oabNumber.filter { it.isDigit() }.nilIfBlank,
            oabUf = oabUf.nilIfBlank,
            cpf = if (personKind == "PF") digitsCpf.nilIfBlank else null,
            scope = scopeValue.raw,
            states = if (scopeValue == PublicationSearchScope.ALL) emptyList() else states,
            recipientIds = recipientIds,
            isActive = initial?.isActive ?: true,
        )
        val svc = PublicationsService(session.client)
        val editing = initial
        val ok = runner.run { if (editing != null) svc.updateSearch(editing.id, input) else svc.createSearch(input) }
        if (ok) {
            toasts.success(if (editing == null) "Pesquisa cadastrada. Você começará a receber publicações em até 48h." else "Pesquisa atualizada.")
            onSaved()
            onClose()
        } else {
            runner.error?.let { toasts.error(it) }
        }
    }

    @Composable
    fun Error(field: String) = FieldErrorText(error(field), Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))

    @Composable
    fun CheckRow(title: String, checked: Boolean, leading: (@Composable () -> Unit)? = null, onClick: () -> Unit) {
        FormRow(Modifier.semantics { selected = checked }, onClick = onClick) {
            if (leading != null) {
                leading()
                Spacer(Modifier.width(12.dp))
            }
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
            if (checked) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary, modifier = Modifier.size(20.dp))
        }
    }

    OrvyaScreen(
        title = if (initial == null) "Adicionar pesquisa" else "Editar pesquisa",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) onClose() },
        bottomBar = {
            BottomAction(if (initial == null) "Adicionar pesquisa" else "Salvar", loading = runner.isRunning, testTag = "publications.pesquisa.salvar") {
                scope.launch { save() }
            }
        },
    ) {
        OrvyaForm {
            FormSection("Nome para pesquisar") {
                SegmentedControl(
                    listOf(ChoiceOption("PF", "Pessoa física"), ChoiceOption("PJ", "Pessoa jurídica")),
                    personKind,
                    { personKind = it },
                    Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                )
                RowDivider()
                FormTextField(
                    "Nome completo",
                    name,
                    { name = it },
                    Modifier.testTag("publications.pesquisa.nome"),
                    capitalization = KeyboardCapitalization.Words,
                )
                Error("name")
                FormPicker(
                    "O nome tem homônimos?",
                    listOf(ChoiceOption(-1, "Selecione"), ChoiceOption(1, "Sim"), ChoiceOption(0, "Não")),
                    homonym,
                    { homonym = it },
                    Modifier.testTag("publications.pesquisa.homonimos"),
                )
                Error("homonymRisk")
            }
            FormSection("Dados que separam o nome dos homônimos") {
                FormTextField(
                    if (personKind == "PF") "OAB (número)" else "OAB (número, opcional)",
                    oabNumber,
                    { oabNumber = it },
                    Modifier.testTag("publications.pesquisa.oab"),
                    keyboardType = KeyboardType.Number,
                )
                Error("oabNumber")
                FormPicker(
                    "UF da OAB",
                    listOf(ChoiceOption("", "Selecione")) + PublicationUF.all.map { ChoiceOption(it, it) },
                    oabUf,
                    { oabUf = it },
                )
                Error("oabUf")
                if (personKind == "PF") {
                    FormTextField("CPF (opcional)", cpf, { cpf = it }, keyboardType = KeyboardType.Number)
                    Error("cpf")
                }
            }
            FormSection("Abrangência da busca", footer = "Inclui sempre os tribunais superiores.") {
                PublicationSearchScope.entries.forEach { s ->
                    CheckRow(s.label, scopeValue == s) {
                        scopeValue = s
                        if (s == PublicationSearchScope.ONE_STATE && states.size > 1) states = states.take(1)
                        if (s == PublicationSearchScope.ALL) states = emptyList()
                    }
                }
            }
            if (scopeValue != PublicationSearchScope.ALL) {
                FormSection(if (scopeValue == PublicationSearchScope.ONE_STATE) "Estado" else "Estados") {
                    PublicationUF.all.forEach { uf -> CheckRow(uf, uf in states) { toggleState(uf) } }
                    Error("states")
                }
            }
            FormSection("Quem recebe") {
                active.forEach { m ->
                    CheckRow(m.name, m.userId in recipients, leading = { AvatarView(m.name, 28.dp) }) {
                        recipients = if (m.userId in recipients) recipients - m.userId else recipients + m.userId
                    }
                }
                Error("recipientIds")
            }
        }
    }
}

