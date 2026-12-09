import OrvyaKit
import SwiftUI

/// Configurações do financeiro: Contas | Categorias | Centros de custo | Faturamento (administrador).
struct FinSettingsSection: View {
    let lookups: FinLookups
    @Environment(SessionStore.self) private var session

    var body: some View {
        let access = session.finAccess
        List {
            Group {
                Section {
                    NavigationLink { FinAccountsView(lookups: lookups) } label: { Label("Contas", systemImage: "banknote") }
                        .accessibilityIdentifier("financial.config.contas")
                    NavigationLink { FinCategoriesView(lookups: lookups) } label: { Label("Categorias", systemImage: "tag") }
                        .accessibilityIdentifier("financial.config.categorias")
                    NavigationLink { FinCostCentersView(lookups: lookups) } label: { Label("Centros de custo", systemImage: "square.stack.3d.up") }
                        .accessibilityIdentifier("financial.config.centros")
                    if access.admin {
                        NavigationLink { FinBillingSettingsView() } label: { Label("Faturamento", systemImage: "doc.text") }
                            .accessibilityIdentifier("financial.config.faturamento")
                    }
                } footer: {
                    if !access.planFinancial { Text("Criar e alterar contas, categorias e centros de custo não está incluído no plano do escritório.") }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
    }
}

// MARK: - Contas

struct FinAccountsView: View {
    let lookups: FinLookups
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var editing: FinAccount?
    @State private var creating = false
    @State private var deleting: FinAccount?
    @State private var credentialing: String?

    private var canWrite: Bool { session.finAccess.canWrite && session.finAccess.planFinancial }

    var body: some View {
        List {
            Group {
                if let error = lookups.error, lookups.accounts.isEmpty {
                    ErrorStateView(error: error) { await lookups.load(session, force: true) }
                        .listRowBackground(Color.clear)
                } else if lookups.accounts.isEmpty && lookups.loaded {
                    EmptyStateView(title: "Nenhuma conta cadastrada", systemImage: "banknote")
                        .listRowBackground(Color.clear)
                }
                ForEach(lookups.accounts) { a in
                    FinEditableRow(canEdit: canWrite, action: { editing = a }) { FinAccountRow(account: a) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if canWrite && !a.isDefault {
                                Button(role: .destructive) { deleting = a } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                            }
                        }
                        .contextMenu {
                            Button { credentialing = a.id } label: {
                                Label(a.isChargeEnabled ? "Ver credenciamento" : (a.chargeStatus == "WEBHOOK_PENDING" ? "Concluir credenciamento" : "Credenciar"), systemImage: "creditcard")
                            }
                            if canWrite {
                                Button { editing = a } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                                if !a.isDefault { Button(role: .destructive) { deleting = a } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) } }
                            }
                        }
                }
                Section {
                    ForEach(lookups.accounts) { a in
                        NavigationLink { FinChargeProviderView(accountId: a.id) } label: {
                            HStack {
                                Text(a.name)
                                Spacer()
                                if a.isChargeEnabled {
                                    StatusBadge(text: "Credenciada · \(FinChargeLabels.provider(a.chargeProvider))", tone: .success)
                                } else {
                                    Text(a.chargeStatus == "WEBHOOK_PENDING" ? "Concluir credenciamento" : "Credenciar").font(.orvya(.footnote)).foregroundStyle(Color.brandPrimary)
                                }
                            }
                        }
                    }
                } header: { Text("Cobranças (Asaas ou Efí)") }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .navigationTitle("Contas")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("financial.contas")
        .toolbar {
            if canWrite {
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Button { creating = true } label: { Label("Adicionar conta", systemImage: "plus") }
                        .accessibilityIdentifier("financial.novo")
                }.orvyaHeaderTint() }
            }
        }
        .refreshable { await lookups.load(session, force: true) }
        .task { await lookups.load(session) }
        .sheet(isPresented: $creating) { FinAccountForm(account: nil, lookups: lookups) { id in credentialing = id } }
        .sheet(item: $editing) { a in FinAccountForm(account: a, lookups: lookups) { id in credentialing = id } }
        .navigationDestination(item: $credentialing) { id in FinChargeProviderView(accountId: id) }
        .confirmDelete(deleting.map { "Excluir a conta \"\($0.name)\"?" } ?? "Excluir a conta?", message: "Contas com lançamentos não podem ser excluídas; desative-as.",
                       isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let a = deleting { Task { await remove(a) } }
        }
    }

    private func remove(_ a: FinAccount) async {
        do {
            try await session.finService.deleteAccount(a.id)
            toasts.success("A conta foi excluída.")
            await lookups.load(session, force: true)
        } catch {
            toasts.error(error)
        }
    }
}

/// Linha que abre a edição quando a pessoa pode alterar; senão, só mostra o conteúdo, sem o cinza de botão
/// desabilitado (a lista fica legível e o menu de contexto continua disponível).
private struct FinEditableRow<Content: View>: View {
    let canEdit: Bool
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        if canEdit {
            Button(action: action) { content() }
                .foregroundStyle(Color.orvyaInk)
        } else {
            content()
        }
    }
}

struct FinAccountRow: View {
    let account: FinAccount

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(account.name).font(.orvya(.body, weight: .medium))
                    if account.isDefault { StatusBadge(text: "Padrão", tone: .info) }
                    if !account.isActive { StatusBadge(text: "Inativa", tone: .neutral) }
                }
                Text(sub).font(.orvya(.caption)).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(BR.money(account.balance)).font(.orvya(.body).monospacedDigit())
                    .foregroundStyle(FinFormat.isNegative(account.balance) ? Color.statusDanger : Color.orvyaInk)
                Text("previsto \(BR.money(account.forecastBalance))").font(.orvya(.caption2)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var sub: String {
        if account.kind != "CHECKING" { return "Outros" }
        let parts = [account.bankCode, account.agency.map { "Ag. \($0)" }, account.accountNumber.map { "C/C \($0)" }].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? "Conta corrente" : parts.joined(separator: " · ")
    }
}

/// Adicionar/editar conta, com "Salvar e credenciar".
struct FinAccountForm: View {
    let account: FinAccount?
    let lookups: FinLookups
    var onCredential: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var kind = "CHECKING"
    @State private var name = ""
    @State private var hasStart = false
    @State private var startDate = LocalDate.today
    @State private var opening = ""
    @State private var bankCode = ""
    @State private var agency = ""
    @State private var accountNumber = ""
    @State private var manager: SuggestOption?
    @State private var isDefault = false
    @State private var isActive = true
    @State private var hydrated = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let startDate: LocalDate
        let managerId: String?
        let flags: [Bool]
        let texts: [String]
    }

    private var snapshot: Snapshot {
        Snapshot(startDate: startDate, managerId: manager?.id, flags: [hasStart, isDefault, isActive],
                 texts: [kind, name, opening, bankCode, agency, accountNumber])
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    FinFormError(runner: runner)
                    Section {
                        Picker("Tipo de conta", selection: $kind) {
                            Text("Conta corrente").tag("CHECKING")
                            Text("Outros").tag("OTHER")
                        }
                        .pickerStyle(.segmented)
                        TextField("Nome", text: $name, prompt: Text("Ex.: Banco do Brasil — Conta corrente"))
                            .accessibilityIdentifier("financial.nome")
                        FieldErrorText(message: runner.message(for: "name"))
                    }
                    Section {
                        Toggle("Informar início", isOn: $hasStart)
                        if hasStart { DatePicker("Início", selection: $startDate.finDate, displayedComponents: .date) }
                        FinMoneyField(title: "Saldo inicial", text: $opening, error: runner.message(for: "openingBalance"), allowsNegative: true)
                    } footer: {
                        Text("Para saldo negativo, digite “-” antes do valor.")
                    }
                    if kind == "CHECKING" {
                        Section {
                            TextField("Banco", text: $bankCode, prompt: Text("Ex.: 001 - Banco do Brasil"))
                            // Números com o dígito (1234-5); o teclado ainda troca para letras no dígito "X".
                            TextField("Agência", text: $agency)
                                .keyboardType(.numbersAndPunctuation)
                                .autocorrectionDisabled()
                            TextField("Conta", text: $accountNumber)
                                .keyboardType(.numbersAndPunctuation)
                                .autocorrectionDisabled()
                            EntityPicker(title: "Gerente", type: .contact, selection: $manager, placeholder: "Contato do gerente da conta")
                            FieldErrorText(message: runner.message(for: "managerContactId"))
                        }
                    }
                    Section {
                        Toggle("Conta padrão", isOn: $isDefault)
                            .disabled(account?.isDefault == true)
                            .onChange(of: isDefault) { _, v in if v { isActive = true } }
                        Toggle("Ativa", isOn: $isActive).disabled(isDefault)
                    } footer: {
                        if account?.isChargeEnabled == true { Text("Credenciada para cobranças.") }
                    }
                    if account?.isChargeEnabled != true {
                        Section {
                            Button("Salvar e credenciar") { Task { await save(credential: true) } }.disabled(runner.isRunning)
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(account == nil ? "Adicionar conta" : "Editar conta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(account == nil ? "Adicionar conta" : "Salvar", isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await save(credential: false) }
            }
            .onAppear {
                hydrate()
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func hydrate() {
        guard !hydrated, let a = account else { hydrated = true; return }
        hydrated = true
        kind = a.kind
        name = a.name
        hasStart = a.startDate != nil
        startDate = a.startDate ?? .today
        opening = a.openingBalance.map { FinFormat.input($0) } ?? ""
        bankCode = a.bankCode ?? ""
        agency = a.agency ?? ""
        accountNumber = a.accountNumber ?? ""
        manager = a.manager.map { SuggestOption(id: $0.id, label: $0.name) }
        isDefault = a.isDefault
        isActive = a.isActive
    }

    private func save(credential: Bool) async {
        let svc = session.finService
        let input = FinAccountInput(name: name, kind: kind, isDefault: isDefault, isActive: isActive, startDate: hasStart ? startDate : nil,
                                    openingBalance: FinFormat.api(opening) ?? "0", bankCode: bankCode.nilIfBlank, agency: agency.nilIfBlank,
                                    accountNumber: accountNumber.nilIfBlank, managerContactId: manager?.id)
        var saved: FinAccount?
        let ok = await runner.run { _ in
            if let a = account { saved = try await svc.updateAccount(a.id, input) } else { saved = try await svc.createAccount(input) }
        }
        guard ok, let saved else { return }
        toasts.success(account == nil ? "A conta foi adicionada." : "A conta foi alterada.")
        await lookups.load(session, force: true)
        dismiss()
        if credential { onCredential(saved.id) }
    }
}

// MARK: - Categorias

struct FinCategoriesView: View {
    let lookups: FinLookups
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var editing: FinCategory?
    @State private var creating = false
    @State private var deleting: FinCategory?

    private var canWrite: Bool { session.finAccess.canWrite && session.finAccess.planFinancial }

    var body: some View {
        List {
            Group {
                if let error = lookups.error, lookups.categories == nil {
                    ErrorStateView(error: error) { await lookups.load(session, force: true) }
                        .listRowBackground(Color.clear)
                }
                ForEach(lookups.categories?.items ?? []) { c in
                    Section {
                        row(c, child: false)
                        ForEach(c.children ?? []) { k in row(k, child: true) }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .navigationTitle("Categorias")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("financial.categorias")
        .toolbar {
            if canWrite {
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Button { creating = true } label: { Label("Adicionar categoria", systemImage: "plus") }.accessibilityIdentifier("financial.novo")
                }.orvyaHeaderTint() }
            }
        }
        .refreshable { await lookups.load(session, force: true) }
        .task { await lookups.load(session) }
        .sheet(isPresented: $creating) { FinCategoryForm(category: nil, lookups: lookups) }
        .sheet(item: $editing) { FinCategoryForm(category: $0, lookups: lookups) }
        .confirmDelete(deleting.map { "Excluir a categoria \"\($0.name)\"?" } ?? "Excluir a categoria?", message: "Categorias com lançamentos não podem ser excluídas; desative-as.",
                       isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let c = deleting { Task { await remove(c) } }
        }
    }

    private func row(_ c: FinCategory, child: Bool) -> some View {
        FinEditableRow(canEdit: canWrite, action: { editing = c }) {
            HStack(spacing: 8) {
                Circle().fill(Color(finHex: c.color)).frame(width: 12, height: 12).accessibilityHidden(true)
                Text(c.name).font(.orvya(.body, weight: child ? .regular : .medium)).padding(.leading, child ? 16 : 0)
                if c.isSystem == true { Image(systemName: "lock.fill").font(.orvya(.caption)).foregroundStyle(.secondary).accessibilityLabel("Categoria do sistema") }
                Spacer()
                if !c.allowsEntries { Text("Sem lançamento").font(.orvya(.caption)).foregroundStyle(.secondary) }
                if !c.isActive { StatusBadge(text: "Inativa", tone: .neutral) }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canWrite && c.isSystem != true {
                Button(role: .destructive) { deleting = c } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
            }
        }
    }

    private func remove(_ c: FinCategory) async {
        do {
            try await session.finService.deleteCategory(c.id)
            toasts.success("A categoria foi excluída.")
            await lookups.load(session, force: true)
        } catch {
            toasts.error(error)
        }
    }
}

struct FinCategoryForm: View {
    let category: FinCategory?
    let lookups: FinLookups

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var name = ""
    @State private var color = Color.brandPrimary
    @State private var parentId = ""
    @State private var allowsEntries = true
    @State private var active = true
    @State private var hydrated = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário (a cor como "#RRGGBB"), para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let texts: [String]
        let flags: [Bool]
    }

    private var snapshot: Snapshot { Snapshot(texts: [name, color.finHex, parentId], flags: [allowsEntries, active]) }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    private var hasChildren: Bool { !(category?.children ?? []).isEmpty }
    private var roots: [FinCategory] { (lookups.categories?.items ?? []).filter { $0.id != category?.id && $0.parentId == nil } }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    FinFormError(runner: runner)
                    Section {
                        TextField("Nome", text: $name).accessibilityIdentifier("financial.nome")
                        FieldErrorText(message: runner.message(for: "name"))
                        ColorPicker("Cor", selection: $color, supportsOpacity: false)
                        FieldErrorText(message: runner.message(for: "color"))
                        Picker("Categoria pai", selection: $parentId) {
                            Text("Nenhuma (categoria principal)").tag("")
                            ForEach(roots) { Text($0.name).tag($0.id) }
                        }
                        .disabled(hasChildren || category?.isSystem == true)
                        FieldErrorText(message: runner.message(for: "parentId"))
                    } footer: {
                        if hasChildren { Text("Categorias com subcategorias não podem ter categoria pai.") }
                    }
                    Section {
                        Toggle("Permite lançamento", isOn: $allowsEntries).disabled(category?.defaultFor != nil)
                        Toggle("Ativa", isOn: $active).disabled(category?.defaultFor != nil)
                    } footer: {
                        if category?.isSystem == true {
                            Text("Categoria do sistema: não pode ser excluída\(category?.defaultFor != nil ? " nem desativada, por ser padrão" : "").")
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(category == nil ? "Adicionar categoria" : "Editar categoria")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(category == nil ? "Adicionar categoria" : "Salvar", isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await save() }
            }
            .onAppear {
                guard !hydrated else { return }
                hydrated = true
                if let c = category {
                    name = c.name
                    color = Color(finHex: c.color)
                    parentId = c.parentId ?? ""
                    allowsEntries = c.allowsEntries
                    active = c.isActive
                }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        let svc = session.finService
        let input = FinCategoryInput(name: name, color: color.finHex, parentId: parentId.isEmpty ? nil : parentId, allowsEntries: allowsEntries, status: active ? "ACTIVE" : "INACTIVE")
        let ok = await runner.run { _ in
            if let c = category { _ = try await svc.updateCategory(c.id, input) } else { _ = try await svc.createCategory(input) }
        }
        guard ok else { return }
        toasts.success(category == nil ? "A categoria foi adicionada." : "A categoria foi alterada.")
        await lookups.load(session, force: true)
        dismiss()
    }
}

// MARK: - Centros de custo

struct FinCostCentersView: View {
    let lookups: FinLookups
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var editing: FinCostCenter?
    @State private var creating = false
    @State private var deleting: FinCostCenter?

    private var canWrite: Bool { session.finAccess.canWrite && session.finAccess.planFinancial }

    var body: some View {
        List {
            Group {
                if let error = lookups.error, lookups.costCenters.isEmpty {
                    ErrorStateView(error: error) { await lookups.load(session, force: true) }
                        .listRowBackground(Color.clear)
                } else if lookups.costCenters.isEmpty && lookups.loaded {
                    EmptyStateView(title: "Nenhum centro de custo cadastrado", systemImage: "square.stack.3d.up")
                        .listRowBackground(Color.clear)
                }
                ForEach(lookups.costCenters) { c in
                    FinEditableRow(canEdit: canWrite, action: { editing = c }) {
                        HStack {
                            Text(c.name)
                            Spacer()
                            StatusBadge(text: c.isActive ? "Ativo" : "Inativo", tone: c.isActive ? .success : .neutral)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if canWrite { Button(role: .destructive) { deleting = c } label: { Label("Excluir", systemImage: OrvyaIcon.delete) } }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .navigationTitle("Centros de custo")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("financial.centros")
        .toolbar {
            if canWrite {
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Button { creating = true } label: { Label("Adicionar centro de custo", systemImage: "plus") }.accessibilityIdentifier("financial.novo")
                }.orvyaHeaderTint() }
            }
        }
        .refreshable { await lookups.load(session, force: true) }
        .task { await lookups.load(session) }
        .sheet(isPresented: $creating) { FinCostCenterForm(center: nil, lookups: lookups) }
        .sheet(item: $editing) { FinCostCenterForm(center: $0, lookups: lookups) }
        .confirmDelete(deleting.map { "Excluir o centro de custo \"\($0.name)\"?" } ?? "Excluir o centro de custo?",
                       isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let c = deleting { Task { await remove(c) } }
        }
    }

    private func remove(_ c: FinCostCenter) async {
        do {
            try await session.finService.deleteCostCenter(c.id)
            toasts.success("O centro de custo foi excluído.")
            await lookups.load(session, force: true)
        } catch {
            toasts.error(error)
        }
    }
}

struct FinCostCenterForm: View {
    let center: FinCostCenter?
    let lookups: FinLookups

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var name = ""
    @State private var active = true
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let name: String
        let active: Bool
    }

    private var snapshot: Snapshot { Snapshot(name: name, active: active) }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    FinFormError(runner: runner)
                    Section {
                        TextField("Nome", text: $name).accessibilityIdentifier("financial.nome")
                        FieldErrorText(message: runner.message(for: "name"))
                        Toggle("Ativo", isOn: $active)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(center == nil ? "Adicionar centro de custo" : "Editar centro de custo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(center == nil ? "Adicionar centro de custo" : "Salvar", isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await save() }
            }
            .onAppear {
                if let c = center, name.isEmpty { name = c.name; active = c.isActive }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
        // Também em tela cheia: com o texto grande do sistema, a metade da tela cortava o formulário.
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        let svc = session.finService
        let input = FinCostCenterInput(name: name, status: active ? "ACTIVE" : "INACTIVE")
        let ok = await runner.run { _ in
            if let c = center { _ = try await svc.updateCostCenter(c.id, input) } else { _ = try await svc.createCostCenter(input) }
        }
        guard ok else { return }
        toasts.success(center == nil ? "O centro de custo foi adicionado." : "O centro de custo foi alterado.")
        await lookups.load(session, force: true)
        dismiss()
    }
}

// MARK: - Faturamento (administrador)

struct FinBillingSettingsView: View {
    @Environment(SessionStore.self) private var session
    @State private var state = FinState<FinBillingSettings>()
    @State private var editing = false

    var body: some View {
        List {
            Group {
                if let b = state.value {
                    Section("Dados do faturamento") {
                        InfoRow(label: "Próxima fatura", value: String(b.nextInvoiceNumber))
                        ForEach(b.taxes, id: \.name) { t in
                            InfoRow(label: t.name, value: "\(t.pct.raw.replacingOccurrences(of: ".", with: ","))% do valor bruto, mínimo de \(BR.money(t.minRetention.raw))")
                        }
                        InfoRow(label: "Simples Nacional", value: b.simplesNacional ? "Sim, sem retenções" : "Não")
                    }
                } else if let error = state.error {
                    ErrorStateView(error: error) { await load() }
                        .listRowBackground(Color.clear)
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .navigationTitle("Faturamento")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Só para quem pode alterar (no somente leitura, o botão desabilitado não dizia o motivo).
            if !session.finAccess.readOnly {
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Button { editing = true } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                        .disabled(state.value == nil)
                        .accessibilityIdentifier("financial.editar")
                }.orvyaHeaderTint() }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $editing) {
            if let b = state.value { FinBillingSettingsForm(settings: b) { state.set($0) } }
        }
    }

    private func load() async { await state.load { try await session.finService.billingSettings() } }
}

struct FinBillingSettingsForm: View {
    let settings: FinBillingSettings
    var onSaved: (FinBillingSettings) -> Void

    struct TaxRow: Identifiable {
        let id = UUID()
        var name: String
        var pct: String
        var min: String
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var next = ""
    @State private var taxes: [TaxRow] = []
    @State private var simples = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário (o conteúdo de cada retenção), para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let next: String
        let taxes: [[String]]
        let simples: Bool
    }

    private var snapshot: Snapshot { Snapshot(next: next, taxes: taxes.map { [$0.name, $0.pct, $0.min] }, simples: simples) }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    FinFormError(runner: runner)
                    Section {
                        // Com o rótulo ao lado: preenchido, o campo mostrava só o número, sem dizer o que era.
                        LabeledContent("Próxima fatura") {
                            TextField("Próxima fatura", text: $next)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                        FieldErrorText(message: runner.message(for: "nextInvoiceNumber"))
                    }
                    Section {
                        ForEach($taxes) { $t in
                            VStack(alignment: .leading, spacing: 8) {
                                TextField("Nome (ex.: IRRF)", text: $t.name)
                                FinPercentField(title: "Percentual", text: $t.pct)
                                FinMoneyField(title: "Retenção mínima", text: $t.min, identifier: "financial.retencao")
                            }
                        }
                        .onDelete { taxes.remove(atOffsets: $0) }
                        if taxes.count < 10 {
                            Button { taxes.append(TaxRow(name: "", pct: "", min: "")) } label: { Label("Adicionar retenção", systemImage: "plus") }
                                .orvyaAddField()
                        }
                    } header: {
                        Text("Retenções")
                    } footer: {
                        Text("Até 10 retenções. Arraste para a esquerda para remover.")
                    }
                    Section {
                        Toggle("Simples Nacional (sem retenções)", isOn: $simples)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Faturamento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Salvar", isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await save() }
            }
            .onAppear {
                guard next.isEmpty else { return }
                next = String(settings.nextInvoiceNumber)
                taxes = settings.taxes.map { TaxRow(name: $0.name, pct: FinFormat.numberInput($0.pct.double), min: FinFormat.input($0.minRetention.raw)) }
                simples = settings.simplesNacional
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        let svc = session.finService
        let rules = taxes.map { FinBillingTaxRule(name: $0.name, pct: FinFlex(FinFormat.number($0.pct)), minRetention: FinFlex(Decimal(finAPI: FinFormat.api($0.min) ?? "0").finDouble)) }
        let number = Int(next.trimmingCharacters(in: .whitespaces)) ?? 0
        var saved: FinBillingSettings?
        let ok = await runner.run { _ in saved = try await svc.updateBillingSettings(nextInvoiceNumber: number, taxes: rules, simplesNacional: simples) }
        guard ok, let saved else { return }
        toasts.success("Dados do faturamento atualizados.")
        onSaved(saved)
        dismiss()
    }
}

extension Decimal {
    var finDouble: Double { NSDecimalNumber(decimal: self).doubleValue }
}
