import OrvyaKit
import PhotosUI
import SwiftUI

/// Configurações do escritório (`/app/config/...`, só `admin.access`): Escritório, Equipe, Acesso, Tabelas, Feriados,
/// Segurança e os atalhos para Modelos de documento e Publicações, nas mesmas linhas do Menu lateral.
struct AdminHomeView: View {
    @Environment(SessionStore.self) private var session

    init() {}

    var body: some View {
        let me = session.me
        if me?.membership?.can(.adminAccess) != true {
            EmptyStateView(title: "Acesso restrito", message: "Somente administradores do escritório acessam esta área.", systemImage: "lock")
                .navigationTitle("Configurações")
                .navigationBarTitleDisplayMode(.inline)
        } else {
            // Mesmas linhas do Menu lateral: ícone cinza de 28 pt e o nome em peso médio, sem divisórias.
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if me?.isReadOnly == true {
                        BannerView(text: "O escritório está em modo somente leitura: as alterações ficam bloqueadas até a regularização.", tone: .warning, systemImage: "lock")
                            .padding(.vertical, 8)
                    }
                    NavigationLink { AdminOfficeView() } label: { MenuRowLabel(title: "Escritório", icon: .symbol("building.2")) }
                        .buttonStyle(RowPressStyle())
                        .accessibilityIdentifier("admin.office")
                    NavigationLink { AdminTeamsView() } label: { MenuRowLabel(title: "Equipe", icon: .symbol("person.3")) }
                        .buttonStyle(RowPressStyle())
                        .accessibilityIdentifier("admin.teams")
                    NavigationLink { AdminAccessView() } label: { MenuRowLabel(title: "Acesso", icon: .symbol("person.badge.key")) }
                        .buttonStyle(RowPressStyle())
                        .accessibilityIdentifier("admin.access")
                    NavigationLink { AdminTablesView() } label: { MenuRowLabel(title: "Tabelas", icon: .symbol("list.bullet.rectangle")) }
                        .buttonStyle(RowPressStyle())
                        .accessibilityIdentifier("admin.tables")
                    NavigationLink { AdminHolidaysView() } label: { MenuRowLabel(title: "Feriados", icon: .symbol("calendar.badge.exclamationmark")) }
                        .buttonStyle(RowPressStyle())
                        .accessibilityIdentifier("admin.holidays")
                    NavigationLink { AdminSecurityView() } label: { MenuRowLabel(title: "Segurança", icon: .symbol("lock.shield")) }
                        .buttonStyle(RowPressStyle())
                        .accessibilityIdentifier("admin.security")
                    MenuSectionTitle(title: "Outras configurações")
                    NavigationLink(value: AppRoute.module("documents")) { MenuRowLabel(title: "Modelos de documento", icon: .symbol("doc.richtext")) }
                        .buttonStyle(RowPressStyle())
                        .accessibilityIdentifier("admin.documents")
                    if me?.feature("publications") == true {
                        NavigationLink(value: AppRoute.module("publications")) { MenuRowLabel(title: "Publicações", icon: .symbol("newspaper")) }
                            .buttonStyle(RowPressStyle())
                            .accessibilityIdentifier("admin.publications")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.orvyaCanvas)
            .navigationTitle("Configurações")
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("account.lista")
        }
    }
}

// MARK: - Escritório

struct AdminOfficeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var state: LoadState<OfficeData> = .idle
    @State private var editing = false
    @State private var logoItem: PhotosPickerItem?
    @State private var logoVersion = 0
    @State private var confirmRemoveLogo = false
    @State private var runner = ActionRunner()
    @State private var danger: Danger?
    @State private var ai: OfficeAiSettings?

    enum Danger: String, Identifiable { case financial, account; var id: String { rawValue } }

    private var service: OfficeAdminService { OfficeAdminService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        AccountLoadView(state: state, retry: load) { o in
            List {
                Section {
                    InfoRow(label: "Nome", value: o.name)
                    InfoRow(label: "E-mail", value: o.email)
                    InfoRow(label: "Telefone", value: o.phone.map { BR.phone($0) })
                    InfoRow(label: "Endereço", value: o.address?.summary)
                    InfoRow(label: "Site", value: o.website)
                    InfoRow(label: "CPF/CNPJ", value: o.document.map { BR.document($0) })
                    InfoRow(label: "CCM", value: o.ccm)
                    InfoRow(label: "OAB", value: o.oabNumber)
                    InfoRow(label: "Área de atuação", value: (o.practiceAreas ?? []).joined(separator: ", "))
                    if let s = o.deadlineRecessSuspension {
                        InfoRow(label: "Prazos no fim do ano", value: s ? "Suspensos de 20/12 a 20/01" : "Correm normalmente")
                    }
                } header: {
                    Text("Dados do escritório")
                }
                if let hasLogo = o.hasLogo {
                    logoSection(hasLogo: hasLogo)
                }
                if session.me?.flag("aiAnalysisSetup") == true, let ai {
                    Section("Análise com IA") {
                        Text("Incluída no plano. Ao pedir uma análise, os dados são enviados para \(ai.providerText). Confira o resultado antes de usá-lo.")
                            .font(.orvya(.footnote))
                    }
                }
                if session.me?.flag("aiCredits") == true {
                    Section {
                        NavigationLink { AdminAiCreditsView() } label: { Label("Créditos de IA", systemImage: "sparkles") }
                    }
                }
                Section {
                    dangerRow(detail: "Exclui lançamentos, transferências e faturas. Contas e categorias ficam.", button: "Limpar dados do financeiro") { danger = .financial }
                    dangerRow(detail: "Exclui processos, contatos, atividades, documentos e financeiro. Usuários e configurações ficam.", button: "Limpar toda a conta") { danger = .account }
                } header: {
                    Text("Zona de perigo")
                }
            }
            .orvyaCanvas()
            .refreshable { await load() }
            .sheet(isPresented: $editing) { AdminOfficeFormSheet(office: o) { state = .loaded($0) } }
            .sheet(item: $danger) { d in
                switch d {
                case .financial:
                    AccountTypeToConfirmSheet(title: "Limpar dados do financeiro", message: "Esta ação é irreversível e será registrada na auditoria.",
                                              warning: "Todos os lançamentos, transferências e faturas serão excluídos.", expected: "LIMPAR",
                                              confirmLabel: "Limpar dados") {
                        _ = await runner.perform(toasts, success: "Os dados do financeiro foram removidos.") { _ in _ = try await service.cleanupFinancial() }
                    }
                case .account:
                    AccountTypeToConfirmSheet(title: "Limpeza de conta", message: "Todas as informações do escritório serão excluídas definitivamente. Esta ação é irreversível e será registrada na auditoria.",
                                              warning: "Recomendamos exportar seus dados antes de continuar.", expected: o.name,
                                              confirmLabel: "Excluir todas as informações") {
                        _ = await runner.perform(toasts, success: "A limpeza da conta foi concluída.") { _ in _ = try await service.cleanupAccount(officeName: o.name) }
                    }
                }
            }
        }
        .navigationTitle("Escritório")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if state.value != nil {
                ToolbarItem(placement: .primaryAction) { Group {
                    Button { editing = true } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                        .disabled(readOnly)
                        .accessibilityIdentifier("admin.office.edit")
                }.orvyaHeaderTint() }
            }
        }
        .task {
            if state.value == nil { state = .loading; await load() }
            if session.me?.flag("aiAnalysisSetup") == true { ai = try? await service.aiSettings() }
        }
        .onChange(of: logoItem) { _, item in
            guard let item else { return }
            Task { await uploadLogo(item) }
        }
        .confirmationDialog("Remover logotipo", isPresented: $confirmRemoveLogo, titleVisibility: .visible) {
            Button("Remover", role: .destructive) { Task { await removeLogo() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os próximos documentos saem sem o logotipo. Os já gerados não mudam.")
        }
    }

    private func logoSection(hasLogo: Bool) -> some View {
        Section {
            HStack {
                Spacer()
                if hasLogo {
                    AccountRemoteImage(version: logoVersion, fetch: { try await service.logo() }) { ProgressView() }
                        .frame(maxHeight: 96)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
                        .accessibilityLabel("Logotipo do escritório")
                } else {
                    Image(systemName: "photo").font(.orvya(.title2)).foregroundStyle(Color.graphite).accessibilityLabel("Sem logotipo")
                }
                Spacer()
            }
            PhotosPicker(selection: $logoItem, matching: .images) {
                Label(hasLogo ? "Trocar logotipo" : "Enviar logotipo", systemImage: "square.and.arrow.up")
            }
            .disabled(readOnly || runner.isRunning)
            if hasLogo {
                Button(role: .destructive) { confirmRemoveLogo = true } label: { DestructiveLabel("Remover", systemImage: OrvyaIcon.delete) }
                    .disabled(readOnly || runner.isRunning)
            }
        } header: {
            Text("Logotipo")
        } footer: {
            Text("Entra no lugar de ${Logo_escritório} nos modelos em Word. PNG, JPG ou GIF de até 1 MB.")
        }
    }

    /// Ação destrutiva como linha simples da lista (texto vermelho), com a explicação logo abaixo.
    private func dangerRow(detail: String, button: String, action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(button)
                Text(detail).font(.orvya(.footnote)).foregroundStyle(Color.graphite)
            }
        }
        .disabled(readOnly || runner.isRunning)
    }

    private func load() async {
        state = await accountFetch(state) { try await service.office() }
    }

    private func uploadLogo(_ item: PhotosPickerItem) async {
        defer { logoItem = nil }
        guard let data = await AccountImagePrep.jpeg(from: item, maxBytes: 1024 * 1024, maxSide: 1200) else {
            toasts.error("Escolha uma imagem PNG, JPG ou GIF de até 1 MB.")
            return
        }
        let ok = await runner.perform(toasts, success: "Logotipo atualizado.") { _ in
            try await service.uploadLogo(data: data, fileName: "logotipo.jpg", mimeType: "image/jpeg")
        }
        if ok { logoVersion += 1; await load() }
    }

    private func removeLogo() async {
        let ok = await runner.perform(toasts, success: "Logotipo removido.") { _ in try await service.removeLogo() }
        if ok { await load() }
    }
}

/// Editar dados do escritório (`PUT /office`), com o endereço pela ViaCEP.
struct AdminOfficeFormSheet: View {
    let office: OfficeData
    let onSaved: (OfficeData) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var document = ""
    @State private var oab = ""
    @State private var ccm = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var website = ""
    @State private var areas = ""
    @State private var suspension = true
    @State private var address = OfficeAddress()
    @State private var runner = ActionRunner()
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field("Nome", $name, key: "name").accessibilityIdentifier("admin.office.name")
                    field("CPF/CNPJ", $document, key: "document").keyboardType(.numberPad)
                    field("OAB", $oab, key: "oabNumber")
                    field("CCM", $ccm, key: "ccm")
                    field("Telefone", $phone, key: "phone").keyboardType(.phonePad).textContentType(.telephoneNumber)
                    field("E-mail", $email, key: "email").keyboardType(.emailAddress).textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    field("Site", $website, key: "website").keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Área de atuação (separadas por vírgula)", text: $areas)
                    if office.deadlineRecessSuspension != nil {
                        Toggle("Suspender prazos de 20/12 a 20/01 (CPC, art. 220)", isOn: $suspension)
                    }
                }
                Section("Endereço") {
                    TextField("CEP", text: Binding(get: { address.zipCode ?? "" }, set: { address.zipCode = $0 }))
                        .keyboardType(.numberPad)
                        .textContentType(.postalCode)
                        .onChange(of: address.zipCode ?? "") { _, cep in Task { await fillCep(cep) } }
                    FieldErrorText(message: runner.message(for: "address.zipCode"))
                    addressField("Rua", \.street, key: "street")
                    addressField("Número", \.number, key: "number")
                    addressField("Bairro", \.district, key: "district")
                    addressField("Complemento", \.complement, key: "complement")
                    addressField("Cidade", \.city, key: "city")
                    Picker("Estado", selection: Binding(get: { address.state ?? "" }, set: { address.state = $0 })) {
                        Text("UF").tag("")
                        ForEach(AccountUF.all, id: \.self) { Text($0).tag($0) }
                    }
                    FieldErrorText(message: runner.message(for: "address.state"))
                    addressField("País", \.country, key: "country")
                }
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Editar escritório")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            // Salvar fixo embaixo, sempre à mão (sobe com o teclado).
            .orvyaBottomAction("Salvar", isEnabled: name.trimmingCharacters(in: .whitespaces).count >= 2,
                               isLoading: runner.isRunning, identifier: "account.salvar") {
                Task { await save() }
            }
            .onAppear(perform: fill)
        }
    }

    private func field(_ label: String, _ text: Binding<String>, key: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField(label, text: text)
            FieldErrorText(message: runner.message(for: key))
        }
    }

    private func addressField(_ label: String, _ path: WritableKeyPath<OfficeAddress, String?>, key: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField(label, text: Binding(get: { address[keyPath: path] ?? "" }, set: { address[keyPath: path] = $0 }))
            FieldErrorText(message: runner.message(for: "address.\(key)"))
        }
    }

    private func fill() {
        guard !loaded else { return }
        loaded = true
        name = office.name
        document = office.document.map { BR.document($0) } ?? ""
        oab = office.oabNumber ?? ""
        ccm = office.ccm ?? ""
        phone = office.phone ?? ""
        email = office.email ?? ""
        website = office.website ?? ""
        areas = (office.practiceAreas ?? []).joined(separator: ", ")
        suspension = office.deadlineRecessSuspension ?? true
        address = office.address ?? OfficeAddress()
        if address.country?.nilIfBlank == nil { address.country = "Brasil" }
    }

    private func fillCep(_ cep: String) async {
        guard let r = await AccountViaCep.lookup(cep), (address.zipCode ?? "").filter(\.isNumber) == cep.filter(\.isNumber) else { return }
        if address.street?.nilIfBlank == nil { address.street = r.street }
        if address.district?.nilIfBlank == nil { address.district = r.district }
        if address.city?.nilIfBlank == nil { address.city = r.city }
        if address.state?.nilIfBlank == nil { address.state = r.state }
    }

    private func save() async {
        let hasAddress = [address.zipCode, address.street, address.number, address.district, address.complement, address.city, address.state]
            .contains { $0?.nilIfBlank != nil }
        var a = address
        a.type = "BUSINESS"
        let input = OfficeUpdate(name: name.trimmingCharacters(in: .whitespaces), document: document.filter(\.isNumber).nilIfBlank,
                                 oabNumber: oab.nilIfBlank, ccm: ccm.nilIfBlank, email: email.nilIfBlank, phone: phone.nilIfBlank,
                                 website: website.nilIfBlank, address: hasAddress ? a : nil, practiceAreas: OfficeUpdate.areas(from: areas),
                                 deadlineRecessSuspension: office.deadlineRecessSuspension == nil ? nil : suspension)
        let ok = await runner.perform(toasts, success: "Dados do escritório atualizados.") { _ in
            let saved = try await OfficeAdminService(client: session.client).updateOffice(input)
            onSaved(saved)
        }
        if ok {
            await session.refresh()
            dismiss()
        }
    }
}

// MARK: - Créditos de IA (consulta)

/// Saldo, origem dos créditos, custo de cada tarefa e extrato. A compra de pacotes e o pagamento de pedidos não entram
/// no iOS (App Review 3.1.1).
struct AdminAiCreditsView: View {
    @Environment(SessionStore.self) private var session
    @State private var state: LoadState<OfficeAiCredits> = .idle

    var body: some View {
        AccountLoadView(state: state, retry: load) { s in
            List {
                if !s.active {
                    EmptyStateView(title: "Créditos de IA desligados", message: "A análise com IA do escritório não usa créditos.", systemImage: "sparkles")
                        .listRowBackground(Color.clear)
                } else {
                    let tz = session.me?.timeZone ?? .saoPaulo
                    Section {
                        LabeledContent("Saldo", value: OfficeAiCredits.credits(s.balance ?? 0))
                        LabeledContent("Franquia do plano", value: s.monthly.map { "\(OfficeAiCredits.credits($0)) por mês\(s.planName.map { " (\($0))" } ?? ""), renova em \(BR.date(s.renewsAt, timeZone: tz))" } ?? "Sem franquia mensal")
                        LabeledContent("Usados neste mês", value: OfficeAiCredits.credits(s.usedThisMonth ?? 0))
                    } footer: {
                        if (s.balance ?? 0) == 0 {
                            Text("O escritório está sem créditos. A franquia do plano renova na data indicada.")
                        }
                    }
                    if let buckets = s.buckets, !buckets.isEmpty {
                        Section {
                            ForEach(buckets) { b in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.sourceLabel + ((b.note?.nilIfBlank != nil && b.source != "PLAN") ? " · \(b.note!)" : ""))
                                    Text("\(BR.integer(b.remaining)) de \(OfficeAiCredits.credits(b.amount))\(b.expiresAt.map { " · vence em \(BR.dateTime($0, timeZone: tz))" } ?? "")")
                                        .font(.orvya(.caption)).foregroundStyle(Color.graphite)
                                }
                            }
                        } header: {
                            Text("De onde vêm os créditos")
                        } footer: {
                            Text("O uso começa pelos créditos que vencem antes. A franquia do mês não acumula.")
                        }
                    }
                    if let costs = s.costs, !costs.isEmpty {
                        Section {
                            ForEach(costs) { c in LabeledContent(c.label, value: c.text) }
                        } header: {
                            Text("Quanto cada tarefa usa")
                        } footer: {
                            Text("A análise reaproveitada (o mesmo item, sem mudança) não usa créditos de novo. A que não termina devolve os créditos.")
                        }
                    }
                    if let movements = s.movements, !movements.isEmpty {
                        Section("Extrato") {
                            ForEach(movements) { m in
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(m.kindLabel + (m.taskLabel.map { " · \($0)" } ?? "")).font(.orvya(.subheadline, weight: .semibold))
                                        let sub = [m.kind != "DEBIT" ? m.note : nil, m.userName].compactMap { $0?.nilIfBlank }.joined(separator: " · ")
                                        if !sub.isEmpty { Text(sub).font(.orvya(.caption)).foregroundStyle(Color.graphite) }
                                        Text(BR.dateTime(m.createdAt, timeZone: tz)).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                                    }
                                    Spacer()
                                    Text(m.amount > 0 ? "+\(m.amount)" : "\(m.amount)")
                                        .monospacedDigit()
                                        .foregroundStyle(m.amount < 0 ? Color.statusDanger : Color.statusSuccess)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
            }
            .orvyaCanvas()
            .refreshable { await load() }
        }
        .navigationTitle("Créditos de IA")
        .navigationBarTitleDisplayMode(.inline)
        .task { if state.value == nil { state = .loading; await load() } }
    }

    private func load() async {
        state = await accountFetch(state) { try await OfficeAdminService(client: session.client).aiCredits() }
    }
}

// MARK: - Segurança do escritório

/// Sessões abertas dos membros e "Encerrar sessões de todos" (menos a sua).
struct AdminSecurityView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var state: LoadState<[OfficeSession]> = .idle
    @State private var confirm = false
    @State private var runner = ActionRunner()

    var body: some View {
        AccountLoadView(state: state, retry: load) { sessions in
            List {
                Section {
                    Button(role: .destructive) { confirm = true } label: {
                        DestructiveLabel("Encerrar as sessões de todos", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .disabled(runner.isRunning)
                    .accessibilityIdentifier("admin.logoutAll")
                } footer: {
                    Text("Encerra as sessões de todos os usuários do escritório, menos a sua. Cada pessoa precisa entrar de novo.")
                }
                Section("Sessões ativas (\(sessions.count))") {
                    if sessions.isEmpty {
                        Text("Nenhuma sessão ativa.").foregroundStyle(Color.graphite)
                    }
                    ForEach(sessions) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(s.userName ?? s.email ?? "—").font(.orvya(.subheadline, weight: .semibold)).lineLimit(1)
                                if s.current { StatusBadge(text: "Sessão atual", tone: .success) }
                            }
                            Text(ProfileRules.describeUserAgent(s.userAgent)).font(.orvya(.caption))
                            Text("\(s.ip ?? "IP desconhecido") · último acesso \(BR.relative(s.lastSeenAt))").font(.orvya(.caption)).foregroundStyle(Color.graphite)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .orvyaCanvas()
            .refreshable { await load() }
        }
        .navigationTitle("Segurança")
        .navigationBarTitleDisplayMode(.inline)
        .task { if state.value == nil { state = .loading; await load() } }
        .confirmationDialog("Encerrar as sessões de todos?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Encerrar sessões", role: .destructive) {
                Task {
                    var revoked = 0
                    let ok = await runner.run { _ in revoked = try await OfficeAdminService(client: session.client).logoutAll() }
                    if ok { toasts.success(revoked == 1 ? "1 sessão encerrada." : "\(revoked) sessões encerradas.") } else if let e = runner.error { toasts.error(e.userMessage) }
                    await load()
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os usuários precisarão entrar de novo em todos os aparelhos.")
        }
    }

    private func load() async {
        state = await accountFetch(state) { try await OfficeAdminService(client: session.client).officeSessions() }
    }
}
