package net.orvya.core.state

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import net.orvya.kit.ApiError
import net.orvya.kit.Page
import net.orvya.kit.newIdempotencyKey

/** Estado de uma consulta. */
sealed class LoadState<out T> {
    data object Idle : LoadState<Nothing>()
    data object Loading : LoadState<Nothing>()
    data class Loaded<T>(val value: T) : LoadState<T>()
    data class Failed(val error: Throwable) : LoadState<Nothing>()
}

/**
 * Carrega um valor e mantém o último resultado durante a atualização (puxar para atualizar), como o `Loader` do iOS.
 *
 * ```
 * val loader = rememberLoader(id) { MattersService(session.client).detail(id) }   // carrega ao abrir
 * LoaderView(loader) { matter -> ... }
 * ```
 */
@Stable
class Loader<T>(fetch: suspend () -> T) {
    internal var fetch: suspend () -> T = fetch
    var state by mutableStateOf<LoadState<T>>(LoadState.Idle)
        private set
    var isRefreshing by mutableStateOf(false)
        private set

    val value: T? get() = (state as? LoadState.Loaded<T>)?.value
    val error: Throwable? get() = (state as? LoadState.Failed)?.error
    val isLoading: Boolean get() = state is LoadState.Loading

    suspend fun load() {
        val hadValue = state is LoadState.Loaded
        if (!hadValue) state = LoadState.Loading else isRefreshing = true
        try {
            state = LoadState.Loaded(fetch())
        } catch (e: ApiError.Cancelled) {
            // contexto trocado: a tela será recriada
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (hadValue && (e as? ApiError)?.isNetwork == true) return
            state = LoadState.Failed(e)
        } finally {
            isRefreshing = false
        }
    }

    fun set(value: T) { state = LoadState.Loaded(value) }

    /** Atualiza o valor carregado (sem nova consulta). */
    fun update(transform: (T) -> T) {
        val v = value ?: return
        state = LoadState.Loaded(transform(v))
    }
}

/** Cria (e por padrão já carrega) um [Loader] ligado às chaves: mudar uma chave refaz a consulta. */
@Composable
fun <T> rememberLoader(vararg keys: Any?, autoLoad: Boolean = true, fetch: suspend () -> T): Loader<T> {
    val currentFetch by rememberUpdatedState(fetch)
    val loader = remember(*keys) { Loader { currentFetch() } }
    if (autoLoad) LaunchedEffect(loader) { loader.load() }
    return loader
}

/**
 * Lista paginada por cursor (`{ items, nextCursor, total }`), como o `PagedLoader` do iOS. `key` identifica o item (para
 * não repetir itens entre páginas e para as atualizações locais).
 */
@Stable
class PagedLoader<T : Any>(private val key: (T) -> Any, fetch: suspend (cursor: String?) -> Page<T>) {
    internal var fetch: suspend (String?) -> Page<T> = fetch
    val items = mutableStateListOf<T>()
    var total by mutableStateOf<Int?>(null)
        private set
    var isLoading by mutableStateOf(false)
        private set
    var isLoadingMore by mutableStateOf(false)
        private set
    var error by mutableStateOf<Throwable?>(null)
        private set
    var loadedOnce by mutableStateOf(false)
        private set
    private var cursor: String? = null
    var hasMore by mutableStateOf(false)
        private set
    /** Falha ao buscar a próxima página; a lista segue com `hasMore` e tenta de novo na rolagem ou em [loadMore]. */
    var loadMoreError by mutableStateOf<Throwable?>(null)
        private set
    private var generation = 0

    suspend fun reload() {
        generation += 1
        val gen = generation
        isLoading = true
        try {
            val page = fetch(null)
            if (gen != generation) return
            items.clear()
            items.addAll(page.items)
            total = page.total
            cursor = page.nextCursor
            hasMore = page.nextCursor != null
            loadMoreError = null
            error = null
            loadedOnce = true
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (gen != generation) return
            error = e
            loadedOnce = true
        } finally {
            if (gen == generation) isLoading = false
        }
    }

    /**
     * Carrega a próxima página quando uma das últimas [prefetch] linhas aparece, para a rolagem seguir sem parar no fim
     * da página.
     */
    suspend fun loadMoreIfNeeded(current: T, prefetch: Int = PREFETCH) {
        if (!hasMore || isLoadingMore || items.isEmpty()) return
        val start = maxOf(0, items.size - 1 - prefetch)
        val currentKey = key(current)
        for (i in items.size - 1 downTo start) {
            if (key(items[i]) == currentKey) {
                loadMore()
                return
            }
        }
    }

    suspend fun loadMore() {
        if (!hasMore || isLoadingMore) return
        isLoadingMore = true
        val gen = generation
        try {
            val page = fetch(cursor)
            if (gen != generation) return
            val known = items.map(key).toHashSet()
            items.addAll(page.items.filter { key(it) !in known })
            cursor = page.nextCursor
            hasMore = page.nextCursor != null
            loadMoreError = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: ApiError.Cancelled) {
            // Cancelada (nova sessão, linha saiu da tela): não é o fim da lista; a próxima rolagem tenta de novo.
        } catch (e: Throwable) {
            // Falha passageira (rede, tempo esgotado): mantém `hasMore` para não travar a lista nesta página.
            if (gen == generation) loadMoreError = e
        } finally {
            isLoadingMore = false
        }
    }

    companion object {
        /** Linhas antes do fim em que a próxima página começa a carregar. */
        const val PREFETCH = 5
    }

    fun remove(id: Any) {
        val before = items.size
        items.removeAll { key(it) == id }
        if (items.size < before) total = total?.let { maxOf(0, it - 1) }
    }

    fun replace(item: T) {
        val i = items.indexOfFirst { key(it) == key(item) }
        if (i >= 0) items[i] = item
    }

    fun prepend(item: T) {
        items.add(0, item)
        total = total?.plus(1)
    }
}

/** Cria (e por padrão já carrega) um [PagedLoader]; mudar uma chave (filtro, busca) recarrega. */
@Composable
fun <T : Any> rememberPagedLoader(
    vararg keys: Any?,
    autoLoad: Boolean = true,
    key: (T) -> Any,
    fetch: suspend (cursor: String?) -> Page<T>,
): PagedLoader<T> {
    val currentFetch by rememberUpdatedState(fetch)
    val loader = remember { PagedLoader(key) { c -> currentFetch(c) } }
    if (autoLoad) LaunchedEffect(*keys) { loader.reload() }
    return loader
}

/**
 * Executa uma ação com indicador e retorno visual; guarda a chave de idempotência até o sucesso (o `ActionRunner` do iOS).
 *
 * ```
 * val runner = rememberActionRunner()
 * scope.launch { if (runner.run { key -> service.create(input, key) }) { toasts.success("Salvo."); dismiss() } }
 * ```
 */
@Stable
class ActionRunner {
    var isRunning by mutableStateOf(false)
        private set
    var error by mutableStateOf<ApiError?>(null)
    var idempotencyKey: String = newIdempotencyKey()
        private set

    suspend fun run(action: suspend (idempotencyKey: String) -> Unit): Boolean {
        if (isRunning) return false
        isRunning = true
        error = null
        try {
            action(idempotencyKey)
            idempotencyKey = newIdempotencyKey()
            return true
        } catch (e: ApiError) {
            error = e
            return false
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = ApiError.Network(e.toString())
            return false
        } finally {
            isRunning = false
        }
    }

    fun message(field: String): String? = error?.fieldMessages?.get(field)

    /** Mensagem geral (sem erros de campo), para a faixa de erro do formulário. */
    val generalMessage: String? get() = error?.takeIf { it.fieldMessages.isEmpty() }?.userMessage
}

@Composable
fun rememberActionRunner(): ActionRunner = remember { ActionRunner() }
