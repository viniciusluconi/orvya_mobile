import OrvyaKit
import SwiftUI

/// Detalhe do contato (`/app/contacts/:id/:tab`): cadastro, documentos, atendimentos, processos, despesas,
/// honorários e notificações, com "Adicionar ao contato", editar e excluir.
struct ContactDetailView: View {
    let id: String

    /// `initialTab`: a aba aberta na chegada (o "Notificações" da lista abre direto nela).
    init(id: String, initialTab: Tab = .data) {
        self.id = id
        _tab = State(initialValue: initialTab)
    }

    enum Tab: String, CaseIterable, Identifiable {
        case data, documents, consultations, matters, expenses, honoraries, notifications
        var id: String { rawValue }

        var label: String {
            switch self {
            case .data: "Cadastro"
            case .documents: "Documentos"
            case .consultations: "Atendimentos"
            case .matters: "Processos"
            case .expenses: "Despesas"
            case .honoraries: "Honorários"
            case .notifications: "Notificações"
            }
        }
    }

    private enum AddSheet: String, Identifiable {
        case matter, consultation, document
        var id: String { rawValue }
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var contact: LoadState<Contact> = .idle
    @State private var summary: ContactSummary?
    @State private var tab: Tab
    @State private var reloadKey = 0
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var addSheet: AddSheet?
    @State private var previewer = FilePreviewer()
    @State private var appeared = false

    private var service: ContactsService { ContactsService(client: session.client) }
    private var readOnly: Bool { session.contactsReadOnly }

    var body: some View {
        Group {
            switch contact {
            case .idle, .loading:
                LoadingStateView()
            case let .failed(error):
                ErrorStateView(error: error) { await load() }
            case let .loaded(c):
                content(c)
            }
        }
        .navigationTitle(contact.value?.name ?? "Contato")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let c = contact.value { toolbar(c) }
        }
        .task { await load() }
        .onAppear {
            // Volta de um processo, atendimento ou documento: relê o resumo e a aba aberta.
            if appeared, contact.value != nil {
                reloadKey += 1
                Task { await loadSummary() }
            }
            appeared = true
        }
        .sheet(isPresented: $showEdit) {
            ContactFormView(contactId: id) { _ in Task { await load() } }
        }
        .sheet(item: $addSheet) { sheet in
            if let c = contact.value { addSheetView(sheet, c) }
        }
        .confirmDelete("Excluir contato", message: contact.value.map { "Confirma a exclusão do contato \($0.name)?" }, isPresented: $confirmDelete) {
            Task { await delete() }
        }
    }

    // MARK: Conteúdo

    private func content(_ c: Contact) -> some View {
        List {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(c.name).font(.orvya(.title3, weight: .semibold))
                            StatusBadge(text: c.profileLabel, tone: c.isClient ? .info : .neutral)
                        }
                        Text(c.kindLabel).font(.orvya(.subheadline)).foregroundStyle(.secondary)
                        if let created = c.createdAt {
                            Text("Criado em \(BR.date(created, timeZone: session.me?.timeZone ?? .saoPaulo))\(c.createdByName.map { " por \($0)" } ?? "")")
                                .font(.orvya(.footnote))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("contacts.detail.header")
                }
                Section {
                    tabsBar
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                switch tab {
                case .data:
                    ContactDataSections(contact: c)
                case .documents:
                    ContactDocumentsTab(contactId: id, reloadKey: reloadKey, readOnly: readOnly, previewer: previewer) { addSheet = .document }
                case .consultations:
                    ContactConsultationsTab(contactId: id, reloadKey: reloadKey, readOnly: readOnly) { addSheet = .consultation }
                case .matters:
                    ContactMattersTab(contactId: id, reloadKey: reloadKey, readOnly: readOnly) { addSheet = .matter }
                case .expenses:
                    ContactExpensesTab(contactId: id, reloadKey: reloadKey, summary: summary?.expenses)
                case .honoraries:
                    ContactHonorariesTab(contactId: id, reloadKey: reloadKey, summary: summary?.honoraries)
                case .notifications:
                    ContactNotificationsTab(contact: c, reloadKey: reloadKey, readOnly: readOnly) { Task { await loadSummary() } }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .refreshable { await refresh() }
        .filePreview(previewer)
        .accessibilityIdentifier("contacts.detail")
    }

    private var visibleTabs: [Tab] {
        Tab.allCases.filter { t in
            switch t {
            case .expenses, .honoraries: session.contactsCanSeeMoney && summary?.counts.expenses != nil
            default: true
            }
        }
    }

    private func count(_ t: Tab) -> Int? {
        guard let s = summary?.counts else { return nil }
        let n: Int? = switch t {
        case .data: nil
        case .documents: s.documents
        case .consultations: s.consultations
        case .matters: s.matters
        case .expenses: s.expenses
        case .honoraries: s.honoraries
        case .notifications: s.notifications
        }
        return (n ?? 0) > 0 ? n : nil
    }

    private var tabsBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(visibleTabs) { t in
                    Button {
                        tab = t
                    } label: {
                        HStack(spacing: 4) {
                            Text(t.label)
                            if let n = count(t) { Text("\(n)").foregroundStyle(tab == t ? Color.white.opacity(0.85) : Color.graphite) }
                        }
                        .font(.orvya(.subheadline, weight: tab == t ? .semibold : .regular))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .foregroundStyle(tab == t ? Color.white : Color.orvyaInk)
                        .background(tab == t ? Color.buttonPrimary : Color.orvyaSoft, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == t ? .isSelected : [])
                    .accessibilityIdentifier("contacts.tab.\(t.rawValue)")
                }
            }
            .padding(.horizontal, OrvyaLayout.margin)
        }
        .scrollIndicators(.hidden)
    }

    @ToolbarContentBuilder
    private func toolbar(_ c: Contact) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) { Group {
            if CaptainStore.shared.status?.canChat == true {
                // O emblema roxo do Captain, só o ícone (pedido do dono do produto em 11/12/2026).
                Button { router.push(.captain(CaptainDraft.contact(id: c.id, name: c.name))) } label: {
                    Label { Text("Perguntar ao Captain") } icon: { CaptainEmblemMark(size: 22) }
                }
                .accessibilityIdentifier("captain.contato.perguntar")
            }
            if !readOnly {
                Menu {
                    Button { addSheet = .matter } label: { Label("Processo", systemImage: "briefcase") }
                    Button { addSheet = .consultation } label: { Label("Atendimento", systemImage: "bubble.left.and.text.bubble.right") }
                    Button { addSheet = .document } label: { Label("Documento", systemImage: "doc.badge.plus") }
                } label: {
                    Label("Adicionar ao contato", systemImage: "plus")
                }
                .accessibilityIdentifier("contacts.detail.adicionar")
            }
            if !readOnly, c.canEdit == true || c.canDelete == true {
                Menu {
                    if c.canEdit == true {
                        Button { showEdit = true } label: { Label("Editar contato", systemImage: OrvyaIcon.edit) }
                            .accessibilityIdentifier("contacts.detail.editar")
                    }
                    if c.canDelete == true {
                        Button(role: .destructive) { confirmDelete = true } label: { DestructiveLabel("Excluir contato", systemImage: OrvyaIcon.delete) }
                            .accessibilityIdentifier("contacts.detail.excluir")
                    }
                } label: {
                    Label("Mais ações", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("contacts.detail.mais")
            }
        }.orvyaHeaderTint() }
    }

    @ViewBuilder
    private func addSheetView(_ sheet: AddSheet, _ c: Contact) -> some View {
        switch sheet {
        case .matter:
            ContactsMatterSheet(clients: [.init(id: c.id, name: c.name)]) { matterId in
                reloadKey += 1
                Task { await loadSummary() }
                router.push(.matter(id: matterId))
            }
        case .consultation:
            ConsultationFormSheet(clients: [SuggestOption(id: c.id, label: c.name)]) { _ in
                reloadKey += 1
                Task { await loadSummary() }
            }
        case .document:
            DocumentFormSheet(mode: .upload, context: DocumentsContext(person: SuggestOption(id: c.id, label: c.name))) {
                reloadKey += 1
                Task { await loadSummary() }
            }
        }
    }

    // MARK: Dados

    private func load() async {
        if contact.value == nil { contact = .loading }
        do {
            contact = .loaded(try await service.get(id))
            await loadSummary()
        } catch APIError.cancelled {
        } catch {
            if contact.value == nil || (error as? APIError)?.isNotFound == true { contact = .failed(error) } else { toasts.error(error) }
        }
    }

    private func refresh() async {
        await load()
        reloadKey += 1
    }

    private func loadSummary() async {
        if let s = try? await service.summary(id) { summary = s }
    }

    private func delete() async {
        do {
            try await service.delete(id)
            toasts.success("O contato foi excluído.")
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Carregamento das abas

/// Seções carregadas sob demanda (uma por aba), com carregando, erro e nova tentativa.
private struct ContactsAsyncRows<T: Sendable, Rows: View>: View {
    let reloadKey: Int
    let load: @MainActor () async throws -> T
    @ViewBuilder let rows: (T) -> Rows

    @State private var state: LoadState<T> = .idle
    /// Chave da última carga pedida. Na lista, o `.task` do grupo é repassado às linhas (carregando, erro e cada
    /// resultado): só a primeira de cada chave carrega. Assim nenhuma linha relê a aba ao aparecer na rolagem, e o erro
    /// espera o "Tentar novamente" em vez de recarregar sozinho em ciclo.
    @State private var requestedKey: Int?

    var body: some View {
        Group {
            switch state {
            case .idle, .loading:
                HStack { Spacer(); ProgressView(); Spacer() }
                    .padding(.vertical, 12)
                    .listRowBackground(Color.clear)
            case let .failed(error):
                ErrorStateView(error: error) { await run() }
                    .listRowBackground(Color.clear)
            case let .loaded(value):
                rows(value)
            }
        }
        .task(id: reloadKey) {
            guard requestedKey != reloadKey else { return }
            let key = reloadKey
            requestedKey = key
            await run(key: key)
        }
    }

    /// `key`: a chave da carga pedida pelo `.task` (o "Tentar novamente" não passa chave).
    private func run(key: Int? = nil) async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await load())
        } catch APIError.cancelled {
            releaseKey(key)
        } catch is CancellationError {
            releaseKey(key)
        } catch {
            state = .failed(error)
        }
    }

    /// A linha que carregava saiu da tela no meio: a próxima que aparecer carrega de novo (se a chave ainda for esta).
    private func releaseKey(_ key: Int?) {
        if let key, requestedKey == key { requestedKey = nil }
    }
}

/// "Adicionar documento", "Adicionar atendimento"... das abas: o campo cinza de adicionar, sem o texto azul de link.
private struct ContactsAddRow: View {
    let label: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Label(label, systemImage: "plus") }
            .orvyaAddField()
            .accessibilityIdentifier(identifier)
    }
}

private struct ContactsKpi: View {
    let label: String
    let value: String
    var tone: StatusTone = .neutral

    var body: some View {
        LabeledContent(label) {
            Text(value).monospacedDigit().foregroundStyle(tone == .neutral ? Color.orvyaInk : tone.color)
        }
    }
}

// MARK: - Cadastro

private struct ContactDataSections: View {
    let contact: Contact
    @Environment(\.openURL) private var openURL

    private struct InfoItem: Identifiable {
        let label: String
        let value: String?
        var id: String { label }
        init(_ label: String, _ value: String?) {
            self.label = label
            self.value = value
        }
    }

    private func join(_ parts: String?...) -> String? {
        let v = parts.compactMap { $0?.nilIfBlank }.joined(separator: " · ")
        return v.isEmpty ? nil : v
    }

    private func dateText(_ iso: String?) -> String? { iso.flatMap { LocalDate(iso: $0) }.map { BR.date($0) } }

    private func row(_ label: String, _ value: String?) -> some View {
        LabeledContent(label) {
            Text(value?.nilIfBlank ?? "—").multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }

    var body: some View {
        let c = contact
        let d = c.documents
        Section("Identificação") {
            if c.isPerson {
                row("Apelido", c.nickname)
                row(d.cnpj?.isEmpty == false && (d.cpf ?? "").isEmpty ? "CNPJ" : "CPF", d.mainDocumentLabel)
                row("RG", join(d.rg?.number, d.rg?.issuer, dateText(d.rg?.issuedAt).map { "emissão \($0)" }))
                row("Nascimento", c.birthDate.map { BR.date($0) })
                row("Tratamento", ContactLabels.label(ContactLabels.treatments, c.treatment))
                row("Estado civil", ContactLabels.label(ContactLabels.maritalStatuses, c.maritalStatus))
            } else {
                row("Nome fantasia", c.nickname)
                row("CNPJ", d.mainDocumentLabel)
                row("Inscrição estadual", d.stateRegistration)
                row("Atividade econômica", c.economicActivity)
                row("Código", c.code)
                row("Origem", c.origin)
                row("Simples Nacional", c.simplesNacional ? "Sim" : "Não")
            }
        }
        Section("Contato") {
            if !c.isPerson {
                row("Pessoa de contato", c.contactPerson)
                row("Cargo", c.contactRole)
            }
            if c.phones.isEmpty { row("Telefone", nil) }
            ForEach(c.phones.indices, id: \.self) { i in
                let p = c.phones[i]
                let digits = p.number.filter(\.isNumber)
                Button {
                    if let url = URL(string: "tel:\(digits)") { openURL(url) }
                } label: {
                    LabeledContent("Telefone") {
                        Text(p.label + (p.carrier.map { " (\($0))" } ?? "")).multilineTextAlignment(.trailing)
                    }
                }
                .foregroundStyle(Color.orvyaInk)
                .accessibilityHint("Ligar")
            }
            if c.emails.isEmpty { row("E-mail", nil) }
            ForEach(c.emails.indices, id: \.self) { i in
                let e = c.emails[i]
                Button {
                    if let url = URL(string: "mailto:\(e.address)") { openURL(url) }
                } label: {
                    LabeledContent("E-mail") {
                        VStack(alignment: .trailing) {
                            Text(e.address).foregroundStyle(Color.brandPrimary)
                            if let t = ContactLabels.label(ContactLabels.emailTypes, e.type) { Text(t).font(.orvya(.caption)).foregroundStyle(.secondary) }
                        }
                    }
                }
                .foregroundStyle(Color.orvyaInk)
            }
            if c.websites.isEmpty { row("Site", nil) }
            ForEach(c.websites.indices, id: \.self) { i in
                let w = c.websites[i]
                Button {
                    if let url = w.openableURL { openURL(url) }
                } label: {
                    LabeledContent("Site") { Text(w.url).foregroundStyle(Color.brandPrimary) }
                }
                .foregroundStyle(Color.orvyaInk)
            }
            if c.addresses.isEmpty { row("Endereço", nil) }
            ForEach(c.addresses.indices, id: \.self) { i in
                let a = c.addresses[i]
                Button {
                    var comps = URLComponents(string: "https://maps.apple.com/")
                    comps?.queryItems = [URLQueryItem(name: "q", value: a.label.replacingOccurrences(of: " · ", with: ", "))]
                    if let url = comps?.url { openURL(url) }
                } label: {
                    LabeledContent("Endereço") { Text(a.label).multilineTextAlignment(.trailing) }
                }
                .foregroundStyle(Color.orvyaInk)
                .accessibilityHint("Abrir no Mapas")
            }
        }
        if c.isPerson {
            let complementary = [
                InfoItem("Nome do pai", c.fatherName), InfoItem("Nome da mãe", c.motherName), InfoItem("Nacionalidade", c.nationality),
                InfoItem("Naturalidade", join(c.birthplaceCity, c.birthplaceCountry)), InfoItem("Origem", c.origin), InfoItem("Empresa", c.company),
                InfoItem("Profissão", c.profession), InfoItem("Atividade econômica", c.economicActivity), InfoItem("Código", c.code),
                InfoItem("Falecido", c.isDeceased ? "Sim" + (c.deathDate.map { " — óbito em \(BR.date($0))" } ?? "") : nil),
            ].filter { $0.value?.nilIfBlank != nil }
            if !complementary.isEmpty {
                Section("Dados complementares") {
                    ForEach(complementary) { item in row(item.label, item.value) }
                }
            }
            let docs = [
                InfoItem("CTPS", join(d.ctps?.number, d.ctps?.series.map { "série \($0)" }, d.ctps?.uf, dateText(d.ctps?.issuedAt).map { "emissão \($0)" })),
                InfoItem("Título de eleitor", join(d.voter?.number, d.voter?.zone.map { "zona \($0)" }, d.voter?.section.map { "seção \($0)" })),
                InfoItem("PIS", d.pis),
                InfoItem("CNH", join(d.cnh?.number, d.cnh?.category.map { "categoria \($0)" }, dateText(d.cnh?.expiresAt).map { "vence em \($0)" })),
                InfoItem("Certidão reservista", join(d.reservist?.number, d.reservist?.kind, d.reservist?.category)),
                InfoItem("Passaporte", join(d.passport?.number, d.passport?.type, d.passport?.issuer, d.passport?.authority,
                                            dateText(d.passport?.expiresAt).map { "vence em \($0)" })),
            ].filter { $0.value?.nilIfBlank != nil }
            if !docs.isEmpty {
                Section("Outros documentos") {
                    ForEach(docs) { item in row(item.label, item.value) }
                }
            }
        }
        if let b = c.bankAccount, !b.isEmpty {
            Section("Conta bancária") {
                if let t = b.typeLabel { row("Tipo", t) }
                if let v = b.bank?.nilIfBlank { row("Banco", v) }
                if let v = b.agency?.nilIfBlank { row("Agência", v) }
                if let v = b.account?.nilIfBlank { row("Conta", v) }
                if let v = b.pix?.nilIfBlank { row("Chave PIX", v) }
            }
        }
        if let comments = c.comments?.nilIfBlank {
            Section("Comentários") {
                Text(comments).textSelection(.enabled)
            }
        }
        if c.aiOptOut == true {
            Section {
                Label("O cliente pediu para não usar IA nos dados dele.", systemImage: "sparkles")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Documentos

private struct ContactDocumentsTab: View {
    let contactId: String
    let reloadKey: Int
    let readOnly: Bool
    let previewer: FilePreviewer
    let onAdd: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            if !readOnly { ContactsAddRow(label: "Adicionar documento", identifier: "contacts.documents.add", action: onAdd) }
            ContactsAsyncRows(reloadKey: reloadKey, load: { try await ContactsService(client: session.client).relatedDocuments(contactId) }) { rows in
                if rows.isEmpty {
                    Text("Nenhum documento encontrado").foregroundStyle(.secondary)
                }
                ForEach(rows) { r in
                    RouteLink(AppRoute.document(id: r.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.description).font(.orvya(.body, weight: .semibold)).lineLimit(2)
                            Text([r.fileName ?? r.url, r.typeLabel].compactMap { $0 }.joined(separator: " · "))
                                .font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1)
                            Text([r.responsibleName, r.createdAt.map { BR.date($0, timeZone: session.me?.timeZone ?? .saoPaulo) }].compactMap { $0 }.joined(separator: " · "))
                                .font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button { Task { await open(r) } } label: { Label(r.url != nil ? "Abrir link" : "Abrir", systemImage: r.url != nil ? "safari" : "eye") }
                            .tint(Color.brandPrimary)
                    }
                    .contextMenu {
                        Button { Task { await open(r) } } label: { Label(r.url != nil ? "Abrir link" : "Abrir documento", systemImage: "arrow.up.forward.app") }
                    }
                }
            }
        }
    }

    private func open(_ r: ContactDocumentRow) async {
        if let raw = r.url {
            if let url = URL(string: raw.contains("://") ? raw : "https://\(raw)") { openURL(url) }
            return
        }
        let svc = DocumentsService(client: session.client)
        await previewer.open({
            if r.kind == "STANDARD" && r.fileName == nil { return try await svc.export(r.id, format: "pdf", fallbackName: r.description) }
            return try await svc.download(r.id, fallbackName: r.fileName ?? "arquivo")
        }, toasts: toasts)
    }
}

// MARK: - Atendimentos e processos

private struct ContactConsultationsTab: View {
    let contactId: String
    let reloadKey: Int
    let readOnly: Bool
    let onAdd: () -> Void
    @Environment(SessionStore.self) private var session

    var body: some View {
        Section {
            if !readOnly { ContactsAddRow(label: "Adicionar atendimento", identifier: "contacts.consultations.add", action: onAdd) }
            ContactsAsyncRows(reloadKey: reloadKey, load: { try await ContactsService(client: session.client).relatedConsultations(contactId) }) { rows in
                if rows.isEmpty { Text("Nenhum atendimento encontrado").foregroundStyle(.secondary) }
                ForEach(rows) { r in
                    RouteLink(AppRoute.consultation(id: r.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(r.subject).font(.orvya(.body, weight: .semibold)).lineLimit(2)
                                Spacer()
                                StatusBadge(text: r.status == "ACTIVE" ? "Ativo" : "Encerrado", tone: r.status == "ACTIVE" ? .success : .neutral)
                            }
                            Text(["Último registro: \(BR.date(r.lastNoteAt ?? r.createdAt, timeZone: session.me?.timeZone ?? .saoPaulo))", r.responsibleName]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.orvya(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

private struct ContactMattersTab: View {
    let contactId: String
    let reloadKey: Int
    let readOnly: Bool
    let onAdd: () -> Void
    @Environment(SessionStore.self) private var session

    var body: some View {
        Section {
            if !readOnly { ContactsAddRow(label: "Adicionar processo", identifier: "contacts.matters.add", action: onAdd) }
            ContactsAsyncRows(reloadKey: reloadKey, load: { try await ContactsService(client: session.client).relatedMatters(contactId) }) { rows in
                if rows.isEmpty { Text("Nenhum processo encontrado").foregroundStyle(.secondary) }
                ForEach(rows) { r in
                    RouteLink(AppRoute.matter(id: r.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .top) {
                                Text(r.title).font(.orvya(.body, weight: .semibold)).lineLimit(2)
                                Spacer()
                                StatusBadge(text: r.statusLabel, tone: r.status == "ACTIVE" ? .success : .neutral)
                            }
                            if let cnj = r.cnjNumber { Text(BR.cnj(cnj)).font(.orvya(.caption)).monospacedDigit().foregroundStyle(.secondary) }
                            Text([r.typeLabel, r.isClient ? "Cliente" : "Envolvido", r.responsibleName].compactMap { $0 }.joined(separator: " · "))
                                .font(.orvya(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Despesas e honorários (plano billing + honoraries.access)

private struct ContactExpensesTab: View {
    let contactId: String
    let reloadKey: Int
    let summary: ContactSummary.Expenses?
    @Environment(SessionStore.self) private var session
    @State private var advances = true

    var body: some View {
        Section("Resumo") {
            ContactsKpi(label: "Total adiantado", value: BR.money(summary?.advanced))
            ContactsKpi(label: "Total utilizado", value: BR.money(summary?.used))
            let negative = (Decimal(string: summary?.balance ?? "0") ?? 0) < 0
            ContactsKpi(label: "Saldo", value: BR.money(summary?.balance), tone: negative ? .danger : .success)
        }
        Section {
            Picker("Lançamentos", selection: $advances) {
                Text("Adiantamentos").tag(true)
                Text("Despesas").tag(false)
            }
            .pickerStyle(.segmented)
            ContactsAsyncRows(reloadKey: reloadKey, load: { try await ContactsService(client: session.client).relatedExpenses(contactId) }) { all in
                let rows = all.filter { $0.isAdvance == advances }
                if rows.isEmpty {
                    Text(advances ? "Nenhum adiantamento encontrado" : "Nenhuma despesa encontrada").foregroundStyle(.secondary)
                }
                ForEach(rows) { r in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top) {
                            Text(r.description).font(.orvya(.body, weight: .semibold)).lineLimit(2)
                            Spacer()
                            Text(BR.money(r.value)).monospacedDigit()
                        }
                        Text([BR.date(r.date), r.matterTitle, r.billNumber.map { "Fatura \($0)" }].compactMap { $0?.nilIfBlank }.joined(separator: " · "))
                            .font(.orvya(.caption)).foregroundStyle(.secondary)
                        Text("Saldo do cliente: \(BR.money(r.clientBalance))")
                            .font(.orvya(.caption))
                            .foregroundStyle((Decimal(string: r.clientBalance) ?? 0) < 0 ? Color.statusDanger : Color.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text(advances ? "Adiantamentos" : "Despesas")
        }
    }
}

private struct ContactHonorariesTab: View {
    let contactId: String
    let reloadKey: Int
    let summary: ContactSummary.Honoraries?
    @Environment(SessionStore.self) private var session

    private func tone(_ status: String) -> StatusTone {
        switch status {
        case "TO_BILL", "TO_REIMBURSE": .warning
        case "BILLED": .info
        case "RECEIVED", "REIMBURSED": .success
        default: .neutral
        }
    }

    var body: some View {
        Section("Resumo") {
            ContactsKpi(label: "Total lançado (bruto)", value: BR.money(summary?.gross))
            ContactsKpi(label: "Total faturado-recebido (líquido)", value: BR.money(summary?.billedReceived), tone: .success)
            ContactsKpi(label: "Total a faturar (líquido)", value: BR.money(summary?.toBill))
        }
        Section("Honorários") {
            ContactsAsyncRows(reloadKey: reloadKey, load: { try await ContactsService(client: session.client).relatedHonoraries(contactId) }) { rows in
                if rows.isEmpty { Text("Nenhum honorário encontrado").foregroundStyle(.secondary) }
                ForEach(rows) { r in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top) {
                            Text(r.description).font(.orvya(.body, weight: .semibold)).lineLimit(2)
                            Spacer()
                            StatusBadge(text: ContactLabels.billingStatuses[r.status] ?? r.status, tone: tone(r.status))
                        }
                        Text([r.dueDate.map { "Vencimento \(BR.date($0))" }, r.matterTitle, r.responsibleName].compactMap { $0 }.joined(separator: " · "))
                            .font(.orvya(.caption)).foregroundStyle(.secondary)
                        HStack {
                            Text("Valor: \(r.value.map { BR.money($0) } ?? "—")")
                            Spacer()
                            Text("Recebido: \(r.receivedValue.map { BR.money($0) } ?? "—")")
                        }
                        .font(.orvya(.caption))
                        .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: - Notificações por e-mail

private struct ContactNotificationsTab: View {
    let contact: Contact
    let reloadKey: Int
    let readOnly: Bool
    let onChange: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var localKey = 0
    @State private var showAdd = false
    @State private var removing: ContactNotification?

    var body: some View {
        Section {
            if !readOnly {
                ContactsAddRow(label: "Adicionar notificação", identifier: "contacts.notifications.add") { showAdd = true }
                    .sheet(isPresented: $showAdd) {
                        ContactNotificationSheet(contact: contact) {
                            localKey += 1
                            onChange()
                        }
                    }
            }
            ContactsAsyncRows(reloadKey: reloadKey &+ localKey, load: { try await ContactsService(client: session.client).notifications(contact.id) }) { rows in
                if rows.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Nenhuma notificação cadastrada").foregroundStyle(.secondary)
                        Text("Envie ao cliente, por e-mail, as novidades dos processos.").font(.orvya(.caption)).foregroundStyle(.secondary)
                    }
                }
                ForEach(rows) { n in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.typeLabel).font(.orvya(.body, weight: .semibold))
                        Text(n.email).font(.orvya(.subheadline))
                        Text("Último envio: \(n.lastSentAt.map { BR.dateTime($0, timeZone: session.me?.timeZone ?? .saoPaulo) } ?? "—")")
                            .font(.orvya(.caption)).foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        if !readOnly {
                            // Sem o papel destrutivo: ele tira a linha da lista na hora, e a confirmação presa à
                            // linha não teria onde aparecer.
                            Button { removing = n } label: { Label("Remover", systemImage: OrvyaIcon.delete) }
                                .tint(Color.statusDanger)
                        }
                    }
                    .contextMenu {
                        if !readOnly {
                            Button(role: .destructive) { removing = n } label: { DestructiveLabel("Remover notificação", systemImage: OrvyaIcon.delete) }
                        }
                    }
                    .confirmationDialog("Remover notificação", isPresented: Binding(get: { removing?.id == n.id }, set: { if !$0 { removing = nil } }),
                                        titleVisibility: .visible) {
                        Button("Remover", role: .destructive) { Task { await remove(n) } }
                        Button("Cancelar", role: .cancel) {}
                    } message: {
                        Text("Deixar de enviar \"\(n.typeLabel)\" para \(n.email)?")
                    }
                }
            }
        } footer: {
            Text("Andamentos dos processos, audiências agendadas e faturas emitidas são enviados por e-mail.")
        }
    }

    private func remove(_ n: ContactNotification) async {
        removing = nil
        do {
            try await ContactsService(client: session.client).removeNotification(contact.id, notificationId: n.id)
            toasts.success("Notificação removida.")
            localKey += 1
            onChange()
        } catch {
            toasts.error(error)
        }
    }
}

private struct ContactNotificationSheet: View {
    let contact: Contact
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var type = "MOVEMENTS"
    @State private var email = ""
    @State private var runner = ActionRunner()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Picker("Tipo", selection: $type) {
                        ForEach(ContactsOption.list(ContactLabels.notificationTypes)) { Text($0.label).tag($0.value) }
                    }
                    FieldErrorText(message: runner.message(for: "type"))
                    if contact.emails.count > 1 {
                        Picker("E-mail", selection: $email) {
                            ForEach(contact.emails.map(\.address), id: \.self) { Text($0).tag($0) }
                        }
                    } else {
                        TextField("E-mail", text: $email, prompt: Text("email@exemplo.com.br"))
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .submitLabel(.done)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("contacts.notifications.email")
                    }
                    FieldErrorText(message: runner.message(for: "email"))
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Adicionar notificação")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            // Fixo embaixo, sempre à mão (sobe com o teclado).
            .orvyaBottomAction("Adicionar notificação", isEnabled: !email.trimmingCharacters(in: .whitespaces).isEmpty,
                               isLoading: runner.isRunning, identifier: "contacts.notifications.salvar") {
                Task { await save() }
            }
            .onAppear { if email.isEmpty { email = contact.emails.first?.address ?? "" } }
        }
        // Grande também: com o teclado ou com letras maiores, a folha média cortaria o campo e o erro.
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        let svc = ContactsService(client: session.client)
        let id = contact.id
        let t = type
        let e = email
        if await runner.run({ _ in _ = try await svc.addNotification(id, type: t, email: e) }) {
            toasts.success("Notificação adicionada.")
            onSaved()
            dismiss()
        } else if let error = runner.error {
            toasts.error(error.fieldMessages.first?.value ?? error.userMessage)
        }
    }
}
