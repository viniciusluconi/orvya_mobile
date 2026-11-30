package net.orvya.feature.calculations.data

import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import net.orvya.kit.Page
import net.orvya.kit.stringValue

// Apoio aos modelos do grupo Cálculos: inteiros que chegam como número, decimal ou texto (o `calcInt` do iOS) e as
// páginas por deslocamento das listas de cálculos.

/** Inteiro que pode chegar como número JSON inteiro, decimal ou texto ("12", 12.0); inválido vira 0. */
internal object FlexIntSerializer : KSerializer<Int> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("CalcFlexInt", PrimitiveKind.INT)
    override fun serialize(encoder: Encoder, value: Int) = encoder.encodeInt(value)
    override fun deserialize(decoder: Decoder): Int {
        if (decoder is JsonDecoder) {
            val p = decoder.decodeJsonElement() as? JsonPrimitive ?: return 0
            if (p is JsonNull) return 0
            return p.longOrNull?.toInt() ?: p.doubleOrNull?.toInt() ?: p.contentOrNull?.toDoubleOrNull()?.toInt() ?: 0
        }
        return decoder.decodeInt()
    }
}

/** Processo vinculado (`{id, title}`). */
@Serializable
data class CalcMatterRef(val id: String, val title: String = "")

/** Pessoa vinculada (`{id, name}`). */
@Serializable
data class CalcContactRef(val id: String, val name: String = "")

/** Página por deslocamento (`{items, total, offset, limit}`), usada pelas listas de cálculos. */
@Serializable
data class CalcOffsetPage<T>(
    val items: List<T> = emptyList(),
    @Serializable(with = FlexIntSerializer::class) val total: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val offset: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val limit: Int = 0,
) {
    val hasMore: Boolean get() = offset + items.size < total
    val nextOffset: Int get() = offset + items.size

    /** Adaptada ao `PagedLoader` do core: o cursor é o próximo deslocamento. */
    val asCursorPage: Page<T> get() = Page(items, if (hasMore) nextOffset.toString() else null, total)
}

@Serializable
data class CalcCreated(val id: String = "")

@Serializable
data class CalcDocumentCreated(val documentId: String = "")

/** Lista de textos de um array JSON (ignora o que não for texto). */
internal val JsonElement?.strings: List<String>
    get() = (this as? JsonArray)?.mapNotNull { it.stringValue } ?: emptyList()

internal val JsonElement?.objectOrEmpty: Map<String, JsonElement>
    get() = (this as? JsonObject) ?: emptyMap()

/** `null` para lista vazia (o `calcNonEmpty` do iOS). */
internal fun <T> List<T>.nonEmptyOrNull(): List<T>? = ifEmpty { null }
