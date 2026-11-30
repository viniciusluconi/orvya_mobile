import OrvyaKit
import SwiftUI

/// Plano de uso (só `plan.manage`): situação da assinatura e do teste, limites e uso, e as faturas em consulta.
/// Sem preços, contratação, troca de plano, reativação ou pagamento no iOS (App Review 3.1.1): esses passos ficam no
/// Orvya pelo navegador, sem link a partir do app.
struct PlanUsageView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var state: LoadState<SubscriptionOverview> = .idle
    @State private var invoices: LoadState<[SubscriptionInvoice]> = .idle
    @State private var filter: InvoiceFilter = .all
    @State private var search = ""
    @State private var showCancel = false
    @State private var confirmUndoChange = false
    @State private var runner = ActionRunner()

    init() {}

    private var service: PlanService { PlanService(client: session.client) }

    var body: some View {
        Group {
            if session.member?.can(.planManage) != true {
                EmptyStateView(title: "Acesso restrito", message: "Somente administradores do escritório consultam o plano de uso.", systemImage: "lock")
            } else {
                AccountLoadView(state: state, retry: load) { o in
                    list(o)
                }
            }
        }
        .navigationTitle("Plano de uso")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard session.member?.can(.planManage) == true, state.value == nil else { return }
            state = .loading
            await load()
        }
        .task(id: state.value?.subscription?.status) {
            // Como o web: enquanto aguarda o pagamento, a situação é consultada de novo a cada 10 s.
            while !Task.isCancelled, state.value?.subscription?.status == "PENDING_PAYMENT" {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if Task.isCancelled { return }
                await load()
            }
        }
        .sheet(isPresented: $showCancel) { PlanCancelSheet { Task { await load() } } }
        .confirmationDialog("Cancelar a mudança agendada?", isPresented: $confirmUndoChange, titleVisibility: .visible) {
            Button("Cancelar mudança", role: .destructive) {
                Task {
                    let ok = await runner.perform(toasts, success: "Mudança agendada cancelada.") { _ in try await service.cancelScheduledChange() }
                    if ok { await load() }
                }
            }
            Button("Manter", role: .cancel) {}
        } message: {
            Text("O plano e o ciclo atuais continuam na renovação.")
        }
    }

    @ViewBuilder
    private func list(_ o: SubscriptionOverview) -> some View {
        let tz = session.me?.timeZone ?? .saoPaulo
        List {
            Group {
                if o.mode == "SIMULATED" || o.mode == "SANDBOX" {
                    Section {
                        BannerView(text: o.mode == "SIMULATED" ? "Ambiente de demonstração: as faturas são simuladas." : "Ambiente sandbox: as faturas são de teste.", tone: .info, systemImage: "testtube.2")
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                    .listRowBackground(Color.clear)
                }
                if o.tenant.readOnly {
                    Section {
                        BannerView(text: "O escritório está em modo somente leitura. A regularização da assinatura é feita no Orvya pelo navegador.", tone: .warning, systemImage: "lock")
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                    .listRowBackground(Color.clear)
                }
                if let overdue = o.overdueInvoice {
                    Section {
                        NavigationLink { InvoiceDetailView(invoice: overdue) } label: {
                            Label("Fatura vencida em \(BR.date(overdue.dueDate, timeZone: .saoPaulo)): \(overdue.title).", systemImage: "exclamationmark.triangle")
                                .font(.orvya(.subheadline))
                                .foregroundStyle(Color.statusDanger)
                        }
                    }
                }
                subscriptionSection(o, tz: tz)
                usageSection(o)
                invoicesSection(tz: tz)
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .refreshable { await load() }
        .orvyaSearch(text: $search, prompt: "Buscar fatura")
        .accessibilityIdentifier("account.lista")
    }

    @ViewBuilder
    private func subscriptionSection(_ o: SubscriptionOverview, tz: TimeZone) -> some View {
        if let s = o.subscription {
            Section {
                LabeledContent("Situação") { StatusBadge(text: s.statusLabel, tone: Self.tone(s.status)) }
                LabeledContent("Plano", value: s.plan.name)
                LabeledContent("Ciclo", value: s.cycleLabel)
                if s.isComplimentary { LabeledContent("Cobrança", value: "Assinatura de cortesia") }
                if s.status == "TRIAL" {
                    LabeledContent("Fim do teste", value: o.tenant.trialEndsAt.map { BR.date($0, timeZone: tz) } ?? "A definir")
                    if let days = o.tenant.trialDaysLeft { LabeledContent("Dias restantes", value: String(days)) }
                } else if let cancelAt = s.cancelAt {
                    LabeledContent("Acesso até", value: BR.date(cancelAt, timeZone: tz))
                } else if s.status == "CANCELED" {
                    LabeledContent("Cancelada em", value: BR.date(s.canceledAt, timeZone: tz))
                } else if s.status == "PENDING_PAYMENT" {
                    LabeledContent("Próxima renovação", value: "Após pagamento")
                } else {
                    LabeledContent("Próxima renovação", value: s.currentPeriodEnd.map { BR.date($0, timeZone: tz) } ?? "A definir")
                }
                if let start = s.currentPeriodStart, s.status != "PENDING_PAYMENT" {
                    LabeledContent("Período", value: "\(BR.date(start, timeZone: tz)) a \(BR.date(s.currentPeriodEnd, timeZone: tz))")
                }
                if s.status == "PENDING_PAYMENT" {
                    Text(o.openInvoice != nil ? "A contratação foi registrada. A primeira fatura precisa ser paga para ativar o plano." : "A primeira fatura está sendo preparada. A situação é atualizada automaticamente.")
                        .font(.orvya(.footnote)).foregroundStyle(.secondary)
                }
                if s.cancelScheduled, let cancelAt = s.cancelAt {
                    Text("Cancelamento agendado: o acesso continua até \(BR.date(cancelAt, timeZone: tz)).").font(.orvya(.footnote)).foregroundStyle(Color.statusWarning)
                }
                if s.hasScheduledChange {
                    Text("Mudança agendada: \(s.pendingPlan?.name ?? s.plan.name) · \(SubscriptionOverview.cycleLabel(s.pendingCycle ?? s.cycle)) a partir de \(BR.date(s.pendingChangeAt, timeZone: tz)).")
                        .font(.orvya(.footnote))
                    Button("Cancelar mudança agendada") { confirmUndoChange = true }
                        .disabled(runner.isRunning)
                        .accessibilityIdentifier("plan.undoChange")
                }
                if s.canCancel {
                    Button("Cancelar assinatura", role: .destructive) { showCancel = true }
                        .accessibilityIdentifier("plan.cancel")
                }
            } header: {
                Text("Sua assinatura")
            } footer: {
                Text("Contratação, troca de plano e pagamento das faturas são feitos no Orvya pelo navegador.")
            }
        } else {
            Section("Sua assinatura") {
                LabeledContent("Situação", value: o.tenant.status == "TRIAL" ? "Teste grátis" : o.tenant.status)
                if let days = o.tenant.trialDaysLeft { LabeledContent("Dias restantes do teste", value: String(days)) }
            }
        }
    }

    private func usageSection(_ o: SubscriptionOverview) -> some View {
        Section("Limites e uso") {
            usageRow("Usuários", used: o.usage.users, max: o.limits.maxUsers)
            usageRow("Processos monitorados", used: o.usage.monitoredLawsuits, max: o.limits.monitoredLawsuits)
            if let suspended = o.usage.suspendedMonitorings, suspended > 0 {
                LabeledContent("Monitoramentos suspensos", value: BR.integer(suspended))
            }
            usageRow("Nomes de publicação", used: o.usage.publicationNames, max: o.limits.publicationNames)
        }
    }

    private func usageRow(_ label: String, used: Int, max: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(label, value: max.map { "\(BR.integer(used)) de \(BR.integer(Int($0)))" } ?? BR.integer(used))
            if let ratio = SubscriptionOverview.ratio(used: used, max: max) {
                ProgressView(value: ratio)
                    .tint(ratio >= 0.9 ? Color.statusWarning : Color.brandPrimary)
                    .accessibilityLabel(label)
            }
        }
    }

    @ViewBuilder
    private func invoicesSection(tz: TimeZone) -> some View {
        Section {
            Picker("Faturas", selection: $filter) {
                ForEach(InvoiceFilter.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            switch invoices {
            case .idle, .loading:
                ProgressView()
            case let .failed(error):
                ErrorStateView(error: error) { await loadInvoices() }
            case let .loaded(all):
                let shown = filter.apply(all, search: search)
                if shown.isEmpty {
                    Text(all.isEmpty ? "Nenhuma fatura." : "Nenhuma fatura encontrada.").foregroundStyle(.secondary)
                }
                ForEach(shown) { i in
                    NavigationLink { InvoiceDetailView(invoice: i) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(i.title).lineLimit(2)
                                Text("Vencimento \(BR.date(i.dueDate, timeZone: .saoPaulo))\(i.paidAt.map { " · pago em \(BR.date($0, timeZone: tz))" } ?? "")")
                                    .font(.orvya(.caption)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            StatusBadge(text: i.statusLabel, tone: Self.invoiceTone(i.status))
                        }
                    }
                    .accessibilityIdentifier("plan.invoice.\(i.id)")
                }
            }
        } header: {
            Text("Faturas")
        }
    }

    static func tone(_ status: String) -> StatusTone {
        switch status {
        case "ACTIVE": .success
        case "TRIAL": .info
        case "PENDING_PAYMENT", "PAST_DUE": .warning
        case "SUSPENDED", "CANCELED": .danger
        default: .neutral
        }
    }

    static func invoiceTone(_ status: String) -> StatusTone {
        switch status {
        case "CONFIRMED", "RECEIVED", "RECEIVED_IN_CASH": .success
        case "PENDING", "AWAITING_RISK_ANALYSIS": .warning
        case "OVERDUE": .danger
        default: .neutral
        }
    }

    private func load() async {
        state = await accountFetch(state) { try await service.overview() }
        await loadInvoices()
    }

    private func loadInvoices() async {
        invoices = await accountFetch(invoices) { try await service.invoices() }
    }
}

/// Motivo* e detalhes (até 1000). O cancelamento vale no fim do período.
struct PlanCancelSheet: View {
    let onDone: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var detail = ""
    @State private var runner = ActionRunner()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Picker("Motivo", selection: $reason) {
                            Text("Selecione").tag("")
                            ForEach(SubscriptionOverview.cancelReasons, id: \.self) { Text($0).tag($0) }
                        }
                        .accessibilityIdentifier("plan.cancel.reason")
                        FieldErrorText(message: runner.message(for: "reason"))
                        TextField("Detalhes", text: $detail, axis: .vertical)
                            .lineLimit(3...8)
                        FieldErrorText(message: runner.message(for: "detail"))
                    } footer: {
                        Text("O cancelamento vale no fim do período já pago. Até lá, o escritório continua com acesso.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Cancelar assinatura")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Voltar") { dismiss() }.disabled(runner.isRunning) }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Cancelar assinatura", role: .destructive, isEnabled: !reason.isEmpty && detail.count <= 1000,
                               isLoading: runner.isRunning, identifier: "account.salvar") {
                Task { await save() }
            }
        }
    }

    private func save() async {
        var result: SubscriptionCancelResult?
        let ok = await runner.run { _ in result = try await PlanService(client: session.client).cancel(reason: reason, detail: detail) }
        if ok {
            let tz = session.me?.timeZone ?? .saoPaulo
            toasts.success(result?.cancelAt.map { "Cancelamento agendado. O acesso continua até \(BR.date($0, timeZone: tz))." } ?? "Assinatura cancelada.")
            await session.refresh()
            onDone()
            dismiss()
        } else if let e = runner.error, e.fieldMessages.isEmpty {
            toasts.error(e.userMessage)
        }
    }
}

/// Fatura do plano em consulta (sem valor nem link de pagamento).
struct InvoiceDetailView: View {
    let id: String
    private let initial: SubscriptionInvoice?

    @Environment(SessionStore.self) private var session
    @State private var state: LoadState<SubscriptionInvoice> = .idle

    init(id: String) {
        self.id = id
        initial = nil
    }

    init(invoice: SubscriptionInvoice) {
        id = invoice.id
        initial = invoice
    }

    var body: some View {
        AccountLoadView(state: state, retry: load) { i in
            let tz = session.me?.timeZone ?? .saoPaulo
            List {
                Group {
                    Section {
                        LabeledContent("Descrição", value: i.title)
                        LabeledContent("Tipo", value: i.kindLabel)
                        LabeledContent("Vencimento", value: BR.date(i.dueDate, timeZone: .saoPaulo))
                        LabeledContent("Situação") { StatusBadge(text: i.statusLabel, tone: PlanUsageView.invoiceTone(i.status)) }
                        InfoRow(label: "Forma", value: i.billingTypeLabel)
                        InfoRow(label: "Pago em", value: i.paidAt.map { BR.dateTime($0, timeZone: tz) })
                        InfoRow(label: "Cancelada em", value: i.canceledAt.map { BR.dateTime($0, timeZone: tz) })
                        InfoRow(label: "Emissão", value: i.issuanceLabel)
                        InfoRow(label: "Criada em", value: i.createdAt.map { BR.dateTime($0, timeZone: tz) })
                    }
                    if let reason = i.failureReason?.nilIfBlank {
                        Section("Observação") { Text(reason) }
                    }
                    if i.simulated == true {
                        Section { Text("Fatura simulada (ambiente de demonstração).").font(.orvya(.footnote)).foregroundStyle(.secondary) }
                    }
                    if i.isOpen {
                        Section {
                            Text("O pagamento das faturas do Orvya é feito pelo navegador, no Plano de uso.").font(.orvya(.footnote)).foregroundStyle(.secondary)
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .refreshable { await load() }
        }
        .navigationTitle("Fatura")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let initial, state.value == nil { state = .loaded(initial) }
            if state.value == nil { state = .loading; await load() }
        }
    }

    private func load() async {
        guard session.member?.can(.planManage) == true else {
            state = .failed(APIError.server(status: 403, code: "FORBIDDEN", message: "Somente administradores do escritório consultam as faturas do plano.", fieldErrors: [], requestId: nil))
            return
        }
        let invoiceId = id
        state = await accountFetch(state) { try await PlanService(client: session.client).invoice(id: invoiceId) }
    }
}
