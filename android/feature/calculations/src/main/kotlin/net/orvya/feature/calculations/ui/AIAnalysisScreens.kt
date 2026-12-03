package net.orvya.feature.calculations.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import net.orvya.core.files.openUrl
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.dividedItems
import net.orvya.core.ui.sfIcon
import net.orvya.feature.calculations.data.AIAnalysis
import net.orvya.feature.calculations.data.AIAnalysisService
import net.orvya.feature.calculations.data.AICaseLawFlag
import net.orvya.feature.calculations.data.AICitation
import net.orvya.feature.calculations.data.AICredits
import net.orvya.feature.calculations.data.AICreditsSummary
import net.orvya.feature.calculations.data.AIDraftResult
import net.orvya.feature.calculations.data.AIDraftTypes
import net.orvya.feature.calculations.data.AIKind
import net.orvya.feature.calculations.data.AILatest
import net.orvya.feature.calculations.data.AILevel
import net.orvya.feature.calculations.data.AIMatterSummaryResult
import net.orvya.feature.calculations.data.AIOfficeSettings
import net.orvya.feature.calculations.data.AIPublicationResult
import net.orvya.feature.calculations.data.AISectionsResult
import net.orvya.feature.calculations.data.AIStatus
import net.orvya.feature.calculations.data.AISubjectItem
import net.orvya.feature.calculations.data.AISubjectKind
import net.orvya.feature.calculations.data.AIText
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.OfficeAction
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.can
import net.orvya.kit.get
import net.orvya.kit.stringValue

// Análise com IA: escolher o item (processo, documento, publicação ou andamento), ver as tarefas com a análise mais
// recente de cada uma, pedir, acompanhar (consulta a cada 2 s), avaliar, refazer, publicar a explicação ao cliente e
// salvar a minuta. Créditos só para leitura: o app não vende créditos.

/** Item analisado, com o rótulo para a tela. */
internal data class AISubjectRef(val kind: AISubjectKind, val id: String, val title: String)

/** Entrada da Análise com IA no app (aba Menu). */
@Composable
internal fun AIAnalysisListScreen() {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val me = session.me
    val enabled = me?.flag("aiAnalysis") == true
    val canPublications = me?.feature("publications") == true && session.member?.can(OfficeAction.PUBLICATIONS_ACCESS) == true
    val kinds = AISubjectKind.entries.filter { it != AISubjectKind.PUBLICATION || canPublications }
    var subjectKind by remember { mutableStateOf(AISubjectKind.MATTER) }
    var matter by remember { mutableStateOf<SuggestOption?>(null) }
    var subject by remember { mutableStateOf<AISubjectRef?>(null) }
    var settings by remember { mutableStateOf<AIOfficeSettings?>(null) }
    var pickingSubject by remember { mutableStateOf(false) }
    LaunchedEffect(enabled) { if (enabled) settings = runCatching { AIAnalysisService(session.client).officeSettings() }.getOrNull() }

    OrvyaScreen(title = "Análise com IA") {
        if (!enabled) {
            StateMessageView("Análise com IA indisponível", "A análise com IA ainda não está disponível para este escritório.", "sparkles", Modifier.testTag("ai.indisponivel"))
        } else {
            OrvyaForm(Modifier.testTag("ai.lista")) {
                val s = settings
                FormSection(footer = if (s != null && s.offered) "Ao pedir uma análise, os dados são enviados para ${s.providerText}. Confira o resultado antes de usá-lo." else null) {
                    FormPicker(
                        "Analisar", kinds.map { ChoiceOption(it, it.label) }, subjectKind,
                        { k ->
                            subjectKind = k
                            subject = null
                            val m = matter
                            if (k == AISubjectKind.MATTER && m != null) subject = AISubjectRef(AISubjectKind.MATTER, m.id, m.label)
                        },
                        Modifier.testTag("ai.tipo"),
                    )
                    when (subjectKind) {
                        AISubjectKind.MATTER -> EntityPicker("Processo", SuggestType.MATTER, matter, { option ->
                            matter = option
                            subject = option?.let { AISubjectRef(AISubjectKind.MATTER, it.id, it.label) }
                        }, placeholder = "Escolher processo")
                        AISubjectKind.MOVEMENT -> {
                            EntityPicker("Processo", SuggestType.MATTER, matter, { option ->
                                matter = option
                                subject = null
                            }, placeholder = "Escolher processo")
                            if (matter != null) FormNavRow("Andamento", value = subject?.title ?: "Escolher andamento") { pickingSubject = true }
                        }
                        AISubjectKind.DOCUMENT, AISubjectKind.PUBLICATION ->
                            FormNavRow(subjectKind.label, Modifier.testTag("ai.item"), value = subject?.title ?: "Escolher") { pickingSubject = true }
                    }
                }
                subject?.let { subj ->
                    FormSection("Tarefas") {
                        subj.kind.kinds.forEach { kind ->
                            androidx.compose.runtime.key(subj, kind) {
                                AITaskRow(kind, subj, Modifier.testTag("ai.tarefa.${kind.raw}")) { navigator.push { AITaskView(kind, subj) } }
                            }
                        }
                    }
                }
                if (me?.flag("aiCredits") == true) {
                    FormSection {
                        FormNavRow("Créditos de IA", Modifier.testTag("ai.creditos"), icon = "creditcard") { navigator.push { AICreditsView() } }
                    }
                }
            }
        }
    }
    OrvyaSheet(visible = pickingSubject, onDismiss = { pickingSubject = false }) {
        AISubjectSearchView(subjectKind, matter?.id) { item ->
            subject = AISubjectRef(item.kind, item.id, item.title)
            pickingSubject = false
        }
    }
}

private fun kindIcon(kind: AIKind): String = when (kind) {
    AIKind.PUBLICATION -> "newspaper"
    AIKind.MATTER_SUMMARY -> "text.alignleft"
    AIKind.MOVEMENT_CLIENT -> "person.bubble"
    AIKind.DOCUMENT -> "doc.text.magnifyingglass"
    AIKind.DRAFT -> "square.and.pencil"
    AIKind.DOCUMENT_REVIEW -> "checklist"
    AIKind.CASE_LAW -> "building.columns"
}

/** Linha da tarefa com a situação da análise mais recente do item. */
@Composable
private fun AITaskRow(kind: AIKind, subject: AISubjectRef, modifier: Modifier, onClick: () -> Unit) {
    val session = LocalSession.current
    var latest by remember { mutableStateOf<AILatest?>(null) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(kind, subject.id) {
        try {
            latest = AIAnalysisService(session.client).latest(kind, subject.id)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            failed = true
        }
    }
    FormRow(modifier, onClick = onClick) {
        Icon(sfIcon(kindIcon(kind)), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(16.dp))
        Text(kind.label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        val a = latest?.analysis
        when {
            a != null -> AIStatusBadge(a)
            latest?.blockedReason != null -> StatusBadge("Bloqueada", StatusTone.NEUTRAL)
            failed -> Icon(sfIcon("exclamationmark.triangle"), contentDescription = "Erro ao consultar", tint = Orvya.colors.graphite, modifier = Modifier.size(18.dp))
        }
        Spacer(Modifier.width(6.dp))
        Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(16.dp))
    }
}

@Composable
private fun AIStatusBadge(analysis: AIAnalysis) {
    when (analysis.status) {
        AIStatus.QUEUED, AIStatus.RUNNING -> StatusBadge("Analisando", StatusTone.AI)
        AIStatus.FAILED -> StatusBadge("Não concluída", StatusTone.DANGER)
        AIStatus.DONE -> StatusBadge(if (analysis.stale) "Desatualizada" else "Pronta", if (analysis.stale) StatusTone.WARNING else StatusTone.SUCCESS)
    }
}

/** Busca de documento, publicação ou andamento para analisar. */
@Composable
private fun AISubjectSearchView(kind: AISubjectKind, matterId: String?, onSelect: (AISubjectItem) -> Unit) {
    val session = LocalSession.current
    var query by remember { mutableStateOf("") }
    var items by remember { mutableStateOf<List<AISubjectItem>>(emptyList()) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    // Começa carregando: sem isso, "Nenhum resultado" piscava antes da primeira busca.
    var loading by remember { mutableStateOf(true) }

    suspend fun search() {
        loading = true
        val svc = AIAnalysisService(session.client)
        try {
            items = when (kind) {
                AISubjectKind.DOCUMENT -> svc.documents(query)
                AISubjectKind.PUBLICATION -> svc.publications(query)
                AISubjectKind.MOVEMENT -> if (matterId == null) emptyList() else svc.movements(matterId, query)
                AISubjectKind.MATTER -> LookupService(session.client).suggest(SuggestType.MATTER, query, 20).map {
                    AISubjectItem(it.id, AISubjectKind.MATTER, it.label, it.sublabel)
                }
            }
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            items = emptyList()
            error = e
        } finally {
            loading = false
        }
    }
    LaunchedEffect(query) {
        delay(300)
        search()
    }

    OrvyaScreen(title = kind.label, search = ScreenSearch(query, { query = it }, "Buscar ${kind.label.lowercase()}")) {
        val e = error
        when {
            e != null -> ErrorStateView(e) { search() }
            items.isEmpty() && loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { ProgressSpinner() }
            items.isEmpty() -> EmptyStateView("Nenhum resultado", icon = "magnifyingglass")
            else -> LazyColumn(Modifier.fillMaxSize()) {
                dividedItems(items, key = { it.id }) { item ->
                    ListRow(onClick = if (item.readable) ({ onSelect(item) }) else null) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(item.title, style = Orvya.type.body, color = if (item.readable) Orvya.colors.ink else Orvya.colors.graphite)
                            item.subtitle?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 2) }
                            if (!item.readable) Text("A IA lê PDF, Word, texto e documentos do Orvya.", style = Orvya.type.caption2, color = Orvya.colors.graphite)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Tarefa de um item

/** A análise de uma tarefa num item: pedir, acompanhar e usar o resultado. */
@Composable
private fun AITaskView(kind: AIKind, subject: AISubjectRef) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { AIAnalysisService(session.client) }
    val runner = rememberActionRunner()
    var latest by remember { mutableStateOf<AILatest?>(null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var credits by remember { mutableStateOf<AICreditsSummary?>(null) }
    var pollTick by remember { mutableIntStateOf(0) }
    var showForm by remember { mutableStateOf(false) }
    val analysis = latest?.analysis
    val creditsOn = session.me?.flag("aiCredits") == true

    suspend fun load() {
        try {
            latest = service.latest(kind, subject.id)
            loadError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (latest == null) loadError = e else toasts.error(e)
        }
    }

    suspend fun start(refresh: Boolean, options: AIAnalysisService.Options?) {
        var result: AIAnalysis? = null
        val ok = runner.run { result = service.request(kind, subject.id, refresh, options) }
        val r = result
        if (ok && r != null) {
            latest = AILatest(r, latest?.blockedReason)
            showForm = false
            if (creditsOn) credits = runCatching { service.credits() }.getOrNull()
        } else {
            runner.error?.let { toasts.error(it) }
        }
    }

    suspend fun refresh() {
        if (kind.isSnapshot) showForm = true else start(true, null)
    }

    LaunchedEffect(Unit) {
        load()
        if (creditsOn) credits = runCatching { service.credits() }.getOrNull()
    }
    LaunchedEffect(analysis?.id, analysis?.status, pollTick) {
        if (analysis?.isPending != true) return@LaunchedEffect
        delay(2000)
        load()
        pollTick += 1
        if (latest?.analysis?.isPending == false && creditsOn) credits = runCatching { service.credits() }.getOrNull()
    }

    val costText = credits?.let { c -> if (!c.active) null else c.cost(kind)?.let { "Usa ${it.text} · saldo de ${AICredits.text(c.balance)}" } }
    val refreshAction: (() -> Unit)? = if (latest?.blockedReason == null) ({ scope.launch { refresh() } }) else null
    val newAction: (() -> Unit)? = if (kind.isSnapshot && latest?.blockedReason == null) ({ showForm = true }) else null

    OrvyaScreen(title = kind.label, modifier = Modifier.testTag("ai.tarefa")) {
        RefreshBox(onRefresh = { load() }) {
            OrvyaForm(Modifier.calcDisabled(runner.isRunning)) {
                FormSection(subject.kind.label) {
                    Text(subject.title, style = Orvya.type.headline, color = Orvya.colors.ink, modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 10.dp))
                    RowDivider()
                }
                val err = loadError
                val reason = latest?.blockedReason
                when {
                    err != null && latest == null -> Box(Modifier.fillMaxWidth().heightIn(min = 280.dp)) { ErrorStateView(err) { load() } }
                    latest == null -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
                    reason != null && analysis == null -> FormSection { BlockedRow(reason) }
                    analysis != null && !showForm -> AIAnalysisContent(
                        analysis, reason, { latest = AILatest(it, latest?.blockedReason) }, refreshAction, newAction,
                    )
                    else -> when (kind) {
                        AIKind.DRAFT -> {
                            AIDraftForm(subject.id, analysis?.options, runner.isRunning, costText) { options -> scope.launch { start(true, options) } }
                            if (analysis?.status == AIStatus.DONE) FormSection { FormButton("Ver a última minuta") { showForm = false } }
                        }
                        AIKind.CASE_LAW -> {
                            AICaseLawForm(analysis?.question, runner.isRunning, costText) { q -> scope.launch { start(true, AIAnalysisService.Options(question = q)) } }
                            if (analysis?.status == AIStatus.DONE) FormSection { FormButton("Ver a última pesquisa") { showForm = false } }
                        }
                        else -> FormSection {
                            CalcNote(intro(kind), style = Orvya.type.subheadline)
                            CalcNote("Costuma levar de alguns segundos a um minuto.")
                            costText?.let { CalcNote(it) }
                            AIActionRow(startLabel(kind), runner.isRunning, Modifier.testTag("ai.analisar")) { scope.launch { start(false, null) } }
                        }
                    }
                }
            }
        }
    }
}

private fun intro(kind: AIKind): String = when (kind) {
    AIKind.PUBLICATION -> "Resumo, providência e prazo sugerido, para você conferir."
    AIKind.MATTER_SUMMARY -> "Linha do tempo e pontos de atenção, a partir do cadastro, dos andamentos e das publicações."
    AIKind.MOVEMENT_CLIENT -> "A IA escreve em linguagem simples; você revisa e decide se publica no Portal do Cliente."
    AIKind.DOCUMENT -> "Resumo, partes, valores, datas e pontos de atenção, com o trecho e a página de cada informação."
    AIKind.DOCUMENT_REVIEW -> "Pontos a corrigir, pedidos e fundamentos, datas, valores, partes, citações e linguagem, com o trecho de cada apontamento."
    AIKind.DRAFT, AIKind.CASE_LAW -> ""
}

private fun startLabel(kind: AIKind): String = when (kind) {
    AIKind.MATTER_SUMMARY -> "Gerar resumo com IA"
    AIKind.MOVEMENT_CLIENT -> "Explicar com IA"
    AIKind.DOCUMENT -> "Começar leitura"
    AIKind.DOCUMENT_REVIEW -> "Começar revisão"
    else -> "Analisar com IA"
}

/** Botão de ação da IA (violeta, com o brilho), como o `Button` com `.tint(.aiViolet)` do iOS. */
@Composable
private fun AIActionRow(title: String, running: Boolean, modifier: Modifier = Modifier, icon: String = "sparkles", onClick: () -> Unit) {
    FormRow(modifier, onClick = onClick, enabled = !running) {
        Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.aiViolet, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(10.dp))
        Text(title, style = Orvya.type.body, color = Orvya.colors.aiViolet, modifier = Modifier.weight(1f))
        if (running) ProgressSpinner()
    }
}

@Composable
private fun BlockedRow(reason: String) {
    FormRow {
        Icon(sfIcon("nosign"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(10.dp))
        Text(reason, style = Orvya.type.body, color = Orvya.colors.graphite)
    }
}

/** Rota `/app/ai-analysis/{id}`: uma análise específica, acompanhada até terminar. */
@Composable
internal fun AIAnalysisDetailScreen(id: String) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    var analysis by remember { mutableStateOf<AIAnalysis?>(null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var pollTick by remember { mutableIntStateOf(0) }

    suspend fun load() {
        try {
            analysis = AIAnalysisService(session.client).get(id)
            loadError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (analysis == null) loadError = e else toasts.error(e)
        }
    }
    LaunchedEffect(id) { load() }
    LaunchedEffect(analysis?.status, pollTick) {
        if (analysis?.isPending != true) return@LaunchedEffect
        delay(2000)
        load()
        pollTick += 1
    }

    OrvyaScreen(title = analysis?.kind?.label ?: "Análise com IA", modifier = Modifier.testTag("ai.detalhe")) {
        val a = analysis
        val e = loadError
        when {
            session.me?.flag("aiAnalysis") != true ->
                EmptyStateView("Análise com IA indisponível", "A análise com IA ainda não está disponível para este escritório.", icon = "sparkles")
            a != null -> RefreshBox(onRefresh = { load() }) {
                OrvyaForm { AIAnalysisContent(a, null, { analysis = it }, null, null) }
            }
            e != null -> ErrorStateView(e) { load() }
            else -> LoadingStateView()
        }
    }
}

// MARK: - Conteúdo da análise

/** Situação e resultado da análise, com avaliação, aviso de IA e as ações de cada tarefa. */
@Composable
private fun AIAnalysisContent(
    analysis: AIAnalysis,
    blockedReason: String?,
    onChange: (AIAnalysis) -> Unit,
    onRefresh: (() -> Unit)?,
    onNew: (() -> Unit)?,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val service = remember(session.client) { AIAnalysisService(session.client) }
    val zone = session.me?.timeZone ?: SaoPaulo
    val violet = Orvya.colors.aiViolet

    fun sendFeedback(value: String?) {
        scope.launch {
            var updated: AIAnalysis? = null
            val ok = runner.run { updated = service.feedback(analysis.id, value) }
            val u = updated
            if (ok && u != null) {
                onChange(u)
                if (u.feedback != null) toasts.success("Obrigado pela avaliação.")
            } else {
                runner.error?.let { toasts.error(it) }
            }
        }
    }

    if (blockedReason != null) FormSection { BlockedRow(blockedReason) }
    when (analysis.status) {
        AIStatus.QUEUED, AIStatus.RUNNING -> FormSection {
            Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp).testTag("ai.analisando"), verticalAlignment = Alignment.CenterVertically) {
                ProgressSpinner(color = violet)
                Spacer(Modifier.width(12.dp))
                Column {
                    Text("${pendingLabel(analysis.kind)}…", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = violet)
                    Text("Costuma levar de alguns segundos a um minuto.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
                }
            }
            RowDivider()
        }
        AIStatus.FAILED -> FormSection("A análise não foi concluída") {
            FormRow {
                Icon(sfIcon("xmark.octagon"), contentDescription = null, tint = Orvya.colors.statusDanger, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(10.dp))
                Text(analysis.errorMessage ?: "Tente de novo em instantes.", style = Orvya.type.body, color = Orvya.colors.statusDanger)
            }
            when {
                onRefresh != null -> FormButton("Tentar de novo") { onRefresh() }
                onNew != null -> FormButton("Tentar de novo") { onNew() }
            }
        }
        AIStatus.DONE -> {
            if (analysis.stale) {
                FormSection {
                    FormRow {
                        Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = Orvya.colors.statusWarning, modifier = Modifier.size(20.dp))
                        Spacer(Modifier.width(10.dp))
                        Text(
                            if (analysis.kind == AIKind.MOVEMENT_CLIENT) "O andamento mudou depois desta explicação" else "O item mudou depois desta análise",
                            style = Orvya.type.body, color = Orvya.colors.statusWarning,
                        )
                    }
                    if (onRefresh != null) FormButton(if (analysis.kind == AIKind.MOVEMENT_CLIENT) "Explicar de novo" else "Atualizar análise") { onRefresh() }
                }
            }
            AIResult(analysis, onChange)
            FormSection {
                FormRow {
                    Icon(sfIcon("sparkles"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(
                        "Gerado por IA${analysis.finishedAt?.let { " em ${BR.dateTime(it, zone)}" } ?: ""}.${if (analysis.creditsCharged > 0) " Usou ${AICredits.text(analysis.creditsCharged)}." else ""}",
                        style = Orvya.type.caption, color = Orvya.colors.graphite, modifier = Modifier.weight(1f),
                    )
                    FeedbackButton(analysis, "UP", "hand.thumbsup", "A análise foi útil") { sendFeedback(it) }
                    FeedbackButton(analysis, "DOWN", "hand.thumbsdown", "A análise não ajudou") { sendFeedback(it) }
                }
                when {
                    onNew != null -> FormButton(if (analysis.kind == AIKind.DRAFT) "Nova minuta" else "Nova pesquisa") { onNew() }
                    onRefresh != null && !analysis.stale -> FormButton(refreshLabel(analysis.kind), Modifier.testTag("ai.refazer")) { onRefresh() }
                }
            }
        }
    }
}

@Composable
private fun FeedbackButton(analysis: AIAnalysis, value: String, icon: String, label: String, onSend: (String?) -> Unit) {
    val on = analysis.feedback == value
    ActionIconButton(if (on) "$icon.fill" else icon, label, tint = if (on) Orvya.colors.aiViolet else Orvya.colors.graphite) { onSend(if (on) null else value) }
}

private fun pendingLabel(kind: AIKind): String = when (kind) {
    AIKind.PUBLICATION -> "Analisando a publicação com IA"
    AIKind.MATTER_SUMMARY -> "Resumindo o processo com IA"
    AIKind.MOVEMENT_CLIENT -> "Explicando o andamento com IA"
    AIKind.DOCUMENT -> "Lendo o documento com IA"
    AIKind.DOCUMENT_REVIEW -> "Revisando a peça com IA"
    AIKind.DRAFT -> "Escrevendo a minuta com IA"
    AIKind.CASE_LAW -> "Pesquisando a jurisprudência com IA"
}

private fun refreshLabel(kind: AIKind): String = when (kind) {
    AIKind.DOCUMENT -> "Ler de novo"
    AIKind.DOCUMENT_REVIEW -> "Revisar de novo"
    AIKind.MOVEMENT_CLIENT -> "Gerar outra"
    else -> "Atualizar"
}

@Composable
private fun AIResult(analysis: AIAnalysis, onChange: (AIAnalysis) -> Unit) {
    when (analysis.kind) {
        AIKind.PUBLICATION -> analysis.publication?.let { PublicationResult(it) }
        AIKind.MATTER_SUMMARY -> analysis.matterSummary?.let { SummaryResult(it) }
        AIKind.MOVEMENT_CLIENT -> MovementResult(analysis, onChange)
        AIKind.DOCUMENT, AIKind.DOCUMENT_REVIEW, AIKind.CASE_LAW -> analysis.documentResult?.let { SectionsResult(analysis, it) }
        AIKind.DRAFT -> analysis.draft?.let { DraftResult(analysis, it, onChange) }
    }
}

@Composable
private fun BodyText(text: String, color: Color = Orvya.colors.ink) {
    Text(text, style = Orvya.type.body, color = color, modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp))
}

@Composable
private fun BoldLead(lead: String, text: String) {
    Text(
        buildAnnotatedString {
            withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(lead) }
            append(" $text")
        },
        style = Orvya.type.body, color = Orvya.colors.ink,
        modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp),
    )
}

@Composable
private fun PublicationResult(r: AIPublicationResult) {
    val zone = LocalSession.current.me?.timeZone ?: SaoPaulo
    FormSection(r.actLabel.ifEmpty { "Análise com IA" }) {
        Row(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            r.urgency?.let { u ->
                StatusBadge("Urgência ${AILevel.label(u).lowercase()}", if (u == "ALTA") StatusTone.DANGER else if (u == "MEDIA") StatusTone.WARNING else StatusTone.NEUTRAL)
            }
            r.confidence?.let { c -> StatusBadge("Confiança ${AILevel.label(c).lowercase()}", if (c == "ALTA") StatusTone.SUCCESS else StatusTone.WARNING) }
        }
        if (r.actDescription.isNotEmpty()) BodyText(r.actDescription)
        if (r.summary.isNotEmpty()) BodyText(r.summary)
        if (r.action.isNotEmpty()) BoldLead("Providência:", r.action)
        r.deadlineText?.let { InfoRow("Prazo sugerido", it) }
        r.hearingText?.let { InfoRow("Audiência", it) }
    }
    if (r.suggestions.isNotEmpty()) {
        FormSection("Sugestões para a agenda") {
            r.suggestions.forEach { s ->
                Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    val whenText = s.dueDate?.let { " · vence em ${BR.date(it)}" } ?: s.startAt?.let { " · ${BR.dateTime(it, zone)}" } ?: ""
                    Text("${s.title}$whenText", style = Orvya.type.body, color = Orvya.colors.ink)
                    s.reason?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite) }
                }
            }
        }
    }
    ListSection("Pontos de atenção", r.attention)
    NotesSection(r.notes)
}

@Composable
private fun SummaryResult(r: AIMatterSummaryResult) {
    FormSection("Resumo") {
        if (r.summary.isNotEmpty()) BodyText(r.summary)
        if (r.current.isNotEmpty()) BoldLead("Situação atual:", r.current)
    }
    if (r.timeline.isNotEmpty()) {
        FormSection("Linha do tempo") {
            r.timeline.forEach { t ->
                Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp), verticalAlignment = Alignment.Top) {
                    Text(t.date?.let { BR.date(it) } ?: "Sem data", style = Orvya.type.caption.monospacedDigits(), color = Orvya.colors.graphite, modifier = Modifier.width(84.dp))
                    Text(t.event, style = Orvya.type.body, color = Orvya.colors.ink)
                }
            }
        }
    }
    ListSection("Próximos passos", r.nextSteps)
    ListSection("Pontos de atenção", r.attention)
    NotesSection(r.notes)
}

@Composable
private fun MovementResult(analysis: AIAnalysis, onChange: (AIAnalysis) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val service = remember(session.client) { AIAnalysisService(session.client) }
    val zone = session.me?.timeZone ?: SaoPaulo
    var clientText by remember(analysis.id) { mutableStateOf<String?>(null) }
    var confirmPublish by remember { mutableStateOf(false) }
    val r = analysis.movement
    val value = clientText ?: analysis.clientText ?: r?.text ?: ""
    val published = analysis.publishedAt != null

    fun saveClientText(text: String, publish: Boolean) {
        val wasPublished = analysis.publishedAt != null
        scope.launch {
            var updated: AIAnalysis? = null
            val ok = runner.run { updated = service.saveClientText(analysis.id, text, publish || wasPublished) }
            val u = updated
            if (ok && u != null) {
                onChange(u)
                clientText = null
                toasts.success(if (publish && !wasPublished) "Explicação publicada no Portal do Cliente." else if (wasPublished) "Explicação atualizada no portal." else "Rascunho salvo.")
            } else {
                runner.error?.let { toasts.error(it) }
            }
        }
    }

    fun unpublish() {
        scope.launch {
            var updated: AIAnalysis? = null
            val ok = runner.run { updated = service.unpublish(analysis.id) }
            val u = updated
            if (ok && u != null) {
                onChange(u)
                toasts.success("Explicação retirada do portal.")
            } else {
                runner.error?.let { toasts.error(it) }
            }
        }
    }

    analysis.publishedAt?.let { at ->
        FormSection {
            FormRow {
                Icon(sfIcon("checkmark.seal"), contentDescription = null, tint = Orvya.colors.statusSuccess, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(10.dp))
                Text(
                    "Publicada no Portal do Cliente em ${BR.dateTime(at, zone)}${analysis.publishedByName?.let { ", por $it" } ?: ""}. As alterações salvas aparecem para o cliente.",
                    style = Orvya.type.footnote, color = Orvya.colors.statusSuccess,
                )
            }
        }
    }
    r?.internalNote?.takeIf { it.isNotEmpty() }?.let { FormSection("Antes de publicar") { BodyText(it, Orvya.colors.statusWarning) } }
    FormSection(
        "Explicação para o cliente",
        footer = if (analysis.canPublish) "O cliente vê exatamente este texto. ${BR.integer(value.length)} de 3.000 caracteres." else "Só quem pode editar o processo publica a explicação no portal.",
    ) {
        FormMultilineField("Explicação para o cliente", value, { clientText = it.take(3000) }, Modifier.testTag("ai.textoCliente"), minLines = 5, enabled = analysis.canPublish)
        if (analysis.canPublish) {
            if (!published) FormButton("Salvar rascunho", enabled = value.isNotBlank() && !runner.isRunning) { saveClientText(value, false) }
            FormButton(if (published) "Salvar no portal" else "Publicar no portal", Modifier.testTag("ai.publicar"), enabled = value.isNotBlank() && !runner.isRunning) {
                if (published) saveClientText(value, true) else confirmPublish = true
            }
            if (published) FormButton("Tirar do portal", destructive = true, enabled = !runner.isRunning) { unpublish() }
        }
    }
    NotesSection(r?.notes ?: emptyList())
    OrvyaDialog(
        confirmPublish, { confirmPublish = false }, "Publicar no Portal do Cliente?",
        "O cliente passa a ver esta explicação no portal. O texto original do andamento continua como está.",
        listOf(
            DialogButton("Publicar") {
                confirmPublish = false
                saveClientText(value, true)
            },
            DialogButton("Cancelar", DialogRole.CANCEL) { confirmPublish = false },
        ),
    )
}

@Composable
private fun SectionsResult(analysis: AIAnalysis, r: AISectionsResult) {
    val context = LocalContext.current
    analysis.question?.let { q -> FormSection { BodyText("Pergunta: $q", Orvya.colors.graphite) } }
    r.sections.forEach { s ->
        FormSection(s.title) {
            s.parts.forEach { p ->
                Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    SelectionContainer { Text(p.text, style = Orvya.type.body, color = Orvya.colors.ink) }
                    p.citations.forEach { c -> Citation(c) { openUrl(context, it) } }
                }
            }
        }
    }
    if (r.citedParts == 0 && analysis.kind != AIKind.CASE_LAW) {
        FormSection { CalcNote("A análise não trouxe citações: confira cada informação no documento.") }
    }
    FlagsSection(r.flags)
    if (r.sources.isNotEmpty()) {
        FormSection("Fontes oficiais consultadas") {
            r.sources.forEach { s -> FormRow(onClick = { openUrl(context, s.url) }) { Text(s.title, style = Orvya.type.body, color = Orvya.colors.brandPrimary) } }
        }
    }
    NotesSection(r.notes)
}

@Composable
private fun Citation(c: AICitation, onOpen: (String) -> Unit) {
    val url = c.url
    if (url != null) {
        Row(Modifier.fillMaxWidth().then(Modifier), verticalAlignment = Alignment.Top) {
            Icon(sfIcon("link"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(14.dp))
            Spacer(Modifier.width(6.dp))
            TextLinkButton("${c.title?.let { "$it: " } ?: ""}“${c.quote}”", style = Orvya.type.caption) { onOpen(url) }
        }
    } else {
        Row(verticalAlignment = Alignment.Top) {
            Icon(sfIcon("quote.opening"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(14.dp))
            Spacer(Modifier.width(6.dp))
            Text("${c.label}: “${c.quote}”", style = Orvya.type.caption, color = Orvya.colors.graphite)
        }
    }
}

@Composable
private fun DraftResult(analysis: AIAnalysis, r: AIDraftResult, onChange: (AIAnalysis) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val openRoute = rememberRouteOpener()
    var savedDocumentId by remember(analysis.id) { mutableStateOf<String?>(null) }

    fun saveDraft() {
        scope.launch {
            val ok = runner.run {
                val saved = AIAnalysisService(session.client).saveDraftDocument(analysis.id)
                savedDocumentId = saved.document.id
                onChange(saved.analysis)
            }
            if (ok) toasts.success("Minuta salva nos documentos do processo.") else runner.error?.let { toasts.error(it) }
        }
    }

    val docId = savedDocumentId ?: r.savedDocumentId
    if (docId != null) {
        FormSection {
            FormRow {
                Icon(sfIcon("checkmark.seal"), contentDescription = null, tint = Orvya.colors.statusSuccess, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(10.dp))
                Text("Minuta salva nos documentos do processo. Edite e exporte em Word ou PDF pelo documento.", style = Orvya.type.body, color = Orvya.colors.statusSuccess)
            }
            FormNavRow("Abrir documento", icon = "doc") { openRoute(AppRoute.Document(docId)) }
        }
    }
    if (r.remarks.isNotEmpty()) FormSection("Observações para o advogado") { BodyText(r.remarks) }
    FormSection(r.title.ifEmpty { "Minuta" }) {
        SelectionContainer {
            Text(AIText.plain(r.html), style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp))
        }
    }
    ListSection("Para completar ou conferir", r.pending)
    FlagsSection(r.flags)
    NotesSection(r.notes)
    if (docId == null && session.me?.isReadOnly != true) {
        FormSection {
            FormRow(Modifier.testTag("ai.salvarMinuta"), onClick = { saveDraft() }, enabled = !runner.isRunning) {
                Icon(sfIcon("folder.badge.plus"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(10.dp))
                Text("Salvar como documento do processo", style = Orvya.type.body, color = Orvya.colors.brandPrimary, modifier = Modifier.weight(1f))
                if (runner.isRunning) ProgressSpinner()
            }
        }
    }
}

@Composable
private fun FlagsSection(flags: List<AICaseLawFlag>) {
    if (flags.isEmpty()) return
    val context = LocalContext.current
    FormSection("Citações a conferir", footer = "O formato certo não garante que o julgado exista ou diga o que o texto afirma: confira cada um no inteiro teor.") {
        flags.forEach { f ->
            Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(f.text, style = Orvya.type.body, color = Orvya.colors.ink)
                Text("${f.kindLabel}${f.court?.let { " · $it" } ?: ""}", style = Orvya.type.caption, color = Orvya.colors.graphite)
                f.searchURL?.let { url -> TextLinkButton("Pesquisar no tribunal", style = Orvya.type.caption) { openUrl(context, url) } }
            }
        }
    }
}

@Composable
private fun ListSection(title: String, items: List<String>) {
    if (items.isEmpty()) return
    FormSection(title) { items.forEach { BodyText("• $it") } }
}

@Composable
private fun NotesSection(notes: List<String>) {
    if (notes.isEmpty()) return
    FormSection("Limites desta análise") { notes.forEach { CalcNote(it, Orvya.colors.ink) } }
}

// MARK: - Formulários da minuta e da pesquisa

@Composable
private fun AIDraftForm(matterId: String, initial: JsonElement?, running: Boolean, costText: String?, onGenerate: (AIAnalysisService.Options) -> Unit) {
    val session = LocalSession.current
    var type by remember { mutableStateOf(initial["type"].stringValue ?: "") }
    var instructions by remember { mutableStateOf(initial["instructions"].stringValue ?: "") }
    var documentIds by remember { mutableStateOf(initial["documentIds"].list.mapNotNull { it.stringValue }) }
    var templateId by remember { mutableStateOf(initial["templateId"].stringValue ?: "") }
    var documents by remember { mutableStateOf<List<AISubjectItem>?>(null) }
    var templates by remember { mutableStateOf<List<AIAnalysisService.Template>>(emptyList()) }
    var typeError by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(matterId) {
        val svc = AIAnalysisService(session.client)
        documents = runCatching { svc.documents(null, matterId, 100) }.getOrDefault(emptyList())
        templates = runCatching { svc.templates() }.getOrDefault(emptyList())
    }

    FormSection("Minuta com IA", footer = "Teses, pedidos, fatos a destacar, o que rebater. A IA não cita jurisprudência: deixa [inserir precedente] no lugar.") {
        FormPicker(
            "Tipo de documento", listOf(ChoiceOption("", "Escolha")) + AIDraftTypes.all.map { ChoiceOption(it.first, it.second) },
            type, { type = it }, Modifier.testTag("ai.minuta.tipo"),
        )
        typeError?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
        FormMultilineField("Orientações para a minuta", instructions, { instructions = it.take(4000) }, minLines = 4)
        FormPicker("Modelo do escritório", listOf(ChoiceOption("", "Nenhum")) + templates.map { ChoiceOption(it.id, it.title) }, templateId, { templateId = it })
    }
    FormSection("Documentos do processo para a IA ler (até ${AIDraftTypes.maxDocuments})") {
        val docs = documents
        if (docs == null) {
            Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
        } else {
            val readable = docs.filter { it.readable }
            if (readable.isEmpty()) CalcNote("Nenhum documento em PDF, Word ou texto neste processo.", style = Orvya.type.body)
            readable.forEach { d ->
                val on = d.id in documentIds
                FormToggle(
                    d.title, on,
                    { checked ->
                        documentIds = if (checked) {
                            if (documentIds.size < AIDraftTypes.maxDocuments) documentIds + d.id else documentIds
                        } else {
                            documentIds - d.id
                        }
                    },
                    enabled = on || documentIds.size < AIDraftTypes.maxDocuments,
                )
            }
        }
    }
    FormSection {
        costText?.let { CalcNote(it) }
        AIActionRow("Gerar minuta", running, Modifier.testTag("ai.minuta.gerar")) {
            if (type.isEmpty()) {
                typeError = "Escolha o tipo de documento."
            } else {
                typeError = null
                onGenerate(AIAnalysisService.Options(type, instructions, documentIds, templateId.ifEmpty { null }))
            }
        }
    }
}

@Composable
private fun AICaseLawForm(initial: String?, running: Boolean, costText: String?, onSearch: (String) -> Unit) {
    var question by remember { mutableStateOf(initial ?: "") }
    var error by remember { mutableStateOf<String?>(null) }
    FormSection(
        "Pesquisa de jurisprudência com IA",
        footer = "Sem nomes nem dados do cliente. Ex.: prescrição intercorrente na execução fiscal no STJ. A busca roda só em sites oficiais, com a fonte de cada julgado.",
    ) {
        FormMultilineField("O que você quer saber", question, { question = it.take(1000) }, Modifier.testTag("ai.jurisprudencia.pergunta"), minLines = 3)
        error?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
        costText?.let { CalcNote(it) }
        AIActionRow("Pesquisar", running) {
            if (question.trim().length < 10) {
                error = "Escreva a pergunta com ao menos 10 caracteres."
            } else {
                error = null
                onSearch(question)
            }
        }
    }
}

// MARK: - Créditos (somente leitura)

/** Saldo, origem, custos e extrato dos créditos de IA. Sem compra nem pagamento no app. */
@Composable
private fun AICreditsView() {
    val session = LocalSession.current
    val loader = rememberLoader(session.client) { AIAnalysisService(session.client).credits() }
    OrvyaScreen(title = "Créditos de IA") {
        when (val s = loader.state) {
            LoadState.Idle, LoadState.Loading -> LoadingStateView()
            is LoadState.Failed -> ErrorStateView(s.error) { loader.load() }
            is LoadState.Loaded -> RefreshBox(onRefresh = { loader.load() }) {
                val c = s.value
                if (!c.active) EmptyStateView("Créditos de IA não se aplicam ao seu plano", icon = "sparkles") else CreditsContent(c)
            }
        }
    }
}

@Composable
private fun CreditsContent(s: AICreditsSummary) {
    OrvyaForm(Modifier.testTag("ai.creditos.lista")) {
        FormSection {
            FormRow(Modifier.testTag("ai.creditos.saldo")) {
                Text("Saldo", style = Orvya.type.headline, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                Text(AICredits.text(s.balance), style = Orvya.type.headline, color = Orvya.colors.ink)
            }
            LabeledRow(
                "Franquia do plano",
                if (s.monthly > 0) "${AICredits.text(s.monthly)} por mês${s.planName?.let { " ($it)" } ?: ""}${s.renewsAt?.let { ", renova em ${BR.date(it, SaoPaulo)}" } ?: ""}" else "Sem franquia mensal",
            )
            LabeledRow("Usados neste mês", AICredits.text(s.usedThisMonth))
            if (s.balance == 0) {
                FormRow {
                    Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = Orvya.colors.statusWarning, modifier = Modifier.size(20.dp))
                    Spacer(Modifier.width(10.dp))
                    Text("O escritório está sem créditos.", style = Orvya.type.body, color = Orvya.colors.statusWarning)
                }
            }
        }
        if (s.buckets.isNotEmpty()) {
            FormSection("De onde vêm os créditos", footer = "O uso começa pelos créditos que vencem antes. A franquia do mês não acumula.") {
                s.buckets.forEach { b ->
                    Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text("${b.sourceLabel}${b.note?.takeIf { b.source != "PLAN" }?.let { " · $it" } ?: ""}", style = Orvya.type.body, color = Orvya.colors.ink)
                        Text(
                            "${BR.integer(b.remaining)} de ${AICredits.text(b.amount)}${b.expiresAt?.let { " · vence em ${BR.dateTime(it, SaoPaulo)}" } ?: ""}",
                            style = Orvya.type.caption, color = Orvya.colors.graphite,
                        )
                    }
                    RowDivider()
                }
            }
        }
        if (s.costs.isNotEmpty()) {
            FormSection("Quanto cada tarefa usa", footer = "A análise reaproveitada (o mesmo item, sem mudança) não usa créditos de novo. A que não termina devolve os créditos.") {
                s.costs.forEach { c -> LabeledRow(c.label, c.text) }
            }
        }
        if (s.movements.isNotEmpty()) {
            FormSection("Extrato") {
                s.movements.forEach { m ->
                    Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalAlignment = Alignment.Top) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text("${m.kindLabel}${m.taskLabel?.let { " · $it" } ?: ""}", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink)
                            val extra = listOfNotNull(if (m.kind != "DEBIT") m.note else null, m.userName)
                            if (extra.isNotEmpty()) Text(extra.joinToString(" · "), style = Orvya.type.caption, color = Orvya.colors.graphite)
                            m.createdAt?.let { Text(BR.dateTime(it, SaoPaulo), style = Orvya.type.caption2, color = Orvya.colors.graphite) }
                        }
                        Column(horizontalAlignment = Alignment.End) {
                            Text(
                                if (m.amount > 0) "+${m.amount}" else "${m.amount}", style = Orvya.type.body.monospacedDigits(),
                                color = if (m.amount > 0) Orvya.colors.statusSuccess else Orvya.colors.ink,
                            )
                            Text("saldo ${BR.integer(m.balanceAfter)}", style = Orvya.type.caption2, color = Orvya.colors.graphite)
                        }
                    }
                    RowDivider()
                }
            }
        }
    }
}
