import OrvyaKit
import SwiftUI

// Super Admin › Contas e usuários: escritórios e pessoas, com consulta e as ações pontuais do iPhone.

struct SAAccountsView: View {
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("Lista", selection: $tab) {
                Text("Escritórios").tag(0)
                Text("Usuários").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .accessibilityIdentifier("superadmin.contas.abas")
            if tab == 0 { SATenantsListView() } else { SAUsersListView() }
        }
        .navigationTitle("Contas e usuários")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Escritórios

private enum SATenantFilter: String, CaseIterable, Identifiable {
    case all, trial, active, pastDue, suspended, canceled, pending, trialExpiring, delinquent, deleted
    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "Todos"
        case .trial: "Teste grátis"
        case .active: "Ativos"
        case .pastDue: "Inadimplentes"
        case .suspended: "Suspensos"
        case .canceled: "Cancelados"
        case .pending: "Aguardando pagamento"
        case .trialExpiring: "Teste termina em 7 dias"
        case .delinquent: "Inadimplência (vencidos e suspensos)"
        case .deleted: "Excluídos"
        }
    }

    func apply(_ q: inout SATenantQuery) {
        q.status = []
        q.trialExpiring = false
        q.delinquent = false
        q.deletedOnly = false
        switch self {
        case .all: break
        case .trial: q.status = ["TRIAL"]
        case .active: q.status = ["ACTIVE"]
        case .pastDue: q.status = ["PAST_DUE"]
        case .suspended: q.status = ["SUSPENDED"]
        case .canceled: q.status = ["CANCELED"]
        case .pending: q.status = ["PENDING_PAYMENT"]
        case .trialExpiring: q.trialExpiring = true
        case .delinquent: q.delinquent = true
        case .deleted: q.deletedOnly = true
        }
    }
}

struct SATenantsListView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: PagedLoader<SATenant>?
    @State private var stats: SAAccountStats?
    @State private var query = SATenantQuery()
    @State private var filter = SATenantFilter.all
    @State private var search = ""
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var suspending = false
    @State private var extending = false
    @State private var confirmReactivate = false
    @State private var confirmRevoke = false
    @State private var bulkResult: SABulkResult?
    @State private var exporting = FilePreviewer()

    private var access: SAAccess { session.me.map { SAAccess(user: $0.user) } ?? SAAccess(role: .none, areas: [], isPrimary: false) }
    private var service: SuperadminService { SuperadminService(client: session.client) }

    var body: some View {
        List(selection: $selection) {
            if let s = stats?.offices {
                Section {
                    PlatformStatGrid(tiles: [("Escritórios", BR.integer(s.total), .neutral), ("Ativos", BR.integer(s.active), .success),
                                             ("Em teste", "\(BR.integer(s.trial)) (\(s.trialExpiring7d) em 7 dias)", .info), ("Inadimplentes", BR.integer(s.delinquent), .danger),
                                             ("Suspensos", BR.integer(s.suspended), .warning), ("Novos em 30 dias", BR.integer(s.new30d), .neutral)])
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
                        EmptyStateView(title: "Nenhum escritório encontrado", systemImage: "building.2")
                    }
                    ForEach(loader.items) { t in
                        NavigationLink { SATenantDetailView(id: t.id, name: t.name) } label: { SATenantRow(tenant: t) }
                            .tag(t.id)
                            .task { await loader.loadMoreIfNeeded(current: t) }
                            .accessibilityIdentifier("superadmin.escritorio.\(t.slug ?? t.id)")
                    }
                    if loader.isLoadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
                }
            } header: {
                if let total = loader?.total { Text("\(BR.integer(total)) escritório(s)") }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("platform.lista")
        .environment(\.editMode, $editMode)
        .searchable(text: $search, prompt: "Nome, identificador, CNPJ ou e-mail")
        .refreshable { await reload() }
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Situação", selection: $filter) {
                        ForEach(SATenantFilter.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Ordenar", selection: $query.sort) {
                        Text("Mais recentes").tag("createdAt:desc")
                        Text("Mais antigos").tag("createdAt:asc")
                        Text("Nome (A–Z)").tag("name:asc")
                        Text("Plano").tag("plan:asc")
                        Text("Maior MRR").tag("mrr:desc")
                        Text("Próximo vencimento").tag("nextDate:asc")
                        Text("Mais armazenamento").tag("storage:desc")
                    }
                    Divider()
                    if access.canWrite && editMode == .inactive {
                        Button { editMode = .active } label: { Label("Selecionar", systemImage: "checkmark.circle") }
                    }
                    Button { Task { await exportCSV() } } label: { Label("Exportar CSV", systemImage: "square.and.arrow.down") }
                } label: { Label("Filtros", systemImage: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
                    .accessibilityIdentifier("superadmin.escritorios.filtros")
            }
            if editMode == .active {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Concluir") { editMode = .inactive; selection = [] }
                    Spacer()
                    Menu("Ações (\(selection.count))") {
                        Button("Encerrar sessões") { confirmRevoke = true }
                        Button("Suspender", role: .destructive) { suspending = true }
                        if access.canBillingWrite {
                            Button("Reativar") { confirmReactivate = true }
                            Button("Estender ou renovar teste") { extending = true }
                        }
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
        .task(id: query) {
            let service = service
            let q = query
            let l = SAPaging.loader { page in let r = try await service.tenants(q, page: page); return (r.data, r.total, r.hasMore) }
            loader = l
            await l.reload()
            stats = try? await service.accountStats()
        }
        .task(id: search) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            let term = search.trimmingCharacters(in: .whitespaces)
            if (query.q ?? "") != term { query.q = term.isEmpty ? nil : term }
        }
        .onChange(of: filter) { _, f in f.apply(&query) }
        .sheet(isPresented: $suspending) {
            SASuspendSheet(title: "Suspender \(selection.count) escritório(s)") { reason, detail, notify in
                await runBulk("suspend", reason: reason, detail: detail, notify: notify)
            }
        }
        .sheet(isPresented: $extending) {
            SATrialSheet(title: "Teste grátis de \(selection.count) escritório(s)") { days, reason in
                await runBulk("trial-extension", reason: reason, days: days)
            }
        }
        .sheet(item: $bulkResult) { r in SABulkResultSheet(result: r) }
        .confirmationDialog("Reativar \(selection.count) escritório(s)?", isPresented: $confirmReactivate, titleVisibility: .visible) {
            Button("Reativar") { Task { await runBulk("reactivate") } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("Encerrar as sessões de \(selection.count) escritório(s)?", isPresented: $confirmRevoke, titleVisibility: .visible) {
            Button("Encerrar sessões", role: .destructive) { Task { await runBulk("revoke-sessions") } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Todas as pessoas desses escritórios precisarão entrar de novo.")
        }
        .filePreview(exporting)
    }

    private func reload() async {
        await loader?.reload()
        stats = try? await service.accountStats()
    }

    @discardableResult
    private func runBulk(_ action: String, reason: String? = nil, detail: String? = nil, notify: Bool? = nil, days: Int? = nil) async -> Bool {
        let ids = Array(selection.prefix(100))
        do {
            let r = try await service.tenantsBulk(action: action, ids: ids, reason: reason, detail: detail, notify: notify, days: days)
            bulkResult = r
            selection = []
            editMode = .inactive
            await reload()
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    private func exportCSV() async {
        let service = service
        let q = query
        await exporting.open({ try await service.tenantsCSV(q) }, toasts: toasts)
    }
}

private struct SATenantRow: View {
    let tenant: SATenant

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(tenant.name).font(.headline).lineLimit(2)
                Spacer(minLength: 8)
                StatusBadge(text: tenant.statusLabel, tone: tenant.deletedAt != nil ? .neutral : PlatformTone.tenant(tenant.status))
            }
            Text([tenant.plan.map { "\($0.code)\($0.isComplimentary == true ? " · cortesia" : "")" }, tenant.owner?.email, tenant.document].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            HStack(spacing: 12) {
                if let users = tenant.usage?.users { Label("\(users.value)/\(tenant.usage?.maxUsers?.value ?? "—")", systemImage: "person.2").accessibilityLabel("Usuários: \(users.value)") }
                if let mrr = tenant.mrr, (mrr.double ?? 0) > 0 { Text("MRR \(BR.money(mrr.value))") }
                if let trial = tenant.trialEndsAt, tenant.status == "TRIAL" { Text("Teste até \(BR.date(trial, timeZone: .saoPaulo))") }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

struct SATenantDetailView: View {
    let id: String
    let name: String

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: Loader<SATenantDetail>?
    @State private var suspending = false
    @State private var extending = false
    @State private var confirmReactivate = false
    @State private var confirmEndTrial = false
    @State private var confirmRevoke = false
    @State private var transferring = false
    @State private var busy = false

    private var access: SAAccess { session.me.map { SAAccess(user: $0.user) } ?? SAAccess(role: .none, areas: [], isPrimary: false) }
    private var service: SuperadminService { SuperadminService(client: session.client) }

    var body: some View {
        PlatformLoadView(loader: loader) { t in
            List {
                Section {
                    HStack {
                        StatusBadge(text: t.statusLabel, tone: PlatformTone.tenant(t.status))
                        if let r = SALabels.suspendReason(t.suspendedReason), t.status == "SUSPENDED" { Text(r).font(.caption).foregroundStyle(.secondary) }
                    }
                    InfoRow(label: "Identificador", value: t.slug)
                    InfoRow(label: "CPF/CNPJ", value: BR.document(t.document))
                    InfoRow(label: "Titular", value: t.owner.map { "\($0.name) · \($0.email ?? "")" })
                    InfoRow(label: "E-mail", value: t.email)
                    InfoRow(label: "Telefone", value: t.phone)
                    InfoRow(label: "Criado em", value: BR.date(t.createdAt, timeZone: .saoPaulo))
                    InfoRow(label: "Teste grátis até", value: t.trialEndsAt.map { BR.dateTime($0, timeZone: .saoPaulo) })
                    InfoRow(label: "Excluído em", value: t.deletedAt.map { BR.dateTime($0, timeZone: .saoPaulo) })
                    InfoRow(label: "Exclusão definitiva em", value: t.purgeScheduledAt.map { BR.date($0, timeZone: .saoPaulo) })
                    InfoRow(label: "Anotações internas", value: t.internalNotes)
                }
                if let s = t.subscription {
                    Section("Plano e cobrança") {
                        InfoRow(label: "Plano", value: [s.planName ?? s.planCode, s.isComplimentary ? "cortesia" : nil].compactMap { $0 }.joined(separator: " · "))
                        InfoRow(label: "Ciclo", value: s.cycle == "YEARLY" ? "Anual" : s.cycle == "MONTHLY" ? "Mensal" : s.cycle)
                        InfoRow(label: "Assinatura", value: s.status.flatMap { SALabels.subscriptionStatus[$0] ?? $0 })
                        InfoRow(label: "Forma de cobrança", value: s.billingType.flatMap { SALabels.billingType[$0] ?? $0 })
                        InfoRow(label: "Período atual até", value: s.currentPeriodEnd.map { BR.date($0, timeZone: .saoPaulo) })
                        InfoRow(label: "Cancelamento agendado", value: s.cancelAt.map { BR.date($0, timeZone: .saoPaulo) })
                        if let b = t.billingSummary {
                            InfoRow(label: "Próximo vencimento", value: b.nextDueAt.map { BR.date($0) })
                            if (b.overdueDays ?? 0) > 0 { InfoRow(label: "Em atraso", value: "\(b.overdueDays ?? 0) dia(s) · \(BR.money(b.overdueValue))") }
                        }
                    }
                }
                Section("Uso e limites") {
                    ForEach([("maxUsers", "Usuários"), ("monitoredLawsuits", "Processos monitorados"), ("publicationNames", "Nomes de publicação")], id: \.0) { item in
                        let row = t.limitRow(item.0)
                        LabeledContent(item.1, value: "\(row.used ?? "0") de \(row.limit ?? "—")")
                    }
                    InfoRow(label: "Armazenamento", value: t.storageUsedBytes?.int.map { BR.fileSize($0) })
                }
                Section {
                    NavigationLink { SATenantMembersView(tenantId: t.id, ownerless: false) } label: { Label("Membros (\(t.activeMembers) ativos)", systemImage: "person.2") }
                    NavigationLink { SATenantInvoicesView(tenantId: t.id) } label: { Label("Faturas", systemImage: "doc.text") }
                    NavigationLink { SAActivityView(tenantId: t.id) } label: { Label("Atividade", systemImage: "clock.arrow.circlepath") }
                }
                if access.canWrite {
                    Section("Ações") {
                        if t.canSuspend {
                            Button("Suspender", role: .destructive) { suspending = true }.accessibilityIdentifier("superadmin.suspender")
                        }
                        if access.canBillingWrite {
                            if t.canReactivate { Button("Reativar") { confirmReactivate = true }.accessibilityIdentifier("superadmin.reativar") }
                            if t.canExtendTrial { Button(t.status == "TRIAL" ? "Estender teste grátis" : "Renovar teste grátis") { extending = true } }
                            if t.canEndTrial { Button("Encerrar teste grátis", role: .destructive) { confirmEndTrial = true } }
                        }
                        if t.canTransfer { Button("Transferir titularidade") { transferring = true } }
                        if t.isAlive { Button("Encerrar sessões") { confirmRevoke = true } }
                    }
                    .disabled(busy)
                }
                if !t.recentAudit.isEmpty {
                    Section("Atividade recente") {
                        ForEach(t.recentAudit.prefix(5)) { a in SAAuditRow(item: a) }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .refreshable { await loader?.load() }
            .sheet(isPresented: $suspending) {
                SASuspendSheet(title: "Suspender \(t.name)") { reason, detail, notify in
                    await apply("Escritório suspenso.") { try await service.suspend(tenantId: t.id, reason: reason, detail: detail, notify: notify) }
                }
            }
            .sheet(isPresented: $extending) {
                SATrialSheet(title: t.status == "TRIAL" ? "Estender teste grátis" : "Renovar teste grátis") { days, reason in
                    await apply("Teste grátis atualizado.") { try await service.extendTrial(tenantId: t.id, days: days, reason: reason) }
                }
            }
            .sheet(isPresented: $transferring) {
                SATransferSheet(tenantId: t.id, currentOwner: t.owner?.id) { userId in
                    await apply("Titularidade transferida.") { try await service.transferOwnership(tenantId: t.id, newOwnerUserId: userId) }
                }
            }
            .confirmationDialog("Reativar \(t.name)?", isPresented: $confirmReactivate, titleVisibility: .visible) {
                Button("Reativar") { Task { await apply("Escritório reativado.") { try await service.reactivate(tenantId: t.id) } } }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("Encerrar o teste grátis agora?", isPresented: $confirmEndTrial, titleVisibility: .visible) {
                Button("Encerrar teste", role: .destructive) { Task { await apply("Teste grátis encerrado.") { try await service.endTrial(tenantId: t.id, reason: nil) } } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("O escritório passa a seguir as regras do teste encerrado na próxima verificação.")
            }
            .confirmationDialog("Encerrar as sessões do escritório?", isPresented: $confirmRevoke, titleVisibility: .visible) {
                Button("Encerrar sessões", role: .destructive) { Task { await revoke(t.id) } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Todas as pessoas do escritório precisarão entrar de novo.")
            }
        }
        .navigationTitle(loader?.value?.name ?? name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let service = service
                let id = id
                loader = Loader { try await service.tenant(id: id) }
            }
            await loader?.load()
        }
    }

    @discardableResult
    private func apply(_ success: String, _ op: () async throws -> SATenantDetail) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            loader?.set(try await op())
            toasts.success(success)
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    private func revoke(_ id: String) async {
        busy = true
        defer { busy = false }
        do {
            let r = try await service.revokeTenantSessions(tenantId: id)
            toasts.success("\(r.revoked) sessão(ões) encerrada(s).")
        } catch {
            toasts.error(error)
        }
    }
}

/// Novo titular: um membro ativo do escritório (vira coordenador administrador).
private struct SATransferSheet: View {
    let tenantId: String
    let currentOwner: String?
    let onConfirm: (String) async -> Bool

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var loader: Loader<[SAMember]>?
    @State private var chosen: String?
    @State private var running = false

    var body: some View {
        NavigationStack {
            PlatformLoadView(loader: loader) { members in
                List(members.filter { $0.status == "ACTIVE" && $0.userId != currentOwner }, selection: $chosen) { m in
                    VStack(alignment: .leading) {
                        Text(m.name)
                        Text("\(m.email) · \(m.profileLabel)").font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(m.userId)
                }
                .environment(\.editMode, .constant(.active))
            }
            .navigationTitle("Transferir titularidade")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Transferir") {
                        guard let chosen else { return }
                        running = true
                        Task {
                            let ok = await onConfirm(chosen)
                            running = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(chosen == nil || running)
                }
            }
            .task {
                if loader == nil {
                    let service = SuperadminService(client: session.client)
                    let id = tenantId
                    loader = Loader { try await service.members(tenantId: id).data }
                }
                await loader?.load()
            }
        }
    }
}

/// Membros do escritório: reenviar convite e ativar ou desativar o vínculo (o titular é protegido).
struct SATenantMembersView: View {
    let tenantId: String
    var ownerless = false

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: Loader<[SAMember]>?
    @State private var deactivating: SAMember?

    private var canWrite: Bool { session.me.map { SAAccess(user: $0.user).canWrite } ?? false }
    private var service: SuperadminService { SuperadminService(client: session.client) }

    var body: some View {
        PlatformLoadView(loader: loader) { members in
            List(members) { m in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(m.name).font(.headline)
                        if m.isOwner { StatusBadge(text: "Titular", tone: .info) }
                        Spacer()
                        StatusBadge(text: m.statusLabel, tone: m.status == "ACTIVE" ? .success : m.status == "INVITED" ? .info : .neutral)
                    }
                    Text(m.email).font(.subheadline).foregroundStyle(.secondary)
                    Text([m.profileLabel, m.isAdmin ? "Administrador" : nil, m.canAccessFinancial ? "Financeiro" : nil,
                          m.lastLoginAt.map { "Último acesso \(BR.date($0, timeZone: .saoPaulo))" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .swipeActions {
                    if canWrite {
                        if m.status == "INVITED" {
                            Button { Task { await resend(m) } } label: { Label("Reenviar convite", systemImage: "envelope") }.tint(Color.brandPrimary)
                        }
                        if m.status == "ACTIVE" && !m.isOwner {
                            Button(role: .destructive) { deactivating = m } label: { Label("Desativar", systemImage: "person.crop.circle.badge.xmark") }
                        }
                        if m.status == "INACTIVE" {
                            Button { Task { await setStatus(m, "ACTIVE") } } label: { Label("Ativar", systemImage: "person.crop.circle.badge.checkmark") }.tint(Color.statusSuccess)
                        }
                    }
                }
                .contextMenu {
                    if canWrite {
                        if m.status == "INVITED" { Button("Reenviar convite") { Task { await resend(m) } } }
                        if m.status == "ACTIVE" && !m.isOwner { Button("Desativar", role: .destructive) { deactivating = m } }
                        if m.status == "INACTIVE" { Button("Ativar") { Task { await setStatus(m, "ACTIVE") } } }
                    }
                    NavigationLink { SAUserDetailView(id: m.userId, name: m.name) } label: { DestructiveLabel("Abrir usuário", systemImage: "person") }
                }
            }
            .listStyle(.insetGrouped)
            .refreshable { await loader?.load() }
        }
        .navigationTitle("Membros")
        .confirmationDialog("Desativar o acesso?", isPresented: Binding(get: { deactivating != nil }, set: { if !$0 { deactivating = nil } }), titleVisibility: .visible, presenting: deactivating) { m in
            Button("Desativar", role: .destructive) { Task { await setStatus(m, "INACTIVE") } }
            Button("Cancelar", role: .cancel) {}
        } message: { m in
            Text("\(m.name) perde o acesso ao escritório e as sessões abertas são encerradas.")
        }
        .task {
            if loader == nil {
                let service = service
                let id = tenantId
                loader = Loader { try await service.members(tenantId: id).data }
            }
            await loader?.load()
        }
    }

    private func resend(_ m: SAMember) async {
        do {
            try await service.resendInvite(tenantId: tenantId, membershipId: m.id)
            toasts.success("Convite reenviado para \(m.email).")
        } catch {
            toasts.error(error)
        }
    }

    private func setStatus(_ m: SAMember, _ status: String) async {
        deactivating = nil
        do {
            try await service.setMemberStatus(tenantId: tenantId, membershipId: m.id, status: status)
            toasts.success(status == "ACTIVE" ? "Acesso ativado." : "Acesso desativado.")
            await loader?.load()
        } catch {
            toasts.error(error)
        }
    }
}

/// Faturas do escritório (e o histórico de planos).
struct SATenantInvoicesView: View {
    let tenantId: String

    @Environment(SessionStore.self) private var session
    @State private var loader: PagedLoader<SAInvoice>?

    var body: some View {
        let billing = session.me.map { SAAccess(user: $0.user).canOpenBilling } ?? false
        Group {
            if let loader {
                PagedList(loader: loader, emptyTitle: "Nenhuma fatura", emptyImage: "doc.text") { inv in
                    if billing {
                        NavigationLink { SAInvoiceDetailView(id: inv.id) } label: { SAInvoiceRow(invoice: inv, showTenant: false) }
                    } else {
                        SAInvoiceRow(invoice: inv, showTenant: false)
                    }
                }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle("Faturas")
        .task {
            if loader == nil {
                let service = SuperadminService(client: session.client)
                let id = tenantId
                let l = SAPaging.loader { page in let r = try await service.tenantInvoices(tenantId: id, page: page); return (r.data, r.total, r.page * r.pageSize < r.total) }
                loader = l
                await l.reload()
            }
        }
    }
}

// MARK: - Usuários

struct SAUsersListView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: PagedLoader<SAUser>?
    @State private var query = SAUserQuery()
    @State private var search = ""
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var pendingBulk: String?
    @State private var bulkResult: SABulkResult?
    @State private var exporting = FilePreviewer()

    private var canWrite: Bool { session.me.map { SAAccess(user: $0.user).canWrite } ?? false }
    private var service: SuperadminService { SuperadminService(client: session.client) }

    var body: some View {
        List(selection: $selection) {
            if let loader {
                if !loader.loadedOnce && loader.isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if let error = loader.error, loader.items.isEmpty {
                    ErrorStateView(error: error) { await loader.reload() }
                } else if loader.items.isEmpty {
                    EmptyStateView(title: "Nenhuma pessoa encontrada", systemImage: "person.2")
                }
                Section {
                    ForEach(loader.items) { u in
                        NavigationLink { SAUserDetailView(id: u.id, name: u.name) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(u.name).font(.headline)
                                    Spacer()
                                    StatusBadge(text: u.statusLabel, tone: !u.isActive ? .neutral : u.lockedUntil != nil ? .warning : .success)
                                }
                                Text(u.email).font(.subheadline).foregroundStyle(.secondary)
                                Text([u.platformRole != "NONE" ? SALabels.platformRole[u.platformRole] : nil, u.tenants.map(\.name).joined(separator: ", ").nilIfBlank,
                                      u.lastLoginAt.map { "Último login \(BR.date($0, timeZone: .saoPaulo))" } ?? "Nunca entrou"].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        .tag(u.id)
                        .task { await loader.loadMoreIfNeeded(current: u) }
                    }
                    if loader.isLoadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
                } header: {
                    if let total = loader.total { Text("\(BR.integer(total)) pessoa(s)") }
                }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("superadmin.usuarios")
        .environment(\.editMode, $editMode)
        .searchable(text: $search, prompt: "Nome ou e-mail")
        .refreshable { await loader?.reload() }
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Situação", selection: Binding(get: { query.status ?? "" }, set: { query.status = $0.isEmpty ? nil : $0 })) {
                        Text("Todas").tag("")
                        Text("Ativas").tag("ACTIVE")
                        Text("Inativas").tag("INACTIVE")
                        Text("Bloqueadas").tag("LOCKED")
                    }
                    Picker("Papel", selection: Binding(get: { query.role ?? "" }, set: { query.role = $0.isEmpty ? nil : $0 })) {
                        Text("Todos").tag("")
                        Text("Super Admin").tag("SUPER_ADMIN")
                        Text("Suporte").tag("SUPPORT")
                        Text("Sem papel de plataforma").tag("NONE")
                    }
                    Toggle("Nunca entraram", isOn: $query.neverLoggedIn)
                    Picker("Ordenar", selection: $query.sort) {
                        Text("Mais recentes").tag("createdAt:desc")
                        Text("Nome (A–Z)").tag("name:asc")
                        Text("E-mail (A–Z)").tag("email:asc")
                        Text("Último login").tag("lastLoginAt:desc")
                    }
                    Divider()
                    if canWrite && editMode == .inactive { Button { editMode = .active } label: { Label("Selecionar", systemImage: "checkmark.circle") } }
                    Button { Task { await exportCSV() } } label: { Label("Exportar CSV", systemImage: "square.and.arrow.down") }
                } label: { Label("Filtros", systemImage: "line.3.horizontal.decrease.circle") }
            }
            if editMode == .active {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Concluir") { editMode = .inactive; selection = [] }
                    Spacer()
                    Menu("Ações (\(selection.count))") {
                        Button("Encerrar sessões") { pendingBulk = "revoke-sessions" }
                        Button("Desbloquear") { pendingBulk = "unlock" }
                        Button("Enviar redefinição de senha") { pendingBulk = "password-reset" }
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
        .confirmationDialog(bulkTitle, isPresented: Binding(get: { pendingBulk != nil }, set: { if !$0 { pendingBulk = nil } }), titleVisibility: .visible, presenting: pendingBulk) { action in
            Button("Confirmar") { Task { await runBulk(action) } }
            Button("Cancelar", role: .cancel) {}
        }
        .sheet(item: $bulkResult) { r in SABulkResultSheet(result: r) }
        .task(id: query) {
            let service = service
            let q = query
            let l = SAPaging.loader { page in let r = try await service.users(q, page: page); return (r.data, r.total, r.hasMore) }
            loader = l
            await l.reload()
        }
        .task(id: search) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            let term = search.trimmingCharacters(in: .whitespaces)
            if (query.q ?? "") != term { query.q = term.isEmpty ? nil : term }
        }
        .filePreview(exporting)
    }

    private var bulkTitle: String {
        switch pendingBulk {
        case "unlock": "Desbloquear \(selection.count) pessoa(s)?"
        case "password-reset": "Enviar o link de redefinição de senha a \(selection.count) pessoa(s)?"
        default: "Encerrar as sessões de \(selection.count) pessoa(s)?"
        }
    }

    private func runBulk(_ action: String) async {
        pendingBulk = nil
        do {
            bulkResult = try await service.usersBulk(action: action, ids: Array(selection.prefix(100)))
            selection = []
            editMode = .inactive
            await loader?.reload()
        } catch {
            toasts.error(error)
        }
    }

    private func exportCSV() async {
        let service = service
        let q = query
        await exporting.open({ try await service.usersCSV(q) }, toasts: toasts)
    }
}

struct SAUserDetailView: View {
    let id: String
    let name: String

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: Loader<SAUserDetail>?
    @State private var resetLink: SAPasswordReset?
    @State private var confirm: String?
    @State private var busy = false

    private var canWrite: Bool { session.me.map { SAAccess(user: $0.user).canWrite } ?? false }
    private var service: SuperadminService { SuperadminService(client: session.client) }

    var body: some View {
        PlatformLoadView(loader: loader) { d in
            let u = d.user
            List {
                Section {
                    HStack {
                        StatusBadge(text: u.isActive ? (u.lockedUntil != nil ? "Bloqueado" : "Ativo") : "Inativo", tone: u.isActive ? (u.lockedUntil != nil ? .warning : .success) : .neutral)
                        if u.isPrimary { StatusBadge(text: "Super Admin principal", tone: .info) }
                    }
                    InfoRow(label: "E-mail", value: u.email)
                    InfoRow(label: "Papel de plataforma", value: SALabels.platformRole[u.platformRole] ?? u.platformRole)
                    InfoRow(label: "Bloqueado até", value: u.lockedUntil.map { BR.dateTime($0, timeZone: .saoPaulo) })
                    InfoRow(label: "Tentativas com erro", value: u.failedLoginCount.map(String.init))
                    InfoRow(label: "Último login", value: u.lastLoginAt.map { BR.dateTime($0, timeZone: .saoPaulo) } ?? "Nunca entrou")
                    InfoRow(label: "E-mail confirmado em", value: u.emailVerifiedAt.map { BR.date($0, timeZone: .saoPaulo) })
                    InfoRow(label: "Criado em", value: BR.date(u.createdAt, timeZone: .saoPaulo))
                }
                Section("Escritórios") {
                    if d.memberships.isEmpty { Text("Sem vínculos").foregroundStyle(.secondary) }
                    ForEach(d.memberships) { m in
                        NavigationLink { SATenantDetailView(id: m.tenantId, name: m.tenantName) } label: {
                            VStack(alignment: .leading) {
                                Text(m.tenantName)
                                Text([m.isCustomerPortal ? "Portal do Cliente" : (AccessProfile(rawValue: m.profile)?.label ?? m.profile), m.isAdmin ? "Administrador" : nil, m.isOwner ? "Titular" : nil, SALabels.membershipStatus[m.status] ?? m.status]
                                    .compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Sessões abertas") {
                    if d.sessions.isEmpty { Text("Nenhuma sessão aberta").foregroundStyle(.secondary) }
                    ForEach(d.sessions) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.userAgent ?? "Navegador desconhecido").font(.subheadline).lineLimit(2)
                            Text([s.ip, s.tenantName, s.lastSeenAt.map { "Visto \(BR.relative($0))" }, s.impersonation ? "Acesso como outra pessoa" : nil, s.current ? "Esta sessão" : nil]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            if canWrite && !s.current {
                                Button(role: .destructive) { Task { await revoke(session: s.id) } } label: { Label("Encerrar", systemImage: "xmark.circle") }
                            }
                        }
                    }
                }
                Section {
                    NavigationLink { SAActivityView(userId: u.id) } label: { Label("Auditoria", systemImage: "clock.arrow.circlepath") }
                }
                if canWrite && !u.isPrimary {
                    Section("Ações") {
                        Button("Enviar link de redefinição de senha") { confirm = "reset-email" }
                        Button("Gerar link de redefinição de senha") { Task { await reset("LINK") } }
                        if !d.sessions.isEmpty { Button("Encerrar todas as sessões") { confirm = "revoke" } }
                        if u.lockedUntil != nil || (u.failedLoginCount ?? 0) > 0 { Button("Desbloquear") { Task { await unlock() } } }
                        if u.isActive {
                            Button("Desativar conta", role: .destructive) { confirm = "deactivate" }
                        } else {
                            Button("Reativar conta") { Task { await setActive(true) } }
                        }
                    }
                    .disabled(busy)
                }
            }
            .listStyle(.insetGrouped)
            .refreshable { await loader?.load() }
        }
        .navigationTitle(loader?.value?.user.name ?? name)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible, presenting: confirm) { action in
            Button(action == "deactivate" ? "Desativar" : "Confirmar", role: action == "reset-email" ? nil : .destructive) {
                Task {
                    switch action {
                    case "reset-email": await reset("EMAIL")
                    case "revoke": await revoke(session: nil)
                    default: await setActive(false)
                    }
                }
            }
            Button("Cancelar", role: .cancel) {}
        }
        .sheet(item: Binding(get: { resetLink.flatMap { $0.link == nil ? nil : SAResetLinkItem(reset: $0) } }, set: { if $0 == nil { resetLink = nil } })) { item in
            NavigationStack {
                List {
                    Section {
                        PlatformCopyRow(label: "Link de redefinição", value: item.reset.link ?? "", copiedMessage: "Link copiado.", identifier: "superadmin.copiarLink")
                        if let at = item.reset.expiresAt { InfoRow(label: "Válido até", value: BR.dateTime(at, timeZone: .saoPaulo)) }
                    } footer: {
                        Text("Vale uma vez, por 1 hora. Repasse só à própria pessoa.")
                    }
                    Section { ShareLink(item: item.reset.link ?? "") { Label("Compartilhar", systemImage: "square.and.arrow.up") } }
                }
                .navigationTitle("Redefinição de senha")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { resetLink = nil } } }
            }
        }
        .task {
            if loader == nil {
                let service = service
                let id = id
                loader = Loader { try await service.user(id: id) }
            }
            await loader?.load()
        }
    }

    private var confirmTitle: String {
        switch confirm {
        case "reset-email": "Enviar o link de redefinição por e-mail?"
        case "revoke": "Encerrar todas as sessões?"
        default: "Desativar a conta? As sessões abertas são encerradas."
        }
    }

    private func run(_ op: () async throws -> Void) async {
        busy = true
        defer { busy = false }
        do { try await op() } catch { toasts.error(error) }
    }

    private func reset(_ delivery: String) async {
        let service = service
        let id = id
        await run {
            let r = try await service.passwordReset(userId: id, delivery: delivery)
            if delivery == "LINK" { resetLink = r } else { toasts.success("Link de redefinição enviado por e-mail.") }
        }
    }

    private func revoke(session sessionId: String?) async {
        let service = service
        let id = id
        await run {
            let r = try await service.revokeUserSessions(userId: id, sessionId: sessionId)
            toasts.success("\(r.revoked) sessão(ões) encerrada(s).")
            await loader?.load()
        }
    }

    private func unlock() async {
        let service = service
        let id = id
        await run {
            loader?.set(try await service.unlock(userId: id))
            toasts.success("Conta desbloqueada.")
        }
    }

    private func setActive(_ active: Bool) async {
        let service = service
        let id = id
        await run {
            loader?.set(try await service.setUserActive(userId: id, active: active))
            toasts.success(active ? "Conta reativada." : "Conta desativada.")
        }
    }
}

private struct SAResetLinkItem: Identifiable {
    let reset: SAPasswordReset
    var id: String { reset.link ?? "" }
}
