import OrvyaKit
import SwiftUI

// Cobranças (módulo charges do web): cobranças do escritório aos clientes no provedor credenciado em cada conta
// financeira (Asaas ou Efí), com resumo, filtros, emissão e configurações do provedor.

@MainActor
@Observable
final class FinChargesModel {
    let service: FinancialChargesService
    let today: LocalDate
    var accountId: String
    var period: FinChargePeriod = .thisMonth
    var status = ""
    var billingType = ""
    var sort = "dueDate"
    var ascending = false
    var query = ""
    private(set) var provider: FinChargeProvider?
    private(set) var summary: FinChargeSummary?
    private(set) var summaryError: Error?
    private(set) var sync: FinChargeSync?
    private(set) var syncing = false
    private(set) var loader: PagedLoader<FinChargeRow>
    private(set) var appliedKey = ""

    init(client: APIClient, accountId: String, today: LocalDate) {
        service = FinancialChargesService(client: client)
        self.accountId = accountId
        self.today = today
        loader = PagedLoader { _ in Page(items: [], nextCursor: nil, total: 0) }
        rebuild()
    }

    var key: String { "\(accountId)|\(period.rawValue)|\(status)|\(billingType)|\(sort)|\(ascending)|\(query)" }
    var summaryKey: String { "\(accountId)|\(period.rawValue)|\(billingType)" }
    var isEfi: Bool { provider?.provider == "EFI" }
    var capabilities: FinChargeCapabilities { provider?.capabilities ?? summary?.capabilities ?? .full }

    func filters(fresh: Bool = false) -> FinChargeFilters {
        let range = period.range(today: today)
        return FinChargeFilters(from: range.from, to: range.to, status: status.isEmpty ? nil : status,
                                billingType: billingType.isEmpty ? nil : billingType, q: query.nilIfBlank,
                                sort: sort, ascending: ascending, fresh: fresh)
    }

    func rebuild() {
        let f = filters()
        let account = accountId
        let service = self.service
        appliedKey = key
        loader = PagedLoader { cursor in
            let page = Int(cursor ?? "1") ?? 1
            let result = try await service.list(accountId: account, filters: f, page: page, pageSize: 30)
            return Page(items: result.items, nextCursor: result.hasMore ? String(page + 1) : nil, total: result.total)
        }
    }

    func loadAccountInfo() async {
        let account = accountId
        provider = try? await service.provider(accountId: account)
        if isEfi {
            sync = try? await service.syncStatus(accountId: account)
        } else {
            sync = nil
        }
    }

    func loadSummary() async {
        do {
            summary = try await service.summary(accountId: accountId, filters: filters())
            summaryError = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            summaryError = error
        }
    }

    func runSync() async throws -> FinChargeSync {
        syncing = true
        defer { syncing = false }
        let result = try await service.sync(accountId: accountId)
        sync = result
        return result
    }
}

/// Raiz da seção "Cobranças".
struct ChargesScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var accounts: Loader<[FinAccount]>?
    @State private var lookups = FinLookupStore()
    @State private var showAccounts = false

    var body: some View {
        Group {
            if !session.finPerms.financial {
                FinLockedView(message: "Você não tem permissão para acessar as cobranças. Solicite ao administrador do escritório.")
            } else if let accounts {
                OAsyncContent(accounts) { list in
                    let credentialed = list.filter(\.isChargeAccount)
                    if credentialed.isEmpty {
                        OEmptyState(icon: .handHoldingUsd, title: "Credencie uma conta para emitir cobranças",
                                    message: "Conecte uma conta financeira ao Asaas ou à Efí Bank.",
                                    actionTitle: session.finPerms.canWrite ? "Credenciar conta" : nil,
                                    action: session.finPerms.canWrite ? { showAccounts = true } : nil)
                            .oScreenBackground()
                            .refreshable { await accounts.load() }
                    } else {
                        FinChargesContainer(accounts: credentialed)
                    }
                }
            } else {
                OLoadingView()
            }
        }
        .navigationDestination(isPresented: $showAccounts) { FinAccountsSettingsView(lookups: lookups) }
        .task(id: session.contextVersion) {
            let service = FinancialService(client: session.client)
            let newLoader = Loader { try await service.accounts() }
            accounts = newLoader
            await newLoader.load()
            await lookups.load(client: session.client, force: true)
        }
        .onChange(of: showAccounts) { _, open in
            if !open { Task { await accounts?.load() } }
        }
    }
}

/// Guarda o modelo da lista (um por conta escolhida).
private struct FinChargesContainer: View {
    let accounts: [FinAccount]
    @Environment(SessionStore.self) private var session
    @State private var model: FinChargesModel?

    var body: some View {
        Group {
            if let model {
                FinChargesList(model: model, accounts: accounts)
            } else {
                OLoadingView()
            }
        }
        .task {
            if model == nil, let first = accounts.first(where: \.isDefault) ?? accounts.first {
                let m = FinChargesModel(client: session.client, accountId: first.id, today: session.finPerms.today)
                model = m
                await m.loadAccountInfo()
            }
        }
    }
}

private struct FinChargesList: View {
    @Bindable var model: FinChargesModel
    let accounts: [FinAccount]
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var creating = false
    @State private var removing: FinChargeRow?
    @State private var showProvider = false
    @State private var previewer = FilePreviewer()

    private var perms: FinPerms { session.finPerms }

    var body: some View {
        OPagedList(model.loader, emptyIcon: .handHoldingUsd, emptyTitle: "Nenhuma cobrança encontrada",
                   emptyMessage: "Não há cobranças neste período com os filtros escolhidos.") {
            VStack(spacing: 0) {
                if perms.canWrite {
                    HStack {
                        Spacer(minLength: 0)
                        OButton("Adicionar", icon: .plus, size: .small) { creating = true }
                            .accessibilityLabel("Adicionar cobrança")
                            .accessibilityIdentifier("charges.add")
                    }
                    .padding(.horizontal, OSpace.page)
                    .padding(.top, OSpace.sm)
                }
                FinChargesHeader(model: model, accounts: accounts)
            }
        } row: { row in
            NavigationLink(value: AppRoute.charge(id: "\(model.accountId)|\(row.id)")) {
                FinChargeRowView(row: row)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if perms.canWrite && row.isRemovable {
                    Button { removing = row } label: { Label(model.isEfi ? "Cancelar" : "Remover", icon: .trashAlt) }
                        .tint(Color.oDanger)
                }
            }
            .contextMenu { rowMenu(row) }
        }
        .accessibilityIdentifier("charges.list")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .filePreview(previewer)
        .navigationDestination(isPresented: $showProvider) { FinChargeProviderView(accountId: model.accountId) }
        .task(id: model.key) {
            guard model.appliedKey != model.key else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            model.rebuild()
            await model.loader.reload()
        }
        .task(id: model.summaryKey) { await model.loadSummary() }
        .task(id: model.accountId) { await model.loadAccountInfo() }
        .onChange(of: ChangeFeed.shared.version(for: .charges)) { _, _ in
            Task {
                await model.loader.reload()
                await model.loadSummary()
            }
        }
        .sheet(isPresented: $creating) {
            FinChargeFormSheet(accountId: model.accountId, provider: model.provider, editing: nil)
        }
        .confirmationDialog(model.isEfi ? "Cancelar cobrança?" : "Remover cobrança?", isPresented: isPresent($removing),
                            titleVisibility: .visible, presenting: removing) { row in
            Button(model.isEfi ? "Cancelar cobrança" : "Remover cobrança", role: .destructive) { Task { await remove(row) } }
            Button("Voltar", role: .cancel) {}
        } message: { row in
            Text(model.isEfi ? "O boleto deixa de valer. Um boleto já impresso ainda pode ser pago."
                             : "A cobrança de \(row.customerName) será cancelada no provedor.")
        }
    }

    @ViewBuilder
    private func rowMenu(_ row: FinChargeRow) -> some View {
        if let link = row.paymentLink, let url = URL(string: link) {
            ShareLink(item: url) { Label("Compartilhar link", icon: .shareAlt) }
            Button {
                UIPasteboard.general.string = link
                toasts.success("Link copiado.")
            } label: { Label("Copiar link", icon: .copy) }
        }
        if row.isPrintable {
            Button { Task { await printBoleto([row.id]) } } label: { Label("Imprimir boleto", icon: .print) }
        }
        if let contactId = row.contactId {
            Button { router.push(.contact(id: contactId)) } label: { Label("Abrir o contato", icon: .user) }
        }
        if perms.canWrite && row.isRemovable {
            Button(role: .destructive) { removing = row } label: { Label(model.isEfi ? "Cancelar cobrança" : "Remover cobrança", icon: .trashAlt) }
        }
    }

    private var menu: some View {
        Menu {
            Picker("Forma de pagamento", selection: $model.billingType) {
                Text("Todas as formas").tag("")
                ForEach(FinChargeLabels.billingTypeOrder.filter { $0 != "UNDEFINED" }, id: \.self) { type in
                    Text(FinChargeLabels.billingTypes[type] ?? type).tag(type)
                }
            }
            .pickerStyle(.menu)
            Picker("Ordenar por", selection: $model.sort) {
                Text("Vencimento").tag("dueDate")
                Text("Emissão").tag("created")
                Text("Valor").tag("value")
                Text("Cliente").tag("name")
            }
            .pickerStyle(.menu)
            Button { model.ascending.toggle() } label: {
                Label(model.ascending ? "Ordem crescente" : "Ordem decrescente", icon: model.ascending ? .sortAsc : .sortDesc)
            }
            Divider()
            Button { Task { await export() } } label: { Label("Exportar CSV", icon: .fileCsv) }
            if model.sync?.supported == true && perms.canWrite {
                Button { Task { await sync() } } label: { Label("Sincronizar com a Efí", icon: .syncAlt) }
                    .disabled(model.syncing)
            }
            Button { showProvider = true } label: { Label("Configurações de cobrança", icon: .cog) }
        } label: {
            IconView(.ellipsisV, size: 20)
        }
        .accessibilityLabel("Filtros e opções das cobranças")
        .accessibilityIdentifier("charges.menu")
    }

    private func remove(_ row: FinChargeRow) async {
        do {
            try await model.service.remove(row.id, accountId: model.accountId)
            model.loader.remove(id: row.id)
            toasts.success(model.isEfi ? "Cobrança cancelada." : "Cobrança removida.")
            ChangeFeed.shared.bump(.charges)
            ChangeFeed.shared.bump(.financial)
        } catch {
            toasts.error(error)
        }
    }

    private func printBoleto(_ ids: [String]) async {
        let service = model.service
        let account = model.accountId
        await previewer.open({ try await service.boletos(accountId: account, ids: ids) }, toasts: toasts)
    }

    private func export() async {
        let service = model.service
        let account = model.accountId
        let filters = model.filters()
        await previewer.open({ try await service.exportCSV(accountId: account, filters: filters) }, toasts: toasts)
    }

    private func sync() async {
        do {
            let result = try await model.runSync()
            toasts.success("Sincronização concluída: \(result.written ?? 0) cobranças atualizadas.")
            await model.loader.reload()
            await model.loadSummary()
        } catch {
            toasts.error(error)
        }
    }
}

/// Cabeçalho: conta, período, situação, busca e resumo.
private struct FinChargesHeader: View {
    @Bindable var model: FinChargesModel
    let accounts: [FinAccount]

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            if accounts.count > 1 {
                OSelectField("Conta", selection: $model.accountId,
                             options: accounts.map { ($0.id, "\($0.name) · \(FinChargeLabels.provider($0.chargeProvider))") })
            } else if let account = accounts.first {
                HStack(spacing: OSpace.sm) {
                    IconView(.landmark, size: 16).foregroundStyle(Color.oTextMuted)
                    Text(account.name).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                    OBadge(FinChargeLabels.provider(account.chargeProvider), tone: .primary, style: .outline)
                    if let env = account.chargeEnvironment, env != "PRODUCTION" {
                        OBadge(FinChargeLabels.environment(provider: account.chargeProvider, env), tone: .warning)
                    }
                }
            }
            OSearchField(text: $model.query, placeholder: "Pesquisar cliente ou descrição", identifier: "charges.search")
            VStack(spacing: 0) {
                OChips(selection: $model.period, options: FinChargePeriod.allCases.map { ($0, $0.label) })
                OChips(selection: $model.status, options: [("", "Todas")] + FinChargeLabels.groups.map { ($0, FinChargeLabels.groupLabels[$0] ?? $0) })
            }
            .padding(.horizontal, -OSpace.page)
            summary
            if let synced = model.sync?.syncedAt {
                Text("Sincronizado com a Efí \(BR.relative(synced))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        }
        .padding(.horizontal, OSpace.page)
        .padding(.top, OSpace.sm)
        .padding(.bottom, OSpace.md)
    }

    @ViewBuilder
    private var summary: some View {
        if let summary = model.summary {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                HStack {
                    Text("Resumo do período").oOverlineText()
                    Spacer()
                    Text("Total \(BR.money(summary.total))").font(.oFootnoteMedium).foregroundStyle(Color.oText)
                }
                FinKPIGrid {
                    ForEach(FinChargeLabels.groups, id: \.self) { group in
                        let info = summary.groups[group]
                        Button {
                            model.status = model.status == group ? "" : group
                        } label: {
                            OKPICard(title: FinChargeLabels.groupLabels[group] ?? group, value: BR.money(info?.value),
                                     caption: FinFmt.plural(info?.count ?? 0, "cobrança", "cobranças"),
                                     icon: kpiIcon(group), tone: FinTone.chargeGroup(group))
                                .overlay(RoundedRectangle(cornerRadius: ORadius.surface).strokeBorder(model.status == group ? Color.oPrimary : .clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(model.status == group ? .isSelected : [])
                    }
                }
            }
        } else if model.summaryError != nil {
            OBanner("Não foi possível carregar o resumo das cobranças.", tone: .warning)
        }
    }

    private func kpiIcon(_ group: String) -> OIcon {
        switch group {
        case "RECEIVED": .checkCircle
        case "CONFIRMED": .checkDouble
        case "OVERDUE": .exclamationCircle
        default: .clock
        }
    }
}

/// Linha da cobrança: cliente, descrição, vencimento/forma, valor e situação.
struct FinChargeRowView: View {
    let row: FinChargeRow

    var body: some View {
        HStack(spacing: OSpace.md) {
            OAvatar(name: row.customerName, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.customerName).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(1)
                if let description = row.description, !description.isEmpty {
                    Text(description).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
                }
                Text(detail).font(.oFootnote).foregroundStyle(Color.oTextSubtle).lineLimit(1)
            }
            Spacer(minLength: OSpace.sm)
            VStack(alignment: .trailing, spacing: 4) {
                Text(BR.money(row.value)).font(.oCalloutMedium).monospacedDigit().foregroundStyle(Color.oText)
                OBadge(row.stateLabel, tone: row.canceled == true ? .neutral : FinTone.chargeGroup(row.group))
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts: [String] = []
        if let paid = row.paid {
            parts.append("Paga em \(BR.date(paid))")
        } else if let due = row.due {
            parts.append("Vence em \(BR.date(due))")
        }
        if row.isCarnet, let carnet = row.carnet {
            parts.append("Carnê \(carnet.paid)/\(carnet.parcels)")
        } else if let n = row.installmentNumber?.raw, let total = row.installment?.raw {
            parts.append("Parcela \(n) de \(total)")
        }
        if !row.typeLabel.isEmpty { parts.append(row.typeLabel) }
        return parts.joined(separator: " · ")
    }
}
