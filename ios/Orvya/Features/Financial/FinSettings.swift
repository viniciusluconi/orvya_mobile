import OrvyaKit
import SwiftUI

// Financeiro › Configurações (SettingsTab do web): contas (com o credenciamento de cobranças), categorias, centros de
// custo e faturamento.

/// Cor "#RRGGBB" das categorias.
enum FinHexColor {
    static func color(_ hex: String?) -> Color {
        guard let hex else { return .oTextMuted }
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return .oTextMuted }
        return Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    static let palette: [(String, String)] = [
        ("#626E85", "Cinza"), ("#006ED5", "Azul"), ("#067D4D", "Verde"), ("#A24E00", "Laranja"), ("#BA3630", "Vermelho"),
        ("#7C3AED", "Roxo"), ("#0E7490", "Turquesa"), ("#C026D3", "Magenta"), ("#CA8A04", "Amarelo"), ("#141414", "Preto"),
    ]
}

/// Rótulo de linha de navegação (ícone, título, valor e seta), para `NavigationLink`.
struct FinNavLabel: View {
    let title: String
    var icon: OIcon?
    var value: String?

    var body: some View {
        HStack(spacing: OSpace.md) {
            if let icon { IconView(icon, size: 16).foregroundStyle(Color.oTextMuted) }
            Text(title).font(.oCallout).foregroundStyle(Color.oText)
            Spacer(minLength: 0)
            if let value { Text(value).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1) }
            OChevron()
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

/// Aba Configurações.
struct FinSettingsView: View {
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session

    var body: some View {
        let perms = session.finPerms
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                if !perms.planFinancial {
                    OBanner("Alterar as configurações exige o plano com o módulo financeiro.", tone: .warning)
                }
                ORowGroup {
                    NavigationLink { FinAccountsSettingsView(lookups: lookups) } label: {
                        FinNavLabel(title: "Contas", icon: .moneyBill, value: "\(lookups.accounts.count)")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("financial.settings.accounts")
                    ODivider()
                    NavigationLink { FinCategoriesSettingsView(lookups: lookups) } label: {
                        FinNavLabel(title: "Categorias", icon: .tag, value: lookups.categories.map { "\($0.count)" })
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("financial.settings.categories")
                    ODivider()
                    NavigationLink { FinCostCentersSettingsView(lookups: lookups) } label: {
                        FinNavLabel(title: "Centros de custo", icon: .sitemap, value: "\(lookups.costCenters.count)")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("financial.settings.costCenters")
                    if perms.admin && perms.planFinancial {
                        ODivider()
                        NavigationLink { FinBillingSettingsView() } label: {
                            FinNavLabel(title: "Faturamento", icon: .receipt)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("financial.settings.billing")
                    }
                }
                Text("Credencie uma conta no Asaas ou na Efí Bank em Contas › conta › Cobranças para emitir boletos e Pix aos clientes.")
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .oScreenBackground(.oCanvas)
        .refreshable { await lookups.load(client: session.client, force: true) }
    }
}

// MARK: - Contas

struct FinAccountsSettingsView: View {
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @State private var creating = false

    private var canWrite: Bool { session.finPerms.canWrite && session.finPerms.planFinancial }

    var body: some View {
        List {
            if lookups.accounts.isEmpty {
                OEmptyState(icon: .moneyBill, title: "Nenhuma conta", message: "Cadastre as contas bancárias e caixas do escritório.")
                    .finBareRow()
            } else {
                Section {
                    ForEach(lookups.accounts) { account in
                        NavigationLink {
                            FinAccountDetailView(accountId: account.id, lookups: lookups)
                        } label: {
                            FinAccountRow(account: account)
                        }
                        .finCardRow()
                    }
                }
            }
        }
        .finListStyle()
        .navigationTitle("Contas")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await lookups.load(client: session.client, force: true) }
        .toolbar {
            if canWrite {
                ToolbarItem(placement: .topBarTrailing) {
                    OIconButton(.plus, label: "Adicionar conta") { creating = true }
                        .accessibilityIdentifier("financial.account.add")
                }
            }
        }
        .sheet(isPresented: $creating) { FinAccountFormSheet(editing: nil, lookups: lookups) }
    }
}

private struct FinAccountRow: View {
    let account: FinAccount

    var body: some View {
        HStack(spacing: OSpace.md) {
            IconView(account.kind == "CHECKING" ? .landmark : .wallet).foregroundStyle(Color.oTextMuted)
            VStack(alignment: .leading, spacing: 4) {
                Text(account.name).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(1)
                HStack(spacing: OSpace.xs) {
                    Text(account.kindLabel).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    if account.isDefault { OBadge("Padrão", tone: .primary, style: .outline) }
                    if !account.isActive { OBadge("Inativa", tone: .neutral) }
                    if account.isChargeEnabled { OBadge(FinChargeLabels.provider(account.chargeProvider), tone: .success, icon: .qrcode) }
                }
            }
            Spacer(minLength: OSpace.sm)
            if let balance = account.balance {
                Text(BR.money(balance)).font(.oCalloutMedium).monospacedDigit()
                    .foregroundStyle(FinFmt.isNegative(balance) ? Color.oDangerText : Color.oText)
            }
        }
        .padding(.vertical, OSpace.md)
        .accessibilityElement(children: .combine)
    }
}

private struct FinAccountDetailView: View {
    let accountId: String
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false

    private var canWrite: Bool { session.finPerms.canWrite && session.finPerms.planFinancial }

    var body: some View {
        Group {
            if let account = lookups.account(accountId) {
                content(account)
            } else {
                OEmptyState(icon: .moneyBill, title: "Conta não encontrada")
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle(lookups.account(accountId)?.name ?? "Conta")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if canWrite {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { editing = true } label: { Label("Editar", icon: .edit) }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Excluir", icon: .trashAlt) }
                    } label: {
                        IconView(.ellipsisV, size: 20)
                    }
                    .accessibilityLabel("Ações da conta")
                }
            }
        }
        .sheet(isPresented: $editing) {
            if let account = lookups.account(accountId) { FinAccountFormSheet(editing: account, lookups: lookups) }
        }
        .confirmationDialog("Excluir conta?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { Task { await delete() } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Contas com lançamentos não podem ser excluídas; inative-as.") }
    }

    private func content(_ account: FinAccount) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                FinAccountHeader(account: account)
                FinKPIGrid {
                    OKPICard(title: "Saldo", value: BR.money(account.balance), icon: .wallet, tone: FinFmt.isNegative(account.balance) ? .danger : .primary)
                    OKPICard(title: "Saldo previsto", value: BR.money(account.forecastBalance), icon: .chartLine, tone: .primary)
                    OKPICard(title: "A receber", value: BR.money(account.pendingIn), icon: .arrowDown, tone: .success)
                    OKPICard(title: "A pagar", value: BR.money(account.pendingOut), icon: .arrowUp, tone: .danger)
                }
                OSectionCard("Dados da conta", icon: .landmark) {
                    VStack(alignment: .leading, spacing: OSpace.md) {
                        OInfoRow("Tipo", account.kindLabel)
                        OInfoRow("Situação", account.isActive ? (account.isDefault ? "Ativa · conta padrão" : "Ativa") : "Inativa")
                        OInfoRow("Saldo inicial", BR.money(account.openingBalance))
                        if let start = account.startDate { OInfoRow("Início", BR.date(start)) }
                        if let bank = account.bankCode, !bank.isEmpty { OInfoRow("Banco", bank) }
                        if let agency = account.agency, !agency.isEmpty { OInfoRow("Agência", agency, copyable: true) }
                        if let number = account.accountNumber, !number.isEmpty { OInfoRow("Conta", number, copyable: true) }
                        if let manager = account.manager {
                            NavigationLink(value: AppRoute.contact(id: manager.id)) {
                                FinLinkRow(label: "Gerente", value: manager.name, icon: .user)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                ORowGroup {
                    NavigationLink { FinChargeProviderView(accountId: account.id) } label: {
                        FinNavLabel(title: "Cobranças (Asaas ou Efí)", icon: .handHoldingUsd,
                                    value: account.isChargeEnabled ? FinChargeLabels.provider(account.chargeProvider) : "Não credenciada")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("financial.account.chargeProvider")
                }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await lookups.load(client: session.client, force: true) }
    }

    private func delete() async {
        do {
            try await FinancialService(client: session.client).deleteAccount(accountId)
            await lookups.load(client: session.client, force: true)
            toasts.success("Conta excluída.")
            ChangeFeed.shared.bump(.financial)
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}

/// Cabeçalho do detalhe da conta: nome, tipo e selos.
private struct FinAccountHeader: View {
    let account: FinAccount

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text(account.name).font(.oTitle).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
            Text(account.kindLabel).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            HStack(spacing: OSpace.xs) {
                OBadge(account.isActive ? "Ativa" : "Inativa", tone: account.isActive ? .success : .neutral)
                if account.isDefault { OBadge("Padrão", tone: .primary) }
                if account.isChargeEnabled { OBadge(FinChargeLabels.provider(account.chargeProvider), tone: .success, icon: .qrcode) }
            }
        }
        .oCard()
        .accessibilityElement(children: .combine)
    }
}

private struct FinAccountFormSheet: View {
    let editing: FinAccount?
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var name: String
    @State private var kind: String
    @State private var isDefault: Bool
    @State private var isActive: Bool
    @State private var startDate: Date?
    @State private var openingBalance: String
    @State private var bankCode: String
    @State private var agency: String
    @State private var accountNumber: String

    init(editing: FinAccount?, lookups: FinLookupStore) {
        self.editing = editing
        self.lookups = lookups
        _name = State(initialValue: editing?.name ?? "")
        _kind = State(initialValue: editing?.kind ?? "CHECKING")
        _isDefault = State(initialValue: editing?.isDefault ?? false)
        _isActive = State(initialValue: editing?.isActive ?? true)
        _startDate = State(initialValue: editing?.startDate?.localDate)
        _openingBalance = State(initialValue: editing?.openingBalance ?? "")
        _bankCode = State(initialValue: editing?.bankCode ?? "")
        _agency = State(initialValue: editing?.agency ?? "")
        _accountNumber = State(initialValue: editing?.accountNumber ?? "")
    }

    var body: some View {
        OFormSheet(editing == nil ? "Adicionar conta" : "Editar conta", isSaving: runner.isRunning,
                   canConfirm: !name.trimmingCharacters(in: .whitespaces).isEmpty, error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            OFormSection {
                OTextField("Nome", text: $name, placeholder: "Ex.: Banco do Brasil", required: true, error: runner.message(for: "name"),
                           identifier: "financial.account.name")
                OSelectField("Tipo", selection: $kind, options: [("CHECKING", "Conta corrente"), ("OTHER", "Outros")])
                OOptionalDateField("Data de início", date: $startDate)
                OMoneyField("Saldo inicial", value: $openingBalance, error: runner.message(for: "openingBalance"), allowsNegative: true)
            }
            OFormSection("Dados bancários") {
                OTextField("Código do banco", text: $bankCode, placeholder: "Ex.: 001", keyboard: .numberPad)
                OTextField("Agência", text: $agency, keyboard: .numbersAndPunctuation)
                OTextField("Número da conta", text: $accountNumber, keyboard: .numbersAndPunctuation)
            }
            OFormSection {
                OToggleRow("Conta padrão", subtitle: "Sugerida nos novos lançamentos.", isOn: $isDefault)
                OToggleRow("Ativa", isOn: $isActive)
            }
        }
    }

    private func save() async {
        let service = FinancialService(client: session.client)
        let input = FinAccountInput(name: name.trimmingCharacters(in: .whitespaces), kind: kind, isDefault: isDefault, isActive: isActive,
                                    startDate: startDate?.finLocal, openingBalance: openingBalance.isEmpty ? "0" : openingBalance,
                                    bankCode: bankCode.nilIfBlank, agency: agency.nilIfBlank, accountNumber: accountNumber.nilIfBlank,
                                    managerContactId: editing?.managerContactId)
        let editingId = editing?.id
        let ok = await runner.run { _ in
            if let editingId { _ = try await service.updateAccount(editingId, input) } else { _ = try await service.createAccount(input) }
        }
        guard ok else { return }
        await lookups.load(client: session.client, force: true)
        toasts.success(editing == nil ? "Conta adicionada." : "Conta salva.")
        ChangeFeed.shared.bump(.financial)
        dismiss()
    }
}

// MARK: - Categorias

private struct FinCategoriesSettingsView: View {
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var editing: FinCategory?
    @State private var creating = false
    @State private var deleting: FinCategory?

    private var canWrite: Bool { session.finPerms.canWrite && session.finPerms.planFinancial }

    var body: some View {
        List {
            ForEach(lookups.categories?.items ?? []) { root in
                Section {
                    row(root, child: false)
                    ForEach(root.children ?? []) { child in row(child, child: true) }
                }
            }
        }
        .finListStyle()
        .navigationTitle("Categorias")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await lookups.load(client: session.client, force: true) }
        .toolbar {
            if canWrite {
                ToolbarItem(placement: .topBarTrailing) {
                    OIconButton(.plus, label: "Adicionar categoria") { creating = true }
                }
            }
        }
        .sheet(isPresented: $creating) { FinCategoryFormSheet(editing: nil, lookups: lookups) }
        .sheet(item: $editing) { category in FinCategoryFormSheet(editing: category, lookups: lookups) }
        .confirmationDialog("Excluir categoria?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { category in
            Button("Excluir", role: .destructive) { Task { await delete(category) } }
            Button("Cancelar", role: .cancel) {}
        } message: { category in Text("A categoria \"\(category.name)\" será excluída.") }
    }

    private func row(_ category: FinCategory, child: Bool) -> some View {
        Button {
            if canWrite { editing = category }
        } label: {
            HStack(spacing: OSpace.md) {
                ODot(color: FinHexColor.color(category.color), size: 10)
                Text(category.name).font(child ? .oCallout : .oCalloutMedium).foregroundStyle(category.isActive ? Color.oText : Color.oTextMuted)
                if !category.isActive { OBadge("Inativa", tone: .neutral) }
                if category.isSystem == true { OBadge("Padrão", tone: .primary, style: .outline) }
                Spacer(minLength: 0)
                if let count = category.entriesCount, count > 0 {
                    Text(FinFmt.plural(count, "lançamento", "lançamentos")).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
            }
            .padding(.leading, child ? OSpace.xl : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.oSurface)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canWrite && category.isSystem != true {
                Button { deleting = category } label: { Label("Excluir", icon: .trashAlt) }.tint(Color.oDanger)
            }
        }
    }

    private func delete(_ category: FinCategory) async {
        do {
            try await FinancialService(client: session.client).deleteCategory(category.id)
            await lookups.load(client: session.client, force: true)
            toasts.success("Categoria excluída.")
        } catch {
            toasts.error(error)
        }
    }
}

private struct FinCategoryFormSheet: View {
    let editing: FinCategory?
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var name: String
    @State private var color: String
    @State private var parentId: String
    @State private var allowsEntries: Bool
    @State private var isActive: Bool

    init(editing: FinCategory?, lookups: FinLookupStore) {
        self.editing = editing
        self.lookups = lookups
        _name = State(initialValue: editing?.name ?? "")
        _color = State(initialValue: editing?.color ?? "#626E85")
        _parentId = State(initialValue: editing?.parentId ?? "")
        _allowsEntries = State(initialValue: editing?.allowsEntries ?? true)
        _isActive = State(initialValue: editing?.isActive ?? true)
    }

    private var parentOptions: [(String, String)] {
        let roots = (lookups.categories?.items ?? []).filter { $0.id != editing?.id }
        return [("", "Nenhuma (categoria principal)")] + roots.map { ($0.id, $0.name) }
    }

    private var colorOptions: [(String, String)] {
        var list = FinHexColor.palette
        if !list.contains(where: { $0.0.caseInsensitiveCompare(color) == .orderedSame }) { list.insert((color, "Atual (\(color))"), at: 0) }
        return list
    }

    var body: some View {
        OFormSheet(editing == nil ? "Adicionar categoria" : "Editar categoria", isSaving: runner.isRunning,
                   canConfirm: !name.trimmingCharacters(in: .whitespaces).isEmpty, error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            OTextField("Nome", text: $name, required: true, error: runner.message(for: "name"))
            HStack(alignment: .bottom, spacing: OSpace.md) {
                OSelectField("Cor", selection: $color, options: colorOptions)
                Circle().fill(FinHexColor.color(color)).frame(width: 28, height: 28).padding(.bottom, 8).accessibilityHidden(true)
            }
            OSelectField("Categoria principal", selection: $parentId, options: parentOptions, error: runner.message(for: "parentId"))
                .disabled(editing?.isSystem == true || !(editing?.children ?? []).isEmpty)
            OToggleRow("Aceita lançamentos", isOn: $allowsEntries)
            OToggleRow("Ativa", isOn: $isActive)
        }
    }

    private func save() async {
        let service = FinancialService(client: session.client)
        let input = FinCategoryInput(name: name.trimmingCharacters(in: .whitespaces), color: color, parentId: parentId.isEmpty ? nil : parentId,
                                     allowsEntries: allowsEntries, status: isActive ? "ACTIVE" : "INACTIVE")
        let editingId = editing?.id
        let ok = await runner.run { _ in
            if let editingId { _ = try await service.updateCategory(editingId, input) } else { _ = try await service.createCategory(input) }
        }
        guard ok else { return }
        await lookups.load(client: session.client, force: true)
        toasts.success(editing == nil ? "Categoria adicionada." : "Categoria salva.")
        dismiss()
    }
}

// MARK: - Centros de custo

private struct FinCostCentersSettingsView: View {
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var editing: FinCostCenter?
    @State private var creating = false
    @State private var deleting: FinCostCenter?

    private var canWrite: Bool { session.finPerms.canWrite && session.finPerms.planFinancial }

    var body: some View {
        List {
            if lookups.costCenters.isEmpty {
                OEmptyState(icon: .sitemap, title: "Nenhum centro de custo", message: "Use centros de custo para separar receitas e despesas por área.")
                    .finBareRow()
            }
            Section {
                ForEach(lookups.costCenters) { center in
                    Button {
                        if canWrite { editing = center }
                    } label: {
                        OListRow(center.name, subtitle: center.entriesCount.map { FinFmt.plural($0, "lançamento", "lançamentos") }) {
                            IconView(.sitemap).foregroundStyle(Color.oTextMuted)
                        } trailing: {
                            if !center.isActive { OBadge("Inativo", tone: .neutral) }
                        }
                    }
                    .buttonStyle(.plain)
                    .finCardRow()
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if canWrite {
                            Button { deleting = center } label: { Label("Excluir", icon: .trashAlt) }.tint(Color.oDanger)
                        }
                    }
                }
            }
        }
        .finListStyle()
        .navigationTitle("Centros de custo")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await lookups.load(client: session.client, force: true) }
        .toolbar {
            if canWrite {
                ToolbarItem(placement: .topBarTrailing) {
                    OIconButton(.plus, label: "Adicionar centro de custo") { creating = true }
                }
            }
        }
        .sheet(isPresented: $creating) { FinCostCenterFormSheet(editing: nil, lookups: lookups) }
        .sheet(item: $editing) { center in FinCostCenterFormSheet(editing: center, lookups: lookups) }
        .confirmationDialog("Excluir centro de custo?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { center in
            Button("Excluir", role: .destructive) { Task { await delete(center) } }
            Button("Cancelar", role: .cancel) {}
        } message: { center in Text("\"\(center.name)\" será excluído.") }
    }

    private func delete(_ center: FinCostCenter) async {
        do {
            try await FinancialService(client: session.client).deleteCostCenter(center.id)
            await lookups.load(client: session.client, force: true)
            toasts.success("Centro de custo excluído.")
        } catch {
            toasts.error(error)
        }
    }
}

private struct FinCostCenterFormSheet: View {
    let editing: FinCostCenter?
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var name: String
    @State private var isActive: Bool

    init(editing: FinCostCenter?, lookups: FinLookupStore) {
        self.editing = editing
        self.lookups = lookups
        _name = State(initialValue: editing?.name ?? "")
        _isActive = State(initialValue: editing?.isActive ?? true)
    }

    var body: some View {
        OFormSheet(editing == nil ? "Adicionar centro de custo" : "Editar centro de custo", isSaving: runner.isRunning,
                   canConfirm: !name.trimmingCharacters(in: .whitespaces).isEmpty, error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            OTextField("Nome", text: $name, required: true, error: runner.message(for: "name"))
            OToggleRow("Ativo", isOn: $isActive)
        }
    }

    private func save() async {
        let service = FinancialService(client: session.client)
        let input = FinCostCenterInput(name: name.trimmingCharacters(in: .whitespaces), status: isActive ? "ACTIVE" : "INACTIVE")
        let editingId = editing?.id
        let ok = await runner.run { _ in
            if let editingId { _ = try await service.updateCostCenter(editingId, input) } else { _ = try await service.createCostCenter(input) }
        }
        guard ok else { return }
        await lookups.load(client: session.client, force: true)
        toasts.success(editing == nil ? "Centro de custo adicionado." : "Centro de custo salvo.")
        dismiss()
    }
}

// MARK: - Faturamento

private struct FinTaxDraft: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var pct: String
    var minRetention: String
}

/// Faturamento (administrador): próximo número de fatura, retenções e Simples Nacional.
private struct FinBillingSettingsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loaded = false
    @State private var loadError: Error?
    @State private var nextNumber = ""
    @State private var simples = false
    @State private var taxes: [FinTaxDraft] = []
    @State private var runner = ActionRunner()

    private var canWrite: Bool { session.finPerms.canWrite }

    var body: some View {
        Group {
            if loaded {
                form
            } else if let loadError {
                OErrorState(error: loadError) { await load() }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle("Faturamento")
        .navigationBarTitleDisplayMode(.inline)
        .task { if !loaded { await load() } }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                if let error = runner.error { OBanner(error.userMessage, tone: .danger) }
                OSectionCard("Numeração", icon: .listOl) {
                    OTextField("Próximo número de fatura", text: $nextNumber, error: runner.message(for: "nextInvoiceNumber"), keyboard: .numberPad)
                }
                OSectionCard("Regime tributário", icon: .landmark) {
                    OToggleRow("Optante pelo Simples Nacional", subtitle: "Sem retenções nas faturas.", isOn: $simples)
                }
                OSectionCard("Retenções", icon: .calculator) {
                    VStack(alignment: .leading, spacing: OSpace.md) {
                        ForEach($taxes) { $tax in
                            VStack(alignment: .leading, spacing: OSpace.sm) {
                                HStack(alignment: .bottom) {
                                    OTextField("Imposto", text: $tax.name, placeholder: "Ex.: IRRF")
                                    OIconButton(.trashAlt, label: "Remover \(tax.name)", tint: .oTextMuted) {
                                        taxes.removeAll { $0.id == tax.id }
                                    }
                                }
                                HStack(spacing: OSpace.sm) {
                                    FinPercentField(label: "Alíquota", text: $tax.pct)
                                    OMoneyField("Retenção mínima", value: $tax.minRetention)
                                }
                            }
                            ODivider()
                        }
                        OButton("Adicionar imposto", icon: .plus, variant: .ghost, size: .small) {
                            taxes.append(FinTaxDraft(name: "", pct: "", minRetention: ""))
                        }
                    }
                }
                .disabled(simples)
                if canWrite {
                    OButton("Salvar", icon: .check, fullWidth: true, isLoading: runner.isRunning) { Task { await save() } }
                        .accessibilityIdentifier("financial.billing.save")
                }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
    }

    private func load() async {
        do {
            let settings = try await FinancialService(client: session.client).billingSettings()
            nextNumber = String(settings.nextInvoiceNumber)
            simples = settings.simplesNacional
            taxes = settings.taxes.map {
                FinTaxDraft(name: $0.name, pct: FinFmt.numberText($0.pct.double), minRetention: BR.decimalString($0.minRetention.decimal))
            }
            loadError = nil
            loaded = true
        } catch {
            loadError = error
        }
    }

    private func save() async {
        let service = FinancialService(client: session.client)
        let number = Int(nextNumber.filter(\.isNumber)) ?? 1
        let rules = taxes.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }.map {
            FinBillingTaxRule(name: $0.name.trimmingCharacters(in: .whitespaces), pct: FinFlex(FinFmt.number($0.pct)),
                              minRetention: FinFlex(FinFmt.double($0.minRetention)))
        }
        let isSimples = simples
        let ok = await runner.run { _ in _ = try await service.updateBillingSettings(nextInvoiceNumber: number, taxes: rules, simplesNacional: isSimples) }
        guard ok else { return }
        toasts.success("Configurações de faturamento salvas.")
    }
}
