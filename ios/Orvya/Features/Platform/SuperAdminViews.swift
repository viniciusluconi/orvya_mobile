import OrvyaKit
import SwiftUI

// Super Admin no iPhone: Painel (leitura), Contas e usuários, Atendimento, Cobranças, Atividades e Perfil, conforme o
// papel e as áreas (`SAAccess`). As demais áreas ficam no Orvya web (ver docs/ios/paridade/platform.md).

/// Lista numerada do painel (`{ data, page, pageSize, total }`) no `PagedLoader` da base: o cursor é a próxima página.
@MainActor
enum SAPaging {
    static func loader<Item: Decodable & Sendable & Identifiable>(
        _ fetch: @escaping @Sendable (Int) async throws -> (items: [Item], total: Int, hasMore: Bool)
    ) -> PagedLoader<Item> {
        PagedLoader { cursor in
            let page = Int(cursor ?? "1") ?? 1
            let r = try await fetch(page)
            return Page(items: r.items, nextCursor: r.hasMore ? String(page + 1) : nil, total: r.total)
        }
    }
}

enum SAJSON {
    /// Antes e depois da auditoria em texto legível.
    static func pretty(_ value: JSONValue?) -> String? {
        guard let value, !value.isNull else { return nil }
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(value)).map { String(decoding: $0, as: UTF8.self) }
    }
}

/// Raiz para quem é só da plataforma (sem escritório): as áreas permitidas e Sair.
struct SuperAdminRootView: View {
    @Environment(SessionStore.self) private var session
    @State private var confirmLogout = false

    init() {}

    var body: some View {
        NavigationStack {
            SuperAdminHomeView()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { confirmLogout = true } label: { Label("Sair", systemImage: "rectangle.portrait.and.arrow.right") }
                            .accessibilityIdentifier("superadmin.sair")
                    }
                }
                .confirmationDialog("Sair do Orvya?", isPresented: $confirmLogout, titleVisibility: .visible) {
                    Button("Sair", role: .destructive) { Task { await session.logout() } }
                    Button("Cancelar", role: .cancel) {}
                }
        }
    }
}

/// Entrada do Super Admin (também a partir do menu Mais, para a equipe da plataforma com escritório).
struct SuperAdminHomeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var search = ""
    @State private var results: SASearchResult?
    @State private var searchError: Error?

    init() {}

    var body: some View {
        let me = session.me
        let access = me.map { SAAccess(user: $0.user) } ?? SAAccess(role: .none, areas: [], isPrimary: false)
        List {
            if me?.impersonation != nil {
                Section { BannerView(text: "O painel não abre durante o acesso como outra pessoa. Encerre o acesso no Orvya web.", tone: .warning, systemImage: "person.badge.shield.checkmark") }
            }
            if !search.trimmingCharacters(in: .whitespaces).isEmpty, access.hasFullAccess {
                searchSection(access)
            } else {
                Section {
                    LabeledContent("Papel", value: SALabels.platformRole[access.role.rawValue] ?? access.role.rawValue)
                    if !access.isPrimary {
                        LabeledContent("Áreas", value: PlatformArea.allCases.filter { access.has($0) }.map(\.label).joined(separator: ", ").nilIfBlank ?? "Nenhuma")
                    } else {
                        LabeledContent("Áreas", value: "Acesso total")
                    }
                }
                Section("Áreas do painel") {
                    NavigationLink { SADashboardView() } label: { Label("Painel", systemImage: "rectangle.3.group") }
                        .accessibilityIdentifier("superadmin.painel")
                    if access.canOpenAccounts {
                        NavigationLink { SAAccountsView() } label: { Label("Contas e usuários", systemImage: "building.2") }
                            .accessibilityIdentifier("superadmin.contas")
                    }
                    if access.canOpenSupport(features: me?.features ?? [:]) {
                        NavigationLink { SASupportListView() } label: { Label("Atendimento", systemImage: "bubble.left.and.bubble.right") }
                            .accessibilityIdentifier("superadmin.atendimento")
                    }
                    if access.canOpenBilling {
                        NavigationLink { SABillingView() } label: { Label("Cobranças", systemImage: "doc.text.below.ecg") }
                            .accessibilityIdentifier("superadmin.cobrancas")
                    }
                    if access.canOpenActivity {
                        NavigationLink { SAActivityView() } label: { Label("Atividades", systemImage: "clock.arrow.circlepath") }
                            .accessibilityIdentifier("superadmin.atividades")
                    }
                    NavigationLink { SAProfileView() } label: { Label("Perfil", systemImage: "person.crop.circle") }
                        .accessibilityIdentifier("superadmin.perfil")
                }
                Section {
                    if let url = PlatformWeb.url("/superadmin") {
                        Button { openURL(url) } label: { Label("Abrir o painel completo no navegador", systemImage: "safari") }
                    }
                } footer: {
                    Text("Planos, Integrações, Configurações, Equipe Superadmin, Aquisição, Alterar versão e o acesso como outra pessoa ficam no Orvya web, no computador.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("platform.lista")
        .navigationTitle("Super Admin")
        .modifier(SASearchModifier(enabled: access.hasFullAccess, search: $search))
        .task(id: search) {
            let term = search.trimmingCharacters(in: .whitespaces)
            guard access.hasFullAccess, term.count >= 2 else { results = nil; return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            do {
                results = try await SuperadminService(client: session.client).search(term)
                searchError = nil
            } catch {
                searchError = error
            }
        }
    }

    @ViewBuilder
    private func searchSection(_ access: SAAccess) -> some View {
        if let searchError {
            Section { ErrorStateView(error: searchError) }
        } else if let results {
            Section("Escritórios") {
                if results.tenants.isEmpty { Text("Nenhum escritório").foregroundStyle(.secondary) }
                ForEach(results.tenants) { t in
                    NavigationLink { SATenantDetailView(id: t.id, name: t.name) } label: {
                        LabeledContent(t.name, value: t.status.flatMap { SALabels.tenantStatus[$0] } ?? "")
                    }
                }
            }
            Section("Usuários") {
                if results.users.isEmpty { Text("Nenhum usuário").foregroundStyle(.secondary) }
                ForEach(results.users) { u in
                    NavigationLink { SAUserDetailView(id: u.id, name: u.name) } label: {
                        VStack(alignment: .leading) { Text(u.name); Text(u.email).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            Section("Faturas") {
                if results.invoices.isEmpty { Text("Nenhuma fatura").foregroundStyle(.secondary) }
                ForEach(results.invoices) { i in
                    NavigationLink { SAInvoiceDetailView(id: i.id) } label: {
                        LabeledContent(i.tenantName ?? i.asaasPaymentId ?? i.id, value: BR.money(i.value))
                    }
                }
            }
        } else {
            Section { Text("Digite ao menos 2 caracteres.").foregroundStyle(.secondary) }
        }
    }
}

/// Busca do cabeçalho (só com acesso total, como a rota exige as 4 áreas).
private struct SASearchModifier: ViewModifier {
    let enabled: Bool
    @Binding var search: String

    func body(content: Content) -> some View {
        if enabled {
            content.searchable(text: $search, prompt: "Escritórios, pessoas ou faturas")
        } else {
            content
        }
    }
}

// MARK: - Painel

struct SADashboardView: View {
    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<SADashboard>?
    @State private var system: Loader<SASystemPanel>?

    var body: some View {
        let access = session.me.map { SAAccess(user: $0.user) }
        PlatformLoadView(loader: loader) { d in
            List {
                if d.maintenance?.enabled == true {
                    Section { BannerView(text: "Manutenção ligada. \(d.maintenance?.message ?? "")", tone: .warning, systemImage: "wrench.and.screwdriver") }
                }
                if d.scoped {
                    if !d.cards.isEmpty {
                        Section { PlatformStatGrid(tiles: d.cards.map { ($0.label, $0.value.value, StatusTone.neutral) }).listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)) }
                    }
                } else if let k = d.kpis {
                    Section("Indicadores") {
                        PlatformStatGrid(tiles: [
                            ("Escritórios ativos", k.activeTenants?.value ?? "0", .neutral),
                            ("Em teste grátis", "\(k.trialTenants?.value ?? "0") (\(k.trialExpiring7d?.value ?? "0") em 7 dias)", .info),
                            ("Receita recorrente (MRR)", BR.money(k.mrr?.value), .success),
                            ("Recebido no mês", BR.money(k.receivedMonth?.value), .neutral),
                            ("Vencido", BR.money(k.overdueValue?.value), .danger),
                            ("Inadimplência", BR.percent(k.delinquentPct?.double ?? 0), .warning),
                            ("Cancelamentos (30 dias)", BR.percent(k.churn30dPct?.double ?? 0), .neutral),
                            ("Recebido no mês anterior", BR.money(k.receivedPrevMonth?.value), .neutral),
                        ])
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    }
                    if !d.tenantsByStatus.isEmpty {
                        Section("Escritórios por situação") {
                            ForEach(d.tenantsByStatus, id: \.status) { s in
                                LabeledContent(SALabels.tenantStatus[s.status] ?? s.status, value: BR.integer(s.count))
                            }
                        }
                    }
                    if !d.mrrSeries.isEmpty {
                        Section("Receita recorrente por mês") {
                            ForEach(d.mrrSeries.suffix(6)) { m in LabeledContent(m.month, value: BR.money(m.mrr.value)) }
                        }
                    }
                }
                if !d.pending.isEmpty {
                    Section("Pendências") {
                        ForEach(d.pending) { p in LabeledContent(p.label, value: BR.integer(p.count)) }
                    }
                }
                if !d.services.isEmpty {
                    Section("Situação dos serviços") {
                        ForEach(d.services) { s in statusRow(s) }
                    }
                }
                if !d.integrations.isEmpty {
                    Section("Integrações") {
                        ForEach(d.integrations) { s in statusRow(s) }
                    }
                }
                if access?.canOpenSystem == true {
                    Section("Sistema") {
                        PlatformLoadView(loader: system) { sys in
                            InfoRow(label: "Versão em execução", value: sys.currentVersion ?? d.version?.app)
                            InfoRow(label: "Commit", value: sys.gitSha ?? d.version?.gitSha)
                            InfoRow(label: "Agente de publicação", value: sys.deployAgent.map { $0 ? "Instalado" : "Não instalado" })
                            InfoRow(label: "Agente do servidor", value: sys.hostAgent.map { $0 ? "Instalado" : "Não instalado" })
                            LabeledContent("Últimos erros", value: BR.integer(sys.errors.count))
                            Text("Alterar versão, limpar cache e reiniciar as tarefas ficam no Orvya web (área Operação, de IP autorizado).").font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                        .task {
                            if system == nil {
                                let service = SuperadminService(client: session.client)
                                system = Loader { try await service.system() }
                            }
                            await system?.load()
                        }
                    }
                }
                if let v = d.version {
                    Section("Versão") {
                        InfoRow(label: "Aplicativo", value: v.app)
                        InfoRow(label: "Publicada", value: v.release)
                        InfoRow(label: "Commit", value: v.gitSha)
                        InfoRow(label: "Ambiente", value: v.environment)
                        InfoRow(label: "Cobrança", value: d.billingMode)
                    }
                }
                if !d.recentAudit.isEmpty {
                    Section("Atividade recente") {
                        ForEach(d.recentAudit.prefix(10)) { a in SAAuditRow(item: a) }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .refreshable { await loader?.load() }
        }
        .navigationTitle("Painel")
        .task {
            if loader == nil {
                let service = SuperadminService(client: session.client)
                loader = Loader { try await service.dashboard() }
            }
            await loader?.load()
        }
    }

    private func statusRow(_ s: SADashboard.Status) -> some View {
        HStack(alignment: .top) {
            Circle().fill(PlatformTone.service(s.status).color).frame(width: 10, height: 10).padding(.top, 6).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.label)
                if let detail = s.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(s.status == "ok" ? "Funcionando" : s.status == "warning" ? "Atenção" : s.status == "error" ? "Com erro" : "Desligado")
    }
}

// MARK: - Perfil

/// Perfil do painel: troca de senha (`PUT /auth/password`).
struct SAProfileView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var runner = ActionRunner()

    var body: some View {
        Form {
            Section {
                LabeledContent("Nome", value: session.me?.user.name ?? "")
                LabeledContent("E-mail", value: session.me?.user.email ?? "")
            }
            Section("Trocar senha") {
                SecureField("Senha atual", text: $current).textContentType(.password)
                FieldErrorText(message: runner.message(for: "currentPassword"))
                SecureField("Nova senha", text: $new).textContentType(.newPassword)
                FieldErrorText(message: runner.message(for: "newPassword"))
                SecureField("Confirme a nova senha", text: $confirm).textContentType(.newPassword)
                FieldErrorText(message: runner.message(for: "confirm"))
                if let e = runner.error, e.fieldMessages.isEmpty { FieldErrorText(message: e.userMessage) }
                Button("Salvar nova senha") { Task { await save() } }
                    .disabled(runner.isRunning || current.isEmpty || new.isEmpty || confirm.isEmpty)
                    .accessibilityIdentifier("platform.salvar")
            }
        }
        .navigationTitle("Perfil")
    }

    private func save() async {
        let auth = session.auth
        let c = current, n = new, k = confirm
        if await runner.run({ _ in try await auth.changePassword(current: c, new: n, confirm: k) }) {
            current = ""
            new = ""
            confirm = ""
            toasts.success("Senha alterada.")
        }
    }
}

// MARK: - Atividades

struct SAAuditRow: View {
    let item: SAAuditItem

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.summary ?? item.title).font(.subheadline)
            Text([BR.dateTime(item.createdAt, timeZone: .saoPaulo), item.actorName, item.tenantName ?? item.tenant?.name, item.impersonator.map { "Acesso de \($0.name ?? "suporte")" }]
                .compactMap { $0?.nilIfBlank }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 1)
    }
}

/// Atividades: auditoria com período, filtros, detalhe e CSV.
struct SAActivityView: View {
    /// Só os registros de um escritório (aba Atividade do escritório).
    var tenantId: String?
    /// Só os registros de uma pessoa (aba Auditoria do usuário).
    var userId: String?

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: PagedLoader<SAAuditItem>?
    @State private var stats: SAAuditStats?
    @State private var query = SAAuditQuery()
    @State private var from = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @State private var to = Date()
    @State private var showFilters = false
    @State private var exporting = FilePreviewer()

    private var scoped: Bool { tenantId != nil || userId != nil }

    init(tenantId: String? = nil, userId: String? = nil) {
        self.tenantId = tenantId
        self.userId = userId
        var q = SAAuditQuery()
        if tenantId == nil && userId == nil {
            q.from = LocalDate(Date(), timeZone: .saoPaulo).adding(days: -7)
            q.to = LocalDate(Date(), timeZone: .saoPaulo)
        }
        _query = State(initialValue: q)
    }

    var body: some View {
        List {
            if !scoped, let s = stats {
                Section {
                    PlatformStatGrid(tiles: [("Hoje", BR.integer(s.today), .neutral), ("Últimos 7 dias", BR.integer(s.last7d), .neutral),
                                             ("Pessoas (30 dias)", BR.integer(s.people30d), .neutral), ("Exclusões (7 dias)", BR.integer(s.deletions7d), .warning),
                                             ("Acessos de atendimento (30 dias)", BR.integer(s.impersonations30d), .info)])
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
                        EmptyStateView(title: "Nenhum registro no período", systemImage: "clock")
                    }
                    ForEach(loader.items) { a in
                        NavigationLink { SAAuditDetailView(item: a, tenantId: tenantId) } label: { SAAuditRow(item: a) }
                            .task { await loader.loadMoreIfNeeded(current: a) }
                    }
                    if loader.isLoadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
                }
            } header: {
                if let total = loader?.total { Text("\(BR.integer(total)) registro(s)") }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("platform.lista")
        .refreshable { await loader?.reload() }
        .navigationTitle(scoped ? "Atividade" : "Atividades")
        .toolbar {
            if !scoped {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showFilters = true } label: { Label("Filtros e período", systemImage: "line.3.horizontal.decrease.circle") }
                        Button { Task { await exportCSV() } } label: { Label("Exportar CSV", systemImage: "square.and.arrow.down") }
                    } label: { Label("Mais", systemImage: "ellipsis.circle") }
                }
            }
        }
        .sheet(isPresented: $showFilters) {
            NavigationStack {
                Form {
                    Section("Período (até 366 dias)") {
                        DatePicker("De", selection: $from, displayedComponents: .date)
                        DatePicker("Até", selection: $to, in: from..., displayedComponents: .date)
                    }
                    Section {
                        TextField("Ação (começa com, ex.: tenant.)", text: Binding(get: { query.action ?? "" }, set: { query.action = $0.nilIfBlank }))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("Entidade (ex.: Tenant)", text: Binding(get: { query.entity ?? "" }, set: { query.entity = $0.nilIfBlank }))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Toggle("Só da plataforma (sem escritório)", isOn: $query.platformOnly)
                        Toggle("Só acessos como outra pessoa", isOn: $query.impersonationOnly)
                    }
                    Section {
                        Button("Limpar filtros", role: .destructive) {
                            query = SAAuditQuery()
                            from = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
                            to = Date()
                        }
                    }
                }
                .navigationTitle("Filtros")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Aplicar") { applyPeriod(); showFilters = false } } }
            }
            .presentationDetents([.medium, .large])
        }
        .task(id: query) {
            let service = SuperadminService(client: session.client)
            let q = query
            let tenantId = tenantId
            let userId = userId
            let l: PagedLoader<SAAuditItem>
            if let tenantId {
                l = SAPaging.loader { page in let r = try await service.tenantAudit(tenantId: tenantId, page: page); return (r.data, r.total, r.hasMore) }
            } else if let userId {
                l = SAPaging.loader { page in let r = try await service.userAudit(userId: userId, page: page); return (r.data, r.total, r.hasMore) }
            } else {
                l = SAPaging.loader { page in let r = try await service.auditLogs(q, page: page); return (r.data, r.total, r.hasMore) }
            }
            loader = l
            await l.reload()
            if !scoped { stats = try? await service.auditStats() }
        }
        .filePreview(exporting)
    }

    private func applyPeriod() {
        query.from = LocalDate(from, timeZone: .saoPaulo)
        query.to = LocalDate(to, timeZone: .saoPaulo)
    }

    private func exportCSV() async {
        let service = SuperadminService(client: session.client)
        let q = query
        await exporting.open({ try await service.auditCSV(q) }, toasts: toasts)
    }
}

/// Detalhe do registro: quem, quando, de onde e o antes/depois (sem segredos).
struct SAAuditDetailView: View {
    let item: SAAuditItem
    var tenantId: String?

    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<SAAuditItem>?

    var body: some View {
        PlatformLoadView(loader: loader) { a in
            List {
                Section {
                    Text(a.summary ?? a.title)
                    InfoRow(label: "Ação", value: a.title)
                    InfoRow(label: "Código", value: a.action)
                    InfoRow(label: "Quando", value: BR.dateTime(a.createdAt, timeZone: .saoPaulo))
                    InfoRow(label: "Quem", value: [a.actorName, a.actor?.email].compactMap { $0 }.joined(separator: " · "))
                    InfoRow(label: "Papel", value: a.actorRole.flatMap { SALabels.platformRole[$0] ?? $0 })
                    InfoRow(label: "Acesso de atendimento", value: a.impersonator?.name)
                    InfoRow(label: "Escritório", value: a.tenantName ?? a.tenant?.name)
                    InfoRow(label: "Entidade", value: [a.entity, a.entityId].compactMap { $0 }.joined(separator: " · "))
                    InfoRow(label: "Motivo", value: a.reason)
                    InfoRow(label: "IP", value: a.ip)
                    InfoRow(label: "Navegador ou app", value: a.userAgent)
                    InfoRow(label: "Pedido", value: a.requestId)
                }
                if let before = SAJSON.pretty(a.before) {
                    Section("Antes") { Text(before).font(.caption.monospaced()).textSelection(.enabled) }
                }
                if let after = SAJSON.pretty(a.after) {
                    Section("Depois") { Text(after).font(.caption.monospaced()).textSelection(.enabled) }
                }
            }
            .listStyle(.insetGrouped)
        }
        .navigationTitle("Registro")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let service = SuperadminService(client: session.client)
                let id = item.id
                let tenantId = tenantId
                if let tenantId {
                    loader = Loader { try await service.tenantAuditDetail(tenantId: tenantId, auditId: id) }
                } else {
                    loader = Loader { try await service.auditLog(id: id) }
                }
            }
            await loader?.load()
        }
    }
}

// MARK: - Folhas de ação compartilhadas

/// Suspender (um ou vários escritórios): motivo, detalhe e aviso aos administradores.
struct SASuspendSheet: View {
    let title: String
    let onConfirm: (String, String?, Bool) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var reason = "OTHER"
    @State private var detail = ""
    @State private var notify = true
    @State private var running = false

    var body: some View {
        NavigationStack {
            Form {
                Picker("Motivo", selection: $reason) {
                    ForEach(SALabels.suspendReasons, id: \.value) { Text($0.label).tag($0.value) }
                }
                TextField("Detalhe (opcional)", text: $detail, axis: .vertical).lineLimit(2...5)
                Toggle("Avisar os administradores do escritório", isOn: $notify)
                Text("O escritório passa a Suspenso e só o administrador consegue entrar para regularizar.").font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Suspender", role: .destructive) {
                        running = true
                        Task {
                            let ok = await onConfirm(reason, String(detail.prefix(1000)).nilIfBlank, notify)
                            running = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(running)
                    .accessibilityIdentifier("platform.confirmar")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Mais dias de teste grátis (1 a 90): em andamento, somam ao fim atual; encerrado, contam a partir de agora.
struct SATrialSheet: View {
    let title: String
    let onConfirm: (Int, String?) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var days = 7
    @State private var reason = ""
    @State private var running = false

    var body: some View {
        NavigationStack {
            Form {
                Stepper("\(days) dia(s)", value: $days, in: 1...90)
                TextField("Motivo (opcional)", text: $reason, axis: .vertical).lineLimit(2...4)
                Text("Em andamento, os dias somam ao fim atual; encerrado, contam a partir de agora. Os administradores recebem o aviso.").font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        running = true
                        Task {
                            let ok = await onConfirm(days, String(reason.prefix(500)).nilIfBlank)
                            running = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(running)
                    .accessibilityIdentifier("platform.salvar")
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// Resultado de uma ação em lote, item a item.
struct SABulkResultSheet: View {
    let result: SABulkResult
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section { LabeledContent("Concluídos", value: BR.integer(result.ok)); LabeledContent("Com falha", value: BR.integer(result.failed)) }
                Section {
                    ForEach(result.results) { r in
                        VStack(alignment: .leading) {
                            Label(r.name ?? r.id, systemImage: r.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                .foregroundStyle(r.ok ? Color.statusSuccess : Color.statusDanger)
                            if let e = r.error { Text(e).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            .navigationTitle("Resultado do lote")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
    }
}
