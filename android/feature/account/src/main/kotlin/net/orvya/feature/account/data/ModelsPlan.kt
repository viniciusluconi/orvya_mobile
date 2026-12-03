@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.account.data

import java.text.Normalizer
import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import net.orvya.kit.BR
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.nilIfBlank

// Plano de uso (`backend/app/Modules/Subscription`): situação da assinatura, limites, uso e faturas em modo consulta.
// O app não mostra preços nem oferece contratação, troca de plano, reativação ou pagamento (regra das lojas): os valores
// que a API envia não são lidos.

/** Fatura da plataforma (`SubscriptionService::invoiceView`). */
@Serializable
data class SubscriptionInvoice(
    val id: String,
    val kind: String = "",
    val description: String? = null,
    val dueDate: Instant? = null,
    val status: String = "",
    val billingType: String? = null,
    val paidAt: Instant? = null,
    val failureReason: String? = null,
    val canceledAt: Instant? = null,
    val createdAt: Instant? = null,
    val simulated: Boolean? = null,
    val issuanceStatus: String? = null,
) {
    val title: String get() = description.nilIfBlank ?: kindLabels[kind] ?: kind
    val kindLabel: String get() = kindLabels[kind] ?: kind
    val statusLabel: String get() = statusLabels[status] ?: status
    val isOpen: Boolean get() = status in listOf("PENDING", "OVERDUE", "AWAITING_RISK_ANALYSIS")
    val isPaid: Boolean get() = status in listOf("CONFIRMED", "RECEIVED", "RECEIVED_IN_CASH")

    val billingTypeLabel: String?
        get() = billingType?.let { mapOf("PIX" to "PIX", "BOLETO" to "Boleto", "CREDIT_CARD" to "Cartão de crédito", "UNDEFINED" to "Página de pagamento")[it] ?: it }

    val issuanceLabel: String?
        get() = issuanceStatus?.let { mapOf("ISSUED" to "Emitida", "VERIFYING" to "Em emissão", "FAILED" to "Falhou na emissão")[it] ?: it }

    companion object {
        val kindLabels = mapOf("SUBSCRIPTION" to "Assinatura", "PRORATION" to "Pro-rata", "MANUAL" to "Avulsa", "AI_CREDITS" to "Créditos de IA")
        val statusLabels = mapOf(
            "PENDING" to "Em aberto", "AWAITING_RISK_ANALYSIS" to "Em análise", "CONFIRMED" to "Confirmada", "RECEIVED" to "Recebida",
            "RECEIVED_IN_CASH" to "Recebida em dinheiro", "OVERDUE" to "Vencida", "REFUND_REQUESTED" to "Estorno solicitado",
            "REFUND_IN_PROGRESS" to "Estorno em andamento", "REFUNDED" to "Estornada", "CHARGEBACK_REQUESTED" to "Chargeback",
            "CHARGEBACK_DISPUTE" to "Disputa de chargeback", "AWAITING_CHARGEBACK_REVERSAL" to "Aguardando reversão", "CANCELED" to "Cancelada",
        )
    }
}

/** `GET /subscription`. */
@Serializable
data class SubscriptionOverview(
    val mode: String? = null,
    val tenant: Tenant = Tenant(),
    val subscription: Subscription? = null,
    val limits: PlanLimitsInfo = PlanLimitsInfo(),
    val usage: PlanUsageInfo = PlanUsageInfo(),
    val openInvoice: SubscriptionInvoice? = null,
    val overdueInvoice: SubscriptionInvoice? = null,
) {
    @Serializable
    data class Tenant(
        val id: String = "",
        val name: String = "",
        val status: String = "",
        val trialEndsAt: Instant? = null,
        val trialDaysLeft: Int? = null,
        val readOnly: Boolean = false,
        val suspendedReason: String? = null,
    )

    @Serializable
    data class Subscription(
        val id: String,
        val status: String = "",
        val cycle: String = "",
        val billingType: String? = null,
        val isComplimentary: Boolean = false,
        val currentPeriodStart: Instant? = null,
        val currentPeriodEnd: Instant? = null,
        val cancelAt: Instant? = null,
        val canceledAt: Instant? = null,
        val cancelReason: String? = null,
        val pendingPlan: PlanRef? = null,
        val pendingCycle: String? = null,
        val pendingChangeAt: Instant? = null,
        val plan: PlanRef = PlanRef(),
    ) {
        @Serializable
        data class PlanRef(val id: String? = null, val code: String = "", val name: String = "")

        val statusLabel: String get() = statusLabels[status] ?: status
        val cycleLabel: String get() = cycleLabel(cycle)
        val hasScheduledChange: Boolean get() = pendingPlan != null || pendingCycle != null
        val cancelScheduled: Boolean get() = cancelAt != null && status != "CANCELED"
        /** Cancelar é permitido em qualquer situação ativa, sem cancelamento já agendado. */
        val canCancel: Boolean get() = status !in listOf("CANCELED", "PENDING_PAYMENT", "TRIAL") && cancelAt == null && !isComplimentary

        companion object {
            val statusLabels = mapOf(
                "TRIAL" to "Teste grátis", "PENDING_PAYMENT" to "Aguardando pagamento", "ACTIVE" to "Ativa", "PAST_DUE" to "Inadimplente",
                "SUSPENDED" to "Suspensa", "CANCELED" to "Cancelada",
            )
        }
    }

    companion object {
        fun cycleLabel(cycle: String): String = mapOf("MONTHLY" to "Mensal", "YEARLY" to "Anual")[cycle] ?: cycle

        /** Uso de um limite em fração (0–1), quando o limite é positivo. */
        fun ratio(used: Int, max: Double?): Double? {
            if (max == null || max <= 0) return null
            return minOf(1.0, used / max)
        }

        /** Motivos do cancelamento (`CANCEL_REASONS`). */
        val cancelReasons = listOf("Preço", "Não estou usando", "Mudança para outro sistema", "Encerramento do escritório", "Outro")
    }
}

/** `POST /subscription/cancel`. */
@Serializable
data class SubscriptionCancelResult(val status: String? = null, val cancelAt: Instant? = null)

/** Filtro da tabela de faturas (Todas, Em aberto, Pagas) e busca pela descrição. */
enum class InvoiceFilter(val label: String) {
    ALL("Todas"), OPEN("Em aberto"), PAID("Pagas");

    fun apply(list: List<SubscriptionInvoice>, search: String): List<SubscriptionInvoice> {
        val q = fold(search.trim())
        return list.filter { i ->
            when (this) {
                ALL -> true
                OPEN -> i.isOpen
                PAID -> i.isPaid
            }
        }.filter { i -> q.isEmpty() || fold("${i.title} ${i.statusLabel}").contains(q) }
    }

    companion object {
        /** Sem acentos e em minúsculas (o `folding(.caseInsensitive, .diacriticInsensitive)` do iOS). */
        fun fold(s: String): String =
            Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "").lowercase(BR.locale)
    }
}
