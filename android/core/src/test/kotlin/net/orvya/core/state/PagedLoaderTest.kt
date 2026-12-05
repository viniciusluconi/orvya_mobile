package net.orvya.core.state

import java.io.IOException
import kotlinx.coroutines.runBlocking
import net.orvya.kit.ApiError
import net.orvya.kit.Page
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PagedLoaderTest {
    /** 120 itens em páginas de 25 (cursor = deslocamento), com falhas opcionais por chamada. */
    private class FakeSource(val failures: MutableList<Throwable?> = mutableListOf()) {
        var calls = 0
        suspend fun fetch(cursor: String?): Page<Int> {
            calls += 1
            failures.removeFirstOrNull()?.let { throw it }
            val offset = cursor?.toInt() ?: 0
            val end = minOf(offset + 25, 120)
            return Page((offset until end).toList(), if (end < 120) end.toString() else null, 120)
        }
    }

    @Test
    fun loadsEveryPageWhileScrolling() = runBlocking {
        val source = FakeSource()
        val loader = PagedLoader<Int>({ it }) { source.fetch(it) }
        loader.reload()
        while (loader.hasMore) loader.loadMoreIfNeeded(loader.items.last())
        assertEquals((0 until 120).toList(), loader.items.toList())
        assertEquals(5, source.calls)
    }

    @Test
    fun prefetchesBeforeTheLastRow() = runBlocking {
        val source = FakeSource()
        val loader = PagedLoader<Int>({ it }) { source.fetch(it) }
        loader.reload()
        loader.loadMoreIfNeeded(10) // longe do fim: não busca
        assertEquals(25, loader.items.size)
        loader.loadMoreIfNeeded(25 - 1 - PagedLoader.PREFETCH) // a 5 linhas do fim: busca
        assertEquals(50, loader.items.size)
    }

    @Test
    fun cancelledPageDoesNotEndTheList() = runBlocking {
        val source = FakeSource(mutableListOf(null, ApiError.Cancelled()))
        val loader = PagedLoader<Int>({ it }) { source.fetch(it) }
        loader.reload()
        loader.loadMoreIfNeeded(loader.items.last())
        assertTrue(loader.hasMore)
        assertNull(loader.loadMoreError)
        loader.loadMoreIfNeeded(loader.items.last())
        assertEquals(50, loader.items.size)
    }

    @Test
    fun failedPageKeepsHasMoreAndRetries() = runBlocking {
        val source = FakeSource(mutableListOf(null, IOException("timeout")))
        val loader = PagedLoader<Int>({ it }) { source.fetch(it) }
        loader.reload()
        loader.loadMoreIfNeeded(loader.items.last())
        assertTrue(loader.hasMore)
        assertNotNull(loader.loadMoreError)
        assertEquals(25, loader.items.size)
        loader.loadMore() // "Tentar novamente"
        assertNull(loader.loadMoreError)
        assertEquals(50, loader.items.size)
    }
}
