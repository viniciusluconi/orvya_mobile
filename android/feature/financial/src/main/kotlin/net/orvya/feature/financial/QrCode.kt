package net.orvya.feature.financial

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * Gerador de QR Code (modo byte, correção M), feito no aparelho como o `CIQRCodeGenerator` do iOS: o app não tem biblioteca
 * de QR Code, então o algoritmo da norma ISO/IEC 18004 está aqui (seleção de versão, Reed-Solomon, intercalação dos blocos
 * e escolha da máscara pela penalidade).
 */
internal class QrMatrix private constructor(val size: Int, private val modules: Array<BooleanArray>) {
    operator fun get(x: Int, y: Int): Boolean = modules[y][x]

    companion object {
        private val ECC_PER_BLOCK_M = intArrayOf(
            -1, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26,
            26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28,
        )
        private val BLOCKS_M = intArrayOf(
            -1, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16,
            17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49,
        )
        private const val FORMAT_BITS_M = 0

        /** Codifica o texto (UTF-8); `null` quando não cabe na versão 40. */
        fun encode(text: String): QrMatrix? {
            val bytes = text.toByteArray(Charsets.UTF_8)
            var version = 1
            while (true) {
                val ccBits = if (version <= 9) 8 else 16
                val used = 4 + ccBits + bytes.size * 8
                if (used <= dataCodewords(version) * 8) break
                version++
                if (version > 40) return null
            }
            return Builder(version, bytes).build()
        }

        private fun rawDataModules(ver: Int): Int {
            var result = (16 * ver + 128) * ver + 64
            if (ver >= 2) {
                val numAlign = ver / 7 + 2
                result -= (25 * numAlign - 10) * numAlign - 55
                if (ver >= 7) result -= 36
            }
            return result
        }

        private fun dataCodewords(ver: Int): Int = rawDataModules(ver) / 8 - ECC_PER_BLOCK_M[ver] * BLOCKS_M[ver]

        private fun gfMultiply(x: Int, y: Int): Int {
            var z = 0
            for (i in 7 downTo 0) {
                z = (z shl 1) xor ((z ushr 7) * 0x11D)
                z = z xor (((y ushr i) and 1) * x)
            }
            return z and 0xFF
        }

        private fun rsDivisor(degree: Int): IntArray {
            val result = IntArray(degree)
            result[degree - 1] = 1
            var root = 1
            for (i in 0 until degree) {
                for (j in result.indices) {
                    result[j] = gfMultiply(result[j], root)
                    if (j + 1 < result.size) result[j] = result[j] xor result[j + 1]
                }
                root = gfMultiply(root, 0x02)
            }
            return result
        }

        private fun rsRemainder(data: IntArray, divisor: IntArray): IntArray {
            val result = IntArray(divisor.size)
            for (b in data) {
                val factor = (b xor result[0]) and 0xFF
                System.arraycopy(result, 1, result, 0, result.size - 1)
                result[result.size - 1] = 0
                for (i in result.indices) result[i] = result[i] xor gfMultiply(divisor[i], factor)
            }
            return result
        }
    }

    private class Builder(val version: Int, val bytes: ByteArray) {
        val size = version * 4 + 17
        val modules = Array(size) { BooleanArray(size) }
        val isFunction = Array(size) { BooleanArray(size) }

        fun build(): QrMatrix {
            drawFunctionPatterns()
            drawCodewords(addEccAndInterleave(dataCodewordsOf()))
            var best = 0
            var minPenalty = Int.MAX_VALUE
            for (mask in 0 until 8) {
                applyMask(mask)
                drawFormatBits(mask)
                val p = penalty()
                if (p < minPenalty) {
                    minPenalty = p
                    best = mask
                }
                applyMask(mask)
            }
            applyMask(best)
            drawFormatBits(best)
            return QrMatrix(size, modules)
        }

        private fun dataCodewordsOf(): IntArray {
            val bits = ArrayList<Boolean>()
            fun append(value: Int, len: Int) {
                for (i in len - 1 downTo 0) bits += ((value ushr i) and 1) != 0
            }
            append(0x4, 4)
            append(bytes.size, if (version <= 9) 8 else 16)
            for (b in bytes) append(b.toInt() and 0xFF, 8)
            val capacity = dataCodewords(version) * 8
            append(0, minOf(4, capacity - bits.size))
            append(0, (8 - bits.size % 8) % 8)
            var pad = 0xEC
            while (bits.size < capacity) {
                append(pad, 8)
                pad = if (pad == 0xEC) 0x11 else 0xEC
            }
            val out = IntArray(bits.size / 8)
            for (i in bits.indices) if (bits[i]) out[i ushr 3] = out[i ushr 3] or (1 shl (7 - (i and 7)))
            return out
        }

        private fun addEccAndInterleave(data: IntArray): IntArray {
            val numBlocks = BLOCKS_M[version]
            val blockEccLen = ECC_PER_BLOCK_M[version]
            val rawCodewords = rawDataModules(version) / 8
            val numShortBlocks = numBlocks - rawCodewords % numBlocks
            val shortBlockLen = rawCodewords / numBlocks
            val divisor = rsDivisor(blockEccLen)
            val blocks = ArrayList<IntArray>()
            var k = 0
            for (i in 0 until numBlocks) {
                val datLen = shortBlockLen - blockEccLen + (if (i < numShortBlocks) 0 else 1)
                val dat = data.copyOfRange(k, k + datLen)
                k += datLen
                val block = dat.copyOf(shortBlockLen + 1)
                val ecc = rsRemainder(dat, divisor)
                System.arraycopy(ecc, 0, block, block.size - blockEccLen, ecc.size)
                blocks += block
            }
            val result = ArrayList<Int>(rawCodewords)
            for (i in blocks[0].indices) {
                for (j in blocks.indices) {
                    if (i != shortBlockLen - blockEccLen || j >= numShortBlocks) result += blocks[j][i]
                }
            }
            return result.toIntArray()
        }

        private fun setFunction(x: Int, y: Int, dark: Boolean) {
            modules[y][x] = dark
            isFunction[y][x] = true
        }

        private fun drawFunctionPatterns() {
            for (i in 0 until size) {
                setFunction(6, i, i % 2 == 0)
                setFunction(i, 6, i % 2 == 0)
            }
            drawFinder(3, 3)
            drawFinder(size - 4, 3)
            drawFinder(3, size - 4)
            val pos = alignmentPositions()
            val n = pos.size
            for (i in 0 until n) {
                for (j in 0 until n) {
                    if ((i == 0 && j == 0) || (i == 0 && j == n - 1) || (i == n - 1 && j == 0)) continue
                    drawAlignment(pos[i], pos[j])
                }
            }
            drawFormatBits(0)
            drawVersion()
        }

        private fun drawFinder(x: Int, y: Int) {
            for (dy in -4..4) for (dx in -4..4) {
                val dist = maxOf(kotlin.math.abs(dx), kotlin.math.abs(dy))
                val xx = x + dx
                val yy = y + dy
                if (xx in 0 until size && yy in 0 until size) setFunction(xx, yy, dist != 2 && dist != 4)
            }
        }

        private fun drawAlignment(x: Int, y: Int) {
            for (dy in -2..2) for (dx in -2..2) setFunction(x + dx, y + dy, maxOf(kotlin.math.abs(dx), kotlin.math.abs(dy)) != 1)
        }

        private fun alignmentPositions(): IntArray {
            if (version == 1) return IntArray(0)
            val numAlign = version / 7 + 2
            val step = (version * 8 + numAlign * 3 + 5) / (numAlign * 4 - 4) * 2
            val result = IntArray(numAlign)
            result[0] = 6
            var pos = size - 7
            for (i in numAlign - 1 downTo 1) {
                result[i] = pos
                pos -= step
            }
            return result
        }

        private fun bit(x: Int, i: Int) = ((x ushr i) and 1) != 0

        private fun drawFormatBits(mask: Int) {
            val data = (FORMAT_BITS_M shl 3) or mask
            var rem = data
            repeat(10) { rem = (rem shl 1) xor ((rem ushr 9) * 0x537) }
            val bits = ((data shl 10) or rem) xor 0x5412
            for (i in 0..5) setFunction(8, i, bit(bits, i))
            setFunction(8, 7, bit(bits, 6))
            setFunction(8, 8, bit(bits, 7))
            setFunction(7, 8, bit(bits, 8))
            for (i in 9 until 15) setFunction(14 - i, 8, bit(bits, i))
            for (i in 0 until 8) setFunction(size - 1 - i, 8, bit(bits, i))
            for (i in 8 until 15) setFunction(8, size - 15 + i, bit(bits, i))
            setFunction(8, size - 8, true)
        }

        private fun drawVersion() {
            if (version < 7) return
            var rem = version
            repeat(12) { rem = (rem shl 1) xor ((rem ushr 11) * 0x1F25) }
            val bits = (version shl 12) or rem
            for (i in 0 until 18) {
                val b = bit(bits, i)
                val a = size - 11 + i % 3
                val c = i / 3
                setFunction(a, c, b)
                setFunction(c, a, b)
            }
        }

        private fun drawCodewords(data: IntArray) {
            var i = 0
            var right = size - 1
            while (right >= 1) {
                if (right == 6) right = 5
                for (vert in 0 until size) {
                    for (j in 0..1) {
                        val x = right - j
                        val upward = ((right + 1) and 2) == 0
                        val y = if (upward) size - 1 - vert else vert
                        if (!isFunction[y][x] && i < data.size * 8) {
                            modules[y][x] = bit(data[i ushr 3], 7 - (i and 7))
                            i++
                        }
                    }
                }
                right -= 2
            }
        }

        private fun applyMask(mask: Int) {
            for (y in 0 until size) for (x in 0 until size) {
                val invert = when (mask) {
                    0 -> (x + y) % 2 == 0
                    1 -> y % 2 == 0
                    2 -> x % 3 == 0
                    3 -> (x + y) % 3 == 0
                    4 -> (x / 3 + y / 2) % 2 == 0
                    5 -> x * y % 2 + x * y % 3 == 0
                    6 -> (x * y % 2 + x * y % 3) % 2 == 0
                    else -> ((x + y) % 2 + x * y % 3) % 2 == 0
                }
                if (invert && !isFunction[y][x]) modules[y][x] = !modules[y][x]
            }
        }

        private fun penalty(): Int {
            var result = 0
            for (pass in 0..1) {
                for (a in 0 until size) {
                    var runColor = false
                    var run = 0
                    val history = IntArray(7)
                    for (b in 0 until size) {
                        val color = if (pass == 0) modules[a][b] else modules[b][a]
                        if (color == runColor) {
                            run++
                            if (run == 5) result += 3 else if (run > 5) result++
                        } else {
                            addHistory(run, history)
                            if (!runColor) result += countPatterns(history) * 40
                            runColor = color
                            run = 1
                        }
                    }
                    var len = run
                    if (runColor) {
                        addHistory(len, history)
                        len = 0
                    }
                    len += size
                    addHistory(len, history)
                    result += countPatterns(history) * 40
                }
            }
            for (y in 0 until size - 1) for (x in 0 until size - 1) {
                val c = modules[y][x]
                if (c == modules[y][x + 1] && c == modules[y + 1][x] && c == modules[y + 1][x + 1]) result += 3
            }
            var dark = 0
            for (row in modules) for (m in row) if (m) dark++
            val total = size * size
            val k = (kotlin.math.abs(dark * 20 - total * 10) + total - 1) / total - 1
            return result + k * 10
        }

        private fun addHistory(length: Int, history: IntArray) {
            var len = length
            if (history[0] == 0) len += size
            System.arraycopy(history, 0, history, 1, history.size - 1)
            history[0] = len
        }

        private fun countPatterns(h: IntArray): Int {
            val n = h[1]
            val core = n > 0 && h[2] == n && h[3] == n * 3 && h[4] == n && h[5] == n
            return (if (core && h[0] >= n * 4 && h[6] >= n) 1 else 0) + (if (core && h[6] >= n * 4 && h[0] >= n) 1 else 0)
        }
    }
}

/** QR Code gerado no aparelho (Pix copia e cola ou link de pagamento), em fundo branco com cantos arredondados. */
@Composable
internal fun FinQRCode(payload: String, size: Dp = 220.dp, modifier: Modifier = Modifier) {
    val matrix = remember(payload) { QrMatrix.encode(payload) } ?: return
    Box(
        modifier.background(Color.White, RoundedCornerShape(12.dp)).padding(12.dp)
            .semantics { contentDescription = "QR Code para pagamento" },
    ) {
        Canvas(Modifier.size(size)) {
            // Zona de silêncio de 2 módulos dentro do fundo branco.
            val cells = matrix.size + 4
            val cell = this.size.minDimension / cells
            for (y in 0 until matrix.size) for (x in 0 until matrix.size) {
                if (matrix[x, y]) {
                    drawRect(Color.Black, topLeft = Offset((x + 2) * cell, (y + 2) * cell), size = Size(cell + 0.5f, cell + 0.5f))
                }
            }
        }
    }
}
