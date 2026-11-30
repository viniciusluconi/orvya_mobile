@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.account.data

import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.boolValue
import net.orvya.kit.get
import net.orvya.kit.stringValue

// Meu perfil (`backend/app/Modules/Me`, `/auth/*` e `/me/whatsapp`): identificação, notificações, fuso, segurança e privacidade.

/** `GET/PUT /me/profile`. */
@Serializable
data class MyProfile(
    val id: String,
    val name: String = "",
    val nickname: String? = null,
    val email: String = "",
    val hasPhoto: Boolean = false,
)

/** `GET/PUT /me/preferences` (o servidor mescla as preferências enviadas com as gravadas). */
@Serializable
data class AccountPreferences(
    val userId: String? = null,
    val timezone: String? = null,
    val notificationPrefs: JsonElement? = null,
    val widgetsConfig: Map<String, Boolean>? = null,
    /** Ausente em impersonação (o token do feed é credencial permanente). */
    val icalToken: String? = null,
)

/** `GET/PUT /me/privacy`. */
@Serializable
data class PrivacySettings(val adMeasurementOptOut: Boolean = false, val since: Instant? = null)

/** `GET/PUT /me/whatsapp`: avisos pelo WhatsApp oficial do Orvya. */
@Serializable
data class WhatsAppConsent(
    val available: Boolean = false,
    val phone: String? = null,
    val hasPhone: Boolean = false,
    /** `null`: ainda sem decisão. */
    val account: Boolean? = null,
    val marketing: Boolean? = null,
    val texts: Map<String, Text>? = null,
) {
    @Serializable
    data class Text(val label: String = "", val text: String = "")

    val accountText: Text? get() = texts?.get("account")
    val marketingText: Text? get() = texts?.get("marketing")
}

/** `GET /public/settings`: só o que o app usa aqui (login com Google e os vídeos do Suporte). */
@Serializable
data class AccountPublicSettings(
    val signupEnabled: Boolean? = null,
    val googleLoginEnabled: Boolean? = null,
    val support: Support? = null,
) {
    @Serializable
    data class Support(val videos: List<Video>? = null)

    @Serializable
    data class Video(val title: String = "", val url: String = "", val thumbnail: String? = null)

    val videos: List<Video> get() = (support?.videos ?: emptyList()).filter { it.url.isNotEmpty() }
}

/** Fusos do seletor (`TIMEZONE_OPTIONS` de `App\Core\Shared\Schemas\Office`). */
object TimeZoneOptions {
    val all: List<Pair<String, String>> = listOf(
        "America/Sao_Paulo" to "São Paulo, Sul e Sudeste do Brasil (BA, GO, DF, MG, ES)",
        "America/Fortaleza" to "Fortaleza, Nordeste do Brasil (MA, PI, CE, RN, PB)",
        "America/Recife" to "Recife (PE)",
        "America/Maceio" to "Maceió (AL, SE)",
        "America/Belem" to "Belém (PA, AP)",
        "America/Araguaina" to "Araguaína (TO)",
        "America/Cuiaba" to "Cuiabá (MT)",
        "America/Campo_Grande" to "Campo Grande (MS)",
        "America/Manaus" to "Manaus (AM)",
        "America/Porto_Velho" to "Porto Velho (RO)",
        "America/Boa_Vista" to "Boa Vista (RR)",
        "America/Rio_Branco" to "Rio Branco (AC)",
        "America/Noronha" to "Fernando de Noronha",
    )

    /** Opções do seletor, incluindo o fuso gravado quando ele não está na lista (como o web). */
    fun options(current: String?): List<Pair<String, String>> {
        if (current.isNullOrEmpty() || all.any { it.first == current }) return all
        return all + (current to current)
    }

    /** Rótulo curto (o trecho antes da vírgula) do fuso gravado. */
    fun shortLabel(tz: String?): String {
        val value = tz ?: "America/Sao_Paulo"
        return all.firstOrNull { it.first == value }?.second?.substringBefore(",") ?: value
    }
}

/** Regras de campos do perfil, iguais ao pacote compartilhado (`mobilePhoneSchema`, `changePasswordSchema`, `profileSchema`). */
object ProfileRules {
    /** DDDs em uso no Brasil seguidos do nono dígito (`MOBILE_PHONE_PATTERN`). */
    private val mobilePattern = Regex("^(1[1-9]|2[12478]|3[1-578]|4[1-9]|5[1345]|6[1-9]|7[134579]|8[1-9]|9[1-9])9\\d{8}$")

    /** Dígitos digitados ou colados, sem o DDI +55 nem o zero de operadora. */
    fun mobileDigits(value: String): String {
        var d = value.filter { it.isDigit() }
        while (d.startsWith("0")) d = d.drop(1)
        if (d.length > 11 && d.startsWith("55")) d = d.drop(2)
        return d
    }

    /** Celular válido (11 dígitos) ou a mensagem de erro do web. */
    fun validateMobile(value: String): Result<String> {
        if (value.isBlank()) return Result.failure(ValidationMessage("Informe seu celular."))
        val d = mobileDigits(value)
        if (!mobilePattern.matches(d)) return Result.failure(ValidationMessage("Informe um celular válido com DDD, como (45) 99999-9999."))
        return Result.success(d)
    }

    /** Erros por campo da troca de senha (`currentPassword`, `newPassword`, `confirm`). */
    fun passwordErrors(current: String, new: String, confirm: String): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        if (current.isEmpty()) out["currentPassword"] = "Informe a senha atual"
        if (new.length < 6) out["newPassword"] = "A senha deve ter pelo menos 6 caracteres."
        if (new != confirm) out["confirm"] = "As senhas não conferem."
        return out
    }

    /** Erros do nome e do apelido (`name` 2–120, `nickname` até 60). */
    fun profileErrors(name: String, nickname: String): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        val n = name.trim()
        if (n.length < 2) out["name"] = "Informe seu nome." else if (n.length > 120) out["name"] = "Máximo de 120 caracteres"
        if (nickname.trim().length > 60) out["nickname"] = "Máximo de 60 caracteres"
        return out
    }

    /** Descrição curta do aparelho a partir do User-Agent (`describeUserAgent` do web, mais os apps do Orvya). */
    fun describeUserAgent(ua: String?): String {
        if (ua.isNullOrEmpty()) return "Navegador desconhecido"
        if (ua.startsWith("Orvya-iOS")) return "App do Orvya no iPhone"
        if (ua.startsWith("Orvya-Android")) return "App do Orvya no Android"
        fun has(p: String) = Regex(p).containsMatchIn(ua)
        val browser = when {
            has("Edg/") -> "Edge"
            has("OPR/") -> "Opera"
            has("Firefox/") -> "Firefox"
            has("Chrome/") -> "Chrome"
            has("Safari/") -> "Safari"
            Regex("node|axios|curl|supertest", RegexOption.IGNORE_CASE).containsMatchIn(ua) -> "Cliente de API"
            else -> "Navegador"
        }
        val os = when {
            has("Windows") -> "Windows"
            has("Android") -> "Android"
            has("iPhone|iPad") -> "iOS"
            has("Mac OS X") -> "macOS"
            has("Linux") -> "Linux"
            else -> null
        }
        return os?.let { "$browser em $it" } ?: browser
    }
}

class ValidationMessage(override val message: String) : Exception(message)

// MARK: - Notificações

/**
 * Preferências de notificação como o web lê e grava (Meu perfil › Notificações): rádio de canal, coluna Celular (push) e os
 * e-mails diários. Funções puras sobre o JSON de `notificationPrefs`.
 */
class NotificationPreferences(value: JsonElement?) {
    sealed class Kind {
        /** E-mail + área de notificações, só a área, ou (com `withNone`) nenhum. */
        data class Channel(val keys: List<String>, val withNone: Boolean) : Kind()
        /** Receber ou não na área de notificações. */
        data class Toggle(val key: String, val onLabel: String) : Kind()
        /** E-mail diário: todos os dias, dias úteis ou nunca. */
        data class Daily(val key: String) : Kind()
    }

    data class Option(val value: String, val label: String)

    data class Row(val id: String, val label: String, val hint: String?, val kind: Kind) {
        val options: List<Option>
            get() = when (kind) {
                is Kind.Channel -> if (kind.withNone) listOf(both, alerts, noneOption) else listOf(both, alerts)
                is Kind.Toggle -> listOf(Option("ON", kind.onLabel), Option("OFF", "Não receber"))
                is Kind.Daily -> listOf(
                    Option("EVERY_DAY", "Receber por email todos os dias"),
                    Option("BUSINESS_DAYS", "Receber por email apenas em dias úteis"),
                    Option("NONE", "Não receber"),
                )
            }

        /** Chaves do push no celular (coluna Celular). Os e-mails diários não vão ao celular. */
        val pushKeys: List<String>?
            get() = when (kind) {
                is Kind.Channel -> kind.keys
                is Kind.Toggle -> listOf(kind.key)
                is Kind.Daily -> null
            }
    }

    var raw: Map<String, JsonElement> = (value as? JsonObject)?.toMap() ?: emptyMap()
        private set

    val json: JsonElement get() = JsonObject(raw)

    private fun section(name: String): Map<String, JsonElement> = (raw[name] as? JsonObject) ?: emptyMap()

    private fun emailEnabled(key: String): Boolean {
        val v = section("email")[key].boolValue
        return if (key in emailOptIn) v == true else v != false
    }

    private fun inAppOff(key: String): Boolean = section("inApp")[key].boolValue == false

    /** Valor do rádio da linha. */
    fun value(row: Row): String = when (val k = row.kind) {
        is Kind.Channel -> when {
            k.keys.all { emailEnabled(it) } -> "EMAIL_AND_ALERTS"
            k.withNone && k.keys.all { inAppOff(it) } -> "NONE"
            else -> "ALERTS_ONLY"
        }
        is Kind.Toggle -> if (inAppOff(k.key)) "OFF" else "ON"
        is Kind.Daily -> raw[k.key].stringValue ?: "BUSINESS_DAYS"
    }

    fun set(value: String, row: Row) {
        when (val k = row.kind) {
            is Kind.Channel -> merge(
                mapOf(
                    "email" to JsonObject(k.keys.associateWith { JsonPrimitive(value == "EMAIL_AND_ALERTS") }),
                    "inApp" to JsonObject(k.keys.associateWith { JsonPrimitive(value != "NONE") }),
                ),
            )
            is Kind.Toggle -> merge(mapOf("inApp" to JsonObject(mapOf(k.key to JsonPrimitive(value == "ON")))))
            is Kind.Daily -> raw = raw + (k.key to JsonPrimitive(value))
        }
    }

    /** Push indisponível: o aviso não é gravado na área de notificações. */
    fun pushDisabled(row: Row): Boolean {
        val keys = row.pushKeys ?: return true
        return keys.all { inAppOff(it) }
    }

    fun pushOn(row: Row): Boolean {
        val keys = row.pushKeys ?: return false
        if (pushDisabled(row)) return false
        return keys.all { section("push")[it].boolValue != false }
    }

    fun setPush(on: Boolean, row: Row) {
        val keys = row.pushKeys ?: return
        merge(mapOf("push" to JsonObject(keys.associateWith { JsonPrimitive(on) })))
    }

    val movementsInvolved: Boolean get() = raw["movementsScope"]["involved"].boolValue == true
    val movementsAllPublic: Boolean get() = raw["movementsScope"]["allPublic"].boolValue == true

    fun setMovementsScope(involved: Boolean? = null, allPublic: Boolean? = null) {
        val scope = LinkedHashMap<String, JsonElement>()
        if (involved != null) scope["involved"] = JsonPrimitive(involved)
        if (allPublic != null) scope["allPublic"] = JsonPrimitive(allPublic)
        merge(mapOf("movementsScope" to JsonObject(scope)))
    }

    /** Mescla profunda de objetos, como o `deepMerge` do web. */
    fun merge(patch: Map<String, JsonElement>) {
        raw = deepMerge(raw, patch)
    }

    fun copy(): NotificationPreferences = NotificationPreferences(json)

    override fun equals(other: Any?): Boolean = other is NotificationPreferences && other.raw == raw
    override fun hashCode(): Int = raw.hashCode()

    companion object {
        internal val both = Option("EMAIL_AND_ALERTS", "Receber por email e na área de notificações")
        internal val alerts = Option("ALERTS_ONLY", "Receber apenas na área de notificações")
        internal val noneOption = Option("NONE", "Não receber nem por email nem na área de notificações")
        private const val RECEIVE = "Receber na área de notificações"

        /** E-mails que só saem com opção explícita (`EMAIL_OPT_IN_KEYS`). */
        private val emailOptIn = setOf("movements", "overdueTasks")

        /** As linhas do web, na mesma ordem. `odsign` só aparece com o módulo ligado. */
        fun rows(odsign: Boolean): List<Row> {
            val rows = listOf(
                Row("movements", "Andamentos", "Novos andamentos dos processos monitorados.", Kind.Channel(listOf("movements"), false)),
                Row("events", "Eventos da agenda", "Eventos, audiências e prazos dos quais você participa.", Kind.Channel(listOf("events", "hearings", "deadlines"), false)),
                Row("publications", "Publicações", null, Kind.Channel(listOf("publications"), true)),
                Row("financial", "Financeiro", "Faturas vencidas e honorários de êxito a cobrar quando o processo é encerrado.", Kind.Toggle("financial", RECEIVE)),
                Row("billPaid", "Pagamentos de boletos", null, Kind.Toggle("billPaid", "Receber notificações quando boletos emitidos forem pagos")),
                Row("odsign", "Assinaturas eletrônicas (ODSign)", "Envelopes concluídos, recusados, anulados ou expirados, de todo o escritório.", Kind.Toggle("odsign", RECEIVE)),
                Row("dailyDigest", "Compromissos do dia (agenda)", "Resumo diário, às 7h, dos compromissos em aberto do dia.", Kind.Daily("dailyDigest")),
                Row("dailyReport", "Relatório do dia (agenda)", "Resumo diário, às 19h, das atividades do dia cumpridas, não cumpridas e pendentes.", Kind.Daily("dailyReport")),
                Row("overdueTasks", "Tarefas atrasadas", "Resumo diário, às 7h, das atividades em aberto que já venceram.", Kind.Channel(listOf("overdueTasks"), false)),
                Row("tasks", "Tarefas delegadas", "Quando alguém delegar uma tarefa para você.", Kind.Channel(listOf("tasks"), false)),
                Row("comments", "Comentários nas atividades", "Comentários nas atividades em que você participa e menções a você.", Kind.Toggle("comments", RECEIVE)),
            )
            return if (odsign) rows else rows.filter { it.id != "odsign" }
        }

        fun deepMerge(a: Map<String, JsonElement>, b: Map<String, JsonElement>): Map<String, JsonElement> {
            val out = LinkedHashMap(a)
            for ((k, v) in b) {
                val ao = a[k]
                out[k] = if (v is JsonObject && ao is JsonObject) JsonObject(deepMerge(ao, v)) else v
            }
            return out
        }
    }
}
