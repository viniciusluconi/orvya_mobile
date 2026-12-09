package net.orvya.feature.publications

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormDateTimeField
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.ProgressSpinner
import net.orvya.feature.publications.data.Publication
import net.orvya.feature.publications.data.PublicationActivityInput
import net.orvya.feature.publications.data.PublicationAssignInput
import net.orvya.feature.publications.data.PublicationAssignResult
import net.orvya.feature.publications.data.PublicationsService
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.canCreateActivity
import net.orvya.kit.todayIn

/** Linha revisável do formulário de conclusão (uma atividade a criar). */
internal data class PubAssignRow(
    val id: String = UUID.randomUUID().toString(),
    val checked: Boolean,
    val type: ActivityType,
    val title: String,
    /** Prazo e tarefa: o dia (às 9h no fuso); audiência e evento: dia e hora. */
    val date: Instant?,
    val responsibleId: String,
    val reason: String?,
) {
    val isTimed: Boolean get() = type == ActivityType.HEARING || type == ActivityType.EVENT
    val requiresDate: Boolean get() = type != ActivityType.TASK
    val isValid: Boolean get() = title.isNotBlank() && (!requiresDate || date != null)
}

/**
 * "Criar atividades e concluir": no processo vinculado (pelo CNJ ou escolhido aqui), cria as atividades sugeridas pelo
 * texto (revisáveis); ao salvar, a publicação fica concluída. Na fila em lote, quem segue para a próxima é a fila.
 */
@Composable
internal fun PublicationAssignSheet(
    publication: Publication,
    title: String = "Adicionar atividade",
    dismissOnDone: Boolean = true,
    onLockChange: (Boolean) -> Unit = {},
    onClose: () -> Unit,
    onDone: (PublicationAssignResult) -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val navigator = LocalNavigator.current
    val zone: ZoneId = session.me?.timeZone ?: SaoPaulo
    val myId = session.me?.user?.id ?: ""

    var matter by remember(publication.id) {
        mutableStateOf((publication.matter ?: publication.matterSuggestion)?.let { SuggestOption(id = it.id, label = it.label, sublabel = it.sublabel) })
    }
    val rows = remember(publication.id) { mutableStateListOf<PubAssignRow>() }
    var loaded by remember(publication.id) { mutableStateOf(false) }
    var suggestionsFailed by remember(publication.id) { mutableStateOf(false) }
    var members by remember { mutableStateOf<List<MemberLookup>>(emptyList()) }
    var matterError by remember(publication.id) { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }
    var showContent by remember { mutableStateOf(false) }
    var confirmDiscard by remember { mutableStateOf(false) }
    var initialSnapshot by remember(publication.id) { mutableStateOf<String?>(null) }

    val activeMembers = members.filter { it.status == null || it.status == "ACTIVE" }
    fun snapshot(): String = "${matter?.id ?: ""}|" + rows.joinToString(";") { "${it.checked}${it.type.raw}${it.title}${it.date?.epochSecond ?: 0}${it.responsibleId}" }
    val dirty = initialSnapshot != null && snapshot() != initialSnapshot

    LaunchedEffect(dirty, saving) { onLockChange(dirty || saving) }
    BackHandler(enabled = (dirty || saving) && navigator.depth == 0) { if (!saving) confirmDiscard = true }

    LaunchedEffect(publication.id) {
        if (loaded) return@LaunchedEffect
        val client = session.client
        members = runCatching { LookupService(client).members() }.getOrDefault(emptyList())
        val list = runCatching { PublicationsService(client).suggestions(publication.id) }.getOrNull()
        suggestionsFailed = list == null
        rows.clear()
        rows.addAll(
            (list ?: emptyList()).map { s ->
                val type = s.activityType ?: ActivityType.TASK
                val date = s.startAt ?: s.dueDate?.let { PubDates.nineAM(it, zone) }
                PubAssignRow(checked = session.member?.canCreateActivity(type) == true, type = type, title = s.title, date = date, responsibleId = myId, reason = s.reason)
            },
        )
        loaded = true
        initialSnapshot = snapshot()
    }

    /** Tipos que o perfil cria (Colaborador não cria prazo nem audiência), mais o atual da linha. */
    fun typeOptions(current: ActivityType): List<ActivityType> =
        ActivityType.scheduled.filter { it == current || session.member?.canCreateActivity(it) == true }

    fun update(id: String, transform: (PubAssignRow) -> PubAssignRow) {
        val i = rows.indexOfFirst { it.id == id }
        if (i >= 0) rows[i] = transform(rows[i])
    }

    suspend fun save() {
        val m = matter
        if (m == null) {
            matterError = "Selecione o processo"
            toasts.error(ApiError.VALIDATION_MESSAGE)
            return
        }
        val chosen = rows.filter { it.checked }
        if (chosen.any { !it.isValid }) {
            toasts.error("Preencha título e data das atividades selecionadas.")
            return
        }
        val activities = chosen.map { r ->
            PublicationActivityInput(
                type = r.type,
                title = r.title.trim(),
                dueDate = if (r.isTimed) null else r.date?.let { PubDates.local(it, zone) },
                startAt = if (r.isTimed) r.date else null,
                responsibleId = r.responsibleId,
            )
        }
        saving = true
        try {
            val result = PublicationsService(session.client).assign(publication.id, PublicationAssignInput(m.id, activities, null))
            val n = result.createdActivities.size
            toasts.success(if (n > 0) "${PubText.count(n, "atividade criada", "atividades criadas")} e publicação concluída." else "Publicação concluída no processo.")
            saving = false
            onDone(result)
            if (dismissOnDone) onClose()
        } catch (e: ApiError) {
            matterError = e.fieldMessages["matterId"]
            toasts.error(e)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            saving = false
        }
    }

    OrvyaScreen(
        title = title,
        navigationIcon = NavIcon.Close("Cancelar") {
            if (!saving) {
                if (dirty) confirmDiscard = true else onClose()
            }
        },
        // Cria as atividades marcadas e conclui a publicação, fixo embaixo (o "Salvar e concluir" do web).
        bottomBar = {
            BottomAction("Salvar e concluir", enabled = loaded, loading = saving, testTag = "publications.salvar") { scope.launch { save() } }
        },
    ) {
        OrvyaForm {
            FormSection {
                PubDisclosure("Conteúdo da publicação", showContent, { showContent = !showContent }) {
                    SelectionContainer { Text(PubText.plain(publication.content), style = Orvya.type.footnote, color = Orvya.colors.ink) }
                }
            }
            FormSection("Processo") {
                EntityPicker("Processo", SuggestType.MATTER, matter, { matter = it; matterError = null }, allowsClear = false, placeholder = "Título ou número")
                FieldErrorText(matterError, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
            }
            if (loaded) {
                if (suggestionsFailed) {
                    FormSection { PubNoteRow("A análise falhou; revise as atividades manualmente.", color = Orvya.colors.statusDanger) }
                } else if (rows.isEmpty()) {
                    FormSection("Atividades sugeridas") { PubNoteRow("Nenhum prazo ou audiência encontrado no texto.") }
                }
                rows.toList().forEach { row ->
                    key(row.id) {
                        FormSection(row.type.label, footer = row.reason?.takeIf { it.isNotEmpty() }) {
                            FormToggle("Criar esta atividade", row.checked, { v -> update(row.id) { it.copy(checked = v) } })
                            FormPicker(
                                "Tipo",
                                typeOptions(row.type).map { ChoiceOption(it, it.label) },
                                row.type,
                                { t -> update(row.id) { it.copy(type = t) } },
                            )
                            FormMultilineField("Título", row.title, { v -> update(row.id) { it.copy(title = v) } }, minLines = 1)
                            if (row.checked && row.title.isBlank()) {
                                FieldErrorText("Obrigatório", Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
                            }
                            val date = row.date
                            if (date != null) {
                                val label = if (row.isTimed) "Data e hora" else if (row.type == ActivityType.DEADLINE) "Data fatal" else "Vencimento"
                                if (row.isTimed) {
                                    FormDateTimeField(label, date, { v -> if (v != null) update(row.id) { it.copy(date = v) } }, zone = zone)
                                } else {
                                    FormDateField(label, PubDates.local(date, zone), { d -> if (d != null) update(row.id) { it.copy(date = PubDates.nineAM(d, zone)) } })
                                }
                                if (!row.requiresDate) {
                                    FormButton("Remover vencimento", destructive = true) { update(row.id) { it.copy(date = null) } }
                                }
                            } else {
                                FormButton(if (row.requiresDate) "Definir data" else "Definir vencimento") {
                                    update(row.id) { it.copy(date = PubDates.nineAM(todayIn(zone), zone)) }
                                }
                                if (row.checked && row.requiresDate) {
                                    FieldErrorText("Informe a data", Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
                                }
                            }
                            val responsibleOptions = buildList {
                                activeMembers.forEach { add(ChoiceOption(it.userId, it.name)) }
                                if (activeMembers.none { it.userId == row.responsibleId }) add(ChoiceOption(row.responsibleId, session.me?.user?.name ?: "Eu"))
                            }
                            FormPicker("Responsável", responsibleOptions, row.responsibleId, { id -> update(row.id) { it.copy(responsibleId = id) } })
                            FormButton("Remover da lista", destructive = true) { rows.removeAll { it.id == row.id } }
                        }
                    }
                }
                FormSection {
                    AddFieldButton(
                        "Adicionar atividade",
                        icon = "plus",
                        modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).testTag("publications.atribuir.adicionar"),
                    ) {
                        val type = if (session.member?.canCreateActivity(ActivityType.DEADLINE) == true) ActivityType.DEADLINE else ActivityType.TASK
                        rows.add(PubAssignRow(checked = true, type = type, title = "", date = null, responsibleId = myId, reason = null))
                    }
                }
            } else {
                FormSection("Atividades sugeridas") {
                    FormRow {
                        ProgressSpinner()
                        Spacer(Modifier.width(10.dp))
                        Text("Buscando prazos e datas no texto…", style = Orvya.type.footnote, color = Orvya.colors.graphite)
                    }
                }
            }
        }
    }

    OrvyaDialog(
        confirmDiscard, { confirmDiscard = false }, "Descartar as alterações?", null,
        listOf(
            DialogButton("Descartar", DialogRole.DESTRUCTIVE) { onClose() },
            DialogButton("Continuar editando", DialogRole.CANCEL),
        ),
    )
}

/**
 * "Adicionar atividades" em lote: cada publicação selecionada abre o formulário de conclusão com o próprio processo e
 * as próprias sugestões; a que não carrega pode ser pulada.
 */
@Composable
internal fun PublicationBulkActivitiesFlow(
    queue: PublicationQueue,
    onLockChange: (Boolean) -> Unit = {},
    onClose: () -> Unit,
    onProcessed: (String) -> Unit,
) {
    val session = LocalSession.current
    var index by remember(queue) { mutableStateOf(0) }
    var publication by remember(queue) { mutableStateOf<Publication?>(null) }
    var error by remember(queue) { mutableStateOf<Throwable?>(null) }
    var attempt by remember { mutableStateOf(0) }

    fun next() {
        if (index + 1 < queue.ids.size) {
            publication = null
            error = null
            index += 1
        } else {
            onClose()
        }
    }

    LaunchedEffect(queue, index, attempt) {
        if (index !in queue.ids.indices) return@LaunchedEffect
        try {
            publication = PublicationsService(session.client).detail(queue.ids[index])
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        }
    }

    val title = "Publicação ${index + 1} de ${queue.ids.size}"
    val p = publication
    if (p != null) {
        key(p.id) {
            PublicationAssignSheet(p, title = title, dismissOnDone = false, onLockChange = onLockChange, onClose = onClose) {
                onProcessed(p.id)
                next()
            }
        }
    } else {
        LaunchedEffect(Unit) { onLockChange(false) }
        val e = error
        OrvyaScreen(
            title = title,
            navigationIcon = NavIcon.Close("Fechar") { onClose() },
            // A que não carrega pode ser pulada pelo botão fixo embaixo, como no rodapé do web.
            bottomBar = if (e != null) ({ BottomAction("Pular publicação", testTag = "publications.lote.pular") { next() } }) else null,
        ) {
            if (e != null) ErrorStateView(e) { attempt++ } else LoadingStateView("Carregando publicação…")
        }
    }
}
