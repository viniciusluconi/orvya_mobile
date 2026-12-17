import OrvyaKit
import SwiftUI

/// Detalhe de uma cobrança do escritório: situação, valores, pagador, link/QR Code para pagar (copiar e
/// compartilhar), segunda via do boleto, histórico e as ações do provedor (editar, alterar vencimento, reenviar,
/// anotar, marcar como paga, cancelar). Na Efí, o carnê mostra as parcelas.
///
/// `id` aceita `<accountId>|<id da cobrança>` (das listas do app), o id da cobrança no provedor (procura nas contas
/// credenciadas) ou `carnet:<id>`.
struct ChargeDetailScreen: View {
    let id: String
    @Environment(SessionStore.self) private var session

    init(id: String) {
        self.id = id
    }

    var body: some View {
        Group {
            if session.finPerms.financial {
                FinChargeDetailContainer(rawRoute: id)
            } else {
                FinLockedView(message: "Você não tem permissão para acessar as cobranças. Solicite ao administrador do escritório.")
            }
        }
        .oScreenBackground(.oCanvas)
    }
}

@MainActor
@Observable
final class FinChargeDetailModel {
    let service: FinancialChargesService
    let financial: FinancialService
    let rawId: String
    private(set) var accountId: String?
    private(set) var provider: FinChargeProvider?
    private(set) var row: FinChargeRow?
    private(set) var detail: FinChargeDetail?
    private(set) var carnet: FinCarnetDetail?
    private(set) var error: Error?
    private(set) var loading = false

    init(client: APIClient, route: String) {
        service = FinancialChargesService(client: client)
        financial = FinancialService(client: client)
        let parts = route.split(separator: "|", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            accountId = parts[0]
            rawId = parts[1]
        } else {
            rawId = route
        }
    }

    var isEfi: Bool { (provider?.provider ?? detail?.provider ?? carnet?.provider) == "EFI" }
    var isCarnetRoute: Bool { rawId.hasPrefix("carnet:") }
    var carnetId: String? {
        if isCarnetRoute { return String(rawId.dropFirst("carnet:".count)) }
        return nil
    }

    func load() async {
        loading = true
        defer { loading = false }
        do {
            let account = try await resolveAccount()
            accountId = account
            if provider == nil { provider = try? await service.provider(accountId: account) }
            if let carnetId {
                carnet = try await service.carnet(carnetId, accountId: account)
            } else if isEfi {
                let d = try await service.detail(rawId, accountId: account)
                detail = d
                row = d.charge
            } else {
                row = try await findRow(account)
            }
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if row == nil && carnet == nil { self.error = error }
        }
    }

    /// Conta da cobrança: informada na rota ou a primeira conta credenciada em que ela existe.
    private func resolveAccount() async throws -> String {
        if let accountId { return accountId }
        let accounts = try await financial.accounts().filter(\.isChargeAccount)
        for a in accounts {
            if a.chargeProvider == "EFI" {
                if let carnetId {
                    if (try? await service.carnet(carnetId, accountId: a.id)) != nil { return a.id }
                } else if let d = try? await service.detail(rawId, accountId: a.id) {
                    detail = d
                    return a.id
                }
            } else if let found = try? await findRow(a.id) {
                row = found
                return a.id
            }
        }
        throw APIError.server(status: 404, code: "NOT_FOUND", message: "Cobrança não encontrada nas contas credenciadas.", fieldErrors: [], requestId: nil)
    }

    /// Asaas: a linha da cobrança vem da listagem da conta (não há rota de detalhe).
    private func findRow(_ account: String) async throws -> FinChargeRow {
        if let row, row.id == rawId { return row }
        let all = try await service.listAll(accountId: account, filters: FinChargeFilters())
        guard let found = all.first(where: { $0.id == rawId }) else {
            throw APIError.server(status: 404, code: "NOT_FOUND", message: "Cobrança não encontrada.", fieldErrors: [], requestId: nil)
        }
        return found
    }

    func refresh() async {
        if !isEfi && carnetId == nil, let accountId {
            let service = self.service
            let id = rawId
            if let all = try? await service.listAll(accountId: accountId, filters: FinChargeFilters()),
               let found = all.first(where: { $0.id == id }) {
                row = found
            }
        } else {
            await load()
        }
    }

    func set(row: FinChargeRow) { self.row = row }
}

private enum FinChargeDetailSheet: Identifiable {
    case edit, action(FinChargeActionKind), linkContact

    var id: String {
        switch self {
        case .edit: "edit"
        case let .action(kind): "action.\(kind.rawValue)"
        case .linkContact: "link"
        }
    }
}

private struct FinChargeDetailContainer: View {
    let rawRoute: String
    @Environment(SessionStore.self) private var session
    @State private var model: FinChargeDetailModel?

    var body: some View {
        Group {
            if let model {
                FinChargeDetailBody(model: model)
            } else {
                OLoadingView()
            }
        }
        .task {
            if model == nil {
                let m = FinChargeDetailModel(client: session.client, route: rawRoute)
                model = m
                await m.load()
            }
        }
    }
}

private struct FinChargeDetailBody: View {
    let model: FinChargeDetailModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: FinChargeDetailSheet?
    @State private var confirmSettle = false
    @State private var confirmRemove = false
    @State private var confirmCancelCarnet = false
    @State private var previewer = FilePreviewer()

    private var perms: FinPerms { session.finPerms }

    var body: some View {
        Group {
            if let carnet = model.carnet {
                FinCarnetContent(model: model, carnet: carnet)
            } else if let row = model.row {
                chargeContent(row)
            } else if let error = model.error {
                OErrorState(error: error) { await model.load() }
            } else {
                OLoadingView()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .filePreview(previewer)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { actionsMenu }
        }
        .sheet(item: $sheet) { item in sheetContent(item) }
        .confirmationDialog("Marcar como paga?", isPresented: $confirmSettle, titleVisibility: .visible) {
            Button("Marcar como paga") { Task { await settle() } }
            Button("Voltar", role: .cancel) {}
        } message: { Text("A Efí registra a baixa manual; nenhum valor é movimentado na conta Efí.") }
        .confirmationDialog(removeTitle, isPresented: $confirmRemove, titleVisibility: .visible) {
            Button(removeTitle.replacingOccurrences(of: "?", with: ""), role: .destructive) { Task { await remove() } }
            Button("Voltar", role: .cancel) {}
        } message: {
            Text(model.isEfi ? "O boleto deixa de valer. Um boleto já impresso ainda pode ser pago." : "A cobrança será cancelada no provedor.")
        }
        .confirmationDialog("Cancelar carnê?", isPresented: $confirmCancelCarnet, titleVisibility: .visible) {
            Button("Cancelar carnê", role: .destructive) { Task { await cancelCarnet() } }
            Button("Voltar", role: .cancel) {}
        } message: { Text("As parcelas em aberto deixam de valer. Parcelas pagas não mudam.") }
    }

    private var title: String {
        if model.carnet != nil || model.isCarnetRoute { return "Carnê" }
        if model.detail?.carnet != nil { return "Parcela de carnê" }
        if model.row?.billingType == "CREDIT_CARD" { return "Link de pagamento" }
        return model.isEfi ? "Boleto" : "Cobrança"
    }

    private var removeTitle: String {
        if model.detail?.carnet != nil { return "Cancelar parcela?" }
        return model.isEfi ? "Cancelar cobrança?" : "Remover cobrança?"
    }

    // MARK: Cobrança

    private func chargeContent(_ row: FinChargeRow) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    FinDetailHeader(title: row.customerName, value: BR.money(row.value), subtitle: row.description) {
                        OBadge(row.stateLabel, tone: row.canceled == true ? .neutral : FinTone.chargeGroup(row.group))
                        if !row.typeLabel.isEmpty { OBadge(row.typeLabel, tone: .neutral, style: .outline) }
                    }
                    quickActions(row)
                }
                .oCard()
                paymentCard(row)
                FinChargeInfoCard(row: row, detail: model.detail)
                if let customer = model.detail?.customer {
                    FinChargeCustomerCard(customer: customer, contactId: row.contactId)
                } else if let contactId = row.contactId {
                    NavigationLink(value: AppRoute.contact(id: contactId)) {
                        FinLinkRow(label: "Contato", value: row.customerName, icon: .user)
                    }
                    .buttonStyle(.plain)
                    .oCard()
                }
                if let history = model.detail?.history { FinChargeHistoryCard(history: history) }
                if let items = model.detail?.items, !items.isEmpty { FinChargeItemsCard(items: items, total: row.value) }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await model.refresh() }
        .accessibilityIdentifier("charges.detail")
    }

    @ViewBuilder
    private func paymentCard(_ row: FinChargeRow) -> some View {
        let links = model.detail?.links ?? FinChargeLinks(view: row.invoiceUrl ?? row.links?.view, pdf: row.bankSlipUrl ?? row.links?.pdf)
        let link = links.view ?? links.pdf ?? row.paymentLink
        if link != nil || row.isPrintable {
            OSectionCard("Pagamento", icon: .qrcode) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    if let link {
                        if row.isOpen { FinQRCode(payload: link).frame(maxWidth: .infinity) }
                        FinCopyBox(label: row.billingType == "CREDIT_CARD" ? "Link de pagamento" : "Link da cobrança", value: link,
                                   copiedMessage: "Link copiado.", identifier: "charges.detail.link")
                    }
                    FinChargeLinksRow(view: links.view, pdf: links.pdf)
                    if row.isPrintable {
                        OButton("Segunda via do boleto (PDF)", icon: .print, variant: .secondary, size: .small) {
                            Task { await printBoleto([row.id]) }
                        }
                        .accessibilityIdentifier("charges.detail.boleto")
                    }
                }
            }
        }
    }

    // MARK: Ações

    /// Ações rápidas em círculos abaixo do cabeçalho (como os detalhes do app de referência).
    @ViewBuilder
    private func quickActions(_ row: FinChargeRow) -> some View {
        let link = row.paymentLink.flatMap(URL.init(string:))
        let canSettle = perms.canWrite && model.isEfi && row.isOpen
        let canEdit = perms.canWrite && !model.isEfi && row.isEditable
        if link != nil || row.isPrintable || canSettle || canEdit {
            FinQuickActionsRow {
                if let link {
                    ShareLink(item: link) { FinQuickActionLabel(title: "Compartilhar", icon: .shareAlt) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Compartilhar link")
                }
                if row.isPrintable {
                    FinQuickAction(title: "Boleto", icon: .print) { Task { await printBoleto([row.id]) } }
                }
                if canSettle {
                    FinQuickAction(title: "Paga", icon: .check) { confirmSettle = true }
                }
                if canEdit {
                    FinQuickAction(title: "Editar", icon: .edit) { sheet = .edit }
                }
            }
        }
    }

    private var actionsMenu: some View {
        Menu {
            if let carnet = model.carnet {
                carnetActions(carnet)
            } else if let row = model.row {
                chargeActions(row)
            }
        } label: {
            IconView(.ellipsisV, size: 20)
        }
        .accessibilityLabel("Ações da cobrança")
        .accessibilityIdentifier("charges.detail.actions")
    }

    @ViewBuilder
    private func chargeActions(_ row: FinChargeRow) -> some View {
        if let link = row.paymentLink, let url = URL(string: link) {
            ShareLink(item: url) { Label("Compartilhar link", icon: .shareAlt) }
        }
        if row.isPrintable {
            Button { Task { await printBoleto([row.id]) } } label: { Label("Segunda via do boleto", icon: .print) }
        }
        if perms.canWrite {
            if model.isEfi {
                if row.isOpen {
                    Button { confirmSettle = true } label: { Label("Marcar como paga", icon: .check) }
                    Button { sheet = .action(.dueDate) } label: { Label("Alterar vencimento", icon: .calendar) }
                    if row.billingType != "CREDIT_CARD" {
                        Button { sheet = .action(.email) } label: { Label("Reenviar por e-mail", icon: .envelope) }
                    }
                }
                Button { sheet = .action(.note) } label: { Label("Adicionar anotação", icon: .commentPlus) }
            } else if row.isEditable {
                Button { sheet = .edit } label: { Label("Editar cobrança", icon: .edit) }
            }
            if model.provider?.contactLinks == true {
                Button { sheet = .linkContact } label: {
                    Label(row.contactId != nil ? "Trocar o contato vinculado" : "Vincular ao cadastro de contatos", icon: .userPlus)
                }
            }
            if (model.isEfi && row.isOpen) || (!model.isEfi && row.isRemovable) {
                Button(role: .destructive) { confirmRemove = true } label: {
                    Label(model.isEfi ? (model.detail?.carnet != nil ? "Cancelar parcela" : "Cancelar cobrança") : "Remover cobrança", icon: .trashAlt)
                }
            }
        }
    }

    @ViewBuilder
    private func carnetActions(_ carnet: FinCarnetDetail) -> some View {
        if let id = model.carnetId {
            Button { Task { await printBoleto(["carnet:\(id)"]) } } label: { Label("Baixar carnê (PDF)", icon: .filePdf) }
        }
        if perms.canWrite {
            let hasOpen = carnet.parcels.contains { $0.canceled != true && $0.isOpen }
            if hasOpen {
                Button { sheet = .action(.email) } label: { Label("Enviar carnê por e-mail", icon: .envelope) }
            }
            Button { sheet = .action(.note) } label: { Label("Adicionar anotação", icon: .commentPlus) }
            if hasOpen {
                Button(role: .destructive) { confirmCancelCarnet = true } label: { Label("Cancelar carnê", icon: .ban) }
            }
        }
    }

    @ViewBuilder
    private func sheetContent(_ item: FinChargeDetailSheet) -> some View {
        if let accountId = model.accountId {
            switch item {
            case .edit:
                if let row = model.row {
                    FinChargeFormSheet(accountId: accountId, provider: model.provider, editing: row)
                        .onDisappear { Task { await model.refresh() } }
                }
            case let .action(kind):
                FinChargeActionSheet(kind: kind, accountId: accountId, targetId: model.carnetId ?? model.row?.id ?? model.rawId,
                                     isCarnet: model.carnet != nil, initialEmail: model.detail?.customer?.email ?? model.carnet?.customer?.email) {
                    Task { await model.load() }
                }
            case .linkContact:
                if let row = model.row {
                    FinChargeLinkContactSheet(accountId: accountId, chargeId: row.id) { Task { await model.refresh() } }
                }
            }
        }
    }

    private func settle() async {
        guard let accountId = model.accountId, let row = model.row else { return }
        do {
            try await model.service.settle(row.id, accountId: accountId)
            toasts.success("Cobrança marcada como paga.")
            ChangeFeed.shared.bump(.charges)
            ChangeFeed.shared.bump(.financial)
            await model.load()
        } catch {
            toasts.error(error)
        }
    }

    private func remove() async {
        guard let accountId = model.accountId, let row = model.row else { return }
        do {
            try await model.service.remove(row.id, accountId: accountId)
            toasts.success(model.isEfi ? "Cobrança cancelada." : "Cobrança removida.")
            ChangeFeed.shared.bump(.charges)
            ChangeFeed.shared.bump(.financial)
            if model.isEfi && model.detail?.carnet != nil { await model.load() } else { dismiss() }
        } catch {
            toasts.error(error)
        }
    }

    private func cancelCarnet() async {
        guard let accountId = model.accountId, let id = model.carnetId else { return }
        do {
            try await model.service.cancelCarnet(id, accountId: accountId)
            toasts.success("Carnê cancelado.")
            ChangeFeed.shared.bump(.charges)
            await model.load()
        } catch {
            toasts.error(error)
        }
    }

    private func printBoleto(_ ids: [String]) async {
        guard let accountId = model.accountId else { return }
        let service = model.service
        await previewer.open({ try await service.boletos(accountId: accountId, ids: ids) }, toasts: toasts)
    }
}

// MARK: - Cartões do detalhe

private struct FinChargeInfoCard: View {
    let row: FinChargeRow
    let detail: FinChargeDetail?

    var body: some View {
        OSectionCard("Dados da cobrança", icon: .fileAlt) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OInfoRow("Nº", row.id, copyable: true)
                if let parcel = detail?.carnet {
                    OInfoRow("Parcela", "\(parcel.parcel.map { String($0) } ?? "—")" + (parcel.parcels.map { " de \($0)" } ?? ""))
                } else if let n = row.installmentNumber?.raw, let total = row.installment?.raw {
                    OInfoRow("Parcela", "\(n) de \(total)")
                }
                OInfoRow("Vencimento", BR.date(row.due), icon: .calendar)
                if let created = row.created { OInfoRow("Emissão", BR.date(created), icon: .clock) }
                if let paid = row.paid { OInfoRow("Pagamento", BR.date(paid), icon: .calendarCheck) }
                if let net = row.netValue { OInfoRow("Valor líquido", BR.money(net)) }
                if let fine = row.fine?.value, fine.double > 0 {
                    OInfoRow("Multa", row.fine?.type == "FIXED" ? BR.money(fine.double) : FinFmt.percent(fine.double))
                }
                if let interest = row.interestPct, interest > 0 { OInfoRow("Juros ao mês", FinFmt.percent(interest)) }
                if let discount = row.discount?.value, discount.double > 0 {
                    OInfoRow("Desconto", row.discount?.type == "FIXED" ? BR.money(discount.double) : FinFmt.percent(discount.double))
                }
                if let origin = row.origin {
                    OInfoRow("Origem", origin == "bill" ? "Gerada por fatura" : "Gerada por lançamento")
                } else if row.source == "PROVIDER" {
                    OInfoRow("Origem", "Emitida fora do Orvya")
                }
                if row.postalService == true { OInfoRow("Correios", "Enviada pelos Correios") }
                if let invoice = row.invoice {
                    OInfoRow("Nota fiscal", (FinChargeLabels.invoiceStatuses[invoice.status] ?? invoice.status) + (invoice.number.map { " · nº \($0.raw)" } ?? ""))
                }
            }
        }
    }
}

private struct FinChargeCustomerCard: View {
    let customer: FinChargeCustomer
    let contactId: String?

    var body: some View {
        OSectionCard("Pagador", icon: .user) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                if let contactId, let name = customer.name {
                    NavigationLink(value: AppRoute.contact(id: contactId)) {
                        FinLinkRow(label: "Nome", value: name)
                    }
                    .buttonStyle(.plain)
                } else {
                    OInfoRow("Nome", customer.name)
                }
                OInfoRow((customer.document?.count ?? 0) > 11 ? "CNPJ" : "CPF", customer.document.map { BR.document($0) })
                if let email = customer.email { OInfoRow("E-mail", email, copyable: true) }
                if let phone = customer.phone { OInfoRow("Telefone", BR.phone(phone)) }
                if let address = customer.address { OInfoRow("Endereço", address) }
            }
        }
    }
}

private struct FinChargeHistoryCard: View {
    let history: [FinChargeHistory]

    var body: some View {
        OSectionCard("Histórico", icon: .history) {
            VStack(alignment: .leading, spacing: 0) {
                if history.isEmpty {
                    Text("Nenhum evento registrado.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                }
                ForEach(Array(history.enumerated()), id: \.offset) { index, event in
                    HStack(alignment: .top, spacing: OSpace.md) {
                        VStack(spacing: 0) {
                            ODot(color: index == 0 ? .oPrimary : .oBorder, size: 9).padding(.top, 5)
                            if index < history.count - 1 {
                                Rectangle().fill(Color.oBorderSubtle).frame(width: 1).frame(maxHeight: .infinity)
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.message).font(.oCallout).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                            Text(FinFmt.providerDateTime(event.at)).font(.oCaption).foregroundStyle(Color.oTextMuted)
                        }
                        .padding(.bottom, OSpace.md)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct FinChargeItemsCard: View {
    let items: [FinChargeItem]
    let total: String

    var body: some View {
        OSectionCard("Itens de cobrança", icon: .listUl) {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    FinTotalLine(label: "\(item.name) (\(item.amount.raw) × \(BR.money(item.value.double)))",
                                 value: BR.money(item.value.double * item.amount.double))
                }
                ODivider()
                FinTotalLine(label: "Valor total", value: BR.money(total), bold: true)
            }
        }
    }
}

// MARK: - Carnê (Efí)

private struct FinCarnetContent: View {
    let model: FinChargeDetailModel
    let carnet: FinCarnetDetail

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                FinDetailHeader(title: carnet.customer?.name ?? "Carnê", value: BR.money(carnet.value), subtitle: "Carnê nº \(carnet.id.raw)") {
                    OBadge(carnet.statusLabel, tone: FinTone.carnet(carnet.status))
                }
                .oCard()
                OSectionCard("Carnê", icon: .fileAlt) {
                    VStack(alignment: .leading, spacing: OSpace.md) {
                        OInfoRow("Parcelas", "\(carnet.paid) de \(carnet.parcelsCount) pagas")
                        OInfoRow("Próximo vencimento", FinFmt.providerDate(carnet.nextDueDate), icon: .calendar)
                        if let created = carnet.createdAt { OInfoRow("Emitido em", FinFmt.providerDateTime(created), icon: .clock) }
                    }
                }
                if let link = carnet.links?.view ?? carnet.links?.pdf {
                    OSectionCard("Pagamento", icon: .qrcode) {
                        VStack(alignment: .leading, spacing: OSpace.md) {
                            FinCopyBox(label: "Link do carnê", value: link, copiedMessage: "Link copiado.")
                            FinChargeLinksRow(view: carnet.links?.view, pdf: carnet.links?.pdf)
                        }
                    }
                }
                if let customer = carnet.customer { FinChargeCustomerCard(customer: customer, contactId: nil) }
                parcels
                if let history = carnet.history { FinChargeHistoryCard(history: history) }
                if let items = carnet.items, !items.isEmpty { FinChargeItemsCard(items: items, total: carnet.value) }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await model.load() }
        .accessibilityIdentifier("charges.carnet.detail")
    }

    private var parcels: some View {
        OSectionCard("Parcelas", icon: .listOl) {
            VStack(spacing: 0) {
                ForEach(Array(carnet.parcels.enumerated()), id: \.offset) { index, parcel in
                    if index > 0 { ODivider() }
                    NavigationLink(value: AppRoute.charge(id: "\(model.accountId ?? "")|\(parcel.id)")) {
                        HStack(spacing: OSpace.md) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Parcela \(parcel.installmentNumber?.raw ?? "\(index + 1)")").font(.oCalloutMedium).foregroundStyle(Color.oText)
                                Text("Vence em \(BR.date(parcel.due))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                            }
                            Spacer(minLength: OSpace.sm)
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(BR.money(parcel.value)).font(.oCallout).monospacedDigit().foregroundStyle(Color.oText)
                                OBadge(parcel.stateLabel, tone: parcel.canceled == true ? .neutral : FinTone.chargeGroup(parcel.group))
                            }
                            OChevron()
                        }
                        .padding(.vertical, OSpace.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
