package net.orvya.core.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch
import net.orvya.core.state.LoadState
import net.orvya.core.state.Loader
import net.orvya.core.state.PagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout

/** Puxar para atualizar (o `.refreshable` do iOS), com o indicador no azul da marca. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RefreshBox(onRefresh: suspend () -> Unit, modifier: Modifier = Modifier, content: @Composable BoxScope.() -> Unit) {
    val scope = rememberCoroutineScope()
    var refreshing by remember { mutableStateOf(false) }
    val state = rememberPullToRefreshState()
    PullToRefreshBox(
        isRefreshing = refreshing,
        onRefresh = {
            scope.launch {
                refreshing = true
                try { onRefresh() } finally { refreshing = false }
            }
        },
        modifier = modifier.fillMaxSize(),
        state = state,
        indicator = {
            PullToRefreshDefaults.Indicator(
                state = state,
                isRefreshing = refreshing,
                modifier = Modifier.align(Alignment.TopCenter),
                color = Orvya.colors.brandPrimary,
                containerColor = Orvya.colors.card,
            )
        },
        content = content,
    )
}

/**
 * Conteúdo de um [Loader]: carregando, erro (com nova tentativa) e o valor (com puxar para atualizar quando `refreshable`).
 */
@Composable
fun <T> LoaderView(
    loader: Loader<T>,
    modifier: Modifier = Modifier,
    refreshable: Boolean = true,
    content: @Composable BoxScope.(T) -> Unit,
) {
    Box(modifier.fillMaxSize()) {
        when (val s = loader.state) {
            LoadState.Idle, LoadState.Loading -> LoadingStateView()
            is LoadState.Failed -> ErrorStateView(s.error) { loader.load() }
            is LoadState.Loaded -> if (refreshable) RefreshBox({ loader.load() }) { content(s.value) } else content(s.value)
        }
    }
}

/**
 * Lista paginada (o `PagedList` do iOS): carregando, erro, vazio, puxar para atualizar e rolagem infinita, com a divisória de
 * 3 dp entre as linhas. `header` vai antes das linhas (filtros, avisos).
 */
@Composable
fun <T : Any> PagedList(
    loader: PagedLoader<T>,
    key: (T) -> Any,
    modifier: Modifier = Modifier,
    emptyTitle: String = "Nada por aqui",
    emptyMessage: String? = null,
    emptyIcon: String = "tray",
    state: LazyListState = rememberLazyListState(),
    dividers: Boolean = true,
    header: (LazyListScope.() -> Unit)? = null,
    footer: (LazyListScope.() -> Unit)? = null,
    row: @Composable (T) -> Unit,
) {
    val scope = rememberCoroutineScope()
    // Rolagem infinita pela posição da lista (não pela linha): a próxima página começa a vir [PagedLoader.PREFETCH]
    // linhas antes do fim e não é cancelada quando a linha que a pediu sai da tela. Depois de uma falha, só o botão
    // "Tentar novamente" (ou atualizar a lista) busca de novo, para não repetir a chamada sem parar sem rede.
    LaunchedEffect(loader, state) {
        snapshotFlow {
            val info = state.layoutInfo
            val last = info.visibleItemsInfo.lastOrNull()?.index
            if (last == null || loader.items.isEmpty() || !loader.hasMore || loader.loadMoreError != null) null
            else (info.totalItemsCount - 1 - last) to loader.items.size
        }
            .distinctUntilChanged()
            .collect { near -> if (near != null && near.first <= PagedLoader.PREFETCH) loader.loadMore() }
    }
    Box(modifier.fillMaxSize()) {
        when {
            !loader.loadedOnce && loader.isLoading -> LoadingStateView()
            loader.error != null && loader.items.isEmpty() -> ErrorStateView(loader.error!!) { loader.reload() }
            else -> RefreshBox({ loader.reload() }) {
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas), state = state) {
                    header?.invoke(this)
                    if (loader.items.isEmpty() && loader.loadedOnce) {
                        item(key = "__empty") {
                            Box(Modifier.fillParentMaxSize()) { EmptyStateView(emptyTitle, emptyMessage, emptyIcon) }
                        }
                    }
                    itemsIndexed(loader.items, key = { _, item -> key(item) }) { _, item ->
                        Column {
                            row(item)
                            if (dividers) RowDivider()
                        }
                    }
                    if (loader.isLoadingMore) {
                        item(key = "__more") {
                            Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
                        }
                    } else if (loader.hasMore && loader.loadMoreError != null) {
                        item(key = "__retry") { LoadMoreRetryRow { scope.launch { loader.loadMore() } } }
                    }
                    footer?.invoke(this)
                }
            }
        }
    }
}

/** Rodapé da lista paginada quando a próxima página falhou: aviso e "Tentar novamente". */
@Composable
fun LoadMoreRetryRow(onRetry: () -> Unit) {
    Column(
        Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text("Não foi possível carregar mais itens.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
        TextLinkButton("Tentar novamente", Modifier.testTag("lista.carregarMais"), style = Orvya.type.footnote, onClick = onRetry)
    }
}

/** Linhas com a divisória (para listas montadas à mão em `LazyColumn`). */
fun <T> LazyListScope.dividedItems(items: List<T>, key: ((T) -> Any)? = null, row: @Composable (T) -> Unit) {
    itemsIndexed(items, key = key?.let { k -> { _: Int, item: T -> k(item) } }) { _, item ->
        Column {
            row(item)
            RowDivider()
        }
    }
}

/** Cabeçalho de seção dentro de `LazyColumn`. */
fun LazyListScope.sectionHeader(title: String, key: Any? = null, uppercase: Boolean = true) {
    item(key = key ?: "header:$title") { SectionHeader(title, uppercase = uppercase) }
}

/**
 * Linha padrão de lista: conteúdo na margem única, toque com o fundo cinza e, se houver, as ações no toque longo (no
 * iPhone, o deslizar e o menu de contexto).
 */
@Composable
fun ListRow(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    actions: List<MenuItem> = emptyList(),
    verticalPadding: androidx.compose.ui.unit.Dp = 12.dp,
    content: @Composable RowScope.() -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    Box(modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth()
                .then(
                    if (onClick != null || actions.isNotEmpty()) Modifier.rowPress(
                        onLongClick = if (actions.isNotEmpty()) ({ menu = true }) else null,
                        onClick = { onClick?.invoke() ?: run { if (actions.isNotEmpty()) menu = true } },
                    ) else Modifier,
                )
                .heightIn(min = 52.dp)
                .padding(horizontal = OrvyaLayout.margin, vertical = verticalPadding),
            verticalAlignment = Alignment.CenterVertically,
            content = content,
        )
        if (actions.isNotEmpty()) {
            Box(Modifier.align(Alignment.TopEnd).padding(end = OrvyaLayout.margin)) {
                OrvyaDropdown(menu, { menu = false }, actions)
            }
        }
    }
}

/** Coluna rolável com a margem do app (detalhes e páginas de conteúdo livre). */
@Composable
fun ScrollPage(
    modifier: Modifier = Modifier,
    contentPadding: PaddingValues = PaddingValues(horizontal = OrvyaLayout.margin, vertical = 16.dp),
    spacing: androidx.compose.ui.unit.Dp = 16.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(
        modifier.fillMaxSize().background(Orvya.colors.canvas)
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spacing),
        content = content,
    )
}
