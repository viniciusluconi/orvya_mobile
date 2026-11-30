@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.account.data

import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonElement
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.get
import net.orvya.kit.intValue
import net.orvya.kit.isNull
import net.orvya.kit.objectValue
import net.orvya.kit.stringValue

// Configurações › Integrações: ODSign (`backend/app/Modules/Odsign`) e o credenciamento de cobranças por conta financeira
// (`backend/app/Modules/Asaas/TenantAsaasController`).

/** `GET /odsign/connection`. */
@Serializable
data class IntegrationOdsignConnection(
    val connected: Boolean = false,
    /** `ACTIVE`, `ACCOUNT_INACTIVE`, `RECONNECT_REQUIRED`, `REVOKED` ou `null` (não conectada). */
    val status: String? = null,
    val statusLabel: String? = null,
    val canManage: Boolean = false,
    val oauthAvailable: Boolean? = null,
    val appUrl: String? = null,
    val autoArchive: Boolean? = null,
    val lastSyncAt: Instant? = null,
    val account: Account? = null,
    /** Plano no ODSign (leitura do `GET /api/v1/account` do ODSign), sem esquema fixo. */
    val plan: JsonElement? = null,
    val reason: String? = null,
    val connectedAs: Person? = null,
    val connectedBy: ConnectedBy? = null,
    val connectedAt: Instant? = null,
    val lastCheckedAt: Instant? = null,
    val lastError: String? = null,
    val message: String? = null,
    val revokedOnOdsign: Boolean? = null,
) {
    @Serializable
    data class Account(val id: String? = null, val name: String = "")

    @Serializable
    data class Person(val name: String = "", val email: String? = null, val roleLabel: String? = null)

    @Serializable
    data class ConnectedBy(val id: String? = null, val name: String = "")

    /** Uso do mês no plano ("x de y no mês", "ilimitado", "não incluído"). */
    data class PlanUsageLine(val label: String, val text: String, val fraction: Double?)

    val needsReconnect: Boolean get() = status == "RECONNECT_REQUIRED" || status == "REVOKED"
    val stopped: Boolean get() = status != null && status != "ACTIVE"

    val planName: String? get() = plan["plan"]["name"].stringValue
    val planStatusLabel: String? get() = plan["plan"]["status_label"].stringValue
    val planUntil: Instant? get() = plan["plan"]["until"].stringValue?.let { OrvyaInstant.parse(it) }
    val planLink: String? get() = plan["links"]["plan"].stringValue?.takeIf { it.startsWith("http") }

    val planUsage: List<PlanUsageLine>
        get() {
            val usage = plan["usage"]
            return listOf("envelopes" to "Envelopes", "whatsapp" to "Envios por WhatsApp", "sms" to "Envios por SMS").mapNotNull { (key, label) ->
                val u = usage[key]
                if (u.objectValue == null) return@mapNotNull null
                val used = u["used"].intValue ?: 0
                if (u["limit"].isNull) return@mapNotNull PlanUsageLine(label, "$used no mês · ilimitado", null)
                val limit = u["limit"].intValue
                if (limit == null || limit <= 0) return@mapNotNull PlanUsageLine(label, "Não incluído no plano", null)
                PlanUsageLine(label, "$used de $limit no mês", minOf(1.0, used.toDouble() / limit))
            }
        }
}

/** `POST /odsign/oauth/start`. */
@Serializable
data class IntegrationOdsignStart(val attemptId: String = "", val authorizeUrl: String = "")

/** `GET /odsign/oauth/attempts/{id}`. */
@Serializable
data class IntegrationOdsignAttempt(
    val id: String,
    /** `PENDING`, `CONFIRM`, `CONNECTED`, `CANCELED` ou `FAILED`. */
    val status: String = "",
    val mode: String? = null,
    val code: String? = null,
    val message: String? = null,
    val result: Result? = null,
) {
    @Serializable
    data class Result(val accountName: String? = null, val planName: String? = null, val userName: String? = null, val previousAccountName: String? = null)

    val isPending: Boolean get() = status == "PENDING"
}

/** `POST /odsign/sync`. */
@Serializable
data class IntegrationSyncResult(val imported: Int = 0, val updated: Int = 0)

/** Conta financeira (`GET /financial/accounts`), só o que as Integrações usam. */
@Serializable
data class IntegrationFinancialAccount(
    val id: String,
    val name: String = "",
    val isActive: Boolean? = null,
    val chargeEnabled: Boolean? = null,
    val chargeStatus: String? = null,
    val chargeProvider: String? = null,
) {
    val label: String
        get() {
            var s = name
            if (chargeEnabled == true) s += " · credenciada" else if (chargeStatus == "WEBHOOK_PENDING") s += " · credenciamento pendente"
            if (isActive == false) s += " (inativa)"
            return s
        }

    companion object {
        /** A credenciada, a pendente, a primeira ativa ou a primeira (como o web). */
        fun preferred(list: List<IntegrationFinancialAccount>): IntegrationFinancialAccount? =
            list.firstOrNull { it.chargeEnabled == true } ?: list.firstOrNull { it.chargeStatus == "WEBHOOK_PENDING" }
                ?: list.firstOrNull { it.isActive != false } ?: list.firstOrNull()
    }
}

/** `GET /financial/accounts/{id}/charge-provider`. */
@Serializable
data class IntegrationChargeProvider(
    val accountId: String = "",
    val accountName: String? = null,
    /** `ASAAS`, `EFI` ou `null`. */
    val provider: String? = null,
    val enabled: Boolean = false,
    val environment: String? = null,
    val keyMasked: String? = null,
    val walletId: String? = null,
    val status: String? = null,
    val webhookUrl: String? = null,
    val lastEventAt: Instant? = null,
    val credentialedAt: Instant? = null,
) {
    val providerLabel: String? get() = provider?.let { mapOf("ASAAS" to "Asaas", "EFI" to "Efí Bank")[it] ?: it }
    val environmentLabel: String? get() = environment?.let { mapOf("SANDBOX" to "Sandbox", "PRODUCTION" to "Produção", "SIMULATED" to "Simulado")[it] ?: it }

    val statusLabel: String?
        get() {
            val s = status ?: return null
            if (provider == "EFI") return mapOf("ACTIVE" to "Ativa", "ERROR" to "Erro na integração")[s] ?: s
            return mapOf("ACTIVE" to "Webhook ativo", "WEBHOOK_PENDING" to "Webhook pendente de cadastro manual", "ERROR" to "Erro na integração")[s] ?: s
        }
}

/** `POST …/charge-provider/webhook/verify`. */
@Serializable
data class IntegrationWebhookStatus(val status: String = "")
