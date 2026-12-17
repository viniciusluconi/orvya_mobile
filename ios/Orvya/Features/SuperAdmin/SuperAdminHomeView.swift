import OrvyaKit
import SwiftUI

/// Super Admin no iPhone (Conta › Plataforma, e a tela de quem só tem acesso à plataforma): consulta do Painel, dos
/// Escritórios, dos Usuários e das Atividades, sem ações e sem links para a web (pedido do dono do produto em
/// 02/12/2026). O Atendimento é o único módulo completo, com o chat no padrão do WhatsApp e as cores do app.
struct SuperAdminHomeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.routePresentation) private var presentation
    @State private var counts: SupportCounts?
    @State private var supportFullScreen = false

    init() {}

    private var user: Me.User? { session.me?.user }
    private var showsSupport: Bool {
        session.me?.flag("support") == true && user?.hasPlatformArea(.clients) == true
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if showsSupport {
                    supportRow
                        .buttonStyle(RowPressStyle())
                        .accessibilityIdentifier("superadmin.atendimento")
                }
                NavigationLink { SADashboardView() } label: {
                    SuperAdminRow(title: "Painel", systemImage: "rectangle.3.group")
                }
                .buttonStyle(RowPressStyle())
                .accessibilityIdentifier("superadmin.painel")
                if user?.hasPlatformArea(.clients) == true {
                    NavigationLink { SAOfficesView() } label: {
                        SuperAdminRow(title: "Escritórios", systemImage: "building.2")
                    }
                    .buttonStyle(RowPressStyle())
                    .accessibilityIdentifier("superadmin.escritorios")
                    NavigationLink { SAUsersView() } label: {
                        SuperAdminRow(title: "Usuários", systemImage: "person.2")
                    }
                    .buttonStyle(RowPressStyle())
                    .accessibilityIdentifier("superadmin.usuarios")
                }
                NavigationLink { SAActivityView() } label: {
                    SuperAdminRow(title: "Atividades", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(RowPressStyle())
                .accessibilityIdentifier("superadmin.atividades")
                Text("No iPhone, o painel é só de consulta. O Atendimento funciona por completo: responda, envie modelos, áudios e arquivos.")
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
                    .padding(.top, 20)
            }
            .padding(.horizontal, OrvyaLayout.margin)
        }
        .background(Color.orvyaCanvas)
        .navigationTitle("Super Admin")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard showsSupport else { return }
            counts = try? await SupportInboxService(client: session.client).counts()
        }
        .refreshable {
            if showsSupport { counts = try? await SupportInboxService(client: session.client).counts() }
        }
        .accessibilityIdentifier("superadmin.lista")
        .fullScreenCover(isPresented: $supportFullScreen, onDismiss: { refreshCounts() }) {
            SupportFullScreenView()
        }
    }

    /// O Atendimento abre em tela inteira (pedido do dono do produto em 05/12/2026). Dentro da Conta, que é uma folha,
    /// sobe por cima dela; na tela de quem só tem acesso à plataforma, que já ocupa a tela, é empilhado.
    @ViewBuilder
    private var supportRow: some View {
        let label = SuperAdminRow(title: "Atendimento", systemImage: "bubble.left.and.text.bubble.right", badge: counts?.attention)
        if presentation == .sheet {
            NavigationLink { SupportInboxView() } label: { label }
        } else {
            Button { supportFullScreen = true } label: { label }
        }
    }

    private func refreshCounts() {
        guard showsSupport else { return }
        Task { counts = try? await SupportInboxService(client: session.client).counts() }
    }
}

/// Atendimento em tela inteira, com a própria pilha (lista e conversas) e o botão de voltar das telas do app.
private struct SupportFullScreenView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SupportInboxView()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Group {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left")
                                .fontWeight(.semibold)
                        }
                        .accessibilityLabel("Voltar")
                        .accessibilityIdentifier("superadmin.atendimento.fechar")
                    }.orvyaHeaderTint() }
                }
        }
        .environment(\.routePresentation, .pushView)
    }
}

/// Linha do Super Admin: o mesmo desenho das linhas do Menu (ícone cinza, nome em peso regular, divisória de 1 pt), com
/// o contador do Atendimento e a seta.
private struct SuperAdminRow: View {
    let title: String
    let systemImage: String
    var badge: Int?

    var body: some View {
        HStack(spacing: 20) {
            MenuIconView(icon: .symbol(systemImage))
                .foregroundStyle(Color.orvyaIcon)
            Text(title)
                .font(.orvya(.body))
                .foregroundStyle(Color.orvyaInk)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let badge, badge > 0 {
                Text("\(badge)")
                    .font(.orvya(.caption, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Color.brandPrimary, in: Capsule())
                    .accessibilityLabel("\(badge) aguardando")
            }
            Image(systemName: "chevron.right")
                .font(.orvya(.footnote, weight: .semibold))
                .foregroundStyle(Color.graphite)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { OrvyaDivider() }
    }
}

// MARK: - Painel

struct SADashboardView: View {
    @Environment(SessionStore.self) private var session
    @State private var state: LoadState<SADashboard> = .idle

    var body: some View {
        AccountLoadView(state: state, retry: load) { d in
            List {
                Group {
                    if d.maintenance?.enabled == true {
                        BannerView(text: d.maintenance?.message?.nilIfBlank ?? "Modo de manutenção ligado.", tone: .warning)
                            .listRowBackground(Color.clear)
                    }
                    if let k = d.kpis {
                        Section("Indicadores") {
                            InfoRow(label: "Escritórios ativos", value: k.activeTenants.map { BR.integer($0) })
                            InfoRow(label: "Em avaliação", value: k.trialTenants.map { BR.integer($0) })
                            InfoRow(label: "Avaliações terminando em 7 dias", value: k.trialExpiring7d.map { BR.integer($0) })
                            InfoRow(label: "Receita recorrente mensal", value: money(k.mrr))
                            InfoRow(label: "Recebido no mês", value: money(k.receivedMonth))
                            InfoRow(label: "Recebido no mês anterior", value: money(k.receivedPrevMonth))
                            InfoRow(label: "Em atraso", value: money(k.overdueValue))
                            InfoRow(label: "Inadimplência", value: k.delinquentPct?.value.map { BR.percent($0, digits: 1) })
                            InfoRow(label: "Cancelamentos em 30 dias", value: k.churn30dPct?.value.map { BR.percent($0, digits: 1) })
                        }
                    }
                    if !d.cards.isEmpty {
                        Section("Indicadores") {
                            ForEach(d.cards, id: \.self) { c in InfoRow(label: c.label, value: c.value) }
                        }
                    }
                    if !d.tenantsByStatus.isEmpty {
                        Section("Escritórios por situação") {
                            ForEach(d.tenantsByStatus, id: \.self) { s in
                                InfoRow(label: SALabels.tenantStatus(s.status), value: BR.integer(s.count))
                            }
                        }
                    }
                    if !d.pending.isEmpty {
                        Section("Pendências") {
                            ForEach(d.pending, id: \.self) { p in InfoRow(label: p.label, value: p.value) }
                        }
                    }
                    if !d.services.isEmpty {
                        Section("Serviços") {
                            ForEach(d.services, id: \.self) { s in SAStatusRow(item: s) }
                        }
                    }
                    if !d.integrations.isEmpty {
                        Section("Integrações") {
                            ForEach(d.integrations, id: \.self) { s in SAStatusRow(item: s) }
                        }
                    }
                    if let v = d.version {
                        Section("Versão") {
                            InfoRow(label: "Aplicativo", value: v.release ?? v.app)
                            InfoRow(label: "Commit", value: v.gitSha)
                            InfoRow(label: "Ambiente", value: v.environment)
                        }
                    }
                    if !d.recentAudit.isEmpty {
                        Section("Atividades recentes") {
                            ForEach(d.recentAudit) { a in SAAuditRow(item: a) }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .refreshable { await load() }
        }
        .navigationTitle("Painel")
        .navigationBarTitleDisplayMode(.inline)
        .task { if state.value == nil { state = .loading; await load() } }
    }

    private func money(_ n: SALooseNumber?) -> String? {
        guard let n else { return nil }
        if let v = n.value { return BR.money(v) }
        return n.text
    }

    private func load() async {
        state = await accountFetch(state) { try await SuperAdminService(client: session.client).dashboard() }
    }
}

private struct SAStatusRow: View {
    let item: SADashboard.Service

    private var tone: StatusTone {
        switch item.status {
        case "ok", "connected", "configured": .success
        case "warning", "warn", "degraded": .warning
        case "error", "down", "failed": .danger
        default: .neutral
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(tone.color).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.label).foregroundStyle(Color.orvyaInk)
                if let detail = item.detail?.nilIfBlank {
                    Text(detail).font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SAAuditRow: View {
    let item: SAAuditItem
    @Environment(SessionStore.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.title)
                .foregroundStyle(Color.orvyaInk)
                .lineLimit(3)
            Text([item.actorName, item.tenantName, BR.dateTime(item.createdAt, timeZone: session.me?.timeZone ?? .current)]
                .compactMap { $0?.nilIfBlank }.joined(separator: " · "))
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
            if let reason = item.reason?.nilIfBlank {
                Text("Motivo: \(reason)").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Listas paginadas

/// Página numerada do Super Admin como página por cursor (o número da próxima página), para usar o `PagedLoader`.
private func numbered<T: Decodable & Sendable>(_ fetch: @escaping (Int) async throws -> NumberedPage<T>) -> (String?) async throws -> Page<T> {
    { cursor in
        let page = Int(cursor ?? "1") ?? 1
        let r = try await fetch(page)
        return Page(items: r.data, nextCursor: r.hasMore ? String(page + 1) : nil, total: r.total)
    }
}

struct SAOfficesView: View {
    @Environment(SessionStore.self) private var session
    @State private var query = ""
    @State private var loader: PagedLoader<SAOffice>?

    var body: some View {
        Group {
            if let loader {
                PagedList(loader: loader, emptyTitle: "Nenhum escritório", emptyImage: "building.2") { o in
                    NavigationLink { SAOfficeDetailView(office: o) } label: { SAOfficeRow(office: o) }
                }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle("Escritórios")
        .navigationBarTitleDisplayMode(.inline)
        .orvyaSearch(text: $query, prompt: "Buscar por nome, documento ou e-mail") { Task { await reload() } }
        .onChange(of: query) { _, q in if q.isEmpty { Task { await reload() } } }
        .task { if loader == nil { await reload() } }
    }

    private func reload() async {
        let svc = SuperAdminService(client: session.client)
        let q = query
        let l = PagedLoader<SAOffice>(numbered { try await svc.offices(query: q, page: $0) })
        loader = l
        await l.reload()
    }
}

private struct SAOfficeRow: View {
    let office: SAOffice

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(office.name).font(.orvya(.body, weight: .semibold)).foregroundStyle(Color.orvyaInk).lineLimit(2)
                Spacer(minLength: 6)
                StatusBadge(text: office.statusLabel, tone: SAOfficeRow.tone(office.status))
            }
            Text([office.plan?.name, office.owner?.email].compactMap { $0?.nilIfBlank }.joined(separator: " · "))
                .font(.orvya(.subheadline))
                .foregroundStyle(Color.graphite)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    static func tone(_ status: String) -> StatusTone {
        switch status {
        case "ACTIVE": .success
        case "TRIAL": .info
        case "PAST_DUE": .warning
        case "SUSPENDED", "CANCELED": .danger
        default: .neutral
        }
    }
}

/// Escritório (consulta): os dados da linha da lista, sem ações.
struct SAOfficeDetailView: View {
    let office: SAOffice
    @Environment(SessionStore.self) private var session

    var body: some View {
        let tz = session.me?.timeZone ?? .current
        List {
            Group {
                Section {
                    InfoRow(label: "Nome", value: office.name)
                    InfoRow(label: "CPF/CNPJ", value: office.document)
                    InfoRow(label: "Situação", value: office.statusLabel)
                    InfoRow(label: "Motivo da suspensão", value: office.suspendedReason)
                    InfoRow(label: "Criado em", value: office.createdAt.map { BR.date($0, timeZone: tz) })
                    InfoRow(label: "Excluído em", value: office.deletedAt.map { BR.date($0, timeZone: tz) })
                }
                Section("Responsável") {
                    InfoRow(label: "Nome", value: office.owner?.name)
                    InfoRow(label: "E-mail", value: office.owner?.email)
                }
                Section("Plano") {
                    InfoRow(label: "Plano", value: office.plan?.name)
                    InfoRow(label: "Ciclo", value: office.plan?.cycle.map(Self.cycle))
                    InfoRow(label: "Cortesia", value: office.plan?.isComplimentary == true ? "Sim" : nil)
                    InfoRow(label: "Receita mensal", value: office.mrr?.value.map { BR.money($0) })
                    InfoRow(label: "Avaliação até", value: office.trialEndsAt.map { BR.date($0, timeZone: tz) })
                    InfoRow(label: "Período atual até", value: office.currentPeriodEnd.map { BR.date($0, timeZone: tz) })
                }
                Section("Uso") {
                    InfoRow(label: "Usuários", value: office.usage.map { u in
                        "\(u.users ?? 0)" + (u.maxUsers?.value.map { " de \(Int($0))" } ?? "")
                    })
                    InfoRow(label: "Armazenamento", value: office.usage?.storageUsedBytes?.value.map { BR.fileSize(Int($0)) })
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .navigationTitle(office.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    static func cycle(_ c: String) -> String {
        switch c {
        case "MONTHLY": "Mensal"
        case "QUARTERLY": "Trimestral"
        case "SEMIANNUALLY": "Semestral"
        case "YEARLY", "ANNUAL": "Anual"
        default: c
        }
    }
}

struct SAUsersView: View {
    @Environment(SessionStore.self) private var session
    @State private var query = ""
    @State private var loader: PagedLoader<SAUser>?

    var body: some View {
        Group {
            if let loader {
                PagedList(loader: loader, emptyTitle: "Nenhum usuário", emptyImage: "person.2") { u in
                    SAUserRow(user: u)
                }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle("Usuários")
        .navigationBarTitleDisplayMode(.inline)
        .orvyaSearch(text: $query, prompt: "Buscar por nome ou e-mail") { Task { await reload() } }
        .onChange(of: query) { _, q in if q.isEmpty { Task { await reload() } } }
        .task { if loader == nil { await reload() } }
    }

    private func reload() async {
        let svc = SuperAdminService(client: session.client)
        let q = query
        let l = PagedLoader<SAUser>(numbered { try await svc.users(query: q, page: $0) })
        loader = l
        await l.reload()
    }
}

private struct SAUserRow: View {
    let user: SAUser
    @Environment(SessionStore.self) private var session

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(name: user.name, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(user.name).font(.orvya(.body, weight: .semibold)).foregroundStyle(Color.orvyaInk).lineLimit(1)
                    Spacer(minLength: 6)
                    if let role = user.roleLabel { StatusBadge(text: role, tone: .info) }
                    if user.statusLabel != "Ativo" { StatusBadge(text: user.statusLabel, tone: .danger) }
                }
                Text(user.email).font(.orvya(.subheadline)).foregroundStyle(Color.graphite).lineLimit(1)
                let offices = user.tenants.compactMap(\.name).joined(separator: ", ")
                if !offices.isEmpty {
                    Text(offices).font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(2)
                }
                Text(user.lastLoginAt.map { "Último acesso: \(BR.dateTime($0, timeZone: session.me?.timeZone ?? .current))" } ?? "Nunca acessou")
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct SAActivityView: View {
    @Environment(SessionStore.self) private var session
    @State private var loader: PagedLoader<SAAuditItem>?

    var body: some View {
        Group {
            if let loader {
                PagedList(loader: loader, emptyTitle: "Nenhuma atividade nos últimos 7 dias", emptyImage: "clock.arrow.circlepath") { a in
                    SAAuditRow(item: a)
                }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle("Atividades")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard loader == nil else { return }
            let svc = SuperAdminService(client: session.client)
            let l = PagedLoader<SAAuditItem>(numbered { try await svc.activity(page: $0) })
            loader = l
            await l.reload()
        }
    }
}
