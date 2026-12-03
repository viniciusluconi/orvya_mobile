package net.orvya.feature.contacts.data

import java.math.BigDecimal
import java.math.RoundingMode
import kotlinx.serialization.KSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.nullable
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import net.orvya.kit.OrvyaJson

/*
 * Decodificação tolerante dos modelos de contatos, documentos e atendimentos (o `cgLenient`, `cgInt`, `cgBool` e
 * `cgDecimal` do iOS): um campo em formato inesperado não derruba o registro inteiro.
 */

/** Valor opcional que vira `null` quando chega em outro formato (o `cgLenient` do iOS). */
internal abstract class TolerantSerializer<T : Any>(private val inner: KSerializer<T>) : KSerializer<T?> {
    override val descriptor: SerialDescriptor = inner.nullable.descriptor

    override fun deserialize(decoder: Decoder): T? {
        val json = decoder as? JsonDecoder ?: return inner.deserialize(decoder)
        val el = json.decodeJsonElement()
        if (el is JsonNull) return null
        return runCatching { OrvyaJson.decodeFromJsonElement(inner, el) }.getOrNull()
    }

    override fun serialize(encoder: Encoder, value: T?) {
        if (value == null) encoder.encodeNull() else inner.serialize(encoder, value)
    }
}

/** Inteiro que pode vir como número ou texto (BigInt do Postgres), o `cgInt` do iOS. */
internal object FlexIntSerializer : KSerializer<Int?> {
    override val descriptor: SerialDescriptor = Int.serializer().nullable.descriptor

    override fun deserialize(decoder: Decoder): Int? {
        val json = decoder as? JsonDecoder ?: return decoder.decodeInt()
        val p = json.decodeJsonElement() as? JsonPrimitive ?: return null
        if (p is JsonNull) return null
        return p.longOrNull?.toInt() ?: p.doubleOrNull?.toInt() ?: p.content.trim().toIntOrNull()
    }

    override fun serialize(encoder: Encoder, value: Int?) {
        if (value == null) encoder.encodeNull() else encoder.encodeInt(value)
    }
}

/** Booleano que pode vir como `true`/`false`, 0/1 ou texto (o `cgBool` do iOS); ausente ou inválido vale `false`. */
internal object FlexBoolSerializer : KSerializer<Boolean> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("ContactsFlexBool", PrimitiveKind.BOOLEAN)

    override fun deserialize(decoder: Decoder): Boolean {
        val json = decoder as? JsonDecoder ?: return decoder.decodeBoolean()
        val p = json.decodeJsonElement() as? JsonPrimitive ?: return false
        if (p is JsonNull) return false
        p.booleanOrNull?.let { return it }
        p.longOrNull?.let { return it != 0L }
        return p.content.equals("true", ignoreCase = true)
    }

    override fun serialize(encoder: Encoder, value: Boolean) = encoder.encodeBoolean(value)
}

/** Booleano tolerante que, ausente/nulo/inválido, vale `true` (`isActive` das notificações). */
internal object FlexBoolTrueSerializer : KSerializer<Boolean> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("ContactsFlexBoolTrue", PrimitiveKind.BOOLEAN)

    override fun deserialize(decoder: Decoder): Boolean {
        val json = decoder as? JsonDecoder ?: return decoder.decodeBoolean()
        val p = json.decodeJsonElement() as? JsonPrimitive ?: return true
        if (p is JsonNull) return true
        p.booleanOrNull?.let { return it }
        p.longOrNull?.let { return it != 0L }
        return !p.content.equals("false", ignoreCase = true)
    }

    override fun serialize(encoder: Encoder, value: Boolean) = encoder.encodeBoolean(value)
}

/**
 * Valor decimal da API: texto ("123.45") ou número, devolvido sempre como texto decimal (o `cgDecimal` do iOS: um
 * número vira texto com duas casas, `120.5` → `"120.50"`).
 */
internal object FlexDecimalSerializer : KSerializer<String?> {
    override val descriptor: SerialDescriptor = String.serializer().nullable.descriptor

    override fun deserialize(decoder: Decoder): String? {
        val json = decoder as? JsonDecoder ?: return decoder.decodeString()
        val p = json.decodeJsonElement() as? JsonPrimitive ?: return null
        if (p is JsonNull) return null
        if (p.isString) return p.content
        val d = p.content.toBigDecimalOrNull() ?: return null
        return decimalString(d)
    }

    override fun serialize(encoder: Encoder, value: String?) {
        if (value == null) encoder.encodeNull() else encoder.encodeString(value)
    }

    fun decimalString(d: BigDecimal): String = d.setScale(2, RoundingMode.HALF_UP).toPlainString()
}

/** Documentos do contato: `{}` ou `[]` (lista vazia do PHP) quando o contato não tem documentos. */
internal object ContactDocumentsSerializer : KSerializer<ContactDocuments> {
    private val inner = ContactDocuments.serializer()
    override val descriptor: SerialDescriptor = inner.descriptor

    override fun deserialize(decoder: Decoder): ContactDocuments {
        val json = decoder as? JsonDecoder ?: return inner.deserialize(decoder)
        val el = json.decodeJsonElement() as? JsonObject ?: return ContactDocuments()
        return runCatching { OrvyaJson.decodeFromJsonElement(inner, el) }.getOrDefault(ContactDocuments())
    }

    override fun serialize(encoder: Encoder, value: ContactDocuments) = inner.serialize(encoder, value)
}

internal object TolerantRG : TolerantSerializer<ContactDocuments.RG>(ContactDocuments.RG.serializer())
internal object TolerantCTPS : TolerantSerializer<ContactDocuments.CTPS>(ContactDocuments.CTPS.serializer())
internal object TolerantVoter : TolerantSerializer<ContactDocuments.Voter>(ContactDocuments.Voter.serializer())
internal object TolerantCNH : TolerantSerializer<ContactDocuments.CNH>(ContactDocuments.CNH.serializer())
internal object TolerantPassport : TolerantSerializer<ContactDocuments.Passport>(ContactDocuments.Passport.serializer())
internal object TolerantReservist : TolerantSerializer<ContactDocuments.Reservist>(ContactDocuments.Reservist.serializer())
internal object TolerantBank : TolerantSerializer<ContactBankAccount>(ContactBankAccount.serializer())
internal object TolerantMoved : TolerantSerializer<Map<String, Int>>(
    MapSerializer(String.serializer(), Int.serializer()),
)
