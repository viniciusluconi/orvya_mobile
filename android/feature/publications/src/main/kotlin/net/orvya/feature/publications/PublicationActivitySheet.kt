package net.orvya.feature.publications

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormDateTimeField
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.dividedItems
import net.orvya.core.ui.sfIcon
import net.orvya.feature.publications.data.PubTitleItem
import net.orvya.feature.publications.data.Publication
import net.orvya.feature.publications.data.PublicationStandaloneActivityInput
import net.orvya.feature.publications.data.PublicationsService
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.nilIfBlank
import net.orvya.kit.todayIn

/** Atividade avulsa ligada à publicação, sem concluí-la (o "+" do cartão Atividades): prazo, audiência, tarefa ou evento. */
@Composable
internal fun PublicationActivitySheet(publication: Publication, type: ActivityType, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val navigator = LocalNavigator.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val zone: ZoneId = session.me?.timeZone ?: SaoPaulo
    val timed = type == ActivityType.HEARING || type == ActivityType.EVENT

    var titleItem by remember { mutableStateOf<PubTitleItem?>(null) }
    var date by remember { mutableStateOf(Instant.now()) }
    var hasDueDate by remember { mutableStateOf(true) }
    var endDate by remember { mutableStateOf(Instant.now()) }
    var responsibleId by remember { mutableStateOf("") }
    var matter by remember { mutableStateOf(publication.matter?.let { SuggestOption(id = it.id, label = it.label, sublabel = it.sublabel) }) }
    var descriptionText by remember { mutableStateOf("") }
    var members by remember { mutableStateOf<List<MemberLookup>>(emptyList()) }
    var taskListId by remember { mutableStateOf<String?>(null) }
    var prepared by remember { mutableStateOf(false) }

    val base = "Criada a partir da publicação de ${BR.date(publication.publishedAt, zone)}${publication.journal?.let { " ($it)" } ?: ""}."

    LaunchedEffect(Unit) {
        if (prepared) return@LaunchedEffect
        descriptionText = base
        val today = todayIn(zone)
        date = if (timed) PubDates.nineAM(today, zone) else PubDates.noon(today, zone)
        endDate = date.plus(Duration.ofHours(1))
        responsibleId = session.me?.user?.id ?: ""
        members = runCatching { LookupService(session.client).members() }.getOrDefault(emptyList())
        if (type == ActivityType.TASK) {
            val lists = runCatching { PublicationsService(session.client).taskLists() }.getOrDefault(emptyList())
            taskListId = (lists.firstOrNull { it.isDefault == true } ?: lists.firstOrNull())?.id
        }
        prepared = true
    }

    fun setStart(value: Instant) {
        date = value
        if (endDate < value) endDate = value.plus(Duration.ofHours(1))
    }

    suspend fun save() {
        val item = titleItem
        if (item == null) {
            toasts.error("Selecione um título cadastrado.")
            return
        }
        // A observação padrão do título entra junto com a origem, quando o texto ainda é o gerado.
        val description = if (descriptionText == base) listOfNotNull(item.defaultDescription.nilIfBlank, base).joinToString("\n\n") else descriptionText
        val input = PublicationStandaloneActivityInput(
            type = type.raw,
            title = item.name,
            titleItemId = item.id,
            description = description.nilIfBlank,
            dueDate = if (timed || (type == ActivityType.TASK && !hasDueDate)) null else PubDates.local(date, zone),
            startAt = if (timed) date else null,
            endAt = when (type) {
                ActivityType.EVENT -> endDate
                ActivityType.HEARING -> date.plus(Duration.ofHours(1))
                else -> null
            },
            responsibleId = responsibleId,
            taskListId = if (type == ActivityType.TASK) taskListId else null,
            matterId = matter?.id,
            sourcePublicationId = publication.id,
        )
        val ok = runner.run { PublicationsService(session.client).createActivity(input) }
        if (ok) {
            toasts.success("Atividade criada.")
            onSaved()
            dismiss()
        } else {
            runner.error?.let { toasts.error(it) }
        }
    }

    val label = type.label.lowercase(BR.locale)
    OrvyaScreen(
        title = "Adicionar $label",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        // "Adicionar prazo" (o título da folha) fixo embaixo.
        bottomBar = {
            BottomAction(
                "Adicionar $label",
                enabled = prepared && titleItem != null && responsibleId.isNotEmpty() && !(type == ActivityType.HEARING && matter == null),
                loading = runner.isRunning,
                testTag = "publications.atividade.salvar",
            ) { scope.launch { save() } }
        },
    ) {
        OrvyaForm {
            FormSection {
                // O escritório usa títulos tabelados por tipo (como o formulário do web): escolha ou cadastre um item.
                FormRow(
                    Modifier.testTag("publications.atividade.titulo"),
                    onClick = {
                        navigator.push {
                            ActivityTitlePicker(type, titleItem) { titleItem = it }
                        }
                    },
                ) {
                    Text("Título", style = Orvya.type.body, color = Orvya.colors.ink)
                    Spacer(Modifier.width(12.dp).weight(1f))
                    Text(
                        titleItem?.name ?: "Selecione um título",
                        style = Orvya.type.body,
                        color = if (titleItem == null) Orvya.colors.graphite else Orvya.colors.ink,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(2f, fill = false),
                    )
                    Spacer(Modifier.width(6.dp))
                    Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
                }
                FieldError(runner.message("titleItemId") ?: runner.message("title"))
                if (type == ActivityType.TASK) {
                    FormToggle("Com vencimento", hasDueDate, { hasDueDate = it })
                }
                if (timed) {
                    FormDateTimeField("Início", date, { v -> if (v != null) setStart(v) }, zone = zone)
                    FieldError(runner.message("startAt"))
                    if (type == ActivityType.EVENT) {
                        FormDateTimeField("Término", endDate, { v -> if (v != null) endDate = if (v < date) date else v }, zone = zone)
                        FieldError(runner.message("endAt"))
                    }
                } else if (type != ActivityType.TASK || hasDueDate) {
                    FormDateField(
                        if (type == ActivityType.DEADLINE) "Data fatal" else "Vencimento",
                        PubDates.local(date, zone),
                        { d -> if (d != null) date = PubDates.noon(d, zone) },
                    )
                    FieldError(runner.message("dueDate"))
                }
                FormPicker(
                    "Responsável",
                    members.filter { it.status == null || it.status == "ACTIVE" }.map { ChoiceOption(it.userId, it.name) },
                    responsibleId,
                    { responsibleId = it },
                )
                FieldError(runner.message("responsibleId"))
            }
            FormSection(footer = if (type == ActivityType.HEARING) "A audiência precisa de um processo." else null) {
                EntityPicker("Processo", SuggestType.MATTER, matter, { matter = it }, placeholder = if (type == ActivityType.HEARING) "Obrigatório" else "Opcional")
                FieldError(runner.message("matterId"))
            }
            FormSection("Descrição", footer = "A atividade fica ligada à publicação, que continua em Recebidas até ser concluída.") {
                FormMultilineField("Descrição", descriptionText, { descriptionText = it }, minLines = 2)
            }
        }
    }
}

@Composable
private fun FieldError(message: String?) {
    FieldErrorText(message, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
}

/** Escolha do título no catálogo do tipo, com cadastro de item novo (`ActivityTitleSelect` + `TitleItemModal`). */
@Composable
internal fun ActivityTitlePicker(type: ActivityType, selection: PubTitleItem?, onSelect: (PubTitleItem) -> Unit) {
    val session = LocalSession.current
    val dismiss = rememberDismiss()
    var items by remember { mutableStateOf<List<PubTitleItem>>(emptyList()) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var loading by remember { mutableStateOf(true) }
    var query by remember { mutableStateOf("") }
    var creating by remember { mutableStateOf(false) }

    suspend fun load() {
        loading = true
        try {
            items = PublicationsService(session.client).titleItems(type)
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        } finally {
            loading = false
        }
    }

    LaunchedEffect(Unit) { load() }

    val q = query.trim().lowercase(BR.locale)
    val shown = items.filter { q.isEmpty() || it.name.lowercase(BR.locale).contains(q) }
    OrvyaScreen(
        title = "Título",
        search = ScreenSearch(query, { query = it }, "Buscar título"),
        actions = { TopBarIconButton("plus", "Cadastrar título", Modifier.testTag("activities.tituloNovo")) { creating = true } },
    ) {
        val e = error
        when {
            e != null && items.isEmpty() -> ErrorStateView(e) { load() }
            loading && items.isEmpty() -> LoadingStateView("Carregando títulos…")
            items.isEmpty() -> EmptyStateView("Nenhum título cadastrado", "Toque em + para cadastrar o primeiro.", "text.badge.plus")
            shown.isEmpty() -> EmptyStateView("Nenhum resultado", "Nenhum título com “$query”.", "magnifyingglass")
            else -> RefreshBox({ load() }) {
                LazyColumn(Modifier.fillMaxSize()) {
                    dividedItems(shown, key = { it.id }) { item ->
                        ListRow(
                            Modifier.testTag("activities.tituloItem"),
                            onClick = {
                                onSelect(item)
                                dismiss()
                            },
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(item.name, style = Orvya.type.body, color = Orvya.colors.ink)
                                item.defaultDescription.nilIfBlank?.let { d ->
                                    Text(d, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                }
                            }
                            if (selection?.id == item.id) {
                                Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary)
                            }
                        }
                    }
                }
            }
        }
    }

    OrvyaSheet(visible = creating, onDismiss = { creating = false }) {
        TitleItemFormSheet(type, initialName = query, onClose = { creating = false }) { item ->
            items = (items.filter { it.id != item.id } + item).sortedWith(compareBy(java.text.Collator.getInstance(BR.locale)) { it.name })
            onSelect(item)
            dismiss()
        }
    }
}

/** Cadastro de item da tabela de títulos (nome e observação padrão). */
@Composable
private fun TitleItemFormSheet(type: ActivityType, initialName: String, onClose: () -> Unit, onSaved: (PubTitleItem) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var name by remember { mutableStateOf(initialName) }
    var defaultDescription by remember { mutableStateOf("") }
    var nameError by remember { mutableStateOf<String?>(null) }

    suspend fun save() {
        val n = name.nilIfBlank
        if (n == null) {
            nameError = "Obrigatório"
            return
        }
        if (n.length > 500) {
            nameError = "Máximo de 500 caracteres"
            return
        }
        nameError = null
        var saved: PubTitleItem? = null
        val ok = runner.run { saved = PublicationsService(session.client).createTitleItem(type, n, defaultDescription) }
        val item = saved
        if (!ok || item == null) {
            runner.error?.let { toasts.error(it.userMessage) }
            return
        }
        toasts.success("Item cadastrado.")
        onClose()
        onSaved(item)
    }

    OrvyaScreen(
        title = "Novo título",
        navigationIcon = NavIcon.Close("Cancelar") { onClose() },
        bottomBar = {
            BottomAction("Cadastrar título", loading = runner.isRunning, testTag = "activities.tituloNovo.salvar") { scope.launch { save() } }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            FormSection("Título") {
                FormTextField(
                    "Título",
                    name,
                    { name = it },
                    Modifier.testTag("activities.tituloNovo.nome"),
                    capitalization = KeyboardCapitalization.Sentences,
                    error = nameError ?: runner.message("name"),
                )
            }
            FormSection("Observação padrão", footer = "Preenchida nas novas atividades deste título.") {
                FormMultilineField("Observação padrão", defaultDescription, { defaultDescription = it }, minLines = 3, error = runner.message("defaultDescription"))
            }
        }
    }
}

