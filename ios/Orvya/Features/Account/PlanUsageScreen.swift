import OrvyaKit
import SwiftUI

/// Plano de uso, só para consulta: plano atual, situação da assinatura, limites e uso (usuários, processos
/// monitorados, nomes pesquisados e créditos do Assistente). Sem preços, contratação, troca de plano, faturas ou compra
/// de créditos no iOS (App Review 3.1.1).
struct PlanUsageScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<SubscriptionOverview>?
    @State private var credits: CaptainCredits?

    init() {}

    private var canManage: Bool { session.member?.can(.planManage) == true }

    var body: some View {
        Group {
            if canManage {
                if let loader {
                    OAsyncContent(loader) { o in AcctPlanContent(overview: o, credits: credits) }
                } else {
                    OLoadingView()
                }
            } else {
                AcctPlanContent(overview: nil, credits: credits)
            }
        }
        .refreshable {
            await loader?.load()
            await loadCredits()
            await session.refresh()
        }
        .task {
            if canManage, loader == nil {
                let service = PlanService(client: session.client)
                loader = Loader { try await service.overview() }
            }
            await loadCredits()
        }
        .accessibilityIdentifier("plan.screen")
    }

    private func loadCredits() async {
        guard session.me?.feature("captain") != false else { return }
        if let status = try? await CaptainService(client: session.client).status(), status.available {
            credits = status.credits
        }
    }
}

/// Conteúdo do plano: com a assinatura (administradores) ou só com os limites da sessão (`/auth/me › plan`).
private struct AcctPlanContent: View {
    let overview: SubscriptionOverview?
    let credits: CaptainCredits?
    @Environment(SessionStore.self) private var session

    var body: some View {
        AcctScroll {
            if overview?.tenant.readOnly == true || (overview == nil && session.me?.isReadOnly == true) {
                OBanner("O escritório está em modo somente leitura: as alterações ficam bloqueadas até a regularização da assinatura.",
                        tone: .warning, icon: .lock)
            }
            if let overview {
                AcctPlanSubscriptionCard(overview: overview)
            } else {
                AcctPlanSummaryCard()
            }
            AcctPlanUsageCard(overview: overview)
            if let credits, credits.total > 0 {
                AcctPlanCreditsCard(credits: credits)
            }
            AcctFootnote(session.member?.can(.planManage) == true
                ? "O plano e os limites são da assinatura do escritório. Mudanças no plano não são feitas pelo app."
                : "Para alterar o plano, fale com o administrador do escritório.")
        }
    }
}

/// Plano e situação da assinatura (administradores).
private struct AcctPlanSubscriptionCard: View {
    let overview: SubscriptionOverview
    @Environment(SessionStore.self) private var session

    var body: some View {
        let tz = session.acctTimeZone
        OSectionCard("Sua assinatura", icon: .creditCard) {
            VStack(alignment: .leading, spacing: 0) {
                if let s = overview.subscription {
                    AcctValueRow("Plano", value: s.plan.name)
                    ODivider()
                    AcctValueRow("Situação") { OBadge(s.statusLabel, tone: AcctPlanTone.of(s.status)) }
                    ODivider()
                    AcctValueRow("Ciclo", value: s.cycleLabel)
                    if s.isComplimentary {
                        ODivider()
                        AcctValueRow("Cobrança", value: "Assinatura de cortesia")
                    }
                    dates(s, tz: tz)
                    notes(s, tz: tz)
                } else {
                    AcctValueRow("Plano", value: overview.limits.planName ?? "—")
                    ODivider()
                    AcctValueRow("Situação") {
                        OBadge(overview.tenant.status == "TRIAL" ? "Teste grátis" : AcctPlanTone.tenantLabel(overview.tenant.status),
                               tone: AcctPlanTone.of(overview.tenant.status))
                    }
                    if let days = overview.tenant.trialDaysLeft {
                        ODivider()
                        AcctValueRow("Dias restantes do teste", value: String(days))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func dates(_ s: SubscriptionOverview.Subscription, tz: TimeZone) -> some View {
        ODivider()
        if s.status == "TRIAL" {
            AcctValueRow("Fim do teste", value: overview.tenant.trialEndsAt.map { BR.date($0, timeZone: tz) } ?? "A definir")
            if let days = overview.tenant.trialDaysLeft {
                ODivider()
                AcctValueRow("Dias restantes", value: String(days))
            }
        } else if let cancelAt = s.cancelAt {
            AcctValueRow("Acesso até", value: BR.date(cancelAt, timeZone: tz))
        } else if s.status == "CANCELED" {
            AcctValueRow("Cancelada em", value: BR.date(s.canceledAt, timeZone: tz))
        } else if s.status == "PENDING_PAYMENT" {
            AcctValueRow("Próxima renovação", value: "Após a ativação")
        } else {
            AcctValueRow("Próxima renovação", value: s.currentPeriodEnd.map { BR.date($0, timeZone: tz) } ?? "A definir")
        }
        if let start = s.currentPeriodStart, s.status != "PENDING_PAYMENT", s.status != "TRIAL" {
            ODivider()
            AcctValueRow("Período atual", value: "\(BR.date(start, timeZone: tz)) a \(BR.date(s.currentPeriodEnd, timeZone: tz))")
        }
    }

    @ViewBuilder
    private func notes(_ s: SubscriptionOverview.Subscription, tz: TimeZone) -> some View {
        if s.cancelScheduled, let cancelAt = s.cancelAt {
            OBanner("Cancelamento agendado: o acesso continua até \(BR.date(cancelAt, timeZone: tz)).", tone: .warning)
                .padding(.top, OSpace.md)
        }
        if s.hasScheduledChange {
            OBanner("Mudança agendada: \(s.pendingPlan?.name ?? s.plan.name) · \(SubscriptionOverview.cycleLabel(s.pendingCycle ?? s.cycle)) a partir de \(BR.date(s.pendingChangeAt, timeZone: tz)).",
                    tone: .primary)
                .padding(.top, OSpace.md)
        }
        if s.status == "PENDING_PAYMENT" {
            OBanner("A assinatura ainda não foi ativada.", tone: .warning).padding(.top, OSpace.md)
        }
    }
}

/// Plano da sessão (quem não administra o plano).
private struct AcctPlanSummaryCard: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        let me = session.me
        OSectionCard("Plano do escritório", icon: .creditCard) {
            VStack(alignment: .leading, spacing: 0) {
                AcctValueRow("Plano", value: me?.plan?.limits.planName ?? "—")
                if let status = me?.tenant?.subscriptionStatus ?? me?.tenant?.status {
                    ODivider()
                    AcctValueRow("Situação") { OBadge(AcctPlanTone.subscriptionLabel(status), tone: AcctPlanTone.of(status)) }
                }
                if let days = me?.tenant?.trialDaysLeft, me?.tenant?.status == "TRIAL" {
                    ODivider()
                    AcctValueRow("Dias restantes do teste", value: String(days))
                }
            }
        }
    }
}

/// Limites e uso, com as barras do web (amarela a partir de 90%).
private struct AcctPlanUsageCard: View {
    let overview: SubscriptionOverview?
    @Environment(SessionStore.self) private var session

    private struct Line: Identifiable {
        let id: String
        let label: String
        let icon: OIcon
        let used: Int
        let max: Double?
    }

    private var lines: [Line] {
        if let o = overview {
            return [
                Line(id: "users", label: "Usuários", icon: .users, used: o.usage.users, max: o.limits.maxUsers),
                Line(id: "lawsuits", label: "Processos monitorados", icon: .folder, used: o.usage.monitoredLawsuits, max: o.limits.monitoredLawsuits),
                Line(id: "names", label: "Nomes pesquisados nas publicações", icon: .bullhorn, used: o.usage.publicationNames, max: o.limits.publicationNames),
            ]
        }
        guard let plan = session.me?.plan else { return [] }
        return [
            Line(id: "users", label: "Usuários", icon: .users, used: plan.usage.users, max: plan.limits.maxUsers),
            Line(id: "lawsuits", label: "Processos monitorados", icon: .folder, used: plan.usage.monitoredLawsuits, max: plan.limits.monitoredLawsuits),
            Line(id: "names", label: "Nomes pesquisados nas publicações", icon: .bullhorn, used: plan.usage.publicationNames, max: plan.limits.publicationNames),
        ]
    }

    private var suspended: Int? { overview?.usage.suspendedMonitorings ?? session.me?.plan?.usage.suspendedMonitorings }

    var body: some View {
        OSectionCard("Limites e uso", icon: .chartBar) {
            if lines.isEmpty {
                Text("Os limites do plano não estão disponíveis no momento.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            } else {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    ForEach(lines) { line in AcctUsageLine(label: line.label, icon: line.icon, used: line.used, max: line.max) }
                    if let suspended, suspended > 0 {
                        OBanner("\(BR.integer(suspended)) \(suspended == 1 ? "monitoramento suspenso" : "monitoramentos suspensos") por falta de vagas no plano.", tone: .warning)
                    }
                }
            }
        }
    }
}

/// Uma linha de uso: rótulo, "x de y" e a barra.
struct AcctUsageLine: View {
    let label: String
    var icon: OIcon?
    let used: Int
    let max: Double?

    var body: some View {
        let ratio = SubscriptionOverview.ratio(used: used, max: max)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: OSpace.sm) {
                if let icon { IconView(icon, size: 15).foregroundStyle(Color.oTextMuted) }
                Text(label).font(.oSubheadline).foregroundStyle(Color.oText)
                Spacer(minLength: OSpace.sm)
                Text(valueText).font(.oSubheadlineMedium).foregroundStyle(Color.oText).monospacedDigit()
            }
            if let ratio {
                OProgressBar(value: ratio, tone: ratio >= 1 ? .danger : ratio >= 0.9 ? .warning : .primary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var valueText: String {
        guard let max else { return "\(BR.integer(used)) · ilimitado" }
        if max <= 0 { return "Não incluído" }
        return "\(BR.integer(used)) de \(BR.integer(Int(max)))"
    }
}

/// Créditos do Assistente no mês (só leitura).
private struct AcctPlanCreditsCard: View {
    let credits: CaptainCredits

    var body: some View {
        OSectionCard("Créditos do Assistente", icon: .captain, trailing: {
            if credits.blocked {
                OBadge("Esgotados", tone: .danger)
            } else if credits.low {
                OBadge("Acabando", tone: .warning)
            }
        }) {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                HStack {
                    Text("Usados no mês").font(.oSubheadline).foregroundStyle(Color.oText)
                    Spacer()
                    Text("\(CaptainCredits.format(credits.used)) de \(CaptainCredits.format(credits.total))")
                        .font(.oSubheadlineMedium).foregroundStyle(Color.oText).monospacedDigit()
                }
                OProgressBar(value: credits.total > 0 ? credits.used / credits.total : 0,
                             tone: credits.blocked ? .danger : credits.low ? .warning : .captain)
                Text(credits.blocked ? "O Assistente volta a responder no início do próximo mês."
                     : "Restam \(CaptainCredits.label(credits.left)) neste mês.")
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        }
    }
}

/// Tons e rótulos das situações do plano.
enum AcctPlanTone {
    static func of(_ status: String) -> OTone {
        switch status {
        case "ACTIVE": .success
        case "TRIAL": .primary
        case "PENDING_PAYMENT", "PAST_DUE": .warning
        case "SUSPENDED": .danger
        default: .neutral
        }
    }

    static func tenantLabel(_ status: String) -> String {
        ["ACTIVE": "Ativo", "TRIAL": "Em teste", "SUSPENDED": "Suspenso", "CANCELED": "Cancelado", "PENDING_PAYMENT": "Aguardando ativação",
         "PAST_DUE": "Pendente"][status] ?? status
    }

    static func subscriptionLabel(_ status: String) -> String {
        SubscriptionOverview.Subscription.statusLabels[status] ?? tenantLabel(status)
    }
}
