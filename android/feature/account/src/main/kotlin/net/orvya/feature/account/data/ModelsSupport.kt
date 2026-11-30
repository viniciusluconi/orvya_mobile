@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.account.data

import java.net.URI
import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonElement
import net.orvya.kit.BR
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.OrvyaJson
import net.orvya.kit.nilIfBlank

// Suporte e chat de suporte no app (`backend/app/Modules/Support/Site/AppChatController`, `supportChat/chat.ts` do web),
// pesquisa global (`GET /search`) e exclusão da própria conta (`/me/account-deletion`).

/** `GET /support/chat/status`. Campos ausentes valem como desligados (`normalizeStatus`). */
@Serializable
data class SupportChatStatus(
    val enabled: Boolean = false,
    val online: Boolean = false,
    val hours: String = "",
    val assistant: Boolean = false,
    val open: Boolean = false,
    /** O último telefone do chat ou o celular do perfil, só com dígitos (E.164). */
    val phone: String? = null,
    /** A equipe da plataforma no próprio escritório só vê a prévia: não começa nem envia. */
    val preview: Boolean = false,
) {
    val hoursText: String get() = hours.trim()
    val phoneValue: String? get() = phone.nilIfBlank

    /** Linha de status do cabeçalho (`statusLine`): texto e se está online. */
    val line: Pair<String, Boolean>
        get() = when {
            !enabled -> "Atendimento por e-mail" to false
            online -> "Equipe online" to true
            assistant -> (if (hoursText.isEmpty()) "Assistente virtual online" else "Assistente virtual online · equipe em $hoursText") to true
            else -> (if (hoursText.isEmpty()) "Fora do horário" else "Fora do horário · $hoursText") to false
        }
}

/** Mensagem do chat; sem um dos campos, é descartada (como o `isMessage` do web). */
@Serializable
data class SupportChatMessage(
    val id: String,
    val seq: Int,
    /** `VISITOR`, `TEAM`, `ASSISTANT` (IA, sempre identificada) ou `SYSTEM`. */
    val author: String,
    val text: String,
    val at: Instant,
) {
    val isMine: Boolean get() = author == "VISITOR"
    val isNotice: Boolean get() = author == "SYSTEM"

    /** Quem escreveu, como a pessoa vê (`authorLabel`). */
    val authorLabel: String?
        get() = when (author) {
            "TEAM" -> "Equipe Orvya"
            "ASSISTANT" -> "Assistente virtual · IA"
            else -> null
        }
}

/** `POST /support/chat` e `GET /support/chat/messages`. */
@Serializable
data class SupportChatThread(
    val status: String? = null,
    val online: Boolean? = null,
    val typing: Boolean? = null,
    @kotlinx.serialization.SerialName("messages") val rawMessages: List<JsonElement> = emptyList(),
) {
    /** Mensagens fora do formato são descartadas, como o `isMessage` do web. */
    val messages: List<SupportChatMessage>
        get() = rawMessages.mapNotNull { runCatching { OrvyaJson.decodeFromJsonElement(SupportChatMessage.serializer(), it) }.getOrNull() }

    val closed: Boolean get() = status == "closed"
}

/** `POST /support/chat/messages`. */
@Serializable
data class SupportChatSent(val message: SupportChatMessage)

/** Regras do chat no cliente (`chat.ts`): texto, limites de envio e telefone. */
object SupportChatRules {
    const val MAX_TEXT = 1000
    const val MAX_LINKS = 3
    const val POLL_OPEN_MS = 4_000L
    const val MIN_GAP_MS = 1_500L
    const val BURST_COUNT = 20
    const val BURST_WINDOW_MS = 600_000L
    const val ASSISTANT_WAIT_MS = 45_000L
    const val SUPPORT_EMAIL = "suporte@orvya.net"
    const val PREVIEW_NOTICE = "Prévia da equipe do Orvya: a mensagem não é enviada."

    fun greeting(name: String): String =
        "Olá${if (name.isEmpty()) "" else ", $name"}! Que bom ter você por aqui. Estamos prontos para ajudar no que você precisar."

    const val PHONE_QUESTION = "Antes de começarmos, poderia nos informar o melhor telefone para contato? Assim conseguimos falar com você se a conversa for interrompida."
    const val MESSAGE_QUESTION = "Muito obrigado! Agora conte para nós: como podemos ajudar você hoje?"

    fun receivedNotice(status: SupportChatStatus?): String {
        if (status == null || status.online || status.hoursText.isEmpty()) return "Recebemos a sua mensagem! A equipe já vai responder por aqui."
        return "Recebemos a sua mensagem! A equipe atende em ${status.hoursText} e responde por aqui."
    }

    /** O apelido do perfil ou o primeiro nome. */
    fun callName(name: String, nickname: String?): String {
        val n = nickname?.trim()
        if (!n.isNullOrEmpty()) return n
        return name.trim().split(" ").firstOrNull { it.isNotEmpty() } ?: ""
    }

    /** Sem caracteres de controle (menos a quebra de linha) e sem linhas em branco demais. */
    fun cleanText(raw: String): String {
        var s = raw.replace("\r\n", "\n").replace("\r", "\n")
        s = s.filter { it == '\n' || !(it.code < 0x20 || it.code == 0x7F) }
        while (s.contains("\n\n\n")) s = s.replace("\n\n\n", "\n\n")
        return s.trim()
    }

    private val linkPattern = Regex("\\b(?:https?://|www\\.)[^\\s<>\"]+", RegexOption.IGNORE_CASE)

    fun linkCount(text: String): Int = linkPattern.findAll(text).count()

    fun textError(raw: String): String? {
        val text = cleanText(raw)
        if (text.isEmpty()) return "Escreva a mensagem."
        if (text.length > MAX_TEXT) return "Use no máximo ${BR.integer(MAX_TEXT)} caracteres."
        if (linkCount(text) > MAX_LINKS) return "Envie no máximo $MAX_LINKS links por mensagem."
        return null
    }

    /** Intervalo mínimo e no máximo 20 mensagens em 10 minutos (instantes em milissegundos). */
    fun sendGate(history: List<Long>, now: Long = System.currentTimeMillis()): String? {
        val recent = history.filter { now - it < BURST_WINDOW_MS }
        val last = recent.lastOrNull()
        if (last != null && now - last < MIN_GAP_MS) return "Aguarde um instante antes de mandar outra mensagem."
        if (recent.size >= BURST_COUNT) return "Você mandou muitas mensagens seguidas. Aguarde alguns minutos para continuar."
        return null
    }

    /** Parte do texto com os links http/https separados (o texto nunca é interpretado como marcação). */
    data class TextPart(val text: String, val url: String?)

    fun linkParts(text: String): List<TextPart> {
        val parts = mutableListOf<TextPart>()
        var last = 0
        for (m in linkPattern.findAll(text)) {
            var raw = m.value
            while (raw.isNotEmpty() && raw.last() in ".,;:!?)") raw = raw.dropLast(1)
            val start = m.range.first
            if (start < last) continue
            if (start > last) parts += TextPart(text.substring(last, start), null)
            val href = if (raw.lowercase().startsWith("www.")) "https://$raw" else raw
            val scheme = runCatching { URI(href).scheme?.lowercase() }.getOrNull()
            parts += TextPart(raw, if (scheme == "http" || scheme == "https") href else null)
            last = start + raw.length
        }
        if (last < text.length) parts += TextPart(text.substring(last), null)
        return parts
    }

    /** Junta as mensagens novas às da tela, sem repetir e na ordem do servidor. */
    fun merge(current: List<SupportChatMessage>, incoming: List<SupportChatMessage>): List<SupportChatMessage> {
        val byId = LinkedHashMap<String, SupportChatMessage>()
        current.forEach { byId[it.id] = it }
        incoming.forEach { byId[it.id] = it }
        return byId.values.sortedBy { it.seq }
    }

    /** Telefone em E.164, só com dígitos (`phoneE164`), ou `null`. */
    fun phoneE164(input: String?): String? {
        val raw = (input ?: "").trim()
        if (raw.isEmpty()) return null
        val international = raw.startsWith("+") || raw.startsWith("00")
        var digits = raw.filter { it.isDigit() }
        if (raw.startsWith("00")) digits = digits.drop(2)
        if (!international) {
            while (digits.startsWith("0")) digits = digits.drop(1)
            if (digits.length == 10 || digits.length == 11) digits = "55$digits"
        }
        if (digits.startsWith("55") && digits.length >= 12) {
            return if (Regex("^[1-9][1-9](\\d{8}|9\\d{8})$").matches(digits.drop(2))) digits else null
        }
        return if (international && Regex("^[1-9]\\d{7,14}$").matches(digits)) digits else null
    }

    fun phoneError(raw: String): String? {
        if (raw.isBlank()) return "Informe o telefone."
        return if (phoneE164(raw) == null) "Use o DDD e o número, como (45) 99999-1234, ou + e o código do país." else null
    }

    /** Telefone já conhecido: primeiro como brasileiro e, se não for, como internacional. */
    fun knownPhone(raw: String?): String? {
        val digits = (raw ?: "").filter { it.isDigit() }
        if (digits.isEmpty()) return null
        return phoneE164(digits) ?: phoneE164("+$digits")
    }

    /** Brasileiro como "(45) 99999-1234"; de outro país, "+" e os dígitos. */
    fun formatPhone(value: String?): String {
        val digits = (value ?: "").filter { it.isDigit() }
        if (digits.isEmpty()) return ""
        if (digits.startsWith("55") && (digits.length == 12 || digits.length == 13)) return BR.phone(digits.drop(2))
        return "+$digits"
    }
}

// MARK: - Pesquisa global

enum class GlobalSearchType(val raw: String, val label: String) {
    ALL("all", "Todos"),
    TASK("task", "Tarefas"),
    DEADLINE("deadline", "Prazos"),
    HEARING("hearing", "Audiências"),
    EVENT("event", "Eventos"),
    LAWSUIT("lawsuit", "Judiciais"),
    CASE("case", "Extrajudiciais"),
    APPEAL("appeal", "Recursos"),
    INCIDENT("incident", "Desdobramentos"),
    CONSULTATION("consultation", "Atendimentos"),
    CONTACT("contact", "Contatos");

    companion object {
        fun from(raw: String?): GlobalSearchType? = entries.firstOrNull { it.raw == raw }
    }
}

/** Resultado da busca: `link` é a rota da SPA (`/app/matters/{id}`, `/app/workspace?activity={id}`…). */
@Serializable
data class GlobalSearchResult(
    val id: String,
    val title: String = "",
    val type: String = "",
    val typeLabel: String = "",
    val subtitle: String? = null,
    val link: String = "",
) {
    /** O mesmo id pode aparecer em tipos diferentes (processo e instância). */
    val key: String get() = "$type:$id"
    val searchType: GlobalSearchType? get() = GlobalSearchType.from(type)
}

object GlobalSearchRules {
    private val recordPattern = Regex("^(?:ficha\\s*(?:n[º°o.]?\\s*)?)?#?\\s*(\\d{1,4})$", RegexOption.IGNORE_CASE)

    /** Número da ficha do processo ("123", "#12", "ficha nº 7"), como `parseMatterRecordNumber`. */
    fun recordNumber(value: String): Int? {
        val m = recordPattern.find(value.trim()) ?: return null
        val n = m.groupValues[1].toIntOrNull() ?: return null
        return if (n in 1..9999) n else null
    }

    /** Mínimo de 2 caracteres ou o número da ficha. */
    fun canSearch(q: String): Boolean {
        val t = q.trim()
        return t.length >= 2 || recordNumber(t) != null
    }

    /** Itens recentes (até 5, sem repetir), como `recentSearches.ts`; guardados por usuário e escritório. */
    fun remember(item: GlobalSearchResult, list: List<GlobalSearchResult>): List<GlobalSearchResult> {
        val seen = HashSet<String>()
        return (listOf(item) + list).filter { r ->
            if (!r.link.startsWith("/app/") || r.title.isBlank() || r.key in seen) return@filter false
            seen += r.key
            true
        }.take(5)
    }

    fun recentsKey(userId: String, tenantId: String?): String = "orvya.recent-items.$userId.${tenantId ?: "-"}"
}

// MARK: - Exclusão da conta

/** `GET /me/account-deletion`. */
@Serializable
data class AccountDeletionPreview(
    /** `IMMEDIATE` (sai na hora), `REQUEST` (titular: pedido ao suporte, até 15 dias) ou `BLOCKED` (precisa de providência). */
    val mode: String = "BLOCKED",
    val reasons: List<Reason> = emptyList(),
    val ownedOffices: List<Office> = emptyList(),
    val requiresPassword: Boolean = true,
) {
    @Serializable
    data class Reason(val code: String = "", val message: String = "", val tenantId: String? = null, val tenantName: String? = null)

    @Serializable
    data class Office(val id: String, val name: String = "")

    val isImmediate: Boolean get() = mode == "IMMEDIATE"
    val isBlocked: Boolean get() = mode != "IMMEDIATE" && mode != "REQUEST"
}

/** `POST /me/account-deletion`: `DELETED` ou `REQUESTED`. */
@Serializable
data class AccountDeletionResult(val status: String = "")
