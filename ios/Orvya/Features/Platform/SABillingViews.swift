import OrvyaKit
import SwiftUI

// Super Admin › Cobranças: faturas (detalhe, PIX, reenvio, recebimento, vencimento, estorno, cancelamento) e inadimplência.

struct SABillingView: View {
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("Lista", selection: $tab) {
                Text("Faturas").tag(0)
                Text("Inadimplência").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
            if tab == 0 { SAInvoicesListView() } else { SADunningView() }
        }
        .navigationTitle("Cobranças")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SAInvoiceRow: View {
    let invoice: SAInvoice
    var showTenant = true

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(showTenant ? (invoice.tenant?.name ?? invoice.description ?? "Fatura") : (invoice.description ?? "Fatura")).font(.headline).lineLimit(2)
                Text([invoice.kind.flatMap { SALabels.invoiceKind[$0] }, invoice.billingType.flatMap { SALabels.billingType[$0] }, "Vence \(BR.date(invoice.dueDate))"]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if invoice.issuanceStatus == "VERIFYING" { Text("Emissão em verificação").font(.caption).foregroundStyle(Color.statusWarning) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(BR.money(invoice.value)).font(.body.monospacedDigit())
                StatusBadge(text: invoice.statusLabel, tone: PlatformTone.invoice(invoice.status))
            }
        }
        .padding(.vertical, 2)
    }
}

struct SAInvoicesListView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: PagedLoader<SAInvoice>?
    @State private var summary: SABillingSummary?
    @State private var totals: SAInvoicePage.Totals?
    @State private var query = SAInvoiceQuery()
    @State private var search = ""
    @State private var exporting = FilePreviewer()

    private var service: SuperadminBillingService { SuperadminBillingService(client: session.client) }

    var body: some View {
        List {
            if let s = summary {
                Section {
                    PlatformStatGrid(tiles: [("Receita recorrente", BR.money(s.mrr?.value), .success), ("Recebido no mês", "\(BR.money(s.receivedMonth?.value)) (\(s.receivedCount?.value ?? "0"))", .neutral),
                                             ("Em aberto", "\(BR.money(s.openValue?.value)) (\(s.openCount?.value ?? "0"))", .info), ("Vencido", "\(BR.money(s.overdueValue?.value)) (\(s.overdueCount?.value ?? "0"))", .danger)])
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    if s.mode == "SIMULATED" || s.mode == "SANDBOX" {
                        Text(s.mode == "SIMULATED" ? "Modo de testes do Orvya: as cobranças são simuladas." : "Ambiente de testes (Sandbox) do provedor.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                if let loader {
                    if !loader.loadedOnce && loader.isLoading {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if let error = loader.error, loader.items.isEmpty {
                        ErrorStateView(error: error) { await loader.reload() }
                    } else if loader.items.isEmpty {
                        EmptyStateView(title: "Nenhuma fatura encontrada", systemImage: "doc.text")
                    }
                    ForEach(loader.items) { inv in
                        NavigationLink { SAInvoiceDetailView(id: inv.id) } label: { SAInvoiceRow(invoice: inv) }
                            .task { await loader.loadMoreIfNeeded(current: inv) }
                    }
                    if loader.isLoadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
                }
            } header: {
                if let total = loader?.total {
                    Text("\(BR.integer(total)) fatura(s)\(totals.map { " · total \(BR.money($0.gross?.value))" } ?? "")")
                }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("platform.lista")
        .searchable(text: $search, prompt: "Escritório, descrição ou ID no provedor")
        .refreshable { await reload() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Situação", selection: Binding(get: { query.status.first ?? "" }, set: { query.status = $0.isEmpty ? [] : [$0] })) {
                        Text("Todas").tag("")
                        Text("Em aberto").tag("OPEN")
                        Text("Vencidas").tag("OVERDUE")
                        Text("Pagas").tag("PAID")
                        Text("Estornadas").tag("REFUNDED")
                        Text("Canceladas").tag("CANCELED")
                    }
                    Picker("Forma", selection: Binding(get: { query.billingType.first ?? "" }, set: { query.billingType = $0.isEmpty ? [] : [$0] })) {
                        Text("Todas").tag("")
                        Text("PIX").tag("PIX")
                        Text("Boleto").tag("BOLETO")
                        Text("Cartão de crédito").tag("CREDIT_CARD")
                    }
                    Picker("Ordenar", selection: $query.sort) {
                        Text("Vencimento mais recente").tag("dueDate:desc")
                        Text("Vencimento mais antigo").tag("dueDate:asc")
                        Text("Maior valor").tag("value:desc")
                        Text("Pagamento mais recente").tag("paidAt:desc")
                    }
                    Divider()
                    Button { Task { await exportCSV() } } label: { Label("Exportar CSV", systemImage: "square.and.arrow.down") }
                } label: { Label("Filtros", systemImage: "line.3.horizontal.decrease.circle") }
            }
        }
        .task(id: query) {
            let service = service
            let q = query
            let box = SATotalsBox()
            let l = SAPaging.loader { page in
                let r = try await service.invoices(q, page: page)
                if page == 1 { box.set(r.totals) }
                return (r.data, r.total, r.hasMore)
            }
            loader = l
            await l.reload()
            totals = box.value
            summary = try? await service.summary()
        }
        .task(id: search) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            let term = search.trimmingCharacters(in: .whitespaces)
            if (query.q ?? "") != term { query.q = term.isEmpty ? nil : term }
        }
        .filePreview(exporting)
    }

    private func reload() async {
        await loader?.reload()
        summary = try? await service.summary()
    }

    private func exportCSV() async {
        let service = service
        let q = query
        await exporting.open({ try await service.invoicesCSV(q) }, toasts: toasts)
    }
}

/// Totais da primeira página, lidos de dentro da consulta (que roda fora da interface).
final class SATotalsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: SAInvoicePage.Totals?

    func set(_ v: SAInvoicePage.Totals?) { lock.withLock { stored = v } }
    var value: SAInvoicePage.Totals? { lock.withLock { stored } }
}

private enum SAInvoiceAction: String, Identifiable {
    case resend, cancel, receive, refund, dueDate, pix
    var id: String { rawValue }
}

struct SAInvoiceDetailView: View {
    let id: String

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL
    @State private var loader: Loader<SAInvoiceDetail>?
    @State private var action: SAInvoiceAction?
    @State private var confirmUndo = false
    @State private var busy = false

    private var access: SAAccess { session.me.map { SAAccess(user: $0.user) } ?? SAAccess(role: .none, areas: [], isPrimary: false) }
    private var service: SuperadminBillingService { SuperadminBillingService(client: session.client) }

    var body: some View {
        PlatformLoadView(loader: loader) { d in
            let inv = d.invoice
            let b = access.canBillingWrite
            List {
                Section {
                    HStack {
                        Text(BR.money(inv.value)).font(.title2.weight(.semibold))
                        Spacer()
                        StatusBadge(text: inv.statusLabel, tone: PlatformTone.invoice(inv.status))
                    }
                    if let tenant = inv.tenant {
                        if access.canOpenAccounts {
                            NavigationLink { SATenantDetailView(id: tenant.id, name: tenant.name ?? "") } label: { LabeledContent("Escritório", value: tenant.name ?? "") }
                        } else {
                            InfoRow(label: "Escritório", value: tenant.name)
                        }
                    }
                    InfoRow(label: "Descrição", value: inv.description)
                    InfoRow(label: "Tipo", value: inv.kind.flatMap { SALabels.invoiceKind[$0] ?? $0 })
                    InfoRow(label: "Vencimento", value: BR.date(inv.dueDate))
                    InfoRow(label: "Forma", value: inv.billingType.flatMap { SALabels.billingType[$0] ?? $0 })
                    InfoRow(label: "Pago em", value: inv.paidAt.map { BR.date($0, timeZone: .saoPaulo) })
                    InfoRow(label: "Líquido", value: inv.netValue.map { BR.money($0) })
                    InfoRow(label: "Estornado", value: inv.refundedValue.flatMap { Double($0) ?? 0 > 0 ? BR.money($0) : nil })
                    InfoRow(label: "Emissão", value: inv.issuanceStatus == "ISSUED" ? "Registrada no provedor" : inv.issuanceStatus == "VERIFYING" ? "Em verificação" : inv.issuanceStatus == "FAILED" ? "Falhou" : nil)
                    InfoRow(label: "Motivo da falha", value: inv.failureReason)
                    InfoRow(label: "Cancelada em", value: inv.canceledAt.map { BR.date($0, timeZone: .saoPaulo) })
                    if let pid = inv.asaasPaymentId { PlatformCopyRow(label: "ID no provedor", value: pid, copiedMessage: "Identificador copiado.") }
                    if let line = inv.identificationField { PlatformCopyRow(label: "Linha digitável", value: line, copiedMessage: "Linha digitável copiada.") }
                }
                if let s = d.subscription {
                    Section("Assinatura") {
                        InfoRow(label: "Plano", value: s.plan.map { $0.name ?? $0.code })
                        InfoRow(label: "Ciclo", value: s.cycle == "YEARLY" ? "Anual" : s.cycle == "MONTHLY" ? "Mensal" : s.cycle)
                        InfoRow(label: "Situação", value: s.status.flatMap { SALabels.subscriptionStatus[$0] ?? $0 })
                    }
                }
                Section("Ações") {
                    if let raw = inv.invoiceUrl, let url = URL(string: raw) {
                        Button { openURL(url) } label: { Label("Abrir link da fatura", systemImage: "safari") }
                    }
                    if let raw = inv.bankSlipUrl, let url = URL(string: raw) {
                        Button { openURL(url) } label: { Label("Abrir boleto", systemImage: "doc.richtext") }
                    }
                    if inv.acceptsPix { Button { action = .pix } label: { Label("PIX copia e cola", systemImage: "qrcode") }.accessibilityIdentifier("superadmin.pix") }
                    if b && inv.isOpenRemote {
                        Button { action = .resend } label: { Label("Reenviar link", systemImage: "envelope") }
                        Button { action = .dueDate } label: { Label("Alterar vencimento", systemImage: "calendar") }
                        Button { action = .receive } label: { Label("Receber em dinheiro", systemImage: "banknote") }
                    }
                    if b && inv.status == "RECEIVED_IN_CASH" {
                        Button { confirmUndo = true } label: { Label("Desfazer recebimento em dinheiro", systemImage: "arrow.uturn.backward") }
                    }
                    if b && inv.refundable {
                        Button { action = .refund } label: { Label(inv.refundSupported ? "Estornar" : "Estornar (indisponível para boleto)", systemImage: "arrow.uturn.left.circle") }
                            .disabled(!inv.refundSupported)
                    }
                    if b {
                        Button { Task { await sync() } } label: { Label(inv.asaasPaymentId != nil ? "Atualizar situação" : "Verificar emissão", systemImage: "arrow.clockwise") }
                    }
                    if b && inv.canSimulate(mode: d.mode) {
                        if inv.isOpenRemote { Button("Simular pagamento") { Task { await simulate("PAYMENT_RECEIVED", "Pagamento simulado. O evento foi enviado para processamento.") } } }
                        if inv.status == "PENDING" { Button("Simular vencimento") { Task { await simulate("PAYMENT_OVERDUE", "Vencimento simulado.") } } }
                        if inv.canSimulateRefund(mode: d.mode) && inv.isPaid { Button("Simular estorno") { Task { await simulate("PAYMENT_REFUNDED", "Estorno simulado.") } } }
                    }
                    if b && inv.isOpenRemote {
                        Button(role: .destructive) { action = .cancel } label: { DestructiveLabel("Cancelar cobrança", systemImage: "xmark.circle") }
                    }
                }
                .disabled(busy)
                if !d.timeline.isEmpty {
                    Section("Histórico") {
                        ForEach(d.timeline) { t in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.label).font(.subheadline)
                                Text([BR.dateTime(t.at, timeZone: .saoPaulo), t.kind == "WEBHOOK" ? "Provedor" : t.actorName, t.status, t.reason].compactMap { $0?.nilIfBlank }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .refreshable { await loader?.load() }
            .sheet(item: $action) { a in actionSheet(a, inv) }
            .confirmationDialog("Desfazer recebimento em dinheiro?", isPresented: $confirmUndo, titleVisibility: .visible) {
                Button("Desfazer") { Task { await update("Recebimento desfeito.") { try await service.undoReceiveInCash(invoiceId: inv.id) } } }
                Button("Cancelar", role: .cancel) {}
            }
        }
        .navigationTitle("Fatura")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let service = service
                let id = id
                loader = Loader { try await service.invoice(id: id) }
            }
            await loader?.load()
        }
    }

    @ViewBuilder
    private func actionSheet(_ a: SAInvoiceAction, _ inv: SAInvoice) -> some View {
        switch a {
        case .pix: SAPixSheet(invoiceId: inv.id)
        case .resend: SAResendSheet(invoiceId: inv.id) { to in
                await perform("Envio do link colocado na fila de e-mail.") { try await service.resend(invoiceId: inv.id, to: to) }
            }
        case .dueDate: SADueDateSheet(current: inv.dueDate) { date in
                await update("Vencimento alterado.") { try await service.changeDueDate(invoiceId: inv.id, dueDate: date) }
            }
        case .receive: SAReceiveSheet(value: inv.value) { date, value, notify in
                await update("Fatura marcada como recebida em dinheiro.") { try await service.receiveInCash(invoiceId: inv.id, paymentDate: date, value: value, notifyCustomer: notify) }
            }
        case .refund: SARefundSheet(remaining: remaining(inv)) { value, reason in
                await update("Estorno solicitado.") { try await service.refund(invoiceId: inv.id, value: value, reason: reason) }
            }
        case .cancel:
            PlatformReasonSheet(title: "Cancelar cobrança?", message: "A cobrança é cancelada no provedor e deixa de valer para pagamento.", confirmLabel: "Cancelar cobrança", destructive: true) { reason in
                await update("Cobrança cancelada.") { try await service.cancel(invoiceId: inv.id, reason: reason) }
            }
        }
    }

    private func remaining(_ inv: SAInvoice) -> String {
        let total = Decimal(string: inv.value, locale: Locale(identifier: "en_US_POSIX")) ?? 0
        let refunded = Decimal(string: inv.refundedValue ?? "0", locale: Locale(identifier: "en_US_POSIX")) ?? 0
        return BR.decimalString(total - refunded)
    }

    /// Ação que devolve a fatura atualizada: troca a fatura no detalhe e relê o histórico.
    @discardableResult
    private func update(_ success: String, _ op: () async throws -> SAInvoice) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            _ = try await op()
            toasts.success(success)
            await loader?.load()
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    @discardableResult
    private func perform(_ success: String, _ op: () async throws -> Void) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            try await op()
            toasts.success(success)
            await loader?.load()
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    private func sync() async {
        let service = service
        let id = id
        busy = true
        defer { busy = false }
        do {
            let inv = try await service.sync(invoiceId: id)
            toasts.success(inv.issuanceStatus == "VERIFYING" ? "Emissão ainda em verificação. Aguarde e consulte novamente." : "Situação da cobrança atualizada.")
            await loader?.load()
        } catch {
            toasts.error(error)
        }
    }

    private func simulate(_ event: String, _ success: String) async {
        let service = service
        let id = id
        await perform(success) { try await service.simulate(invoiceId: id, event: event) }
    }
}

/// PIX copia e cola com o QR Code (gerado pelo provedor).
private struct SAPixSheet: View {
    let invoiceId: String
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var loader: Loader<SAPix>?

    var body: some View {
        NavigationStack {
            PlatformLoadView(loader: loader, loadingMessage: "Gerando o PIX…") { pix in
                List {
                    if let b64 = pix.encodedImage, let data = Data(base64Encoded: b64), let image = UIImage(data: data) {
                        Section {
                            Image(uiImage: image).resizable().interpolation(.none).scaledToFit().frame(maxWidth: 240).frame(maxWidth: .infinity)
                                .accessibilityLabel("QR Code do PIX")
                        }
                    }
                    if let payload = pix.payload {
                        Section { PlatformCopyRow(label: "PIX copia e cola", value: payload, copiedMessage: "Código PIX copiado.", identifier: "superadmin.copiarPix") }
                        Section { ShareLink(item: payload) { Label("Compartilhar o código", systemImage: "square.and.arrow.up") } }
                    }
                    if let exp = pix.expirationDate?.date { Section { InfoRow(label: "Válido até", value: BR.date(exp, timeZone: .saoPaulo)) } }
                }
            }
            .navigationTitle("PIX copia e cola")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
        }
        .task {
            if loader == nil {
                let service = SuperadminBillingService(client: session.client)
                let id = invoiceId
                loader = Loader { try await service.pix(invoiceId: id) }
            }
            await loader?.load()
        }
    }
}

/// Reenvio do link: destinatários padrão (prévia) ou outros e-mails.
private struct SAResendSheet: View {
    let invoiceId: String
    let onConfirm: ([String]) async -> Bool

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var preview: SAResendPreview?
    @State private var previewError: Error?
    @State private var to = ""
    @State private var running = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Destinatários padrão") {
                    if let previewError { FieldErrorText(message: (previewError as? APIError)?.userMessage ?? APIError.genericMessage) }
                    if let preview {
                        if preview.recipients.isEmpty { Text("Nenhum destinatário de cobrança cadastrado.").foregroundStyle(.secondary) }
                        ForEach(preview.recipients, id: \.self) { Text($0) }
                    } else if previewError == nil {
                        ProgressView()
                    }
                }
                Section {
                    TextField("Outros e-mails (separados por vírgula)", text: $to, axis: .vertical)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                } footer: {
                    Text("Em branco, vai para os destinatários padrão.")
                }
            }
            .navigationTitle("Reenviar link da fatura?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Reenviar") {
                        let list = to.split(whereSeparator: { ",; \n".contains($0) }).map(String.init).filter { !$0.isEmpty }
                        running = true
                        Task {
                            let ok = await onConfirm(list)
                            running = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(running)
                }
            }
            .task {
                do {
                    preview = try await SuperadminBillingService(client: session.client).resendPreview(invoiceId: invoiceId)
                } catch {
                    previewError = error
                }
            }
        }
    }
}

private struct SADueDateSheet: View {
    let current: LocalDate?
    let onConfirm: (LocalDate) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var running = false

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Novo vencimento", selection: $date, in: Date()..., displayedComponents: .date)
                Text("O vencimento deve ser hoje ou futuro. A linha digitável muda com o novo vencimento.").font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("Alterar vencimento?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        running = true
                        Task {
                            let ok = await onConfirm(LocalDate(date, timeZone: .saoPaulo))
                            running = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(running)
                }
            }
            .onAppear { if let current, current.localDate > Date() { date = current.localDate } }
        }
        .presentationDetents([.medium])
    }
}

private struct SAReceiveSheet: View {
    let value: String
    let onConfirm: (LocalDate, String, Bool) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var amount = ""
    @State private var notify = false
    @State private var running = false

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Data do pagamento", selection: $date, in: ...Date(), displayedComponents: .date)
                TextField("Valor recebido", text: $amount).keyboardType(.decimalPad)
                Toggle("Avisar o cliente", isOn: $notify)
            }
            .navigationTitle("Marcar como recebida em dinheiro?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Marcar como recebida") {
                        running = true
                        Task {
                            let ok = await onConfirm(LocalDate(date, timeZone: .saoPaulo), BR.parseMoney(amount), notify)
                            running = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(running || amount.isEmpty)
                }
            }
            .onAppear { if amount.isEmpty { amount = BR.money(value).replacingOccurrences(of: "R$", with: "").trimmingCharacters(in: .whitespaces) } }
        }
        .presentationDetents([.medium])
    }
}

private struct SARefundSheet: View {
    let remaining: String
    let onConfirm: (String?, String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var reason = ""
    @State private var running = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Valor do estorno", text: $amount).keyboardType(.decimalPad)
                Text("Disponível para estorno: \(BR.money(remaining))").font(.footnote).foregroundStyle(.secondary)
                TextField("Motivo", text: $reason, axis: .vertical).lineLimit(2...5)
                FieldErrorText(message: error)
            }
            .navigationTitle("Estornar pagamento?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Estornar", role: .destructive) {
                        guard !reason.trimmingCharacters(in: .whitespaces).isEmpty else { error = "Informe o motivo."; return }
                        running = true
                        Task {
                            let ok = await onConfirm(amount.isEmpty ? nil : BR.parseMoney(amount), reason)
                            running = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(running)
                }
            }
            .onAppear { if amount.isEmpty { amount = BR.money(remaining).replacingOccurrences(of: "R$", with: "").trimmingCharacters(in: .whitespaces) } }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Inadimplência

struct SADunningView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: PagedLoader<SADunningRow>?
    @State private var kpis: SADunningPage.Kpis?
    @State private var stage: Int?
    @State private var range: String?
    @State private var pausing: SADunningRow?

    private var canBilling: Bool { session.me.map { SAAccess(user: $0.user).canBillingWrite } ?? false }
    private var canAccounts: Bool { session.me.map { SAAccess(user: $0.user).canOpenAccounts } ?? false }
    private var service: SuperadminBillingService { SuperadminBillingService(client: session.client) }

    private struct Filters: Equatable { var stage: Int?; var range: String? }

    var body: some View {
        List {
            if let k = kpis {
                Section {
                    PlatformStatGrid(tiles: [("Total vencido", BR.money(k.overdueTotal?.value), .danger), ("Inadimplentes", k.pastDueTenants?.value ?? "0", .warning),
                                             ("Suspensos por inadimplência", k.suspendedDelinquency?.value ?? "0", .neutral), ("Recuperado em 30 dias", BR.money(k.recovered30d?.value), .success)])
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
            }
            Section {
                if let loader {
                    if !loader.loadedOnce && loader.isLoading {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if let error = loader.error, loader.items.isEmpty {
                        ErrorStateView(error: error) { await loader.reload() }
                    } else if loader.items.isEmpty {
                        EmptyStateView(title: "Nenhum escritório inadimplente", systemImage: "checkmark.seal")
                    }
                    ForEach(loader.items) { r in
                        row(r)
                            .task { await loader.loadMoreIfNeeded(current: r) }
                            .swipeActions {
                                if canBilling { Button { pausing = r } label: { Label("Pausar régua", systemImage: "pause.circle") }.tint(Color.statusWarning) }
                            }
                            .contextMenu {
                                if canBilling { Button { pausing = r } label: { Label("Pausar régua", systemImage: "pause.circle") } }
                                if canAccounts { NavigationLink { SATenantDetailView(id: r.tenant.id, name: r.tenant.name) } label: { Label("Abrir escritório", systemImage: "building.2") } }
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("superadmin.inadimplencia")
        .refreshable { await loader?.reload() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Etapa", selection: $stage) {
                        Text("Todas").tag(Int?.none)
                        ForEach(1..<SALabels.dunningStages.count, id: \.self) { i in Text(SALabels.dunningStages[i]).tag(Int?.some(i)) }
                    }
                    Picker("Atraso", selection: $range) {
                        Text("Qualquer").tag(String?.none)
                        Text("1 a 15 dias").tag(String?.some("1-15"))
                        Text("16 a 30 dias").tag(String?.some("16-30"))
                        Text("31 a 60 dias").tag(String?.some("31-60"))
                        Text("Mais de 60 dias").tag(String?.some("60+"))
                    }
                } label: { Label("Filtros", systemImage: "line.3.horizontal.decrease.circle") }
            }
        }
        .sheet(item: $pausing) { r in
            SAPauseSheet(tenantName: r.tenant.name) { days, reason in
                do {
                    let p = try await service.pauseDunning(tenantId: r.tenant.id, days: days, reason: reason)
                    toasts.success("Régua pausada\(p.dunningPausedUntil.map { " até \(BR.date($0, timeZone: .saoPaulo))" } ?? "").")
                    await loader?.reload()
                    return true
                } catch {
                    toasts.error(error)
                    return false
                }
            }
        }
        .task(id: Filters(stage: stage, range: range)) {
            let service = service
            let stage = stage
            let range = range
            let box = SAKpisBox()
            let l = SAPaging.loader { page in
                let r = try await service.dunning(stage: stage, overdueRange: range, page: page)
                box.set(r.kpis)
                return (r.data, r.total, r.hasMore)
            }
            loader = l
            await l.reload()
            kpis = box.value
        }
    }

    @ViewBuilder
    private func row(_ r: SADunningRow) -> some View {
        let content = VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(r.tenant.name).font(.headline)
                Spacer()
                Text(BR.money(r.overdueValue)).font(.body.monospacedDigit()).foregroundStyle(Color.statusDanger)
            }
            Text([r.plan?.code, "\(r.daysOverdue) dia(s) em atraso", r.stageLabel].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            Text([r.nextAction, r.pausedUntil.map { "Pausada até \(BR.date($0, timeZone: .saoPaulo))" }, r.lastContactAt.map { "Último contato \(BR.date($0, timeZone: .saoPaulo))" }]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        if canAccounts {
            NavigationLink { SATenantDetailView(id: r.tenant.id, name: r.tenant.name) } label: { content }
        } else {
            content
        }
    }
}

final class SAKpisBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: SADunningPage.Kpis?

    func set(_ v: SADunningPage.Kpis?) { lock.withLock { stored = v } }
    var value: SADunningPage.Kpis? { lock.withLock { stored } }
}

/// Pausa a régua de cobrança do escritório (1 a 60 dias), com o motivo.
private struct SAPauseSheet: View {
    let tenantName: String
    let onConfirm: (Int, String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var days = 7
    @State private var reason = ""
    @State private var running = false

    var body: some View {
        NavigationStack {
            Form {
                Stepper("\(days) dia(s)", value: $days, in: 1...60)
                TextField("Motivo", text: $reason, axis: .vertical).lineLimit(2...5)
                Text("Durante a pausa, \(tenantName) não recebe avisos de cobrança nem é suspenso pela régua.").font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("Pausar a régua")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pausar") {
                        running = true
                        Task {
                            let ok = await onConfirm(days, reason.trimmingCharacters(in: .whitespacesAndNewlines))
                            running = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(running || reason.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
