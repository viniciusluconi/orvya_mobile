import OrvyaKit
import SwiftUI

/// Detalhe de uma cobrança do escritório (Asaas: dados da linha; Efí: painel do provedor, carnê com parcelas, histórico,
/// itens e anotações), com link de pagamento em QR Code, copiar e as ações do provedor.
///
/// `init(id:)` aceita o id da cobrança no provedor (procura nas contas credenciadas), `carnet:<id>` (Efí) ou
/// `<accountId>|<id da cobrança>` quando a conta já é conhecida.
struct ChargeDetailView: View {
    private let rawId: String
    private let knownAccountId: String?
    private let initialRow: FinChargeRow?
    private let initialProvider: FinChargeProvider?
    private let onChange: () -> Void

    init(id: String) {
        let parts = id.split(separator: "|", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            rawId = parts[1]
            knownAccountId = parts[0]
        } else {
            rawId = id
            knownAccountId = nil
        }
        initialRow = nil
        initialProvider = nil
        onChange = {}
    }

    init(accountId: String, row: FinChargeRow, provider: FinChargeProvider? = nil, onChange: @escaping () -> Void = {}) {
        rawId = row.id
        knownAccountId = accountId
        initialRow = row
        initialProvider = provider
        self.onChange = onChange
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var accountId: String?
    @State private var provider: FinChargeProvider?
    @State private var row: FinChargeRow?
    @State private var detail: FinChargeDetail?
    @State private var carnet: FinCarnetDetail?
    @State private var error: Error?
    @State private var loading = false
    @State private var editing = false
    @State private var invoicing = false
    @State private var linkingEntry = false
    @State private var linkingContact = false
    @State private var action: FinChargeBulkAction?
    @State private var replicating: FinChargeTemplate?
    @State private var confirmSettle = false
    @State private var confirmCancel = false
    @State private var confirmCancelCarnet = false
    @State private var noting = false
    @State private var previewer = FilePreviewer()
    @State private var running = false

    private var access: FinAccess { session.finAccess }
    private var efi: Bool { (provider?.provider ?? detail?.provider ?? carnet?.provider) == "EFI" }
    private var isCarnetView: Bool { carnet != nil || rawId.hasPrefix("carnet:") || (row?.isCarnet ?? false) }
    private var carnetId: String? {
        if rawId.hasPrefix("carnet:") { return String(rawId.dropFirst(7)) }
        return row?.carnet?.id.raw
    }

    var body: some View {
        Group {
            if let carnet {
                carnetContent(carnet)
            } else if let row {
                chargeContent(row)
            } else if let error {
                ErrorStateView(error: error) { await load() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { if row == nil && carnet == nil { await load() } }
        .refreshable { await load() }
        .filePreview(previewer)
        .sheet(isPresented: $editing) {
            if let accountId, let row {
                FinChargeFormView(accountId: accountId, provider: provider, editing: row) { updated, _ in
                    self.row = updated
                    onChange()
                }
            }
        }
        .sheet(item: $replicating) { t in
            if let accountId {
                FinChargeFormView(accountId: accountId, provider: provider, template: t) { _, _ in onChange() }
            }
        }
        .sheet(isPresented: $invoicing) {
            // Recarrega a cobrança depois de emitir: a tela seguia com "Emitir nota fiscal" e sem a situação da nota.
            if let accountId, let row { FinChargeInvoiceSheet(accountId: accountId, charge: row) { Task { await refreshAfterAction() } } }
        }
        .sheet(isPresented: $linkingEntry) {
            if let accountId, let row { FinLinkEntrySheet(accountId: accountId, charge: row) { Task { await refreshAfterAction() } } }
        }
        .sheet(isPresented: $linkingContact) {
            if let accountId, let row { FinLinkContactSheet(accountId: accountId, charge: row) { Task { await refreshAfterAction() } } }
        }
        .sheet(item: $action) { a in
            if let accountId, let target = actionTarget {
                FinChargeActionSheet(accountId: accountId, rows: [target], action: a, initialEmail: detail?.customer?.email ?? carnet?.customer?.email) { _ in
                    Task { await refreshAfterAction() }
                }
            }
        }
        .sheet(isPresented: $noting) {
            if let accountId, let target = actionTarget {
                FinChargeActionSheet(accountId: accountId, rows: [target], action: .note) { _ in Task { await refreshAfterAction() } }
            }
        }
        .confirmationDialog("Marcar como paga?", isPresented: $confirmSettle, titleVisibility: .visible) {
            Button("Marcar como paga") { Task { await settle() } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("A Efí registra a baixa manual; nenhum valor é movimentado na conta Efí.") }
        .confirmationDialog(cancelTitle, isPresented: $confirmCancel, titleVisibility: .visible) {
            Button(cancelTitle.replacingOccurrences(of: "?", with: ""), role: .destructive) { Task { await removeCharge() } }
            Button("Voltar", role: .cancel) {}
        } message: {
            Text(efi ? "O boleto deixa de valer. Um boleto já impresso ainda pode ser pago." : "A cobrança será cancelada no provedor\(row?.origin != nil ? " e o lançamento de origem deixará de ter boleto" : "").")
        }
        .confirmationDialog("Cancelar carnê?", isPresented: $confirmCancelCarnet, titleVisibility: .visible) {
            Button("Cancelar carnê", role: .destructive) { Task { await cancelCarnet() } }
            Button("Voltar", role: .cancel) {}
        } message: { Text("As parcelas em aberto deixam de valer. Parcelas pagas não mudam.") }
    }

    private var title: String {
        if carnet != nil { return "Carnê" }
        guard let row else { return "Cobrança" }
        if detail?.carnet != nil { return "Parcela de carnê" }
        return row.billingType == "CREDIT_CARD" ? "Link de pagamento" : (efi ? "Boleto" : "Cobrança")
    }

    private func parcelLabel(_ p: FinChargeDetail.Carnet) -> String {
        let n = p.parcel.map { String($0) } ?? "—"
        guard let total = p.parcels else { return n }
        return "\(n) de \(total)"
    }

    private var cancelTitle: String {
        if detail?.carnet != nil { return "Cancelar parcela?" }
        return efi ? "Cancelar cobrança?" : "Remover esta cobrança?"
    }

    /// Linha usada nas ações de e-mail/anotação: a cobrança, ou o carnê inteiro (`carnet:<id>`).
    private var actionTarget: FinChargeRow? {
        if let row { return row }
        return nil
    }

    // MARK: - Cobrança / parcela

    private func chargeContent(_ r: FinChargeRow) -> some View {
        let links = detail?.links ?? FinChargeLinks(view: r.invoiceUrl ?? r.links?.view, pdf: r.bankSlipUrl ?? r.links?.pdf, cover: nil)
        let link = links.view ?? links.pdf ?? r.paymentLink
        let customer = detail?.customer
        return List {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.customerName).font(.orvya(.headline))
                        Text(BR.money(r.value)).font(.orvya(.title2).monospacedDigit().weight(.semibold))
                        StatusBadge(text: r.stateLabel, tone: .finChargeGroup(r.group))
                    }
                    .accessibilityElement(children: .combine)
                    InfoRow(label: "Nº", value: r.id)
                    if let p = detail?.carnet { InfoRow(label: "Parcela", value: parcelLabel(p)) }
                    InfoRow(label: "Vencimento", value: BR.date(r.due))
                    InfoRow(label: "Emissão", value: r.created.map { BR.date($0) })
                    if let paid = r.paid { InfoRow(label: "Pagamento", value: BR.date(paid)) }
                    InfoRow(label: "Forma de pagamento", value: r.typeLabel)
                    InfoRow(label: "Descrição", value: r.description)
                    if let net = r.netValue { InfoRow(label: "Valor líquido", value: BR.money(net)) }
                    if let fine = r.fine?.value, fine.double > 0 { InfoRow(label: "Multa", value: r.fine?.type == "FIXED" ? BR.money(fine.raw) : "\(FinFormat.numberInput(fine.double))%") }
                    if let i = r.interestPct, i > 0 { InfoRow(label: "Juros ao mês", value: "\(FinFormat.numberInput(i))%") }
                    if let d = r.discount?.value, d.double > 0 { InfoRow(label: "Desconto", value: r.discount?.type == "FIXED" ? BR.money(d.raw) : "\(FinFormat.numberInput(d.double))%") }
                    if let o = r.origin { InfoRow(label: "Origem", value: o == "bill" ? "Gerada por fatura" : "Gerada por lançamento") }
                    else if r.source == "PROVIDER" { InfoRow(label: "Origem", value: "Emitida fora do Orvya") }
                    if let inv = r.invoice { InfoRow(label: "Nota fiscal", value: (FinChargeLabels.invoiceStatuses[inv.status] ?? inv.status) + (inv.number.map { " · nº \($0.raw)" } ?? "")) }
                    if let contactId = r.contactId {
                        RouteLink(AppRoute.contact(id: contactId)) { Label("Abrir o contato", systemImage: "person") }
                    } else if provider?.contactLinks == true {
                        Text("Sem contato vinculado").font(.orvya(.footnote)).foregroundStyle(.secondary)
                    }
                }
                if let link {
                    paymentSection(link: link, r: r, pdf: links.pdf)
                }
                if let c = customer { customerSection(c, type: title, createdAt: detail?.createdAt) }
                actionsSection(r)
                if let h = detail?.history { historySection(h) }
                if let items = detail?.items, !items.isEmpty { itemsSection(items, total: r.value) }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("financial.cobranca.detalhe")
    }

    private func paymentSection(link: String, r: FinChargeRow, pdf: String?) -> some View {
        Section("Pagamento") {
            FinQRCode(payload: link, size: 180).frame(maxWidth: .infinity)
            FinCopyRow(label: r.billingType == "CREDIT_CARD" ? "Link de pagamento" : "Link da cobrança", value: link, copiedMessage: "Link copiado.", identifier: "financial.cobranca.link")
            if let url = URL(string: link) {
                Link(destination: url) { Label(r.billingType == "CREDIT_CARD" ? "Abrir link de pagamento" : "Visualizar boleto", systemImage: "safari") }
            }
            if let pdf, pdf != link, let url = URL(string: pdf) {
                Link(destination: url) { Label("Baixar PDF", systemImage: "arrow.down.doc") }
            }
        }
    }

    private func customerSection(_ c: FinChargeCustomer, type: String, createdAt: String?) -> some View {
        Section("Dados do cliente") {
            InfoRow(label: "Nome", value: c.name)
            InfoRow(label: (c.document?.count ?? 0) == 14 ? "CNPJ" : "CPF", value: c.document.map { BR.document($0) })
            InfoRow(label: "Telefone", value: c.phone.map { BR.phone($0) })
            InfoRow(label: "E-mail", value: c.email)
            InfoRow(label: "Endereço", value: c.address)
            InfoRow(label: "Tipo", value: type)
            if let createdAt { InfoRow(label: "Emitido em", value: FinFormat.providerDateTime(createdAt)) }
        }
    }

    private func historySection(_ h: [FinChargeHistory]) -> some View {
        Section("Histórico") {
            if h.isEmpty { Text("Nenhum evento registrado").foregroundStyle(.secondary) }
            ForEach(h.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(h[i].message)
                    Text(FinFormat.providerDateTime(h[i].at)).font(.orvya(.caption)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func itemsSection(_ items: [FinChargeItem], total: String) -> some View {
        Section("Itens de cobrança") {
            ForEach(items.indices, id: \.self) { i in
                let it = items[i]
                HStack {
                    VStack(alignment: .leading) {
                        Text(it.name)
                        Text("\(it.amount.raw) × \(BR.money(it.value.double))").font(.orvya(.caption)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(BR.money(it.value.double * it.amount.double)).font(.orvya(.body).monospacedDigit())
                }
            }
            FinTotalRow(label: "Valor total", value: total, bold: true)
        }
    }

    @ViewBuilder
    private func actionsSection(_ r: FinChargeRow) -> some View {
        if access.canWrite {
            Section("Ações") {
                if efi {
                    if r.isOpen {
                        Button { confirmSettle = true } label: { Label("Marcar como paga", systemImage: OrvyaIcon.complete) }
                        Button { action = .dueDate } label: { Label("Alterar vencimento", systemImage: OrvyaIcon.reschedule) }
                        if r.billingType != "CREDIT_CARD" {
                            Button { action = .email } label: { Label("Enviar por e-mail", systemImage: "envelope") }
                        }
                    }
                    Button { noting = true } label: { Label("Adicionar anotação", systemImage: OrvyaIcon.addNote) }
                    if r.source == "PROVIDER" && r.installment == nil && (r.isRemovable || r.group == "RECEIVED" || r.group == "CONFIRMED") {
                        Button { linkingEntry = true } label: { Label("Vincular a lançamento", systemImage: "link") }
                    }
                } else {
                    if r.isEditable {
                        Button { editing = true } label: { Label("Editar cobrança", systemImage: OrvyaIcon.edit) }
                            .accessibilityIdentifier("financial.editar")
                    } else if r.origin != nil {
                        Text("Edite pelo lançamento ou fatura de origem.").font(.orvya(.footnote)).foregroundStyle(.secondary)
                    }
                    if provider?.capabilities?.allowsInvoices ?? true {
                        Button { invoicing = true } label: { Label(r.invoice != nil ? "Nota fiscal" : "Emitir nota fiscal", systemImage: "doc.text") }
                    }
                }
                if r.isPrintable {
                    Button { Task { await printBoleto([r.id]) } } label: { Label("Imprimir boleto", systemImage: "printer") }
                        .accessibilityIdentifier("financial.cobranca.boleto")
                }
                if provider?.contactLinks == true {
                    Button { linkingContact = true } label: { Label(r.contactId != nil ? "Trocar o contato vinculado" : "Vincular ao cadastro de contatos", systemImage: "person.crop.circle.badge.plus") }
                }
                if (efi && r.isOpen) || (!efi && r.isRemovable) {
                    Button(role: .destructive) { confirmCancel = true } label: { DestructiveLabel(efi ? (detail?.carnet != nil ? "Cancelar parcela" : "Cancelar cobrança") : "Remover cobrança", systemImage: OrvyaIcon.delete) }
                        .accessibilityIdentifier("financial.excluir")
                }
            }
        } else if r.isPrintable {
            Section { Button { Task { await printBoleto([r.id]) } } label: { Label("Imprimir boleto", systemImage: "printer") } }
        }
    }

    // MARK: - Carnê

    private func carnetContent(_ c: FinCarnetDetail) -> some View {
        let hasOpen = c.parcels.contains { $0.canceled != true && $0.isOpen }
        let link = c.links?.view ?? c.links?.pdf
        return List {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(c.customer?.name ?? row?.customerName ?? "").font(.orvya(.headline))
                        Text(BR.money(c.value)).font(.orvya(.title2).monospacedDigit().weight(.semibold))
                        StatusBadge(text: c.statusLabel, tone: .finCarnet(c.status))
                    }
                    .accessibilityElement(children: .combine)
                    InfoRow(label: "Carnê", value: "Nº \(c.id.raw)")
                    InfoRow(label: "Parcelas", value: "\(c.paid) de \(c.parcelsCount) pagas")
                    InfoRow(label: "Próximo vencimento", value: c.nextDueDate.flatMap { LocalDate(iso: $0) }.map { BR.date($0) } ?? "—")
                }
                if let link, let r = row {
                    paymentSection(link: link, r: r, pdf: c.links?.pdf)
                } else if let link, let url = URL(string: link) {
                    Section("Pagamento") {
                        FinCopyRow(label: "Link do carnê", value: link, copiedMessage: "Link copiado.", identifier: "financial.carne.link")
                        Link(destination: url) { Label("Visualizar carnê", systemImage: "safari") }
                    }
                }
                if access.canWrite {
                    Section("Ações do carnê") {
                        Button {
                            replicating = FinChargeTemplate(billingType: "CARNET", value: c.value, installmentCount: c.parcelsCount, description: c.items?.first?.name)
                        } label: { Label("Replicar carnê", systemImage: OrvyaIcon.duplicate) }
                        if hasOpen {
                            if row != nil { Button { action = .email } label: { Label("Enviar por e-mail", systemImage: "envelope") } }
                            Button(role: .destructive) { confirmCancelCarnet = true } label: { DestructiveLabel("Cancelar carnê", systemImage: "xmark") }
                        }
                        if row != nil { Button { noting = true } label: { Label("Adicionar anotação", systemImage: OrvyaIcon.addNote) } }
                        if let id = carnetId { Button { Task { await printBoleto(["carnet:\(id)"]) } } label: { Label("Baixar PDF", systemImage: "arrow.down.doc") } }
                    }
                }
                if let cu = c.customer { customerSection(cu, type: "Carnê", createdAt: c.createdAt) }
                Section("Parcelas") {
                    ForEach(c.parcels) { p in
                        NavigationLink {
                            if let accountId { ChargeDetailView(accountId: accountId, row: p, provider: provider) { Task { await load(); onChange() } } }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Parcela \(p.installmentNumber?.raw ?? "—")")
                                    Text("Vencimento \(BR.date(p.due)) · Nº \(p.id)").font(.orvya(.caption)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(BR.money(p.value)).font(.orvya(.body).monospacedDigit())
                                    StatusBadge(text: p.stateLabel, tone: p.canceled == true ? .neutral : .finChargeGroup(p.group))
                                }
                            }
                        }
                    }
                }
                if let h = c.history { historySection(h) }
                if let items = c.items, !items.isEmpty { itemsSection(items, total: c.value) }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("financial.carne.detalhe")
    }

    // MARK: - Dados

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let account = try await resolveAccount()
            accountId = account
            if provider == nil { provider = initialProvider }
            if provider == nil { provider = try? await session.finCharges.provider(accountId: account) }
            if row == nil { row = initialRow }
            if efi {
                if isCarnetView, let id = carnetId {
                    carnet = try await session.finCharges.carnet(id, accountId: account)
                } else {
                    let d = try await session.finCharges.detail(rawId, accountId: account)
                    detail = d
                    row = d.charge
                }
            } else if row == nil {
                row = try await findAsaasRow(account)
            }
            error = nil
        } catch APIError.cancelled {
        } catch {
            if row == nil && carnet == nil { self.error = error } else { toasts.error(error) }
        }
    }

    /// Conta da cobrança: informada, ou a primeira conta credenciada em que a cobrança existe.
    private func resolveAccount() async throws -> String {
        if let accountId { return accountId }
        if let knownAccountId { return knownAccountId }
        let accounts = try await session.finService.accounts().filter(\.isChargeAccount)
        for a in accounts {
            if a.chargeProvider == "EFI" {
                if rawId.hasPrefix("carnet:") {
                    if (try? await session.finCharges.carnet(String(rawId.dropFirst(7)), accountId: a.id)) != nil { return a.id }
                } else if (try? await session.finCharges.detail(rawId, accountId: a.id)) != nil {
                    return a.id
                }
            } else if let found = try? await findAsaasRow(a.id) {
                row = found
                return a.id
            }
        }
        throw APIError.server(status: 404, code: "NOT_FOUND", message: "Cobrança não encontrada nas contas credenciadas.", fieldErrors: [], requestId: nil)
    }

    private func findAsaasRow(_ account: String) async throws -> FinChargeRow {
        let all = try await session.finCharges.listAll(accountId: account, filters: FinChargeFilters())
        guard let r = all.first(where: { $0.id == rawId }) else {
            throw APIError.server(status: 404, code: "NOT_FOUND", message: "Cobrança não encontrada.", fieldErrors: [], requestId: nil)
        }
        return r
    }

    private func refreshAfterAction() async {
        onChange()
        if efi {
            await load()
        } else if let accountId, let found = try? await findAsaasRow(accountId) {
            row = found
        }
    }

    // MARK: - Ações

    private func settle() async {
        guard let accountId, let r = row else { return }
        do {
            try await session.finCharges.settle(r.id, accountId: accountId)
            toasts.success("Cobrança marcada como paga.")
            await refreshAfterAction()
        } catch {
            toasts.error(error)
        }
    }

    private func removeCharge() async {
        guard let accountId, let r = row else { return }
        do {
            try await session.finCharges.remove(r.id, accountId: accountId)
            toasts.success(efi ? "Cobrança cancelada." : "Cobrança removida.")
            onChange()
            if efi && detail?.carnet != nil { await load() } else { dismiss() }
        } catch {
            toasts.error(error)
        }
    }

    private func cancelCarnet() async {
        guard let accountId, let id = carnetId else { return }
        do {
            try await session.finCharges.cancelCarnet(id, accountId: accountId)
            toasts.success("Carnê cancelado.")
            onChange()
            await load()
        } catch {
            toasts.error(error)
        }
    }

    private func printBoleto(_ ids: [String]) async {
        guard let accountId else { return }
        await previewer.open({ try await session.finCharges.boletos(accountId: accountId, ids: ids) }, toasts: toasts)
    }
}
