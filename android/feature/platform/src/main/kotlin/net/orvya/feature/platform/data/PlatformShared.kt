package net.orvya.feature.platform.data

import java.time.Instant
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerializationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.descriptors.buildClassSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.OrvyaJson

// Tipos de apoio do grupo Platform (Portal do Cliente e ODSign): respostas que repassam dados de terceiros (ODSign,
// provedor de pagamentos) ou que mudam de tipo conforme a origem (número ou texto). Porte do `PlatformShared.swift`.

/** Texto de um valor que chega ora como texto, ora como número ou booleano (o `PlatformText` do iOS). */
internal fun platformText(el: JsonElement?): String? {
    val p = el as? JsonPrimitive ?: return null
    if (p is JsonNull) return null
    if (p.isString) return p.content
    p.longOrNull?.let { return it.toString() }
    p.doubleOrNull?.let { d ->
        return if (d == Math.rint(d) && kotlin.math.abs(d) < 1e15) d.toLong().toString() else d.toString()
    }
    p.booleanOrNull?.let { return if (it) "true" else "false" }
    return ""
}

/** Número inteiro de um texto do ODSign ("3", 3, "3.0"). */
internal fun platformInt(text: String?): Int? = text?.let { it.toIntOrNull() ?: it.toDoubleOrNull()?.toInt() }

/** Instante que nunca derruba a decodificação (o `PlatformInstant` do iOS): ISO com fuso, sem o T, só a data ou milissegundos. */
internal fun platformInstant(el: JsonElement?): Instant? {
    val p = el as? JsonPrimitive ?: return null
    if (p is JsonNull) return null
    if (p.isString) return OrvyaInstant.parse(p.content)
    return p.doubleOrNull?.let { Instant.ofEpochMilli(it.toLong()) }
}

/** Texto, número ou booleano como `String` (o `PlatformText` dos campos `@Serializable`). */
internal object PlatformTextSerializer : KSerializer<String> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("PlatformText", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: String) = encoder.encodeString(value)
    override fun deserialize(decoder: Decoder): String {
        if (decoder is JsonDecoder) return platformText(decoder.decodeJsonElement()) ?: ""
        return decoder.decodeString()
    }
}

/**
 * Leitura manual e tolerante de um objeto JSON (os `init(from:)` com `platformLoose` do iOS): tipo diferente ou ausente vira
 * `null`/padrão em vez de derrubar a resposta inteira. Só leitura (as respostas não voltam ao servidor).
 */
abstract class LooseObjectSerializer<T>(private val name: String) : KSerializer<T> {
    override val descriptor: SerialDescriptor = buildClassSerialDescriptor(name)
    override fun serialize(encoder: Encoder, value: T) = throw SerializationException("$name só é lido da API")
    override fun deserialize(decoder: Decoder): T {
        val el = (decoder as? JsonDecoder)?.decodeJsonElement() ?: throw SerializationException("$name: JSON esperado")
        return read(el as? JsonObject ?: throw SerializationException("$name: objeto esperado"))
    }

    abstract fun read(o: JsonObject): T
}

/** Ajudantes da leitura tolerante. */
internal fun JsonObject.str(key: String): String? = (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull && it.isString }?.content
internal fun JsonObject.text(key: String): String? = platformText(this[key])
internal fun JsonObject.textInt(key: String): Int? = platformInt(text(key))
internal fun JsonObject.bool(key: String): Boolean? = (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull && !it.isString }?.booleanOrNull
internal fun JsonObject.instant(key: String): Instant? = platformInstant(this[key])
internal fun JsonObject.obj(key: String): JsonObject? = this[key] as? JsonObject
internal fun JsonObject.array(key: String): JsonArray? = this[key] as? JsonArray
internal inline fun <reified T> JsonObject.loose(key: String): T? {
    val el = this[key] ?: return null
    if (el is JsonNull) return null
    return runCatching { OrvyaJson.decodeFromJsonElement<T>(el) }.getOrNull()
}

/** Referência curta `{ id, name }` (contato, usuário, responsável). */
@Serializable
data class PlatformRef(val id: String, val name: String? = null)

internal fun JsonObject.ref(key: String): PlatformRef? = obj(key)?.let { o -> o.text("id")?.let { PlatformRef(it, o.str("name")) } }

/** Textos em HTML dos andamentos (portal) como texto simples (o `PlatformHTML` do iOS). */
object PlatformHTML {
    private val entities = listOf(
        "&nbsp;" to " ", "&amp;" to "&", "&lt;" to "<", "&gt;" to ">", "&quot;" to "\"", "&#39;" to "'", "&apos;" to "'",
        "&ordm;" to "º", "&ordf;" to "ª", "&sect;" to "§", "&ndash;" to "–", "&mdash;" to "—",
    )

    fun plainText(html: String): String {
        var s = html
        for (tag in listOf("<br>", "<br/>", "<br />", "</p>", "</div>", "</li>", "</h1>", "</h2>", "</h3>", "</tr>")) {
            s = s.replace(tag, "\n", ignoreCase = true)
        }
        s = s.replace("<li>", "• ", ignoreCase = true)
        s = s.replace(Regex("<[^>]+>"), "")
        for ((k, v) in entities) s = s.replace(k, v)
        s = s.replace(Regex("\n{3,}"), "\n\n")
        return s.trim()
    }
}
