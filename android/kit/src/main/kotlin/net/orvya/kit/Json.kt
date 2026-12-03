package net.orvya.kit

import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerializationException
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/**
 * JSON da API do Orvya (equivalente ao `OrvyaJSON` do app iOS).
 *
 * - `ignoreUnknownKeys`: campos novos do servidor não quebram a decodificação.
 * - `explicitNulls = false`: propriedades nulas não são enviadas (como o `encodeIfPresent` do Swift). Para enviar `null`
 *   de propósito (o `Patch.null` do iOS), monte o corpo com [jsonObjectOf] e `JsonNull`.
 * - `coerceInputValues`: `null` em propriedade com valor padrão usa o padrão; enum desconhecido em propriedade com padrão
 *   também.
 */
val OrvyaJson: Json = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
    coerceInputValues = true
    isLenient = true
    encodeDefaults = true
}

/** Fuso usado pelo Orvya nas regras de prazos e agenda. */
val SaoPaulo: ZoneId = ZoneId.of("America/Sao_Paulo")

object OrvyaInstant {
    private val plainLocal = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss")
    private val isoMillis = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSSXXX")

    /** Instantes da API: ISO 8601 com ou sem milissegundos, só a data, ou "yyyy-MM-dd HH:mm:ss" (UTC do banco). */
    fun parse(s: String): Instant? {
        val t = s.trim()
        runCatching { return Instant.parse(t) }
        runCatching { return OffsetDateTime.parse(t).toInstant() }
        if (t.length == 10) parseLocalDate(t)?.let { return it.atStartOfDay(ZoneOffset.UTC).toInstant() }
        runCatching { return LocalDateTime.parse(t, plainLocal).toInstant(ZoneOffset.UTC) }
        runCatching { return LocalDateTime.parse(t).toInstant(ZoneOffset.UTC) }
        return null
    }

    /** "2026-11-28T17:00:00.000Z" (com milissegundos e o fuso UTC). */
    fun format(i: Instant): String = isoMillis.format(i.atOffset(ZoneOffset.UTC)).replace("+00:00", "Z")
}

/** Aceita "2026-11-28" e também um instante ISO ("2026-11-28T00:00:00.000Z"), usando só a data (sem recuar um dia). */
fun parseLocalDate(s: String?): LocalDate? {
    if (s == null || s.length < 10) return null
    return runCatching { LocalDate.parse(s.substring(0, 10)) }.getOrNull()
}

/** "2026-11-28". */
val LocalDate.iso: String get() = toString()

/** Hoje no fuso informado (padrão: America/Sao_Paulo). */
fun todayIn(zone: ZoneId = SaoPaulo): LocalDate = LocalDate.now(zone)

/** Serializador dos instantes da API (ISO, milissegundos numéricos ou "yyyy-MM-dd HH:mm:ss"). */
object InstantSerializer : KSerializer<Instant> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("OrvyaInstant", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: Instant) = encoder.encodeString(OrvyaInstant.format(value))
    override fun deserialize(decoder: Decoder): Instant {
        if (decoder is JsonDecoder) {
            val el = decoder.decodeJsonElement()
            val p = el as? JsonPrimitive ?: throw SerializationException("Instante inválido: $el")
            if (!p.isString) p.doubleOrNull?.let { return Instant.ofEpochMilli(it.toLong()) }
            return OrvyaInstant.parse(p.content) ?: throw SerializationException("Instante inválido: ${p.content}")
        }
        val s = decoder.decodeString()
        return OrvyaInstant.parse(s) ?: throw SerializationException("Instante inválido: $s")
    }
}

/** Serializador das datas civis (vencimento, prazo, nascimento): "YYYY-MM-DD" ou um instante ISO à meia-noite. */
object LocalDateSerializer : KSerializer<LocalDate> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("OrvyaLocalDate", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: LocalDate) = encoder.encodeString(value.iso)
    override fun deserialize(decoder: Decoder): LocalDate {
        val s = decoder.decodeString()
        return parseLocalDate(s) ?: throw SerializationException("Data inválida: $s")
    }
}

/**
 * Número que pode chegar como número ou texto ("12.5"). Use em campos numéricos que o backend às vezes devolve como string
 * (decimais do Prisma/Postgres).
 */
object FlexibleDoubleSerializer : KSerializer<Double> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("FlexibleDouble", PrimitiveKind.DOUBLE)
    override fun serialize(encoder: Encoder, value: Double) = encoder.encodeDouble(value)
    override fun deserialize(decoder: Decoder): Double {
        if (decoder is JsonDecoder) {
            val p = decoder.decodeJsonElement() as? JsonPrimitive ?: return 0.0
            return p.doubleOrNull ?: p.contentOrNull?.toDoubleOrNull() ?: 0.0
        }
        return decoder.decodeDouble()
    }
}

/** Dinheiro e decimais como texto decimal da API ("1234.5"), mesmo quando o servidor manda número. */
object DecimalStringSerializer : KSerializer<String> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("DecimalString", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: String) = encoder.encodeString(value)
    override fun deserialize(decoder: Decoder): String {
        if (decoder is JsonDecoder) {
            val p = decoder.decodeJsonElement() as? JsonPrimitive ?: return "0"
            return p.content
        }
        return decoder.decodeString()
    }
}

// MARK: - JsonElement (o `JSONValue` do iOS)

operator fun JsonElement?.get(key: String): JsonElement? = (this as? JsonObject)?.get(key)
val JsonElement?.stringValue: String? get() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
val JsonElement?.textValue: String? get() = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
val JsonElement?.boolValue: Boolean? get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull
val JsonElement?.doubleValue: Double? get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull
val JsonElement?.intValue: Int? get() = (this as? JsonPrimitive)?.let { it.longOrNull?.toInt() ?: it.doubleOrNull?.toInt() }
val JsonElement?.arrayValue: List<JsonElement>? get() = this as? JsonArray
val JsonElement?.objectValue: Map<String, JsonElement>? get() = this as? JsonObject
val JsonElement?.isNull: Boolean get() = this == null || this is JsonNull

/**
 * Converte valores Kotlin num [JsonElement]: `null` vira `JsonNull`, mapas viram objetos, listas viram arrays, e
 * [JsonElement]s passam direto. Objetos `@Serializable` devem ser convertidos antes com `OrvyaJson.encodeToJsonElement`.
 */
fun toJsonElement(value: Any?): JsonElement = when (value) {
    null -> JsonNull
    is JsonElement -> value
    is String -> JsonPrimitive(value)
    is Number -> JsonPrimitive(value)
    is Boolean -> JsonPrimitive(value)
    is Enum<*> -> JsonPrimitive(value.name)
    is LocalDate -> JsonPrimitive(value.iso)
    is Instant -> JsonPrimitive(OrvyaInstant.format(value))
    is Map<*, *> -> JsonObject(value.entries.associate { (k, v) -> k.toString() to toJsonElement(v) })
    is Iterable<*> -> JsonArray(value.map { toJsonElement(it) })
    is Array<*> -> JsonArray(value.map { toJsonElement(it) })
    else -> JsonPrimitive(value.toString())
}

/**
 * Objeto JSON para corpos de pedidos. Valores `null` são OMITIDOS (como o Swift); para mandar `null` explícito, passe
 * `JsonNull`.
 *
 * ```
 * jsonObjectOf("title" to title, "dueDate" to date?.iso, "teamId" to JsonNull)
 * ```
 */
fun jsonObjectOf(vararg pairs: Pair<String, Any?>): JsonObject =
    JsonObject(pairs.filter { it.second != null }.associate { (k, v) -> k to toJsonElement(v) })
