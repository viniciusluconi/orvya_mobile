package net.orvya.feature.publications.data

import kotlinx.serialization.KSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.descriptors.nullable
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonNull
import net.orvya.kit.InstantSerializer
import net.orvya.kit.OrvyaJson

/**
 * Campo tolerante (o `try? c.decodeIfPresent` do iOS): um valor com tipo inesperado vira `null` em vez de quebrar a
 * decodificação da resposta inteira.
 */
internal open class LooseSerializer<T : Any>(private val inner: KSerializer<T>) : KSerializer<T?> {
    override val descriptor: SerialDescriptor = inner.descriptor.nullable

    override fun serialize(encoder: Encoder, value: T?) {
        if (value == null) encoder.encodeNull() else encoder.encodeSerializableValue(inner, value)
    }

    override fun deserialize(decoder: Decoder): T? {
        if (decoder is JsonDecoder) {
            val element = decoder.decodeJsonElement()
            if (element is JsonNull) return null
            return runCatching { OrvyaJson.decodeFromJsonElement(inner, element) }.getOrNull()
        }
        return runCatching { decoder.decodeSerializableValue(inner) }.getOrNull()
    }
}

internal object LooseString : LooseSerializer<String>(String.serializer())

internal object LooseInstant : LooseSerializer<java.time.Instant>(InstantSerializer)

internal object LooseProvenance : LooseSerializer<LawsuitSearchProvenance>(LawsuitSearchProvenance.serializer())

internal object LooseJobResult : LooseSerializer<LawsuitImportJob.Result>(LawsuitImportJob.Result.serializer())
