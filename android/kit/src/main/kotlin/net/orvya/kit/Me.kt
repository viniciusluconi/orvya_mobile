@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.kit

import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

@Serializable
enum class AccessProfile(val label: String) {
    @SerialName("COLLABORATOR") COLLABORATOR("Colaborador"),
    @SerialName("SUPERVISED_LAWYER") SUPERVISED_LAWYER("Advogado supervisionado"),
    @SerialName("AUTONOMOUS_LAWYER") AUTONOMOUS_LAWYER("Advogado com autonomia"),
    @SerialName("COORDINATOR") COORDINATOR("Coordenador");

    val raw: String get() = name
}

@Serializable
enum class PlatformRole {
    @SerialName("NONE") NONE,
    @SerialName("SUPPORT") SUPPORT,
    @SerialName("SUPER_ADMIN") SUPER_ADMIN,
}

/** Vínculo da pessoa com o escritório atual (matriz de permissões do `@orvya/shared`). */
@Serializable
data class MemberContext(
    val userId: String,
    val profile: AccessProfile = AccessProfile.COLLABORATOR,
    val isAdmin: Boolean = false,
    val canAccessFinancial: Boolean = false,
    val canAccessHonoraries: Boolean = false,
    val teamIds: List<String>? = null,
)

@Serializable
data class Me(
    val sessionKind: String = "APP",
    val user: User,
    val tenant: Tenant? = null,
    val membership: MemberContext? = null,
    val memberships: List<MembershipSummary> = emptyList(),
    val impersonation: Impersonation? = null,
    val plan: Plan? = null,
    val features: Map<String, Boolean> = emptyMap(),
    val appVersion: String? = null,
    val preferences: Preferences? = null,
) {
    @Serializable
    data class User(
        val id: String,
        val name: String = "",
        val nickname: String? = null,
        val email: String = "",
        val welcomeOabPending: Boolean? = null,
        val platformRole: PlatformRole = PlatformRole.NONE,
        val platformAreas: List<String> = emptyList(),
        val isPrimarySuperAdmin: Boolean = false,
        val hasPhoto: Boolean = false,
        val hasPassword: Boolean? = null,
        val phone: String? = null,
        val phoneVerifiedAt: Instant? = null,
        val google: ExternalLink? = null,
        /** ID Apple ligado (só exibido; o login com a Apple é do iPhone). */
        val apple: ExternalLink? = null,
    ) {
        val displayName: String get() = nickname?.takeIf { it.isNotEmpty() } ?: name

        fun hasPlatformArea(area: PlatformArea) = isPrimarySuperAdmin || platformAreas.contains(area.raw)
        val isPlatformStaff: Boolean get() = platformRole != PlatformRole.NONE
        /** SUPPORT só lê o painel (e responde no Atendimento). */
        val canWritePlatform: Boolean get() = platformRole == PlatformRole.SUPER_ADMIN
    }

    /** Conta externa ligada ao usuário (Google ou ID Apple): e-mail informado pelo provedor e data do vínculo. */
    @Serializable
    data class ExternalLink(val email: String? = null, val linkedAt: Instant? = null)

    @Serializable
    data class Tenant(
        val id: String,
        val name: String = "",
        val status: String? = null,
        val trialEndsAt: Instant? = null,
        val trialDaysLeft: Int? = null,
        val readOnly: Boolean = false,
        val subscriptionStatus: String? = null,
    )

    @Serializable
    data class MembershipSummary(val tenantId: String, val tenantName: String = "", val tenantStatus: String = "") {
        val id: String get() = tenantId
    }

    @Serializable
    data class Impersonation(val by: String = "", val mode: String = "", val endsAt: Instant? = null, val reason: String? = null)

    @Serializable
    data class Plan(val limits: Limits = Limits(), val usage: Usage = Usage()) {
        @Serializable
        data class Limits(
            val planCode: String? = null,
            val planName: String? = null,
            val features: Map<String, Boolean>? = null,
            val maxUsers: Double? = null,
            val monitoredLawsuits: Double? = null,
            val publicationNames: Double? = null,
        )

        @Serializable
        data class Usage(
            val suspendedMonitorings: Int? = null,
            val users: Int = 0,
            val monitoredLawsuits: Int = 0,
            val publicationNames: Int = 0,
        )
    }

    @Serializable
    data class Preferences(
        val timezone: String? = null,
        val notificationPrefs: JsonElement? = null,
        val widgetsConfig: Map<String, Boolean>? = null,
        val icalToken: String? = null,
    )

    val isPortal: Boolean get() = sessionKind == "PORTAL"

    /** A mesma identidade do `identityOf` do web, enviada em `X-Orvya-Context`. */
    val contextIdentity: String
        get() = JsonArray(
            listOf(
                JsonPrimitive(user.id),
                tenant?.let { JsonPrimitive(it.id) } ?: JsonNull,
                JsonPrimitive(sessionKind),
                impersonation?.let { JsonPrimitive(it.mode) } ?: JsonNull,
            ),
        ).toString()

    /** Como `perms.feature` do web: ausente vale incluída (`!== false`). */
    fun feature(key: String): Boolean = features[key] != false

    /** Chaves que só valem quando o servidor manda `true` (chat de suporte, Atendimento, aceite do WhatsApp). */
    fun flag(key: String): Boolean = features[key] == true

    /** Fuso das preferências (padrão do Orvya: America/Sao_Paulo). */
    val timeZone: ZoneId get() = preferences?.timezone?.let { runCatching { ZoneId.of(it) }.getOrNull() } ?: SaoPaulo

    /** Escritório em modo somente leitura (teste encerrado, suspenso ou cancelado). */
    val isReadOnly: Boolean get() = tenant?.readOnly == true || impersonation?.mode == "READ_ONLY"
}
