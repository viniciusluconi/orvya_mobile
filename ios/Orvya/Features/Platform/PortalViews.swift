import OrvyaKit
import SwiftUI

// Portal do Cliente: o app inteiro da sessão PORTAL (Meus processos, Pagamentos, Novidades e Meu perfil), em abas.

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

    var systemImage: String {
        switch self {
        case .matters: "folder"
        case .payments: "creditcard"
        case .news: "megaphone"
        case .profile: "person.crop.circle"
        }
    }
}

/// Raiz do Portal do Cliente para sessões `PORTAL`, com a barra de abas do escritório (padrão do Astrea): Meus
/// processos, Pagamentos, Novidades e Meu perfil.
struct PortalRootView: View {
    @Environment(SessionStore.self) private var session
    @State private var tab: PortalTab = .matters
    @State private var header: Loader<PortalMe>?

    init() {}

    var body: some View {
        Group {
            if session.me?.feature("customerPortal") == false {
                PortalBlockedView(title: "Portal indisponível", message: "O plano atual do escritório não inclui o portal do cliente.")
            } else if case .some(.failed(let error)) = header?.state, let api = error as? APIError, api.code == "FEATURE_DISABLED" || api.code == "TENANT_BLOCKED" {
                PortalBlockedView(title: "Portal indisponível", message: api.userMessage)
            } else {
                if #available(iOS 18.0, *) {
                    TabView(selection: $tab) {
                        Tab(value: PortalTab.matters) { stack(.matters) } label: { label(.matters) }
                        Tab(value: PortalTab.payments) { stack(.payments) } label: { label(.payments) }
                        Tab(value: PortalTab.news) { stack(.news) } label: { label(.news) }
                        Tab(value: PortalTab.profile) { stack(.profile) } label: { label(.profile) }
                    }
                } else {
                    // iOS 17: as mesmas abas com `tabItem` e `tag` (a API `Tab` é do iOS 18).
                    TabView(selection: $tab) {
                        ForEach(PortalTab.allCases, id: \.self) { t in
                            stack(t).tabItem { label(t) }.tag(t)
                        }
                    }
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

    private func stack(_ t: PortalTab) -> some View {
        NavigationStack {
            screen(t)
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func label(_ t: PortalTab) -> some View {
        TabLabel(title: t.title, systemImage: t.systemImage)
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

/// Portal bloqueado (função fora do plano, escritório suspenso): só sair.
private struct PortalBlockedView: View {
    let title: String
    let message: String
    @Environment(SessionStore.self) private var session

    var body: some View {
        NavigationStack {
            StateMessageView(title: title, message: message, systemImage: "lock") {
                Button("Sair") { Task { await session.logout() } }
                    .buttonStyle(.orvyaSecondary)
                    .frame(maxWidth: 260)
                    .padding(.top, 6)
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
                Group {
                    if let office { Section { Text("Portal do Cliente · \(office)").font(.orvya(.subheadline)).foregroundStyle(.secondary) } }
                    if data.matters.isEmpty {
                        EmptyStateView(title: "Nenhum processo disponível", message: "Aparecem aqui quando o escritório vinculá-los ao seu cadastro.", systemImage: "briefcase")
                            .listRowBackground(Color.clear)
                    } else if matters.isEmpty {
                        // A pesquisa não achou nenhum processo: sem isso, a lista ficava em branco.
                        EmptyStateView(title: "Nenhum processo encontrado", message: "Tente outro nome, número ou juízo.", systemImage: "magnifyingglass")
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
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .listStyle(.insetGrouped)
            // A pesquisa do cabeçalho abre o teclado; rolar os resultados o fecha.
            .scrollDismissesKeyboard(.immediately)
            .accessibilityIdentifier("platform.lista")
            .refreshable { await loader?.load() }
            .orvyaSearch(text: $search, prompt: "Buscar processo")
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
                Text(matter.title).font(.orvya(.headline)).lineLimit(2)
                Spacer(minLength: 8)
                StatusBadge(text: PortalLabels.matterStatus(matter.status), tone: matter.isActive ? .success : .neutral)
            }
            Text(line).font(.orvya(.subheadline)).foregroundStyle(.secondary).lineLimit(2)
            Text(last).font(.orvya(.footnote)).foregroundStyle(.secondary)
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
                    Text(document.description).foregroundStyle(Color.orvyaInk).multilineTextAlignment(.leading)
                    Text(BR.date(document.createdAt, timeZone: .saoPaulo)).font(.orvya(.caption)).foregroundStyle(.secondary)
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
                Group {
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
                                Text(h.title).font(.orvya(.headline))
                                Text(BR.dateTime(h.startAt, timeZone: session.me?.timeZone ?? .saoPaulo)).font(.orvya(.subheadline)).foregroundStyle(.secondary)
                                if !h.place.isEmpty { Text(h.place).font(.orvya(.footnote)).foregroundStyle(.secondary) }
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
                .orvyaRowDividers()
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
            Text(BR.dateTime(movement.occurredAt, timeZone: .saoPaulo)).font(.orvya(.caption)).foregroundStyle(.secondary)
            if let explanation = movement.explanation {
                Text(explanation.text)
                Text("Explicação do escritório").font(.orvya(.caption)).foregroundStyle(.secondary)
                if let html = movement.contentHtml {
                    DisclosureGroup("Ver o texto do andamento", isExpanded: $showText) {
                        Text(PlatformHTML.plainText(html)).font(.orvya(.subheadline)).textSelection(.enabled)
                    }
                    .font(.orvya(.subheadline))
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
                    Group {
                        Button { selected = inv } label: { PortalInvoiceRow(invoice: inv) }
                            .foregroundStyle(Color.orvyaInk)
                            .disabled(inv.isPaid)
                            .accessibilityIdentifier("portal.fatura.\(inv.id)")
                            .accessibilityHint(inv.isPaid ? "" : "Ver opções de pagamento")
                    }
                    .orvyaRowDividers()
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
                Text("Fatura nº \(invoice.number.map(String.init) ?? "—")").font(.orvya(.headline))
                Text("Emissão \(BR.date(invoice.issueDate)) · Vencimento \(BR.date(invoice.dueDate))").font(.orvya(.footnote)).foregroundStyle(.secondary)
                if !invoice.isPaid { Text("Ver opções de pagamento").font(.orvya(.footnote)).foregroundStyle(Color.brandPrimary) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text(BR.money(invoice.netValue)).font(.orvya(.body).monospacedDigit())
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
                Group {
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
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Fatura nº \(invoice.number.map(String.init) ?? "—")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() } }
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
                    Group {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(n.title).font(.orvya(.headline))
                            if let d = n.localDate { Text(BR.date(d)).font(.orvya(.caption)).foregroundStyle(.secondary) }
                            if let body = n.body { Text(body) }
                            if let raw = n.link, let url = URL(string: raw) {
                                Button("Saiba mais") { openURL(url) }.buttonStyle(.borderless)
                            }
                        }
                    }
                    .orvyaRowDividers()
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
                Group {
                    Section {
                        HStack(spacing: 12) {
                            AvatarView(name: p.name, size: 44)
                            VStack(alignment: .leading) {
                                Text(p.name).font(.orvya(.headline))
                                Text("Acesso com \(session.me?.user.email ?? "")").font(.orvya(.subheadline)).foregroundStyle(.secondary)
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
                                Text("\(a.district) · \(a.city)/\(a.state) · \(a.zipCode)").font(.orvya(.footnote)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section {
                        Button { editing = true } label: { Label("Editar meus dados", systemImage: OrvyaIcon.edit) }
                            .accessibilityIdentifier("portal.editarPerfil")
                        NavigationLink { AccountDeletionView() } label: {
                            Label("Excluir minha conta", systemImage: "person.crop.circle.badge.xmark").foregroundStyle(Color.statusDanger)
                        }
                        .accessibilityIdentifier("portal.deleteAccount")
                        Button(role: .destructive) { confirmLogout = true } label: { DestructiveLabel("Sair", systemImage: "rectangle.portrait.and.arrow.right") }
                            .accessibilityIdentifier("portal.sair")
                    }
                }
                .orvyaRowDividers()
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
    @State var confirmDiscard = false

    private var dirty: Bool { phones != profile.phones || emails != profile.emails || addresses != profile.addresses }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { BannerView(text: error.userMessage, tone: .danger, systemImage: "exclamationmark.triangle") }
                    }
                    Section("Telefones") {
                        ForEach(phones.indices, id: \.self) { i in
                            VStack(alignment: .leading) {
                                Picker("Tipo", selection: phone(i, \.type)) {
                                    ForEach(PortalLabels.phoneTypes, id: \.code) { Text($0.label).tag($0.code) }
                                }
                                TextField("Número", text: phone(i, \.number))
                                    .keyboardType(.phonePad)
                                    .textContentType(.telephoneNumber)
                                    .accessibilityIdentifier("portal.telefone.\(i)")
                                FieldErrorText(message: runner.message(for: "phones.\(i).number"))
                            }
                        }
                        .onDelete { phones.remove(atOffsets: $0) }
                        if phones.count < PortalProfileUpdate.maxPhones {
                            // Campos cinza de adicionar (telefone, e-mail e endereço), sem o texto azul de link.
                            Button { phones.append(PortalPhone()) } label: { Label("Adicionar telefone", systemImage: "plus") }
                                .orvyaAddField()
                                .accessibilityIdentifier("portal.adicionarTelefone")
                        }
                    }
                    Section("E-mails") {
                        ForEach(emails.indices, id: \.self) { i in
                            VStack(alignment: .leading) {
                                Picker("Tipo", selection: email(i, \.type)) {
                                    ForEach(PortalLabels.emailTypes, id: \.code) { Text($0.label).tag($0.code) }
                                }
                                TextField("E-mail", text: email(i, \.address))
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
                                .orvyaAddField()
                        }
                    }
                    ForEach(addresses.indices, id: \.self) { i in
                        Section {
                            Picker("Tipo", selection: address(i, \.type)) {
                                ForEach(PortalLabels.emailTypes, id: \.code) { Text($0.label).tag($0.code) }
                            }
                            field("CEP", address(i, \.zipCode), "addresses.\(i).zipCode", keyboard: .numberPad, content: .postalCode)
                            field("Rua", address(i, \.street), "addresses.\(i).street", content: .streetAddressLine1)
                            field("Número", address(i, \.number), "addresses.\(i).number")
                            field("Bairro", address(i, \.district), "addresses.\(i).district", content: .sublocality)
                            TextField("Complemento", text: Binding(get: { i < addresses.count ? (addresses[i].complement ?? "") : "" },
                                                                   set: { v in if i < addresses.count { addresses[i].complement = v } }))
                                .textContentType(.streetAddressLine2)
                            field("Cidade", address(i, \.city), "addresses.\(i).city", content: .addressCity)
                            Picker("Estado", selection: address(i, \.state)) {
                                Text("Selecione").tag("")
                                ForEach(PortalLabels.ufs, id: \.self) { Text($0).tag($0) }
                            }
                            FieldErrorText(message: runner.message(for: "addresses.\(i).state"))
                            field("País", address(i, \.country), "addresses.\(i).country", content: .countryName)
                            Button("Remover endereço", role: .destructive) { if i < addresses.count { addresses.remove(at: i) } }
                        } header: {
                            Text(i == 0 ? "Endereços" : "Endereço \(i + 1)")
                        }
                    }
                    if addresses.count < PortalProfileUpdate.maxAddresses {
                        Section {
                            Button { addresses.append(PortalAddress()) } label: { Label("Adicionar endereço", systemImage: "plus") }
                                .orvyaAddField()
                        } header: {
                            if addresses.isEmpty { Text("Endereços") }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .navigationTitle("Meus dados")
            .navigationBarTitleDisplayMode(.inline)
            .orvyaBottomAction("Salvar", isLoading: runner.isRunning, identifier: "platform.salvar") {
                Task { await save() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                        .disabled(runner.isRunning)
                }.orvyaHeaderTint() }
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

    // Ligações por posição com conferência: ao remover uma linha (deslizar ou "Remover endereço"), o `ForEach` por
    // índices ainda lê a linha que saiu, e `$lista[i]` direto passaria do fim da lista e derrubaria o app.
    private func phone(_ i: Int, _ key: WritableKeyPath<PortalPhone, String>) -> Binding<String> {
        Binding(get: { i < phones.count ? phones[i][keyPath: key] : "" },
                set: { v in if i < phones.count { phones[i][keyPath: key] = v } })
    }

    private func email(_ i: Int, _ key: WritableKeyPath<PortalEmail, String>) -> Binding<String> {
        Binding(get: { i < emails.count ? emails[i][keyPath: key] : "" },
                set: { v in if i < emails.count { emails[i][keyPath: key] = v } })
    }

    private func address(_ i: Int, _ key: WritableKeyPath<PortalAddress, String>) -> Binding<String> {
        Binding(get: { i < addresses.count ? addresses[i][keyPath: key] : "" },
                set: { v in if i < addresses.count { addresses[i][keyPath: key] = v } })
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
