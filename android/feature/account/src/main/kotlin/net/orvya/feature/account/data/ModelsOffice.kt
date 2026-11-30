@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.account.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonElement
import net.orvya.kit.AccessProfile
import net.orvya.kit.BR
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.nilIfBlank

// Configurações do escritório (`backend/app/Modules/Office`, tabelas e feriados de `Activities`, IA de `AiAnalysis`).

@Serializable
data class OfficeAddress(
    val type: String? = "BUSINESS",
    val zipCode: String? = null,
    val street: String? = null,
    val number: String? = null,
    val district: String? = null,
    val complement: String? = null,
    val city: String? = null,
    val state: String? = null,
    val country: String? = "Brasil",
) {
    /** "Rua X, 10 - sala 2 · Centro · Cascavel/PR · CEP 85800-000", como o web. */
    val summary: String?
        get() {
            if (street.isNullOrEmpty()) return null
            var first = street
            if (!number.isNullOrEmpty()) first += ", $number"
            if (!complement.isNullOrEmpty()) first += " - $complement"
            val place = listOfNotNull(city.nilIfBlank, state.nilIfBlank).joinToString("/")
            return listOfNotNull(first, district.nilIfBlank, place.nilIfBlank, zipCode.nilIfBlank?.let { "CEP $it" }).joinToString(" · ")
        }
}

/** `GET /office` (dados do `Tenant` + `hasLogo`). */
@Serializable
data class OfficeData(
    val id: String,
    val name: String = "",
    val document: String? = null,
    val oabNumber: String? = null,
    val ccm: String? = null,
    val email: String? = null,
    val phone: String? = null,
    val website: String? = null,
    val address: OfficeAddress? = null,
    val practiceAreas: List<String>? = null,
    val deadlineRecessSuspension: Boolean? = null,
    val hasLogo: Boolean? = null,
    val timezone: String? = null,
    val status: String? = null,
)

/** `PUT /office`. Campos ausentes viram nulos no servidor (`$input[...] ?? null`). */
@Serializable
data class OfficeUpdate(
    val name: String = "",
    val document: String? = null,
    val oabNumber: String? = null,
    val ccm: String? = null,
    val email: String? = null,
    val phone: String? = null,
    val website: String? = null,
    val address: OfficeAddress? = null,
    val practiceAreas: List<String> = emptyList(),
    val deadlineRecessSuspension: Boolean? = null,
) {
    companion object {
        /** Os mesmos dados do escritório, para gravar sem perder nada. */
        fun of(o: OfficeData) = OfficeUpdate(
            name = o.name, document = o.document, oabNumber = o.oabNumber, ccm = o.ccm, email = o.email, phone = o.phone,
            website = o.website, address = if (o.address?.street.nilIfBlank == null) null else o.address,
            practiceAreas = o.practiceAreas ?: emptyList(), deadlineRecessSuspension = o.deadlineRecessSuspension,
        )

        /** Áreas de atuação digitadas separadas por vírgula (até 30). */
        fun areas(text: String): List<String> = text.split(",").map { it.trim() }.filter { it.isNotEmpty() }.take(30)
    }
}

/** Limites do plano (`PlanLimitsService::limits`). */
@Serializable
data class PlanLimitsInfo(
    val planCode: String? = null,
    val planName: String? = null,
    val features: Map<String, JsonElement>? = null,
    val maxUsers: Double? = null,
    val monitoredLawsuits: Double? = null,
    val publicationNames: Double? = null,
)

/** Uso atual (`PlanLimitsService::usage`). */
@Serializable
data class PlanUsageInfo(
    val users: Int = 0,
    val monitoredLawsuits: Int = 0,
    val suspendedMonitorings: Int? = null,
    val publicationNames: Int = 0,
)

/** `GET /office/usage`. */
@Serializable
data class OfficeUsage(val limits: PlanLimitsInfo = PlanLimitsInfo(), val usage: PlanUsageInfo = PlanUsageInfo(), val seats: Seats = Seats()) {
    @Serializable
    data class Seats(val max: Double = 0.0, val used: Int = 0, val available: Double = 0.0) {
        val hasAvailable: Boolean get() = available > 0
    }
}

enum class MemberStatus(val raw: String, val label: String) {
    ACTIVE("ACTIVE", "Ativo"),
    INVITED("INVITED", "Convite enviado"),
    INACTIVE("INACTIVE", "Inativo");

    companion object {
        fun from(raw: String?): MemberStatus? = entries.firstOrNull { it.raw == raw }
    }
}

/** Usuário do escritório ou cliente do portal (`MembersService::view`). */
@Serializable
data class OfficeMember(
    val id: String,
    val userId: String = "",
    val name: String = "",
    val email: String = "",
    val profile: String = "",
    val isAdmin: Boolean = false,
    val canAccessFinancial: Boolean = false,
    val canAccessHonoraries: Boolean = false,
    val status: String = "",
    val isCustomerPortal: Boolean? = null,
    val contactId: String? = null,
    val inviteExpiresAt: Instant? = null,
    val inviteCancelled: Boolean? = null,
    val lastLoginAt: Instant? = null,
    val createdAt: Instant? = null,
    val isMe: Boolean = false,
    val contactName: String? = null,
) {
    val accessProfile: AccessProfile? get() = AccessProfile.entries.firstOrNull { it.raw == profile }
    val memberStatus: MemberStatus? get() = MemberStatus.from(status)
    val cancelled: Boolean get() = inviteCancelled == true
    val displayName: String get() = contactName ?: name

    /** Admin · Financeiro · Honorários (o financeiro inclui os honorários). */
    val extraAccess: String
        get() = listOfNotNull(
            if (isAdmin) "Admin" else null,
            if (canAccessFinancial) "Financeiro" else null,
            if (canAccessHonoraries || canAccessFinancial) "Honorários" else null,
        ).joinToString(" · ")

    // Ações disponíveis, como os botões da tabela do web.
    val canResend: Boolean get() = status == "INVITED" || cancelled
    val canDeactivate: Boolean get() = !isMe && status != "INACTIVE"
    val canReactivate: Boolean get() = status == "INACTIVE" && !cancelled
    val canDelete: Boolean get() = !isMe

    fun inviteExpired(now: Instant = Instant.now()): Boolean = inviteExpiresAt?.let { it < now } ?: false
}

/** `POST /office/members`. */
@Serializable
data class MemberInvite(
    val name: String = "",
    val email: String = "",
    val profile: String = "",
    val isAdmin: Boolean = false,
    val canAccessFinancial: Boolean = false,
    val canAccessHonoraries: Boolean = false,
) {
    companion object {
        fun of(name: String, email: String, profile: AccessProfile, isAdmin: Boolean, canAccessFinancial: Boolean, canAccessHonoraries: Boolean) =
            MemberInvite(
                name = name.trim(),
                email = email.trim(),
                profile = profile.raw,
                // O perfil Colaborador não pode ser administrador.
                isAdmin = if (profile == AccessProfile.COLLABORATOR) false else isAdmin,
                canAccessFinancial = canAccessFinancial,
                canAccessHonoraries = canAccessHonoraries,
            )
    }
}

/** `PATCH /office/members/{id}` (e o `status` de `/office/portal-clients/{id}`). */
@Serializable
data class MemberUpdate(
    val profile: String? = null,
    val isAdmin: Boolean? = null,
    val canAccessFinancial: Boolean? = null,
    val canAccessHonoraries: Boolean? = null,
    val status: String? = null,
) {
    companion object {
        fun of(
            profile: AccessProfile? = null,
            isAdmin: Boolean? = null,
            canAccessFinancial: Boolean? = null,
            canAccessHonoraries: Boolean? = null,
            status: MemberStatus? = null,
        ) = MemberUpdate(
            profile = profile?.raw,
            isAdmin = if (profile == AccessProfile.COLLABORATOR) false else isAdmin,
            canAccessFinancial = canAccessFinancial,
            canAccessHonoraries = canAccessHonoraries,
            status = status?.raw,
        )
    }
}

/** Painel explicativo dos perfis de acesso (`admin/profiles.ts`). */
data class AccessProfileInfo(val level: String, val usage: String, val can: List<String>, val cannot: List<String>) {
    companion object {
        fun of(p: AccessProfile): AccessProfileInfo = when (p) {
            AccessProfile.COLLABORATOR -> AccessProfileInfo(
                "Básico", "Indicado para estagiários, secretários, administrativo/financeiro ou advogados com prazos e audiências sob total supervisão.",
                listOf("Concluir tarefas e eventos dos quais é responsável", "Adicionar e editar tarefas e eventos criados por ele"),
                listOf("Editar ou excluir informações, tarefas e eventos de outros usuários", "Ver e tratar publicações", "Adicionar ou editar prazos e audiências", "Ser administrador do sistema"),
            )
            AccessProfile.SUPERVISED_LAWYER -> AccessProfileInfo(
                "Intermediário", "Indicado para escritórios com controle centralizado de prazos e audiências.",
                listOf("Concluir tarefas e eventos em que é responsável ou envolvido", "Adicionar e editar tarefas e eventos criados por ele", "Adicionar, editar e concluir prazos e audiências criados por ele", "Ver e tratar publicações"),
                listOf("Editar ou excluir informações, tarefas e eventos de outros usuários", "Concluir, editar e excluir prazos e audiências delegados a ele"),
            )
            AccessProfile.AUTONOMOUS_LAWYER -> AccessProfileInfo(
                "Avançado", "Indicado para advogados com autonomia sobre seus prazos e audiências.",
                listOf("Concluir tarefas e eventos em que é responsável ou envolvido", "Adicionar, editar e concluir tarefas e eventos criados por ele ou dos quais é responsável", "Adicionar prazos e audiências", "Concluir e editar prazos e audiências de que é responsável", "Ver e tratar publicações"),
                listOf("Editar ou excluir informações, tarefas e eventos de outros usuários"),
            )
            AccessProfile.COORDINATOR -> AccessProfileInfo(
                "Total", "Indicado para coordenadores de equipe, sócios e advogados com total autonomia.",
                listOf("Adicionar, editar, excluir e concluir qualquer tarefa, evento, prazo e audiência", "Editar e excluir informações de outros usuários", "Ver e tratar publicações"),
                emptyList(),
            )
        }
    }
}

/** `GET /office/teams`. */
@Serializable
data class OfficeTeam(val id: String, val name: String = "", val createdAt: Instant? = null, val members: List<Member> = emptyList()) {
    @Serializable
    data class Member(val userId: String = "", val name: String = "")
}

/** `GET /office/security/sessions`: sessões de todos os membros. */
@Serializable
data class OfficeSession(
    val id: String,
    val userId: String = "",
    val userName: String? = null,
    val email: String? = null,
    val ip: String? = null,
    val userAgent: String? = null,
    val createdAt: Instant? = null,
    val lastSeenAt: Instant? = null,
    val current: Boolean = false,
)

/** Tipos das tabelas de títulos de atividade. */
enum class TitleItemType(val raw: String, val tableLabel: String, val singular: String) {
    TASK("TASK", "Tarefas", "Tarefa"),
    EVENT("EVENT", "Eventos", "Evento"),
    DEADLINE("DEADLINE", "Prazos", "Prazo"),
    HEARING("HEARING", "Audiências", "Audiência"),
}

/** Título de atividade (`ActivityTitleItem`). */
@Serializable
data class OfficeTitleItem(val id: String, val type: String? = null, val name: String = "", val defaultDescription: String? = null)

/** Feriado (`HolidaysService::list`). Os nacionais são calculados e não podem ser removidos. */
@Serializable
data class OfficeHoliday(
    val id: String,
    val date: LocalDate? = null,
    val name: String = "",
    val scope: String = "",
    val uf: String? = null,
    val city: String? = null,
    val isNational: Boolean? = null,
) {
    val national: Boolean get() = isNational ?: false
    val place: String get() = listOfNotNull(city.nilIfBlank, uf.nilIfBlank).joinToString("/")
    val scopeLabel: String get() = scopeLabels[scope] ?: scope

    companion object {
        val scopeLabels = mapOf("NACIONAL" to "Nacional", "FORENSE" to "Forense", "MUNICIPAL" to "Municipal", "ESTADUAL" to "Estadual")
        /** Abrangências que o escritório cadastra. */
        val scopes = listOf("FORENSE" to "Forense (tribunal ou comarca)", "MUNICIPAL" to "Municipal", "ESTADUAL" to "Estadual")
    }
}

/** `GET /office/ai-analysis`. */
@Serializable
data class OfficeAiSettings(val offered: Boolean = false, val providers: List<String>? = null) {
    /** "o provedor de IA contratado pelo Orvya (Anthropic)" ou a lista com "e". */
    val providerText: String
        get() {
            val list = providers?.takeIf { it.isNotEmpty() } ?: listOf("Anthropic")
            if (list.size == 1) return "o provedor de IA contratado pelo Orvya (${list[0]})"
            return "os provedores de IA contratados pelo Orvya (${list.dropLast(1).joinToString(", ")} e ${list.last()})"
        }
}

/** `GET /office/ai-credits` (saldo, franquia, custos e extrato). A compra de pacotes não entra no app (regra das lojas). */
@Serializable
data class OfficeAiCredits(
    val active: Boolean = false,
    val balance: Int? = null,
    val buckets: List<Bucket>? = null,
    val monthly: Int? = null,
    val planName: String? = null,
    val renewsAt: Instant? = null,
    val usedThisMonth: Int? = null,
    val costs: List<Cost>? = null,
    val movements: List<Movement>? = null,
) {
    @Serializable
    data class Bucket(
        val id: String,
        val source: String = "",
        val sourceLabel: String = "",
        val amount: Int = 0,
        val remaining: Int = 0,
        val expiresAt: Instant? = null,
        val note: String? = null,
    )

    @Serializable
    data class Cost(
        val kind: String = "",
        val label: String = "",
        val base: Int = 0,
        val perStep: Int? = null,
        val pageStep: Int? = null,
        val includedPages: Int? = null,
    ) {
        val id: String get() = kind

        /** "2 créditos" ou "2 créditos + 2 a cada 10 páginas além de 10". */
        val text: String
            get() {
                var s = credits(base)
                if (perStep != null && perStep > 0 && pageStep != null && pageStep > 0) {
                    s += " + $perStep a cada $pageStep páginas"
                    if (includedPages != null && includedPages > 0) s += " além de $includedPages"
                }
                return s
            }
    }

    @Serializable
    data class Movement(
        val id: String,
        val kind: String = "",
        val amount: Int = 0,
        val balanceAfter: Int? = null,
        val source: String? = null,
        val analysisKind: String? = null,
        val taskLabel: String? = null,
        val note: String? = null,
        val userName: String? = null,
        val createdAt: Instant? = null,
    ) {
        val kindLabel: String
            get() = mapOf("GRANT" to "Crédito", "DEBIT" to "Uso", "REFUND" to "Devolução", "EXPIRE" to "Vencimento", "REVOKE" to "Estorno")[kind] ?: kind
    }

    companion object {
        fun credits(n: Int): String = if (n == 1) "1 crédito" else "${BR.integer(n)} créditos"
    }
}

/** UFs do Brasil (`UFS` do pacote compartilhado). */
object AccountUF {
    val all = listOf("AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI", "RJ", "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO")
}
