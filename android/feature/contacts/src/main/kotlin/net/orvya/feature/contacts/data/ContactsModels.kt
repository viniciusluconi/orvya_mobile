@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.contacts.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.BR
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.Query
import net.orvya.kit.iso
import net.orvya.kit.nilIfBlank
import net.orvya.kit.Page
import net.orvya.kit.parseLocalDate

// Modelos do módulo Contatos (`backend/app/Modules/Contacts`, `frontend/apps/web/src/modules/contacts/types.ts`).

// MARK: - Rótulos (packages/shared/src/schemas/contacts.ts)

internal object ContactLabels {
    val phoneTypes = listOf(
        "MOBILE_BUSINESS" to "Celular comercial", "PHONE_BUSINESS" to "Telefone comercial", "FAX" to "Fax",
        "MOBILE_PERSONAL" to "Celular pessoal", "PHONE_PERSONAL" to "Telefone pessoal", "WHATSAPP" to "WhatsApp", "OTHER" to "Outro",
    )

    /** Tipos de e-mail e de endereço (`CONTACT_EMAIL_TYPE_LABEL` = `CONTACT_ADDRESS_TYPE_LABEL`). */
    val emailTypes = listOf("BUSINESS" to "Comercial", "PERSONAL" to "Pessoal")
    val treatments = listOf(
        "SR" to "Sr.", "SRA" to "Sra.", "DR" to "Dr.", "DRA" to "Dra.", "EXMO" to "Exmo.", "EXMA" to "Exma.", "MM" to "MM.",
    )
    val maritalStatuses = listOf(
        "SINGLE" to "Solteiro(a)", "MARRIED" to "Casado(a)", "STABLE_UNION" to "União estável",
        "DIVORCED" to "Divorciado(a)", "SEPARATED" to "Separado(a)", "WIDOWED" to "Viúvo(a)",
    )
    val genders = listOf("F" to "Feminino", "M" to "Masculino", "O" to "Outro / prefiro não informar")
    val notificationTypes = listOf(
        "MOVEMENTS" to "Andamentos dos processos", "HEARINGS" to "Audiências agendadas", "BILLS" to "Faturas emitidas",
    )
    val ufs = listOf(
        "AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI",
        "RJ", "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO",
    )

    /** Campos da mesclagem (`CONTACT_MERGE_FIELDS`). */
    val mergeFields = listOf(
        "name" to "Nome", "nickname" to "Apelido", "kind" to "Tipo de pessoa", "isClient" to "Perfil", "birthDate" to "Nascimento",
        "maritalStatus" to "Estado civil", "profession" to "Profissão", "company" to "Empresa", "origin" to "Origem", "code" to "Código",
        "documents" to "Documentação", "bankAccount" to "Conta bancária", "comments" to "Comentários",
    )

    /** Situações de honorários e despesas (aba Honorários/Despesas do contato). */
    val billingStatuses = mapOf(
        "TO_BILL" to "A faturar", "BILLED" to "Faturado", "RECEIVED" to "Recebido", "CANCELED" to "Cancelado",
        "TO_REIMBURSE" to "A reembolsar", "REIMBURSED" to "Reembolsado",
    )

    fun label(table: List<Pair<String, String>>, value: String?): String? {
        if (value.isNullOrEmpty()) return null
        return table.firstOrNull { it.first == value }?.second ?: value
    }

    fun notificationType(value: String): String = label(notificationTypes, value) ?: value
}

// MARK: - Partes do contato

@Serializable
internal data class ContactPhone(
    val type: String? = "MOBILE_BUSINESS",
    val number: String = "",
    /** `operator` na API. */
    @SerialName("operator") val carrier: String? = null,
) {
    /** "(11) 98888-7777 · Celular comercial". */
    val label: String
        get() = ContactLabels.label(ContactLabels.phoneTypes, type)?.let { "$number · $it" } ?: number

    fun toJson(): JsonObject = jsonOf(
        "type" to JsonPrimitive(type ?: "MOBILE_BUSINESS"),
        "number" to JsonPrimitive(number),
        "operator" to orNull(carrier.nilIfBlank),
    )
}

@Serializable
internal data class ContactEmail(val type: String? = "BUSINESS", val address: String = "")

@Serializable
internal data class ContactWebsite(val url: String = "") {
    /** Link abrível (o cadastro aceita "www.exemplo.com.br"). */
    val openableURL: String?
        get() {
            val raw = url.trim()
            if (raw.isEmpty()) return null
            val lower = raw.lowercase()
            return if (lower.startsWith("http://") || lower.startsWith("https://")) raw else "https://$raw"
        }
}

@Serializable
internal data class ContactAddress(
    val type: String? = "BUSINESS",
    val zipCode: String = "",
    val street: String = "",
    val number: String = "",
    val district: String = "",
    val complement: String? = null,
    val city: String = "",
    val state: String = "",
    val country: String = "Brasil",
) {
    /** Mesmo texto do `addressLabel` do web. */
    val label: String
        get() {
            var first = street
            if (number.isNotEmpty()) first += ", $number"
            if (!complement.isNullOrEmpty()) first += " - $complement"
            val cityUF = if (state.isEmpty()) city else "$city/$state"
            return listOf(first, district, cityUF, if (zipCode.isEmpty()) "" else "CEP $zipCode", if (country == "Brasil") "" else country)
                .filter { it.isNotEmpty() }
                .joinToString(" · ")
        }

    fun toJson(): JsonObject = jsonOf(
        "type" to JsonPrimitive(type ?: "BUSINESS"),
        "zipCode" to JsonPrimitive(zipCode),
        "street" to JsonPrimitive(street),
        "number" to JsonPrimitive(number),
        "district" to JsonPrimitive(district),
        "complement" to orNull(complement.nilIfBlank),
        "city" to JsonPrimitive(city),
        "state" to JsonPrimitive(state),
        "country" to JsonPrimitive(country),
    )
}

/** Documentos da pessoa (`documents` em JSON livre no banco). */
@Serializable
internal data class ContactDocuments(
    val cpf: String? = null,
    val cnpj: String? = null,
    @Serializable(with = TolerantRG::class) val rg: RG? = null,
    @Serializable(with = TolerantCTPS::class) val ctps: CTPS? = null,
    val pis: String? = null,
    @Serializable(with = TolerantVoter::class) val voter: Voter? = null,
    @Serializable(with = TolerantCNH::class) val cnh: CNH? = null,
    @Serializable(with = TolerantPassport::class) val passport: Passport? = null,
    @Serializable(with = TolerantReservist::class) val reservist: Reservist? = null,
    val stateRegistration: String? = null,
) {
    @Serializable
    data class RG(val number: String? = null, val issuedAt: String? = null, val issuer: String? = null)

    @Serializable
    data class CTPS(val number: String? = null, val series: String? = null, val issuedAt: String? = null, val uf: String? = null)

    @Serializable
    data class Voter(val number: String? = null, val zone: String? = null, val section: String? = null)

    @Serializable
    data class CNH(val number: String? = null, val category: String? = null, val expiresAt: String? = null)

    @Serializable
    data class Passport(
        val number: String? = null,
        val type: String? = null,
        val issuer: String? = null,
        val authority: String? = null,
        val expiresAt: String? = null,
    )

    @Serializable
    data class Reservist(val number: String? = null, val kind: String? = null, val category: String? = null)

    /** CPF ou CNPJ formatado (`docLabel` do web). */
    val mainDocumentLabel: String
        get() = when {
            !cpf.isNullOrEmpty() -> BR.document(cpf)
            !cnpj.isNullOrEmpty() -> BR.document(cnpj)
            else -> ""
        }

    /** Documentos enviados: CPF/CNPJ só com dígitos, blocos vazios como `null`. */
    fun toJson(): JsonObject {
        fun digits(s: String?): String? = s?.filter { it.isDigit() }.nilIfBlank
        fun block(vararg fields: Pair<String, String?>): JsonElement {
            if (fields.none { it.second.nilIfBlank != null }) return JsonNull
            return jsonOf(*fields.map { (k, v) -> k to orNull(v.nilIfBlank) }.toTypedArray())
        }
        return jsonOf(
            "cpf" to orNull(digits(cpf)),
            "cnpj" to orNull(digits(cnpj)),
            "pis" to orNull(pis.nilIfBlank),
            "stateRegistration" to orNull(stateRegistration.nilIfBlank),
            "rg" to block("number" to rg?.number, "issuedAt" to rg?.issuedAt, "issuer" to rg?.issuer),
            "ctps" to block("number" to ctps?.number, "series" to ctps?.series, "issuedAt" to ctps?.issuedAt, "uf" to ctps?.uf),
            "voter" to block("number" to voter?.number, "zone" to voter?.zone, "section" to voter?.section),
            "cnh" to block("number" to cnh?.number, "category" to cnh?.category, "expiresAt" to cnh?.expiresAt),
            "passport" to block(
                "number" to passport?.number, "type" to passport?.type, "issuer" to passport?.issuer,
                "authority" to passport?.authority, "expiresAt" to passport?.expiresAt,
            ),
            "reservist" to block("number" to reservist?.number, "kind" to reservist?.kind, "category" to reservist?.category),
        )
    }
}

@Serializable
internal data class ContactBankAccount(
    val type: String? = null,
    val bank: String? = null,
    val agency: String? = null,
    val account: String? = null,
    val pix: String? = null,
) {
    val isEmpty: Boolean get() = listOf(type, bank, agency, account, pix).all { it.isNullOrEmpty() }

    val typeLabel: String?
        get() = when (type) {
            "SAVINGS" -> "Conta poupança"
            "CHECKING" -> "Conta corrente"
            else -> null
        }

    fun toJson(): JsonObject = jsonOf(
        "type" to orNull(type.nilIfBlank),
        "bank" to orNull(bank.nilIfBlank),
        "agency" to orNull(agency.nilIfBlank),
        "account" to orNull(account.nilIfBlank),
        "pix" to orNull(pix.nilIfBlank),
    )
}

// MARK: - Contato

/** Contato (item da lista `GET /contacts` ou detalhe `GET /contacts/{id}`; a lista traz só parte dos campos). */
@Serializable
internal data class Contact(
    val id: String,
    val kind: String = "PERSON",
    @Serializable(with = FlexBoolSerializer::class) val isClient: Boolean = false,
    val name: String = "",
    val nickname: String? = null,
    val phones: List<ContactPhone> = emptyList(),
    val emails: List<ContactEmail> = emptyList(),
    @Serializable(with = ContactDocumentsSerializer::class) val documents: ContactDocuments = ContactDocuments(),
    val createdAt: Instant? = null,
    @Serializable(with = FlexIntSerializer::class) val notificationsCount: Int? = null,
    val canEdit: Boolean? = null,
    val canDelete: Boolean? = null,
    // Detalhe
    val code: String? = null,
    val origin: String? = null,
    val treatment: String? = null,
    val birthDate: LocalDate? = null,
    val deathDate: LocalDate? = null,
    @Serializable(with = FlexBoolSerializer::class) val isDeceased: Boolean = false,
    val gender: String? = null,
    val maritalStatus: String? = null,
    val profession: String? = null,
    val company: String? = null,
    val economicActivity: String? = null,
    val fatherName: String? = null,
    val motherName: String? = null,
    val birthplaceCity: String? = null,
    val birthplaceCountry: String? = null,
    val nationality: String? = null,
    val contactPerson: String? = null,
    val contactRole: String? = null,
    @Serializable(with = FlexBoolSerializer::class) val simplesNacional: Boolean = false,
    val aiOptOut: Boolean? = null,
    val comments: String? = null,
    val websites: List<ContactWebsite> = emptyList(),
    val addresses: List<ContactAddress> = emptyList(),
    @Serializable(with = TolerantBank::class) val bankAccount: ContactBankAccount? = null,
    val createdByName: String? = null,
    val updatedAt: Instant? = null,
) {
    val isPerson: Boolean get() = kind != "COMPANY"
    val kindLabel: String get() = if (isPerson) "Pessoa física" else "Pessoa jurídica"
    val profileLabel: String get() = if (isClient) "Cliente" else "Contato"

    /** Valor exibido na comparação da mesclagem (`show` de ContactMergePage). */
    fun mergeDisplay(field: String): String = when (field) {
        "name" -> name
        "nickname" -> nickname ?: ""
        "kind" -> kindLabel
        "isClient" -> profileLabel
        "birthDate" -> BR.date(birthDate)
        "maritalStatus" -> ContactLabels.label(ContactLabels.maritalStatuses, maritalStatus) ?: ""
        "profession" -> profession ?: ""
        "company" -> company ?: ""
        "origin" -> origin ?: ""
        "code" -> code ?: ""
        "documents" -> documents.mainDocumentLabel
        "bankAccount" -> bankAccount?.let { b -> listOf(b.bank, b.agency, b.account, b.pix).mapNotNull { it.nilIfBlank }.joinToString(" · ") } ?: ""
        "comments" -> comments ?: ""
        else -> ""
    }
}

/** Corpo de `POST /contacts` e `PUT /contacts/{id}` (`Contacts/Schemas::contact`): todas as chaves vão no corpo. */
internal data class ContactInput(
    val kind: String = "PERSON",
    val isClient: Boolean = false,
    val name: String = "",
    val nickname: String? = null,
    val code: String? = null,
    val origin: String? = null,
    val treatment: String? = null,
    val birthDate: LocalDate? = null,
    val deathDate: LocalDate? = null,
    val isDeceased: Boolean = false,
    val gender: String? = null,
    val maritalStatus: String? = null,
    val profession: String? = null,
    val company: String? = null,
    val economicActivity: String? = null,
    val fatherName: String? = null,
    val motherName: String? = null,
    val birthplaceCity: String? = null,
    val birthplaceCountry: String? = null,
    val nationality: String? = null,
    val contactPerson: String? = null,
    val contactRole: String? = null,
    val simplesNacional: Boolean = false,
    /** Ausente = mantém (só vai no corpo quando a IA é oferecida ao escritório). */
    val aiOptOut: Boolean? = null,
    val comments: String? = null,
    val phones: List<ContactPhone> = emptyList(),
    val emails: List<ContactEmail> = emptyList(),
    val websites: List<ContactWebsite> = emptyList(),
    val addresses: List<ContactAddress> = emptyList(),
    val documents: ContactDocuments = ContactDocuments(),
    val bankAccount: ContactBankAccount = ContactBankAccount(),
) {
    companion object {
        /** Preenche o formulário a partir do detalhe (`toForm` do web). */
        fun from(c: Contact) = ContactInput(
            kind = c.kind, isClient = c.isClient, name = c.name, nickname = c.nickname, code = c.code, origin = c.origin,
            treatment = c.treatment, birthDate = c.birthDate, deathDate = c.deathDate, isDeceased = c.isDeceased, gender = c.gender,
            maritalStatus = c.maritalStatus, profession = c.profession, company = c.company, economicActivity = c.economicActivity,
            fatherName = c.fatherName, motherName = c.motherName, birthplaceCity = c.birthplaceCity, birthplaceCountry = c.birthplaceCountry,
            nationality = c.nationality, contactPerson = c.contactPerson, contactRole = c.contactRole, simplesNacional = c.simplesNacional,
            aiOptOut = c.aiOptOut, comments = c.comments, phones = c.phones, emails = c.emails, websites = c.websites,
            addresses = c.addresses, documents = c.documents, bankAccount = c.bankAccount ?: ContactBankAccount(),
        )
    }

    /** Corpo do pedido: textos vazios como `null`, todas as chaves presentes (o esquema do backend lê todas). */
    fun toJson(): JsonObject {
        val texts = listOf(
            "nickname" to nickname, "code" to code, "origin" to origin, "treatment" to treatment, "gender" to gender,
            "maritalStatus" to maritalStatus, "profession" to profession, "company" to company, "economicActivity" to economicActivity,
            "fatherName" to fatherName, "motherName" to motherName, "birthplaceCity" to birthplaceCity,
            "birthplaceCountry" to birthplaceCountry, "nationality" to nationality, "contactPerson" to contactPerson,
            "contactRole" to contactRole,
        )
        val out = LinkedHashMap<String, JsonElement>()
        out["kind"] = JsonPrimitive(kind)
        out["isClient"] = JsonPrimitive(isClient)
        out["name"] = JsonPrimitive(name.trim())
        for ((k, v) in texts) out[k] = orNull(v.nilIfBlank)
        out["birthDate"] = orNull(birthDate?.iso)
        out["deathDate"] = orNull(if (isDeceased) deathDate?.iso else null)
        out["isDeceased"] = JsonPrimitive(isDeceased)
        out["simplesNacional"] = JsonPrimitive(simplesNacional)
        aiOptOut?.let { out["aiOptOut"] = JsonPrimitive(it) }
        out["comments"] = orNull(comments.nilIfBlank)
        out["phones"] = JsonArray(phones.map { it.toJson() })
        out["emails"] = JsonArray(
            emails.map { jsonOf("type" to JsonPrimitive(it.type ?: "BUSINESS"), "address" to JsonPrimitive(it.address.trim().lowercase())) },
        )
        out["websites"] = JsonArray(websites.map { jsonOf("url" to JsonPrimitive(it.url)) })
        out["addresses"] = JsonArray(addresses.map { it.toJson() })
        out["documents"] = documents.toJson()
        out["bankAccount"] = if (bankAccount.isEmpty) JsonNull else bankAccount.toJson()
        return JsonObject(out)
    }
}

// MARK: - Lista, lote, mesclagem e importação

@Serializable
internal data class ContactsPage(
    val items: List<Contact> = emptyList(),
    val nextCursor: String? = null,
    val total: Int? = null,
    val totalAll: Int? = null,
) {
    val page: Page<Contact> get() = Page(items, nextCursor, total)
}

/** Filtros da lista (`Contacts/Schemas::query`). */
internal data class ContactFilters(
    val q: String = "",
    val isClient: ClientFilter = ClientFilter.ALL,
    val notifications: NotificationFilter = NotificationFilter.ALL,
    val notificationType: String = "",
    val letter: String = "",
    val ids: List<String> = emptyList(),
) {
    enum class ClientFilter(val raw: String) { ALL(""), CLIENT("true"), CONTACT("false") }
    enum class NotificationFilter(val raw: String) { ALL(""), WITH("WITH"), WITHOUT("WITHOUT") }

    val isFiltering: Boolean
        get() = q.isNotBlank() || isClient != ClientFilter.ALL || notifications != NotificationFilter.ALL ||
            notificationType.isNotEmpty() || letter.isNotEmpty() || ids.isNotEmpty()

    val query: Query
        get() = Query()
            .add("q", q.trim())
            .add("isClient", isClient.raw)
            .add("notifications", notifications.raw)
            .add("notificationType", notificationType)
            .add("letter", letter)
            .add("ids", ids)
}

internal enum class ContactBatchAction(val raw: String) { DELETE("DELETE"), SET_CLIENT("SET_CLIENT"), SET_CONTACT("SET_CONTACT") }

@Serializable
internal data class ContactBatchResult(val updated: List<String> = emptyList(), val failed: List<Failure> = emptyList()) {
    @Serializable
    data class Failure(val id: String, val message: String? = null)
}

@Serializable
internal data class ContactMergeResult(val contact: Contact, @Serializable(with = TolerantMoved::class) val moved: Map<String, Int>? = null)

@Serializable
internal data class ContactImportResult(
    @Serializable(with = FlexIntSerializer::class) val created: Int? = 0,
    val errors: List<LineError> = emptyList(),
    val rejectedCsv: String = "",
) {
    @Serializable
    data class LineError(val line: Int = 0, val message: String = "")

    val createdCount: Int get() = created ?: 0

    companion object {
        /** Planilha modelo, gerada no cliente como no web (`TEMPLATE` de ImportModal). */
        const val TEMPLATE_CSV = "nome,tipo,cliente,cpf_cnpj,email,telefone\nMaria Souza,PF,sim,123.456.789-09,maria@exemplo.com.br,(11) 98888-7777\nEmpresa Exemplo Ltda.,PJ,não,,contato@exemplo.com.br,(11) 3333-4444\n"
    }
}

// MARK: - Resumo e abas

@Serializable
internal data class ContactSummary(
    val counts: Counts = Counts(),
    val expenses: Expenses? = null,
    val honoraries: Honoraries? = null,
) {
    @Serializable
    data class Counts(
        val documents: Int = 0,
        val consultations: Int = 0,
        val matters: Int = 0,
        val activeMatters: Int = 0,
        @Serializable(with = FlexIntSerializer::class) val expenses: Int? = null,
        @Serializable(with = FlexIntSerializer::class) val honoraries: Int? = null,
        val notifications: Int = 0,
    )

    @Serializable
    data class Expenses(
        @Serializable(with = FlexDecimalSerializer::class) val advanced: String? = "0.00",
        @Serializable(with = FlexDecimalSerializer::class) val used: String? = "0.00",
        @Serializable(with = FlexDecimalSerializer::class) val balance: String? = "0.00",
    )

    @Serializable
    data class Honoraries(
        @Serializable(with = FlexDecimalSerializer::class) val gross: String? = "0.00",
        @Serializable(with = FlexDecimalSerializer::class) val billedReceived: String? = "0.00",
        @Serializable(with = FlexDecimalSerializer::class) val toBill: String? = "0.00",
    )
}

@Serializable
internal data class ContactMatterRow(
    val id: String,
    val title: String = "",
    val type: String = "LAWSUIT",
    val status: String = "ACTIVE",
    val cnjNumber: String? = null,
    @Serializable(with = FlexBoolSerializer::class) val isClient: Boolean = false,
    val responsibleName: String? = null,
    val lastMovementAt: Instant? = null,
) {
    /** `MATTER_TYPE_LABEL`: Judicial / Extrajudicial. */
    val typeLabel: String get() = if (type == "CASE") "Extrajudicial" else "Judicial"
    val statusLabel: String get() = if (status == "ACTIVE") "Ativo" else "Encerrado"
}

@Serializable
internal data class ContactConsultationRow(
    val id: String,
    val subject: String = "",
    val status: String = "ACTIVE",
    val responsibleName: String? = null,
    val lastNoteAt: Instant? = null,
    val createdAt: Instant? = null,
)

@Serializable
internal data class ContactDocumentRow(
    val id: String,
    val kind: String = "FILE",
    val description: String = "",
    val fileName: String? = null,
    val url: String? = null,
    val mimeType: String? = null,
    @Serializable(with = FlexIntSerializer::class) val sizeBytes: Int? = null,
    val createdAt: Instant? = null,
    val responsibleName: String? = null,
) {
    val typeLabel: String get() = if (url != null) "Link" else if (fileName != null) "Arquivo" else "Documento"
}

@Serializable
internal data class ContactExpenseRow(
    val id: String,
    val kind: String = "CLIENT_EXPENSE",
    val date: LocalDate? = null,
    val description: String = "",
    val status: String? = null,
    @Serializable(with = FlexDecimalSerializer::class) val value: String? = "0.00",
    @Serializable(with = FlexIntSerializer::class) val billNumber: Int? = null,
    val matterTitle: String? = null,
    @Serializable(with = FlexDecimalSerializer::class) val clientBalance: String? = "0.00",
) {
    val isAdvance: Boolean get() = kind == "ADVANCE"
}

@Serializable
internal data class ContactHonoraryRow(
    val id: String,
    val kind: String? = null,
    val status: String = "",
    val dueDate: LocalDate? = null,
    val description: String = "",
    @Serializable(with = FlexDecimalSerializer::class) val value: String? = null,
    @Serializable(with = FlexDecimalSerializer::class) val receivedValue: String? = null,
    val matterTitle: String? = null,
    val responsibleName: String? = null,
)

@Serializable
internal data class ContactNotification(
    val id: String,
    val contactId: String? = null,
    val type: String = "",
    val email: String = "",
    @Serializable(with = FlexBoolTrueSerializer::class) val isActive: Boolean = true,
    val lastSentAt: Instant? = null,
    val createdAt: Instant? = null,
) {
    val typeLabel: String get() = ContactLabels.notificationType(type)
}

/** Endereço sugerido pelo ViaCEP (o web consulta direto do navegador; o app repete, sem dados além do CEP). */
internal data class ContactCEPResult(val street: String, val district: String, val city: String, val state: String)

// MARK: - Apoio aos corpos JSON

/** Objeto JSON com todas as chaves (inclusive as nulas). */
internal fun jsonOf(vararg pairs: Pair<String, JsonElement>): JsonObject = JsonObject(linkedMapOf(*pairs))

internal fun orNull(value: String?): JsonElement = value?.let { JsonPrimitive(it) } ?: JsonNull

/** Data civil guardada como texto "YYYY-MM-DD" (documentos do contato). */
internal fun String?.asLocalDate(): LocalDate? = parseLocalDate(this)
