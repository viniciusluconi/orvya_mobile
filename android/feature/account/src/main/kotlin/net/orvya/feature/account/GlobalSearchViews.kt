package net.orvya.feature.account

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.serialization.builtins.ListSerializer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.AppRouter
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSearchBar
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.state.LoadState
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.StatusBadge
import net.orvya.feature.account.data.GlobalSearchResult
import net.orvya.feature.account.data.GlobalSearchRules
import net.orvya.feature.account.data.GlobalSearchService
import net.orvya.feature.account.data.GlobalSearchType
import net.orvya.kit.ApiError
import net.orvya.kit.OrvyaJson
import net.orvya.kit.nilIfBlank

/**
 * Pesquisa global (`GET /search`): abas por tipo, mínimo de 2 caracteres (ou o número da ficha), itens recentes por usuário
 * e escritório. Cada resultado abre a tela nativa do link da web, empilhada na mesma folha. Abre em tela inteira, sem o
 * topo: o campo fica no alto, já com o teclado, e o fechar em círculo à direita dele encerra a pesquisa.
 */
@Composable
internal fun GlobalSearchScreen() {
    val session = LocalSession.current
    val context = LocalContext.current
    val dismiss = rememberDismiss()
    val openRoute = rememberRouteOpener()
    val service = remember(session.client) { GlobalSearchService(session.client) }
    val recentsKey = GlobalSearchRules.recentsKey(session.me?.user?.id ?: "-", session.me?.tenant?.id)
    var query by remember { mutableStateOf("") }
    var type by remember { mutableStateOf(GlobalSearchType.ALL) }
    var state by remember { mutableStateOf<LoadState<List<GlobalSearchResult>>>(LoadState.Idle) }
    var recents by remember(recentsKey) { mutableStateOf(SearchRecents.load(context, recentsKey)) }
    var attempt by remember { mutableStateOf(0) }
    val trimmed = query.trim()

    LaunchedEffect(trimmed, type, attempt) {
        if (!GlobalSearchRules.canSearch(trimmed)) {
            state = LoadState.Idle
            return@LaunchedEffect
        }
        delay(300)
        state = LoadState.Loading
        state = try {
            LoadState.Loaded(service.search(trimmed, type))
        } catch (e: ApiError.Cancelled) {
            LoadState.Idle
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            LoadState.Failed(e)
        }
    }

    fun keepRecent(r: GlobalSearchResult) {
        recents = GlobalSearchRules.remember(r, recents)
        SearchRecents.save(context, recentsKey, recents)
    }

    fun forget(r: GlobalSearchResult) {
        recents = recents.filter { it.key != r.key }
        SearchRecents.save(context, recentsKey, recents)
    }

    @Composable
    fun ResultRow(r: GlobalSearchResult, actions: List<MenuItem> = emptyList()) {
        val route = searchRoute(r)
        ListRow(
            Modifier.testTag("search.result.${r.key}"),
            onClick = route?.let { { keepRecent(r); openRoute(it) } },
            actions = actions,
        ) {
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                Text(r.title, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                r.subtitle.nilIfBlank?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis) }
            }
            Spacer(Modifier.width(8.dp))
            StatusBadge(r.typeLabel, searchTone(r.searchType ?: GlobalSearchType.ALL))
        }
        RowDivider()
    }

    HideTabBar(true)
    OrvyaScreen(title = "Pesquisa", showTopBar = false) {
        Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
            OrvyaSearchBar(text = query, onTextChange = { query = it }, prompt = "Pesquisar") { dismiss() }
            LazyColumn(Modifier.fillMaxSize().testTag("account.lista")) {
                item(key = "types") {
                    ChipRow {
                        GlobalSearchType.entries.forEach { t ->
                            CapsuleChip(t.label, type == t, Modifier.testTag("search.type.${t.raw}")) { type = t }
                        }
                    }
                }
                if (!GlobalSearchRules.canSearch(trimmed)) {
                    if (trimmed.isEmpty() && recents.isNotEmpty()) {
                        item(key = "recents.header") { SectionHeader("Recentes") }
                        items(recents, key = { "recent:${it.key}" }) { r ->
                            ResultRow(r, listOf(MenuItem("Excluir", OrvyaIcon.delete, destructive = true) { forget(r) }))
                        }
                        item(key = "recents.footer") {
                            Text(
                                "Toque e segure para excluir um item recente.",
                                style = Orvya.type.footnote,
                                color = Orvya.colors.graphite,
                                modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                            )
                        }
                    } else {
                        item(key = "hint") {
                            Box(Modifier.fillParentMaxHeight(0.7f)) {
                                EmptyStateView("Digite ao menos 2 caracteres", "Ou o número da ficha do processo.", icon = "magnifyingglass")
                            }
                        }
                    }
                } else {
                    when (val s = state) {
                        LoadState.Idle, LoadState.Loading -> item(key = "loading") {
                            Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
                        }
                        is LoadState.Failed -> item(key = "error") {
                            Box(Modifier.fillParentMaxHeight(0.7f)) { ErrorStateView(s.error) { attempt += 1 } }
                        }
                        is LoadState.Loaded -> {
                            val results = s.value
                            if (results.isEmpty()) {
                                item(key = "empty") {
                                    Box(Modifier.fillParentMaxHeight(0.7f)) {
                                        EmptyStateView("Nenhum resultado para “$trimmed”", "Confira a ortografia ou tente outra pesquisa.", icon = "magnifyingglass")
                                    }
                                }
                            } else {
                                item(key = "results.header") {
                                    SectionHeader("${results.size} ${if (results.size == 1) "resultado" else "resultados"} para “$trimmed”", uppercase = false)
                                }
                                items(results, key = { "result:${it.key}" }) { r -> ResultRow(r) }
                            }
                        }
                    }
                }
            }
        }
    }
}

/** Rota nativa do link da web do resultado. */
internal fun searchRoute(r: GlobalSearchResult): AppRoute? {
    val path = r.link.substringBefore("?").substringBefore("#")
    val query = r.link.substringAfter("?", "").substringBefore("#").ifEmpty { null }
    return AppRouter.routeFromPath(path, query)
}

internal fun searchTone(t: GlobalSearchType): StatusTone = when (t) {
    GlobalSearchType.TASK, GlobalSearchType.LAWSUIT, GlobalSearchType.CASE -> StatusTone.INFO
    GlobalSearchType.DEADLINE -> StatusTone.DANGER
    GlobalSearchType.HEARING -> StatusTone.WARNING
    GlobalSearchType.EVENT -> StatusTone.SUCCESS
    GlobalSearchType.CONSULTATION -> StatusTone.AI
    else -> StatusTone.NEUTRAL
}

/** Itens recentes da pesquisa, guardados no aparelho por usuário e escritório. */
internal object SearchRecents {
    private const val PREFS = "orvya.search"
    private val serializer = ListSerializer(GlobalSearchResult.serializer())

    fun load(context: Context, key: String): List<GlobalSearchResult> {
        val text = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(key, null) ?: return emptyList()
        return runCatching { OrvyaJson.decodeFromString(serializer, text) }.getOrDefault(emptyList()).take(5)
    }

    fun save(context: Context, key: String, list: List<GlobalSearchResult>) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(key, OrvyaJson.encodeToString(serializer, list)).apply()
    }
}
