import OrvyaKit
import SwiftUI

// Portal do Cliente: o app inteiro da sessão PORTAL (Meus processos, Pagamentos, Novidades e Meu perfil).

enum PortalTab: String, Hashable, CaseIterable {
    case matters, payments, news, profile

    var title: String {
        switch self {
        case .matters: "Meus processos"
        case .payments: "Pagamentos"
        case .news: "Novidades"
        case .profile: "Meu perfil"
        }
    }

    var icon: SideMenuIcon {
        switch self {
        case .matters: .symbol("briefcase")
        case .payments: .symbol("creditcard")
        case .news: .symbol("megaphone")
        case .profile: .symbol("person.crop.circle")
        }
    }

    /// Identificador de teste (mantido das abas: `portal.tab.processos`).
    var testId: String {
        switch self {
        case .matters: "portal.tab.processos"
        case .payments: "portal.tab.pagamentos"
        case .news: "portal.tab.novidades"
        case .profile: "portal.tab.perfil"
        }
    }
}

/// Raiz do Portal do Cliente para sessões `PORTAL`, com o mesmo menu lateral do escritório (padrão do app do Claude).
struct PortalRootView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab: PortalTab = .matters
    @State private var header: Loader<PortalMe>?
    @State private var menuOpen = false
    @State private var visibleRoot: PortalTab?

    init() {}

    var body: some View {
        Group {
            if session.me?.feature("customerPortal") == false {
                PortalBlockedView(title: "Portal indisponível", message: "O plano atual do escritório não inclui o portal do cliente.")
            } else if case .some(.failed(let error)) = header?.state, let api = error as? APIError, api.code == "FEATURE_DISABLED" || api.code == "TENANT_BLOCKED" {
                PortalBlockedView(title: "Portal indisponível", message: api.userMessage)
            } else {
                SideMenuContainer(isOpen: $menuOpen, edgeSwipeEnabled: visibleRoot == tab) {
                    PortalMenuView(selection: tab, office: header?.value?.office?.name) { chosen in
                        withAnimation(SideMenuMetrics.animation(reduceMotion: reduceMotion)) {
                            tab = chosen
                            menuOpen = false
                        }
                    }
                } content: {
                    NavigationStack { root(tab) }
                        .id(tab)
                }
            }
        }
        .task {
            if header == nil {
                let client = session.client
                header = Loader { try await PortalService(client: client).me() }
            }
            await header?.load()
        }
    }

    private func root(_ t: PortalTab) -> some View {
        screen(t)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation(SideMenuMetrics.animation(reduceMotion: reduceMotion)) { menuOpen = true }
                    } label: {
                        SideMenuGlyph()
                    }
                    .accessibilityLabel("Menu")
                    .accessibilityIdentifier("shell.menu")
                }
            }
            .onAppear { visibleRoot = t }
            .onDisappear { if visibleRoot == t { visibleRoot = nil } }
    }

    @ViewBuilder
    private func screen(_ t: PortalTab) -> some View {
        switch t {
        case .matters: PortalMattersView(office: header?.value?.office?.name)
        case .payments: PortalPaymentsView()
        case .news: PortalNewsView()
        case .profile: PortalProfileView(header: header?.value)
        }
    }
}

/// Menu lateral do Portal do Cliente: o logo e o escritório, os três módulos e, no rodapé, o perfil.
private struct PortalMenuView: View {
    let selection: PortalTab
    let office: String?
    let choose: (PortalTab) -> Void

    @Environment(SessionStore.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                OrvyaLogo(height: 26)
                if let office = office?.nilIfBlank {
                    Text(office)
                        .font(.subheadline)
                        .foregroundStyle(Color.graphite)
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach([PortalTab.matters, .payments, .news], id: \.self) { t in
                        SideMenuRow(title: t.title, icon: t.icon, selected: selection == t) { choose(t) }
                            .accessibilityIdentifier(t.testId)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 12) {
                Button { choose(.profile) } label: {
                    HStack(spacing: 12) {
                        AvatarView(name: session.me?.user.name ?? "", size: 40)
                            .padding(4)
                            .background(Color.orvyaCard, in: Circle())
                            .overlay { Circle().strokeBorder(Color.orvyaLine, lineWidth: 0.5) }
                            .shadow(color: .black.opacity(0.06), radius: 6, x: 0, y: 2)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.me?.user.displayName ?? "")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(selection == .profile ? Color.brandPrimary : Color.orvyaInk)
                                .lineLimit(1)
                            Text("Meu perfil")
                                .font(.caption)
                                .foregroundStyle(Color.graphite)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(selection == .profile ? .isSelected : [])
                .accessibilityIdentifier(PortalTab.profile.testId)
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, 8)
            .background {
                LinearGradient(colors: [Color.orvyaMenu.opacity(0), Color.orvyaMenu], startPoint: .top, endPoint: .center)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// Portal bloqueado (função fora do plano, escritório suspenso): só sair.
private struct PortalBlockedView: View {
    let title: String
    let message: String
    @Environment(SessionStore.self) private var session

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(title, systemImage: "lock")
            } description: {
                Text(message)
            } actions: {
                Button("Sair") { Task { await session.logout() } }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("portal.sair")
            }
            .navigationTitle("Portal do Cliente")
        }
    }
}

// MARK: - Meus processos

private struct PortalMattersData {
    let matters: [PortalMatter]
    let documents: [PortalDocument]
}

struct PortalMattersView: View {
    let office: String?

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: Loader<PortalMattersData>?
    @State private var previewer = FilePreviewer()
    @State private var search = ""

    var body: some View {
        PlatformLoadView(loader: loader) { data in
            let matters = filtered(data.matters)
            List {
                if let office { Section { Text("Portal do Cliente · \(office)").font(.subheadline).foregroundStyle(.secondary) } }
                if data.matters.isEmpty {
                    EmptyStateView(title: "Nenhum processo disponível", message: "Aparecem aqui quando o escritório vinculá-los ao seu cadastro.", systemImage: "briefcase")
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(matters) { m in
                            NavigationLink { PortalMatterDetailView(id: m.id, title: m.title) } label: { PortalMatterRow(matter: m) }
                                .accessibilityIdentifier("portal.processo.\(m.id)")
                        }
                    }
                }
                if !data.documents.isEmpty {
                    Section {
                        ForEach(data.documents) { d in PortalDocumentRow(document: d, previewer: previewer) }
                    } header: {
                        Text("Outros documentos")
                    } footer: {
                        Text("Sem ligação com um processo.")
                    }
                }
            }
            .orvyaCanvas()
            .listStyle(.insetGrouped)
            .accessibilityIdentifier("platform.lista")
            .refreshable { await loader?.load() }
            .searchable(text: $search, prompt: "Buscar processo")
        }
        .navigationTitle("Meus processos")
        .filePreview(previewer)
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                loader = Loader {
                    async let matters = service.matters()
                    // Documentos fora de processo: a rota é da API 1.1.4; sem ela, o cartão não aparece.
                    let documents = (try? await service.documents()) ?? []
                    return PortalMattersData(matters: try await matters, documents: documents)
                }
            }
            await loader?.load()
        }
    }

    private func filtered(_ list: [PortalMatter]) -> [PortalMatter] {
        let term = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !term.isEmpty else { return list }
        return list.filter {
            [$0.title, $0.cnjFormatted ?? "", $0.recordNumber ?? "", $0.actionType ?? "", $0.court].joined(separator: " ").lowercased().contains(term)
        }
    }
}

private struct PortalMatterRow: View {
    let matter: PortalMatter

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(matter.title).font(.headline).lineLimit(2)
                Spacer(minLength: 8)
                StatusBadge(text: PortalLabels.matterStatus(matter.status), tone: matter.isActive ? .success : .neutral)
            }
            Text(line).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            Text(last).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var line: String {
        var parts = ["Ficha \(matter.recordNumber ?? "—")", PortalLabels.matterType(matter.type)]
        if let cnj = matter.cnjFormatted { parts.append(cnj) }
        if let action = matter.actionType { parts.append(action) }
        if !matter.court.isEmpty { parts.append(matter.court) }
        return parts.joined(separator: " · ")
    }

    private var last: String {
        let base = matter.lastMovementAt.map { "Último andamento em \(BR.date($0, timeZone: .saoPaulo))" } ?? "Sem movimentações registradas"
        let shared = matter.sharedMovements ?? 0
        return shared > 0 ? "\(base) · \(shared) \(shared == 1 ? "andamento compartilhado" : "andamentos compartilhados")" : base
    }
}

/// Documento compartilhado: baixa (Quick Look com compartilhar) ou abre o link externo.
private struct PortalDocumentRow: View {
    let document: PortalDocument
    let previewer: FilePreviewer

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if document.isLink, let raw = document.url, let url = URL(string: raw) {
                openURL(url)
            } else {
                let service = PortalService(client: session.client)
                let id = document.id
                let name = document.fileName ?? "\(document.description).pdf"
                Task { await previewer.open({ try await service.download(documentId: id, fallbackName: name) }, toasts: toasts) }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: document.isLink ? "link" : "arrow.down.doc").foregroundStyle(Color.brandPrimary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(document.description).foregroundStyle(.primary).multilineTextAlignment(.leading)
                    Text(BR.date(document.createdAt, timeZone: .saoPaulo)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("portal.documento.\(document.id)")
        .accessibilityHint(document.isLink ? "Abre o link no navegador" : "Baixa e abre o documento")
    }
}

// MARK: - Processo

struct PortalMatterDetailView: View {
    let id: String
    let title: String

    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var loader: Loader<PortalMatterDetail>?
    @State private var previewer = FilePreviewer()

    var body: some View {
        PlatformLoadView(loader: loader) { d in
            List {
                Section("Andamentos") {
                    if d.movements.isEmpty {
                        Text("Nenhum andamento compartilhado. O escritório compartilha aqui os andamentos relevantes.").foregroundStyle(.secondary)
                    }
                    ForEach(d.movements) { mv in PortalMovementRow(movement: mv) }
                }
                Section("Dados do processo") {
                    LabeledContent("Situação") {
                        StatusBadge(text: PortalLabels.matterStatus(d.status), tone: d.status == "ACTIVE" ? .success : .neutral)
                    }
                    InfoRow(label: "Ficha", value: d.recordNumber)
                    InfoRow(label: "Tipo", value: PortalLabels.matterType(d.type))
                    InfoRow(label: "Número", value: d.cnjFormatted)
                    InfoRow(label: "Classe", value: d.actionType)
                    InfoRow(label: "Juízo", value: d.court)
                    InfoRow(label: "Distribuído em", value: d.distributedAt.map { BR.date($0, timeZone: .utc) })
                    InfoRow(label: "Advogado responsável", value: d.responsibleName)
                }
                Section("Próximas audiências") {
                    if d.hearings.isEmpty { Text("Nenhuma audiência agendada").foregroundStyle(.secondary) }
                    ForEach(d.hearings) { h in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(h.title).font(.headline)
                            Text(BR.dateTime(h.startAt, timeZone: session.me?.timeZone ?? .saoPaulo)).font(.subheadline).foregroundStyle(.secondary)
                            if !h.place.isEmpty { Text(h.place).font(.footnote).foregroundStyle(.secondary) }
                            if let raw = h.meetingUrl, let url = URL(string: raw) {
                                Button("Acessar sala virtual") { openURL(url) }
                                    .buttonStyle(.borderless)
                                    .accessibilityIdentifier("portal.salaVirtual")
                            }
                        }
                    }
                }
                Section("Documentos") {
                    if d.documents.isEmpty { Text("Nenhum documento compartilhado").foregroundStyle(.secondary) }
                    ForEach(d.documents) { doc in PortalDocumentRow(document: doc, previewer: previewer) }
                }
            }
            .orvyaCanvas()
            .listStyle(.insetGrouped)
            .refreshable { await loader?.load() }
        }
        .navigationTitle(loader?.value?.title ?? title)
        .navigationBarTitleDisplayMode(.inline)
        .filePreview(previewer)
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                let id = id
                loader = Loader { try await service.matter(id: id) }
            }
            await loader?.load()
        }
    }
}

private struct PortalMovementRow: View {
    let movement: PortalMatterDetail.Movement
    @State private var showText = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(BR.dateTime(movement.occurredAt, timeZone: .saoPaulo)).font(.caption).foregroundStyle(.secondary)
            if let explanation = movement.explanation {
                Text(explanation.text)
                Text("Explicação do escritório").font(.caption).foregroundStyle(.secondary)
                if let html = movement.contentHtml {
                    DisclosureGroup("Ver o texto do andamento", isExpanded: $showText) {
                        Text(PlatformHTML.plainText(html)).font(.subheadline).textSelection(.enabled)
                    }
                    .font(.subheadline)
                }
            } else if let html = movement.contentHtml {
                Text(PlatformHTML.plainText(html)).textSelection(.enabled)
            }
        }
    }
}

// MARK: - Pagamentos

struct PortalPaymentsView: View {
    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<[PortalInvoice]>?
    @State private var selected: PortalInvoice?

    var body: some View {
        PlatformLoadView(loader: loader) { invoices in
            if invoices.isEmpty {
                EmptyStateView(title: "Nenhuma fatura por aqui", systemImage: "doc.text")
                    .refreshable { await loader?.load() }
            } else {
                List(invoices) { inv in
                    Button { selected = inv } label: { PortalInvoiceRow(invoice: inv) }
                        .foregroundStyle(.primary)
                        .disabled(inv.isPaid)
                        .accessibilityIdentifier("portal.fatura.\(inv.id)")
                        .accessibilityHint(inv.isPaid ? "" : "Ver opções de pagamento")
                }
                .orvyaCanvas()
                .listStyle(.insetGrouped)
                .accessibilityIdentifier("platform.lista")
                .refreshable { await loader?.load() }
            }
        }
        .navigationTitle("Pagamentos")
        .sheet(item: $selected) { inv in PortalPaymentSheet(invoice: inv) }
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                loader = Loader { try await service.invoices() }
            }
            await loader?.load()
        }
    }
}

private struct PortalInvoiceRow: View {
    let invoice: PortalInvoice

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Fatura nº \(invoice.number.map(String.init) ?? "—")").font(.headline)
                Text("Emissão \(BR.date(invoice.issueDate)) · Vencimento \(BR.date(invoice.dueDate))").font(.footnote).foregroundStyle(.secondary)
                if !invoice.isPaid { Text("Ver opções de pagamento").font(.footnote).foregroundStyle(Color.brandPrimary) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text(BR.money(invoice.netValue)).font(.body.monospacedDigit())
                badge
            }
        }
    }

    @ViewBuilder private var badge: some View {
        if invoice.isPaid {
            StatusBadge(text: invoice.paidAt.map { "Paga em \(BR.date($0, timeZone: .saoPaulo))" } ?? "Paga", tone: .success)
        } else if invoice.overdue == true {
            StatusBadge(text: "Vencida", tone: .danger)
        } else {
            StatusBadge(text: PortalLabels.billStatus(invoice.status), tone: .info)
        }
    }
}

/// Opções de pagamento da fatura do escritório: Pix copia e cola, linha digitável, boleto e fatura no provedor.
private struct PortalPaymentSheet: View {
    let invoice: PortalInvoice
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section {
                    InfoRow(label: "Valor", value: BR.money(invoice.netValue))
                    InfoRow(label: "Vencimento", value: BR.date(invoice.dueDate))
                    InfoRow(label: "Situação", value: PortalLabels.billStatus(invoice.status))
                }
                if invoice.isPaid {
                    Section { Text("Esta fatura já está paga.") }
                } else if !invoice.hasPaymentOptions {
                    Section { Text("Fale com o escritório para receber a cobrança.") }
                } else {
                    if let pix = invoice.pixPayload, !pix.isEmpty {
                        Section { PlatformCopyRow(label: "Pix copia e cola", value: pix, copiedMessage: "Código Pix copiado.", identifier: "portal.copiarPix") }
                    }
                    if let line = invoice.identificationField, !line.isEmpty {
                        Section { PlatformCopyRow(label: "Linha digitável", value: line, copiedMessage: "Linha digitável copiada.", identifier: "portal.copiarLinha") }
                    }
                    Section {
                        if let raw = invoice.boletoUrl, let url = URL(string: raw) {
                            Button { openURL(url) } label: { Label("Abrir boleto", systemImage: "doc.richtext") }
                                .accessibilityIdentifier("portal.abrirBoleto")
                        }
                        if let raw = invoice.chargeUrl, let url = URL(string: raw) {
                            Button { openURL(url) } label: { Label("Abrir fatura no provedor", systemImage: "safari") }
                        }
                    }
                }
            }
            .orvyaCanvas()
            .navigationTitle("Fatura nº \(invoice.number.map(String.init) ?? "—")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Novidades

struct PortalNewsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var loader: Loader<[PortalNewsItem]>?

    var body: some View {
        PlatformLoadView(loader: loader) { items in
            if items.isEmpty {
                EmptyStateView(title: "Nenhuma novidade no momento", systemImage: "megaphone")
            } else {
                List(items) { n in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(n.title).font(.headline)
                        if let d = n.localDate { Text(BR.date(d)).font(.caption).foregroundStyle(.secondary) }
                        if let body = n.body { Text(body) }
                        if let raw = n.link, let url = URL(string: raw) {
                            Button("Saiba mais") { openURL(url) }.buttonStyle(.borderless)
                        }
                    }
                }
                .orvyaCanvas()
                .listStyle(.insetGrouped)
                .refreshable { await loader?.load() }
            }
        }
        .navigationTitle("Novidades")
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                loader = Loader { try await service.news() }
            }
            await loader?.load()
        }
    }
}

// MARK: - Meu perfil

struct PortalProfileView: View {
    let header: PortalMe?

    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<PortalProfile>?
    @State private var editing = false
    @State private var confirmLogout = false

    var body: some View {
        PlatformLoadView(loader: loader) { p in
            List {
                Section {
                    HStack(spacing: 12) {
                        AvatarView(name: p.name, size: 44)
                        VStack(alignment: .leading) {
                            Text(p.name).font(.headline)
                            Text("Acesso com \(session.me?.user.email ?? "")").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if let office = header?.office?.name { InfoRow(label: "Escritório", value: office) }
                }
                Section("Telefones") {
                    if p.phones.isEmpty { Text("Nenhum telefone").foregroundStyle(.secondary) }
                    ForEach(Array(p.phones.enumerated()), id: \.offset) { _, ph in
                        InfoRow(label: PortalLabels.phoneTypes.first { $0.code == ph.type }?.label ?? ph.type, value: ph.number)
                    }
                }
                Section("E-mails") {
                    if p.emails.isEmpty { Text("Nenhum e-mail").foregroundStyle(.secondary) }
                    ForEach(Array(p.emails.enumerated()), id: \.offset) { _, e in
                        InfoRow(label: PortalLabels.emailTypes.first { $0.code == e.type }?.label ?? e.type, value: e.address)
                    }
                }
                Section("Endereços") {
                    if p.addresses.isEmpty { Text("Nenhum endereço").foregroundStyle(.secondary) }
                    ForEach(Array(p.addresses.enumerated()), id: \.offset) { _, a in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(a.street), \(a.number)\(a.complement?.nilIfBlank.map { " — \($0)" } ?? "")")
                            Text("\(a.district) · \(a.city)/\(a.state) · \(a.zipCode)").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button { editing = true } label: { Label("Editar meus dados", systemImage: "pencil") }
                        .accessibilityIdentifier("portal.editarPerfil")
                    NavigationLink { AccountDeletionView() } label: {
                        Label("Excluir minha conta", systemImage: "person.crop.circle.badge.xmark").foregroundStyle(Color.statusDanger)
                    }
                    .accessibilityIdentifier("portal.deleteAccount")
                    Button(role: .destructive) { confirmLogout = true } label: { DestructiveLabel("Sair", systemImage: "rectangle.portrait.and.arrow.right") }
                        .accessibilityIdentifier("portal.sair")
                }
            }
            .orvyaCanvas()
            .listStyle(.insetGrouped)
            .refreshable { await loader?.load() }
            .sheet(isPresented: $editing) {
                PortalProfileForm(profile: p) { saved in loader?.set(saved) }
            }
        }
        .navigationTitle("Meu perfil")
        .confirmationDialog("Sair do Portal do Cliente?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { Task { await session.logout() } }
            Button("Cancelar", role: .cancel) {}
        }
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                loader = Loader { try await service.profile() }
            }
            await loader?.load()
        }
    }
}

/// Telefones, e-mails e endereços do cadastro do cliente (PUT portal/profile), com os erros de campo do servidor.
private struct PortalProfileForm: View {
    let profile: PortalProfile
    let onSaved: (PortalProfile) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var phones: [PortalPhone] = []
    @State private var emails: [PortalEmail] = []
    @State private var addresses: [PortalAddress] = []
    @State private var runner = ActionRunner()
    @State private var loaded = false
    @State private var confirmDiscard = false

    private var dirty: Bool { phones != profile.phones || emails != profile.emails || addresses != profile.addresses }

    var body: some View {
        NavigationStack {
            Form {
                if let error = runner.error, error.fieldMessages.isEmpty {
                    Section { BannerView(text: error.userMessage, tone: .danger, systemImage: "exclamationmark.triangle") }
                }
                Section("Telefones") {
                    ForEach(phones.indices, id: \.self) { i in
                        VStack(alignment: .leading) {
                            Picker("Tipo", selection: $phones[i].type) {
                                ForEach(PortalLabels.phoneTypes, id: \.code) { Text($0.label).tag($0.code) }
                            }
                            TextField("Número", text: $phones[i].number)
                                .keyboardType(.phonePad)
                                .textContentType(.telephoneNumber)
                                .accessibilityIdentifier("portal.telefone.\(i)")
                            FieldErrorText(message: runner.message(for: "phones.\(i).number"))
                        }
                    }
                    .onDelete { phones.remove(atOffsets: $0) }
                    if phones.count < PortalProfileUpdate.maxPhones {
                        Button { phones.append(PortalPhone()) } label: { Label("Adicionar telefone", systemImage: "plus") }
                            .accessibilityIdentifier("portal.adicionarTelefone")
                    }
                }
                Section("E-mails") {
                    ForEach(emails.indices, id: \.self) { i in
                        VStack(alignment: .leading) {
                            Picker("Tipo", selection: $emails[i].type) {
                                ForEach(PortalLabels.emailTypes, id: \.code) { Text($0.label).tag($0.code) }
                            }
                            TextField("E-mail", text: $emails[i].address)
                                .keyboardType(.emailAddress)
                                .textContentType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            FieldErrorText(message: runner.message(for: "emails.\(i).address"))
                        }
                    }
                    .onDelete { emails.remove(atOffsets: $0) }
                    if emails.count < PortalProfileUpdate.maxEmails {
                        Button { emails.append(PortalEmail()) } label: { Label("Adicionar e-mail", systemImage: "plus") }
                    }
                }
                ForEach(addresses.indices, id: \.self) { i in
                    Section {
                        Picker("Tipo", selection: $addresses[i].type) {
                            ForEach(PortalLabels.emailTypes, id: \.code) { Text($0.label).tag($0.code) }
                        }
                        field("CEP", $addresses[i].zipCode, "addresses.\(i).zipCode", keyboard: .numberPad, content: .postalCode)
                        field("Rua", $addresses[i].street, "addresses.\(i).street", content: .streetAddressLine1)
                        field("Número", $addresses[i].number, "addresses.\(i).number")
                        field("Bairro", $addresses[i].district, "addresses.\(i).district")
                        TextField("Complemento", text: Binding(get: { addresses[i].complement ?? "" }, set: { addresses[i].complement = $0 }))
                        field("Cidade", $addresses[i].city, "addresses.\(i).city", content: .addressCity)
                        Picker("Estado", selection: $addresses[i].state) {
                            Text("Selecione").tag("")
                            ForEach(PortalLabels.ufs, id: \.self) { Text($0).tag($0) }
                        }
                        FieldErrorText(message: runner.message(for: "addresses.\(i).state"))
                        field("País", $addresses[i].country, "addresses.\(i).country")
                        Button("Remover endereço", role: .destructive) { addresses.remove(at: i) }
                    } header: {
                        Text(i == 0 ? "Endereços" : "Endereço \(i + 1)")
                    }
                }
                if addresses.count < PortalProfileUpdate.maxAddresses {
                    Section {
                        Button { addresses.append(PortalAddress()) } label: { Label("Adicionar endereço", systemImage: "plus") }
                    } header: {
                        if addresses.isEmpty { Text("Endereços") }
                    }
                }
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Meus dados")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { Task { await save() } }
                        .disabled(runner.isRunning)
                        .accessibilityIdentifier("platform.salvar")
                }
            }
            .confirmationDialog("Descartar as alterações?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            }
            .interactiveDismissDisabled(dirty || runner.isRunning)
            .onAppear {
                guard !loaded else { return }
                loaded = true
                phones = profile.phones
                emails = profile.emails
                addresses = profile.addresses
            }
        }
    }

    private func field(_ label: String, _ text: Binding<String>, _ path: String, keyboard: UIKeyboardType = .default, content: UITextContentType? = nil) -> some View {
        VStack(alignment: .leading) {
            TextField(label, text: text).keyboardType(keyboard).textContentType(content)
            FieldErrorText(message: runner.message(for: path))
        }
    }

    private func save() async {
        let service = PortalService(client: session.client)
        let update = PortalProfileUpdate(phones: phones, emails: emails, addresses: addresses)
        var saved: PortalProfile?
        let ok = await runner.run { _ in saved = try await service.updateProfile(update) }
        if ok, let saved {
            onSaved(saved)
            toasts.success("Seus dados foram atualizados.")
            dismiss()
        } else if let error = runner.error, !error.fieldMessages.isEmpty {
            toasts.error(APIError.validationMessage)
        }
    }
}
