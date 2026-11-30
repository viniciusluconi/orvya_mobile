@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.platform.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonObject
import net.orvya.kit.DecimalStringSerializer
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.nilIfBlank
import net.orvya.kit.parseLocalDate

// Portal do Cliente (`backend/app/Modules/Portal`): sessão `kind=PORTAL`, tudo recortado pelo contato da sessão.

object PortalLabels {
    fun matterType(type: String): String = when (type) {
        "LAWSUIT" -> "Judicial"
        "CASE" -> "Extrajudicial"
        else -> type
    }

    fun matterStatus(status: String): String = when (status) {
        "ACTIVE" -> "Ativo"
        "CLOSED" -> "Encerrado"
        else -> status
    }

    /** `BILL_STATUS_LABEL` do pacote shared. */
    fun billStatus(status: String): String = when (status) {
        "OPEN" -> "Em aberto"
        "OVERDUE" -> "Vencida"
        "PAID" -> "Paga"
        "CANCELED" -> "Cancelada"
        else -> status
    }

    /** `MODALITY_LABEL`. */
    fun modality(value: String?): String? = when (value) {
        "PRESENCIAL" -> "Presencial"
        "VIRTUAL" -> "Virtual"
        "HIBRIDO" -> "Híbrido"
        "NAO_SE_APLICA" -> "Não se aplica"
        null -> null
        else -> value
    }

    /** `CONTACT_PHONE_TYPE_LABEL`, na ordem do web. */
    val phoneTypes: List<Pair<String, String>> = listOf(
        "MOBILE_BUSINESS" to "Celular comercial", "PHONE_BUSINESS" to "Telefone comercial", "FAX" to "Fax",
        "MOBILE_PERSONAL" to "Celular pessoal", "PHONE_PERSONAL" to "Telefone pessoal", "WHATSAPP" to "WhatsApp", "OTHER" to "Outro",
    )

    /** `CONTACT_EMAIL_TYPE_LABEL` (também dos endereços). */
    val emailTypes: List<Pair<String, String>> = listOf("BUSINESS" to "Comercial", "PERSONAL" to "Pessoal")

    val ufs = listOf(
        "AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI", "RJ", "RN",
        "RS", "RO", "RR", "SC", "SP", "SE", "TO",
    )

    /** Juízo como `formatMatterCourt` (vara / comarca / foro, sem repetir). */
    fun court(parts: List<String?>): String {
        val seen = mutableListOf<String>()
        for (p in parts.mapNotNull { it?.trim() }) {
            if (p.isEmpty()) continue
            if (seen.none { it.equals(p, ignoreCase = true) }) seen += p
        }
        return seen.joinToString(" / ")
    }
}

/** `GET portal/me`: cabeçalho do portal. */
@Serializable
data class PortalMe(val contact: Contact, val office: Office? = null, val user: User? = null) {
    @Serializable
    data class Contact(val id: String, val name: String = "", val kind: String? = null)

    @Serializable
    data class Office(val id: String, val name: String = "")

    @Serializable
    data class User(val name: String? = null, val email: String? = null)
}

/** Processo do cliente (`GET portal/matters`). */
@Serializable
data class PortalMatter(
    val id: String,
    val recordNumber: String? = null,
    val title: String = "",
    val type: String = "",
    val status: String = "",
    val cnjNumber: String? = null,
    val cnjFormatted: String? = null,
    val actionType: String? = null,
    val courtDivision: String? = null,
    val courtForum: String? = null,
    val courtBranch: String? = null,
    val lastMovementAt: Instant? = null,
    val createdAt: Instant? = null,
    val sharedMovements: Int? = null,
) {
    val court: String get() = PortalLabels.court(listOf(courtDivision, courtBranch, courtForum))
    val isActive: Boolean get() = status == "ACTIVE"
}

/** Documento compartilhado com o cliente. */
@Serializable
data class PortalDocument(
    val id: String,
    val kind: String = "",
    val description: String = "",
    val fileName: String? = null,
    val mimeType: String? = null,
    val sizeBytes: Int? = null,
    val url: String? = null,
    val createdAt: Instant? = null,
) {
    /** Link externo: o download do backend responde 302 para o endereço (abre no navegador). */
    val isLink: Boolean get() = kind == "LINK"
}

/** Detalhe do processo (`GET portal/matters/{id}`). */
@Serializable
data class PortalMatterDetail(
    val id: String,
    val recordNumber: String? = null,
    val title: String = "",
    val type: String = "",
    val status: String = "",
    val cnjNumber: String? = null,
    val cnjFormatted: String? = null,
    val actionType: String? = null,
    val court: String? = null,
    val subject: String? = null,
    val distributedAt: Instant? = null,
    val lastMovementAt: Instant? = null,
    val responsibleName: String? = null,
    val movements: List<Movement> = emptyList(),
    val hearings: List<Hearing> = emptyList(),
    val documents: List<PortalDocument> = emptyList(),
) {
    @Serializable
    data class Movement(
        val id: String,
        val occurredAt: Instant? = null,
        /** Só vem quando o andamento foi compartilhado; o explicado sem compartilhar traz só a explicação. */
        val contentHtml: String? = null,
        val explanation: Explanation? = null,
    ) {
        @Serializable
        data class Explanation(val text: String = "", val publishedAt: Instant? = null)
    }

    @Serializable
    data class Hearing(
        val id: String,
        val title: String = "",
        val startAt: Instant? = null,
        val endAt: Instant? = null,
        val location: String? = null,
        val modality: String? = null,
        val courthouse: String? = null,
        val courtRoom: String? = null,
        val meetingUrl: String? = null,
    ) {
        val place: String
            get() = listOf(PortalLabels.modality(modality), courthouse, courtRoom, location).mapNotNull { it.nilIfBlank }.joinToString(" · ")
    }
}

/** Fatura do escritório ao cliente (`Bill`), com as formas de pagamento. */
@Serializable
data class PortalInvoice(
    val id: String,
    val number: Int? = null,
    val issueDate: LocalDate? = null,
    val dueDate: LocalDate? = null,
    @Serializable(with = DecimalStringSerializer::class) val netValue: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val grossValue: String = "0",
    val status: String = "",
    val paidAt: Instant? = null,
    val boletoUrl: String? = null,
    val chargeUrl: String? = null,
    val pixPayload: String? = null,
    val identificationField: String? = null,
    val overdue: Boolean? = null,
) {
    val isPaid: Boolean get() = status == "PAID" || paidAt != null
    val hasPaymentOptions: Boolean
        get() = boletoUrl != null || chargeUrl != null || !pixPayload.isNullOrEmpty() || !identificationField.isNullOrEmpty()
}

/** Novidade do portal (`portal.news` e `portal.news.<tenantId>`); o `id` pode faltar ou vir como número. */
@Serializable(with = PortalNewsItem.Reader::class)
data class PortalNewsItem(
    val newsId: String? = null,
    val title: String = "",
    val body: String? = null,
    val date: String? = null,
    val link: String? = null,
) {
    val id: String get() = newsId ?: "$title|${date ?: ""}"
    val localDate: LocalDate? get() = parseLocalDate(date)

    object Reader : LooseObjectSerializer<PortalNewsItem>("PortalNewsItem") {
        override fun read(o: JsonObject) = PortalNewsItem(
            newsId = o.text("id"),
            title = o.str("title") ?: "",
            body = o.str("body"),
            date = o.str("date"),
            link = o.str("link"),
        )
    }
}

/** Telefone do cadastro (mesmo formato dos contatos). */
@Serializable
data class PortalPhone(
    val type: String = "MOBILE_BUSINESS",
    @Serializable(with = PlatformTextSerializer::class) val number: String = "",
    @SerialName("operator") val carrier: String? = null,
)

@Serializable
data class PortalEmail(
    val type: String = "BUSINESS",
    val address: String = "",
)

@Serializable
data class PortalAddress(
    val type: String = "BUSINESS",
    val zipCode: String = "",
    val street: String = "",
    @Serializable(with = PlatformTextSerializer::class) val number: String = "",
    val district: String = "",
    val complement: String? = null,
    val city: String = "",
    val state: String = "",
    val country: String = "Brasil",
)

/** `GET/PUT portal/profile`. */
@Serializable(with = PortalProfile.Reader::class)
data class PortalProfile(
    val id: String,
    val name: String = "",
    val kind: String? = null,
    val phones: List<PortalPhone> = emptyList(),
    val emails: List<PortalEmail> = emptyList(),
    val addresses: List<PortalAddress> = emptyList(),
) {
    object Reader : LooseObjectSerializer<PortalProfile>("PortalProfile") {
        override fun read(o: JsonObject) = PortalProfile(
            id = o.text("id") ?: throw kotlinx.serialization.SerializationException("PortalProfile sem id"),
            name = o.str("name") ?: "",
            kind = o.str("kind"),
            phones = o.loose<List<PortalPhone>>("phones") ?: emptyList(),
            emails = o.loose<List<PortalEmail>>("emails") ?: emptyList(),
            addresses = o.loose<List<PortalAddress>>("addresses") ?: emptyList(),
        )
    }
}

/** Corpo do `PUT portal/profile` (até 10 telefones, 10 e-mails e 5 endereços). */
@Serializable
data class PortalProfileUpdate(
    val phones: List<PortalPhone> = emptyList(),
    val emails: List<PortalEmail> = emptyList(),
    val addresses: List<PortalAddress> = emptyList(),
) {
    companion object {
        const val MAX_PHONES = 10
        const val MAX_EMAILS = 10
        const val MAX_ADDRESSES = 5
    }
}
