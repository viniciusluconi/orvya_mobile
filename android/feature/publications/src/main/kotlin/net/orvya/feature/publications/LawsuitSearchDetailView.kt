package net.orvya.feature.publications

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import kotlin.math.ceil
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TextLinkButton
import net.orvya.feature.publications.data.LawsuitImportJob
import net.orvya.feature.publications.data.LawsuitSearch
import net.orvya.feature.publications.data.LawsuitSearchResult
import net.orvya.feature.publications.data.LawsuitSearchService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.nilIfBlank
import kotlinx.coroutines.launch

/** Resultados por página (a primeira e cada "Carregar mais"). */
private const val RESULT_PAGE_SIZE = 30

/**
 * Detalhe de uma busca (ou vínculo): processos encontrados, importação individual e em lote, nova tentativa e controles.
 * Sair da tela não interrompe a busca; enquanto pendente, ela se atualiza a cada 2,5 s.
 */
@Composable
internal fun LawsuitSearchDetailView(id: String, canCreate: Boolean) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val router = LocalRouter.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { LawsuitSearchService(session.client) }
    val zone: ZoneId = session.me?.timeZone ?: SaoPaulo
    val readOnly = session.me?.isReadOnly == true

    var search by remember { mutableStateOf<LawsuitSearch?>(null) }
    var results by remember { mutableStateOf<List<LawsuitSearchResult>>(emptyList()) }
    var nextCursor by remember { mutableStateOf<String?>(null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var loadingMore by remember { mutableStateOf(false) }
    var monitor by remember { mutableStateOf(false) }
    // Seleção da importação em lote: com `pickAll`, `pickIds` guarda as exceções (vale também para os não carregados).
    var pickAll by remember { mutableStateOf(false) }
    var pickIds by remember { mutableStateOf(setOf<Int>()) }
    var selecting by remember { mutableStateOf(false) }
    var importing by remember { mutableStateOf<Int?>(null) }
    var batchRunning by remember { mutableStateOf(false) }
    var batchProgress by remember { mutableStateOf<String?>(null) }
    var operating by remember { mutableStateOf<LawsuitSearchOperation?>(null) }
    var confirmRemove by remember { mutableStateOf(false) }
    var confirmBatch by remember { mutableStateOf(false) }

    val importBusy = batchRunning || importing != null

    fun isPicked(r: LawsuitSearchResult): Boolean = !r.isImported && (if (pickAll) r.resultIndex !in pickIds else r.resultIndex in pickIds)

    fun togglePick(index: Int) {
        pickIds = if (index in pickIds) pickIds - index else pickIds + index
    }

    val pickedCount: Int = run {
        val importedNow = results.filter { it.isImported }.map { it.resultIndex }.toSet()
        val importable = search?.importableCount ?: results.count { !it.isImported }
        if (pickAll) maxOf(0, importable - pickIds.size) else (pickIds - importedNow).size
    }

    suspend fun loadFirstPage(quiet: Boolean = false) {
        try {
            val s = service.detail(id, limit = RESULT_PAGE_SIZE)
            search = s
            results = s.result
            nextCursor = s.resultNextCursor
            loadError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (search == null) loadError = e else if (!quiet) toasts.error(e)
        }
    }

    /** Atualização periódica enquanto pendente; com mais de uma página carregada, atualiza as linhas no lugar. */
    suspend fun poll() {
        if (results.size <= RESULT_PAGE_SIZE) {
            loadFirstPage(quiet = true)
            return
        }
        val s = runCatching { service.detail(id, limit = RESULT_PAGE_SIZE) }.getOrNull() ?: return
        search = s
        val fresh = s.result.associateBy { it.resultIndex }
        results = results.map { fresh[it.resultIndex] ?: it }
    }

    suspend fun loadMore() {
        val cursor = nextCursor ?: return
        if (loadingMore) return
        loadingMore = true
        try {
            val s = service.detail(id, cursor = cursor, limit = RESULT_PAGE_SIZE)
            val known = results.map { it.resultIndex }.toSet()
            results = results + s.result.filter { it.resultIndex !in known }
            nextCursor = s.resultNextCursor
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            loadingMore = false
        }
    }

    /** Recarrega todas as páginas já vistas (depois de importar, os itens mudam de situação). */
    suspend fun reloadAll() {
        val pages = maxOf(1, ceil(results.size.toDouble() / RESULT_PAGE_SIZE).toInt())
        loadFirstPage(quiet = true)
        var n = 1
        while (n < pages && nextCursor != null) {
            loadMore()
            n += 1
        }
    }

    suspend fun operate(op: LawsuitSearchOperation) {
        val s = search ?: return
        if (operating != null) return
        operating = op
        try {
            op.run(service, s.id)
            toasts.success(op.success(s.isLink))
            if (op == LawsuitSearchOperation.REMOVE) {
                dismiss()
                return
            }
            loadFirstPage(quiet = true)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            operating = null
        }
    }

    suspend fun retryAutoImport() {
        val s = search ?: return
        if (operating != null) return
        operating = LawsuitSearchOperation.RETRY
        try {
            service.retryAutoImport(s.id)
            toasts.info("Os processos pendentes serão adicionados em segundo plano.")
            loadFirstPage(quiet = true)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            operating = null
        }
    }

    suspend fun importOne(r: LawsuitSearchResult) {
        val s = search ?: return
        if (importBusy) return
        importing = r.resultIndex
        try {
            val result = service.importResult(s.id, r.resultIndex, monitor)
            when {
                result.movementsPending == true -> toasts.info(
                    if (result.monitoring == true) "Processo importado. Os andamentos serão buscados na próxima sincronização."
                    else "Processo importado com os dados disponíveis, sem monitoramento ativo.",
                )
                result.monitoring == false && (monitor || s.monitorsOnImport) ->
                    toasts.info("Processo cadastrado sem monitoramento. Confira as vagas do plano e a situação do processo.")
                else -> toasts.success(
                    if (result.created) "Processo importado com ${PubText.count(result.movements, "andamento", "andamentos")}."
                    else "Processo já cadastrado atualizado com os dados disponíveis.",
                )
            }
            importing = null
            reloadAll()
            session.refresh()
        } catch (e: ApiError) {
            if (e.code == "MONITOR_ALREADY_IMPORTED") {
                toasts.info("Este processo já foi importado.")
                importing = null
                reloadAll()
            } else {
                toasts.error(e)
            }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            importing = null
        }
    }

    fun report(job: LawsuitImportJob) {
        val r = job.result
        when {
            r?.interrupted == true -> {
                val done = r.done ?: 0
                toasts.error(
                    when (done) {
                        0 -> "Importação interrompida."
                        1 -> "Importação interrompida. O processo já importado foi preservado."
                        else -> "Importação interrompida. Os $done processos já importados foram preservados."
                    },
                )
            }
            job.state == "failed" -> toasts.error(job.failedReason ?: "A importação não foi concluída.")
            (r?.failed ?: 0) > 0 -> toasts.error("${PubText.count(r?.done ?: 0, "processo importado", "processos importados")}; ${r?.failed} com falha.")
            (r?.unmonitored ?: 0) > 0 ->
                toasts.info("${PubText.count(r?.done ?: 0, "processo importado", "processos importados")}; ${r?.unmonitored} sem monitoramento por falta de vagas.")
            else -> {
                val done = r?.done ?: 0
                val pending = r?.pendingMovements ?: 0
                val extra = if (pending > 0) " Os andamentos de $pending serão buscados na próxima sincronização." else ""
                toasts.success("$done ${if (done == 1) "processo importado" else "processos importados"} com sucesso.$extra")
            }
        }
    }

    suspend fun importBatch() {
        val s = search ?: return
        if (importBusy || pickedCount <= 0) return
        batchRunning = true
        val importedNow = results.filter { it.isImported }.map { it.resultIndex }.toSet()
        try {
            val started = service.importBatch(
                s.id,
                all = pickAll,
                resultIndexes = if (pickAll) emptyList() else (pickIds - importedNow).sorted(),
                exclude = if (pickAll) pickIds.sorted() else emptyList(),
                monitor = monitor,
            )
            batchProgress = "Importando ${started.total} ${if (started.total == 1) "processo" else "processos"}…"
            var job: LawsuitImportJob? = null
            var attempts = 0
            // Acompanha o job a cada 1,2 s até concluir (o aviso segue no sino quando terminar fora da tela).
            while (attempts < 600) {
                attempts += 1
                delay(1200)
                val current = runCatching { service.job(started.jobId) }.getOrNull() ?: continue
                job = current
                val done = current.result?.done
                if (done != null && current.state != "completed") {
                    batchProgress = "Importando ${started.total} ${if (started.total == 1) "processo" else "processos"}… $done de ${started.total}"
                }
                if (current.isFinished) break
            }
            batchProgress = null
            pickAll = false
            pickIds = emptySet()
            selecting = false
            job?.let { report(it) }
            batchRunning = false
            reloadAll()
            session.refresh()
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            batchProgress = null
            toasts.error(e)
        } finally {
            batchRunning = false
        }
    }

    LaunchedEffect(id) {
        loadFirstPage()
        while (isActive) {
            delay(2500)
            if (search?.isPending == true) poll()
        }
    }

    val s = search
    OrvyaScreen(
        title = s?.title ?: "Resultado da busca",
        actions = {
            if (s != null && !s.isLink) {
                var menu by remember { mutableStateOf(false) }
                Box {
                    TopBarIconButton("ellipsis", "Ações da busca", Modifier.testTag("lawsuit.detalhe.acoes"), enabled = operating == null) { menu = true }
                    OrvyaDropdown(
                        menu,
                        { menu = false },
                        buildList {
                            if (s.canPauseSearch) add(MenuItem("Pausar busca", icon = "pause", enabled = canCreate && !readOnly) { scope.launch { operate(LawsuitSearchOperation.PAUSE) } })
                            if (s.canResumeSearch) add(MenuItem("Retomar busca", icon = "play", enabled = canCreate && !readOnly) { scope.launch { operate(LawsuitSearchOperation.RESUME) } })
                            add(MenuItem("Remover busca", icon = OrvyaIcon.delete, destructive = true, enabled = !readOnly && s.canManageSearch) { confirmRemove = true })
                        },
                    )
                }
            }
        },
    ) {
        val error = loadError
        when {
            s != null -> RefreshBox({ loadFirstPage(quiet = true) }) {
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 24.dp).testTag("lawsuit.detalhe")) {
                    FormSection {
                        FormRow {
                            StatusBadge(s.situation.first, s.situation.second.statusTone)
                            Spacer(Modifier.weight(1f))
                            if (s.isPending) ProgressSpinner()
                        }
                        PubNoteRow(listOfNotNull(s.kindLabel, s.sourceLabel).joinToString(" · "))
                        s.createdAt?.let { at ->
                            PubNoteRow("${if (s.isLink) "Monitorado desde" else "Solicitada em"} ${BR.dateTime(at, zone)}")
                        }
                        if (s.oabRerunFailed) {
                            LawsuitNotice(s.errorMessage ?: "A última releitura semanal da OAB não foi concluída.")
                        }
                    }
                    when {
                        s.isLink -> LinkSections(s, results, zone, canCreate, operating) { scope.launch { operate(it) } }
                        s.isPaused -> {
                            FormSection {
                                LawsuitNotice("Busca pausada. Os resultados recebidos e os processos já importados foram mantidos.", icon = "pause")
                                FormRow {
                                    Text(
                                        "${PubText.count(s.resultCount, "processo encontrado", "processos encontrados")} · ${PubText.count(s.importedCount ?: 0, "importado", "importados")}",
                                        style = Orvya.type.footnote,
                                        color = Orvya.colors.ink,
                                    )
                                }
                                if (canCreate && s.canResumeSearch) {
                                    OperationButton("Retomar busca", LawsuitSearchOperation.RESUME, operating) { scope.launch { operate(it) } }
                                }
                            }
                            ResultsSection(results, nextCursor != null, loadingMore, { scope.launch { loadMore() } }, { mid -> router.push(AppRoute.Matter(mid)) }) {
                                if (it.isImported) "Importado" else "Pendente"
                            }
                        }
                        s.autoImport == true -> {
                            FormSection {
                                if (s.isPending) {
                                    LawsuitNotice(
                                        "Os processos são adicionados automaticamente e monitorados até o limite do plano. Você pode sair desta tela.",
                                        StatusTone.INFO,
                                        "clock",
                                    )
                                } else if ((s.importFailedCount ?: 0) == 0 && s.status !in listOf("FAILED", "NOT_FOUND", "LINKED")) {
                                    LawsuitNotice("Os processos elegíveis foram adicionados ao escritório.", StatusTone.INFO, "info.circle")
                                }
                                if (s.status == "FAILED") {
                                    LawsuitNotice(s.errorMessage ?: "A pesquisa foi interrompida.", StatusTone.DANGER)
                                    OperationButton("Retomar busca", LawsuitSearchOperation.RETRY, operating, enabled = canCreate && operating == null) { scope.launch { operate(it) } }
                                }
                                val failed = s.importFailedCount ?: 0
                                if (failed > 0) {
                                    LawsuitNotice(
                                        if (failed == 1) "1 processo não pôde ser adicionado. Os demais já estão no escritório."
                                        else "$failed processos não puderam ser adicionados. Os demais já estão no escritório.",
                                    )
                                    FormButton(
                                        "Tentar adicionar pendentes",
                                        enabled = canCreate && operating == null,
                                        loading = operating == LawsuitSearchOperation.RETRY,
                                    ) { scope.launch { retryAutoImport() } }
                                }
                                FormRow {
                                    Text(
                                        "${PubText.count(s.importedCount ?: 0, "processo adicionado", "processos adicionados")} · ${PubText.count(s.resultCount, "encontrado", "encontrados")}",
                                        style = Orvya.type.footnote,
                                        color = Orvya.colors.ink,
                                    )
                                }
                            }
                            if (s.status == "NOT_FOUND") {
                                NotFoundSection()
                            } else {
                                ResultsSection(results, nextCursor != null, loadingMore, { scope.launch { loadMore() } }, { mid -> router.push(AppRoute.Matter(mid)) }) {
                                    if (it.isImported) "Adicionado" else (it.importError ?: "Adicionando automaticamente…")
                                }
                            }
                        }
                        s.isPending -> FormSection {
                            Column(
                                Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 24.dp)
                                    .semantics(mergeDescendants = true) { },
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                ProgressSpinner()
                                Text("Busca em andamento", style = Orvya.type.headline, color = Orvya.colors.ink)
                                Text(
                                    "Você pode sair desta tela; o resultado fica salvo aqui.",
                                    style = Orvya.type.footnote,
                                    color = Orvya.colors.graphite,
                                    textAlign = TextAlign.Center,
                                )
                            }
                            RowDivider()
                        }
                        s.status == "FAILED" -> FormSection {
                            LawsuitNotice(s.errorMessage ?: "Não foi possível concluir a busca.", StatusTone.DANGER)
                            OperationButton("Tentar novamente", LawsuitSearchOperation.RETRY, operating, enabled = canCreate && operating == null) { scope.launch { operate(it) } }
                        }
                        s.status == "NOT_FOUND" -> NotFoundSection()
                        else -> {
                            val importable = s.importableCount ?: results.count { !it.isImported }
                            val canImport = canCreate && importable > 0
                            FormSection {
                                FormRow {
                                    Text(
                                        PubText.count(s.resultCount, "processo encontrado", "processos encontrados") +
                                            if (importable < s.resultCount) " · $importable a importar" else "",
                                        style = Orvya.type.footnote,
                                        color = Orvya.colors.ink,
                                    )
                                }
                                if (canImport) {
                                    if (s.monitorsOnImport) {
                                        PubNoteRow("Os processos importados passam a ser monitorados quando houver vaga.")
                                    } else {
                                        FormToggle(
                                            "Monitorar os importados",
                                            monitor,
                                            { monitor = it },
                                            Modifier.testTag("lawsuit.monitorar"),
                                            subtitle = "Usa uma vaga por CNJ distinto.",
                                        )
                                    }
                                    FormToggle("Importar em lote", selecting, { on ->
                                        selecting = on
                                        if (!on) {
                                            pickAll = false
                                            pickIds = emptySet()
                                        }
                                    })
                                    if (selecting) {
                                        Row(
                                            Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = 4.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                        ) {
                                            Text(
                                                if (pickedCount == 0) "Nenhum selecionado" else PubText.count(pickedCount, "selecionado", "selecionados"),
                                                style = Orvya.type.footnote,
                                                color = Orvya.colors.ink,
                                                modifier = Modifier.weight(1f),
                                            )
                                            if (pickAll && pickIds.isEmpty()) {
                                                TextLinkButton("Limpar", Modifier.padding(horizontal = 12.dp), style = Orvya.type.footnote) {
                                                    pickAll = false
                                                    pickIds = emptySet()
                                                }
                                            } else {
                                                TextLinkButton("Selecionar todos ($importable)", Modifier.padding(horizontal = 12.dp), style = Orvya.type.footnote) {
                                                    pickAll = true
                                                    pickIds = emptySet()
                                                }
                                            }
                                        }
                                        RowDivider()
                                        if (pickAll && pickIds.isEmpty()) {
                                            PubNoteRow("Todos os $importable processos a importar estão selecionados, inclusive os ainda não carregados.")
                                        }
                                        FormButton(
                                            "Importar selecionados",
                                            Modifier.testTag("lawsuit.importarSelecionados"),
                                            enabled = pickedCount > 0 && !importBusy,
                                            loading = batchRunning,
                                        ) { confirmBatch = true }
                                    }
                                }
                                batchProgress?.let { LawsuitNotice(it, StatusTone.NEUTRAL, "arrow.down") }
                            }
                            FormSection("Processos encontrados") {
                                results.forEach { r ->
                                    FoundRow(
                                        r = r,
                                        showPick = selecting && canImport && !r.isImported,
                                        picked = isPicked(r),
                                        importingThis = importing == r.resultIndex,
                                        importEnabled = canCreate && !importBusy,
                                        onPick = { togglePick(r.resultIndex) },
                                        onOpen = { mid -> router.push(AppRoute.Matter(mid)) },
                                        onImport = { scope.launch { importOne(r) } },
                                    )
                                }
                                LoadMoreRow(nextCursor != null, loadingMore) { scope.launch { loadMore() } }
                            }
                        }
                    }
                }
            }
            error != null -> ErrorStateView(error) { loadFirstPage() }
            else -> LoadingStateView()
        }
    }

    OrvyaDialog(
        confirmRemove, { confirmRemove = false }, "Remover busca?", LAWSUIT_REMOVE_MESSAGE,
        listOf(
            DialogButton("Remover", DialogRole.DESTRUCTIVE) { scope.launch { operate(LawsuitSearchOperation.REMOVE) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    OrvyaDialog(
        confirmBatch, { confirmBatch = false }, "Importar ${PubText.count(pickedCount, "processo", "processos")}?",
        "O cadastro é feito em segundo plano, com os andamentos disponíveis. " +
            if (monitor || (search?.monitorsOnImport ?: false)) "O monitoramento depende das vagas do plano." else "Eles não serão monitorados.",
        listOf(
            DialogButton("Importar processos") { scope.launch { importBatch() } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun OperationButton(
    title: String,
    op: LawsuitSearchOperation,
    operating: LawsuitSearchOperation?,
    enabled: Boolean = true,
    perform: (LawsuitSearchOperation) -> Unit,
) {
    FormButton(title, enabled = enabled, loading = operating == op) { perform(op) }
}

@Composable
private fun LinkSections(
    s: LawsuitSearch,
    results: List<LawsuitSearchResult>,
    zone: ZoneId,
    canCreate: Boolean,
    operating: LawsuitSearchOperation?,
    perform: (LawsuitSearchOperation) -> Unit,
) {
    FormSection {
        when {
            s.isSuspended -> LawsuitNotice("O monitoramento está suspenso pela cota. Libere uma vaga para retomar a coleta.")
            s.isPending -> LawsuitNotice(
                if (s.monitoringStatus == "RUNNING") "Sincronizando os andamentos…" else "Aguardando a próxima coleta de andamentos.",
                StatusTone.INFO,
                "clock",
            )
            s.status == "FAILED" -> {
                LawsuitNotice(s.errorMessage ?: "Não foi possível sincronizar os andamentos deste processo.", StatusTone.DANGER)
                OperationButton(
                    "Tentar sincronizar novamente",
                    LawsuitSearchOperation.RETRY,
                    operating,
                    enabled = canCreate && s.canRetry != false && operating == null,
                    perform = perform,
                )
            }
        }
        val next = s.nextAttemptAt
        PubNoteRow(
            (s.lastSyncAt?.let { "Última coleta: ${BR.dateTime(it, zone)}." } ?: "Primeira coleta pendente.") +
                if (next != null && !s.isSuspended) " Próxima tentativa: ${BR.dateTime(next, zone)}." else "",
        )
    }
    FormSection("Processos vinculados") {
        results.forEach { r ->
            val mid = r.importedMatterId
            if (mid != null) {
                RouteLink(AppRoute.Matter(mid)) {
                    ResultLabel(r, s.matterTitle, Modifier.weight(1f).padding(horizontal = OrvyaLayout.margin, vertical = 11.dp))
                }
                RowDivider()
            } else {
                FormRow { ResultLabel(r, s.matterTitle, Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun NotFoundSection() {
    FormSection {
        Box(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
            EmptyStateView("Nenhum processo encontrado", icon = "magnifyingglass", modifier = Modifier.fillMaxWidth())
        }
    }
}

@Composable
private fun ResultsSection(
    results: List<LawsuitSearchResult>,
    hasMore: Boolean,
    loadingMore: Boolean,
    onLoadMore: () -> Unit,
    onOpen: (String) -> Unit,
    state: (LawsuitSearchResult) -> String,
) {
    FormSection("Processos") {
        results.forEach { r ->
            FormRow {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    ResultLabel(r, null)
                    Text(state(r), style = Orvya.type.caption, color = if (r.isImported) Orvya.colors.statusSuccess else Orvya.colors.graphite)
                    r.importedMatterId?.let { mid ->
                        TextLinkButton("Abrir processo", style = Orvya.type.subheadline) { onOpen(mid) }
                    }
                }
            }
        }
        LoadMoreRow(hasMore, loadingMore, onLoadMore)
    }
}

@Composable
private fun LoadMoreRow(hasMore: Boolean, loadingMore: Boolean, onLoadMore: () -> Unit) {
    if (!hasMore) return
    FormRow(Modifier.testTag("lawsuit.carregarMais"), onClick = if (loadingMore) null else onLoadMore) {
        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
            if (loadingMore) ProgressSpinner() else Text("Carregar mais", style = Orvya.type.body, color = Orvya.colors.brandPrimary)
        }
    }
}

@Composable
private fun FoundRow(
    r: LawsuitSearchResult,
    showPick: Boolean,
    picked: Boolean,
    importingThis: Boolean,
    importEnabled: Boolean,
    onPick: () -> Unit,
    onOpen: (String) -> Unit,
    onImport: () -> Unit,
) {
    FormRow {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.Top) {
                if (showPick) {
                    ActionIconButton(
                        if (picked) "checkmark.circle.fill" else "circle",
                        if (picked) "Desmarcar ${r.cnjFormatted ?: ""}" else "Selecionar ${r.cnjFormatted ?: ""}",
                        tint = if (picked) Orvya.colors.brandPrimary else Orvya.colors.graphite,
                    ) { onPick() }
                    Spacer(Modifier.width(4.dp))
                }
                ResultLabel(r, null, Modifier.weight(1f))
            }
            val mid = r.importedMatterId
            if (mid != null) {
                TextLinkButton("Ver processo importado", style = Orvya.type.subheadline) { onOpen(mid) }
            } else {
                Row(
                    Modifier.testTag("lawsuit.importar").semantics { contentDescription = "Importar processo ${r.cnjFormatted ?: ""}" },
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    TextLinkButton("Importar processo", enabled = importEnabled, style = Orvya.type.subheadline.w(FontWeight.SemiBold)) { onImport() }
                    if (importingThis) {
                        Spacer(Modifier.width(6.dp))
                        ProgressSpinner(size = 16.dp)
                    }
                }
            }
        }
    }
}

@Composable
private fun ResultLabel(r: LawsuitSearchResult, fallbackTitle: String?, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    Column(modifier.semantics(mergeDescendants = true) { }, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(
            lawsuitNameCase(r.title).nilIfBlank ?: fallbackTitle ?: "Processo cadastrado",
            style = Orvya.type.subheadline.w(FontWeight.SemiBold),
            color = c.ink,
        )
        r.cnjFormatted?.let { Text(it, style = Orvya.type.footnote.monospacedDigits(), color = c.ink) }
        r.actionType.nilIfBlank?.let { Text(lawsuitNameCase(it), style = Orvya.type.caption, color = c.graphite) }
        r.courtLabel?.let { Text(lawsuitNameCase(it), style = Orvya.type.caption, color = c.graphite) }
        r.distributedOn?.let { Text("Distribuição: ${BR.date(it)}", style = Orvya.type.caption, color = c.graphite) }
        val p = r.provenance
        val source = p?.source
        if (p != null && source != null) {
            Text(
                "Fonte: $source" + (p.system?.let { " · $it" } ?: "") + (if (p.complete == false) " · dados parciais" else "") +
                    if ((p.enrichment ?: emptyList()).any { it.provisional == true }) " · complemento DataJud provisório" else "",
                style = Orvya.type.caption2,
                color = c.graphite,
            )
        }
        val e = r.importError.nilIfBlank
        if (e != null && !r.isImported) Text(e, style = Orvya.type.caption, color = c.statusDanger)
    }
}
