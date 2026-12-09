import OrvyaKit
import PhotosUI
import SwiftUI
import UIKit
import UserNotifications

/// Conta, aberta pela pessoa no topo da aba Menu: o cartão da pessoa (com a troca de escritório), as preferências
/// do perfil (abas de `/app/profile/:tab`), as configurações do escritório, sair e excluir a conta.
struct ProfileView: View {
    @Environment(SessionStore.self) private var session

    init() {}

    var body: some View {
        let me = session.me
        let member = me?.membership
        List {
            Group {
                Section {
                    HStack(spacing: 14) {
                        AccountAvatar(name: me?.user.name ?? "", hasPhoto: me?.user.hasPhoto == true, size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(me?.user.displayName ?? "")
                                .font(.orvya(.headline))
                                .foregroundStyle(Color.orvyaInk)
                                .lineLimit(1)
                            Text(Self.accountLine(email: me?.user.email, office: me?.tenant?.name))
                                .font(.orvya(.subheadline))
                                .foregroundStyle(Color.graphite)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    if (me?.memberships.count ?? 0) > 1 {
                        NavigationLink { SwitchTenantView() } label: {
                            Label {
                                Text("Trocar de escritório").foregroundStyle(Color.brandPrimary)
                            } icon: {
                                Image(systemName: "arrow.left.arrow.right").foregroundStyle(Color.brandPrimary)
                            }
                        }
                        .accessibilityIdentifier("more.switchTenant")
                    }
                }
                Section("Conta") {
                    NavigationLink { ProfileIdentificationView() } label: { SettingsLabel("Perfil", systemImage: "person") }
                        .accessibilityIdentifier("profile.identification")
                    NavigationLink { ProfileNotificationsView() } label: { SettingsLabel("Notificações", systemImage: "bell") }
                        .accessibilityIdentifier("profile.notifications")
                    NavigationLink { ProfileTimeZoneView() } label: {
                        LabeledContent {
                            Text(Self.timeZoneLabel(me?.preferences?.timezone))
                        } label: {
                            SettingsLabel("Fuso horário", systemImage: "globe.americas")
                        }
                    }
                    .accessibilityIdentifier("profile.timezone")
                    NavigationLink { ProfileSecurityView() } label: { SettingsLabel("Segurança", systemImage: "lock") }
                        .accessibilityIdentifier("profile.security")
                    NavigationLink { ProfilePrivacyView() } label: { SettingsLabel("Privacidade", systemImage: "hand.raised") }
                        .accessibilityIdentifier("profile.privacy")
                }
                if me?.user.isPlatformStaff == true {
                    // Super Admin no iPhone: consulta do painel e o Atendimento completo (pedido do dono do produto em 02/12/2026).
                    Section("Plataforma") {
                        NavigationLink { SuperAdminHomeView() } label: { SettingsLabel("Super Admin", systemImage: "shield.lefthalf.filled") }
                            .accessibilityIdentifier("account.superadmin")
                    }
                }
                if member?.can(.adminAccess) == true {
                    Section("Escritório") {
                        NavigationLink { AdminHomeView() } label: { SettingsLabel("Configurações do escritório", systemImage: "gearshape") }
                            .accessibilityIdentifier("account.admin")
                    }
                }
                Section {
                    Button(role: .destructive) { Task { await session.logout() } } label: {
                        DestructiveLabel("Sair", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .accessibilityIdentifier("more.logout")
                    NavigationLink {
                        AccountDeletionView()
                    } label: {
                        DestructiveLabel("Excluir minha conta", systemImage: "person.crop.circle.badge.xmark")
                    }
                    .accessibilityIdentifier("profile.deleteAccount")
                } footer: {
                    Text(Self.appVersion)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .navigationTitle("Conta")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await session.refresh() }
        .accessibilityIdentifier("account.lista")
    }

    static func accountLine(email: String?, office: String?) -> String {
        [email, office].compactMap { $0?.nilIfBlank }.joined(separator: " · ")
    }

    /// Versão do app no rodapé da conta ("Orvya para iPhone 1.0.5 (1)").
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return "Orvya para iPhone \(version) (\(build))"
    }

    static func timeZoneLabel(_ tz: String?) -> String {
        let value = tz ?? "America/Sao_Paulo"
        return TimeZoneOptions.all.first { $0.value == value }?.label.components(separatedBy: ",").first ?? value
    }
}

// MARK: - Identificação

struct ProfileIdentificationView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var name = ""
    @State private var nickname = ""
    @State private var errors: [String: String] = [:]
    @State private var runner = ActionRunner()
    @State private var photoRunner = ActionRunner()
    @State private var photoItem: PhotosPickerItem?
    @State private var photoVersion = 0
    @State private var confirmRemovePhoto = false
    @State private var showPhone = false
    @State private var showPassword = false
    @State private var loaded = false

    private var service: AccountProfileService { AccountProfileService(client: session.client) }

    var body: some View {
        let me = session.me
        let dirty = loaded && (name != (me?.user.name ?? "") || nickname != (me?.user.nickname ?? ""))
        Form {
            Group {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            ZStack {
                                AccountAvatar(name: me?.user.name ?? "", hasPhoto: me?.user.hasPhoto == true, size: 96, version: photoVersion)
                                if photoRunner.isRunning { ProgressView().controlSize(.large) }
                            }
                            HStack(spacing: 16) {
                                PhotosPicker(selection: $photoItem, matching: .images) {
                                    Text(me?.user.hasPhoto == true ? "Alterar foto" : "Enviar foto")
                                }
                                .disabled(photoRunner.isRunning)
                                .accessibilityIdentifier("profile.photo")
                                if me?.user.hasPhoto == true {
                                    Button("Remover foto", role: .destructive) { confirmRemovePhoto = true }
                                        .disabled(photoRunner.isRunning)
                                }
                            }
                            .buttonStyle(.borderless)
                            Text("JPG, PNG ou WEBP de até 5 MB.").font(.orvya(.caption)).foregroundStyle(Color.graphite)
                        }
                        Spacer()
                    }
                }
                Section {
                    TextField("Nome", text: $name)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.next)
                        .accessibilityIdentifier("profile.name")
                    FieldErrorText(message: errors["name"])
                    TextField("Apelido", text: $nickname)
                        .textContentType(.nickname)
                        .submitLabel(.done)
                        .accessibilityIdentifier("profile.nickname")
                    FieldErrorText(message: errors["nickname"])
                } header: {
                    Text("Dados pessoais")
                } footer: {
                    Text("O apelido aparece no lugar do nome nas saudações.")
                }
                Section {
                    LabeledContent("E-mail", value: me?.user.email ?? "")
                    if me?.impersonation == nil {
                        Button {
                            showPhone = true
                        } label: {
                            LabeledContent("Celular") {
                                Text(me?.user.phone?.nilIfBlank.map { BR.phone($0) } ?? "Informar")
                            }
                        }
                        .foregroundStyle(Color.orvyaInk)
                        .accessibilityLabel(me?.user.phone?.nilIfBlank == nil ? "Informar celular" : "Alterar celular")
                        .accessibilityIdentifier("profile.phone")
                    } else {
                        LabeledContent("Celular", value: me?.user.phone?.nilIfBlank.map { BR.phone($0) } ?? "—")
                    }
                    Button("Alterar senha") { showPassword = true }
                        .accessibilityIdentifier("profile.password")
                } header: {
                    Text("Acesso")
                } footer: {
                    Text("Para alterar o e-mail, procure o suporte.")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Identificação")
        .navigationBarTitleDisplayMode(.inline)
        // A Conta abre em folha: com o nome ou o apelido alterados, arrastar para baixo não fecha a folha e perde a edição.
        .interactiveDismissDisabled(dirty)
        .toolbar {
            // Tela empilhada (não é folha): o X ao lado do voltar parecia fechar a tela; "Descartar" desfaz as edições.
            ToolbarItem(placement: .cancellationAction) { Group {
                if dirty {
                    Button("Descartar") { reset() }
                        .accessibilityHint("Desfaz as alterações do nome e do apelido")
                }
            }.orvyaHeaderTint() }
        }
        .orvyaBottomAction("Salvar", isEnabled: dirty, isLoading: runner.isRunning, identifier: "account.salvar") {
            Task { await save() }
        }
        .onAppear { if !loaded { reset(); loaded = true } }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await upload(item) }
        }
        .confirmationDialog("Remover foto", isPresented: $confirmRemovePhoto, titleVisibility: .visible) {
            Button("Remover", role: .destructive) { Task { await removePhoto() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Deseja remover a foto do perfil?")
        }
        .sheet(isPresented: $showPhone) { ProfilePhoneSheet() }
        .sheet(isPresented: $showPassword) { ProfilePasswordSheet() }
    }

    private func reset() {
        name = session.me?.user.name ?? ""
        nickname = session.me?.user.nickname ?? ""
        errors = [:]
    }

    private func save() async {
        errors = ProfileRules.profileErrors(name: name, nickname: nickname)
        guard errors.isEmpty else { return }
        let ok = await runner.perform(toasts, success: "Perfil atualizado.") { _ in
            _ = try await service.updateProfile(name: name, nickname: nickname)
        }
        if ok {
            await session.refresh()
            reset()
        } else {
            errors = runner.error?.fieldMessages ?? [:]
        }
    }

    private func upload(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
        guard let data = await AccountImagePrep.jpeg(from: item, maxBytes: 5 * 1024 * 1024) else {
            toasts.error("Escolha uma imagem de até 5 MB.")
            return
        }
        let ok = await photoRunner.perform(toasts, success: "Foto atualizada.") { _ in
            try await service.uploadPhoto(data: data, fileName: "foto.jpg", mimeType: "image/jpeg")
        }
        if ok {
            photoVersion += 1
            await session.refresh()
        }
    }

    private func removePhoto() async {
        let ok = await photoRunner.perform(toasts, success: "Foto removida.") { _ in try await service.removePhoto() }
        if ok { await session.refresh() }
    }
}

/// Informar ou trocar o celular (`PUT /auth/phone`), sem código.
struct ProfilePhoneSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var phone = ""
    @State private var error: String?
    @State private var runner = ActionRunner()

    var body: some View {
        let current = session.me?.user.phone?.nilIfBlank
        NavigationStack {
            Form {
                Group {
                    if let current {
                        Section { LabeledContent("Celular atual", value: BR.phone(current)) }
                    }
                    Section {
                        TextField("(45) 99999-9999", text: $phone)
                            .keyboardType(.phonePad)
                            .textContentType(.telephoneNumber)
                            .accessibilityIdentifier("profile.phoneField")
                        FieldErrorText(message: error)
                    } header: {
                        Text(current == nil ? "Celular" : "Novo celular")
                    } footer: {
                        Text("Com DDD.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(current == nil ? "Informar celular" : "Alterar celular")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Salvar", isLoading: runner.isRunning, identifier: "account.salvar") {
                Task { await save() }
            }
            .onAppear { phone = current.map { BR.phone($0) } ?? "" }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        switch ProfileRules.validateMobile(phone) {
        case let .failure(e):
            error = e.message
        case let .success(digits):
            error = nil
            let ok = await runner.run { _ in try await session.auth.updatePhone(digits) }
            if ok {
                await session.refresh()
                toasts.success("Celular salvo.")
                dismiss()
            } else {
                error = runner.message(for: "phone") ?? runner.error?.userMessage
            }
        }
    }
}

/// Alterar a senha atual (`PUT /auth/password`): as demais sessões são encerradas e o link da agenda muda.
struct ProfilePasswordSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var errors: [String: String] = [:]
    @State private var runner = ActionRunner()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        SecureField("Senha atual", text: $current)
                            .textContentType(.password)
                            .accessibilityIdentifier("profile.currentPassword")
                        FieldErrorText(message: errors["currentPassword"])
                    }
                    Section {
                        SecureField("Nova senha", text: $new)
                            .textContentType(.newPassword)
                            .accessibilityIdentifier("profile.newPassword")
                        FieldErrorText(message: errors["newPassword"])
                        SecureField("Confirmação da nova senha", text: $confirm)
                            .textContentType(.newPassword)
                            .accessibilityIdentifier("profile.confirmPassword")
                        FieldErrorText(message: errors["confirm"])
                    } footer: {
                        Text("Mínimo de 6 caracteres. Ao alterar a senha, as demais sessões são encerradas.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Alterar senha")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(!current.isEmpty || !new.isEmpty)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Alterar senha", isLoading: runner.isRunning, identifier: "account.salvar") {
                Task { await save() }
            }
        }
    }

    private func save() async {
        errors = ProfileRules.passwordErrors(current: current, new: new, confirm: confirm)
        guard errors.isEmpty else { return }
        let ok = await runner.run { _ in try await session.auth.changePassword(current: current, new: new, confirm: confirm) }
        if ok {
            toasts.success("Senha alterada. As outras sessões foram encerradas e o link da agenda mudou: atualize a assinatura nos seus calendários.")
            dismiss()
        } else {
            errors = runner.error?.fieldMessages ?? [:]
            if errors.isEmpty, let e = runner.error { toasts.error(e.userMessage) }
        }
    }
}

// MARK: - Notificações

struct ProfileNotificationsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL

    @State private var state: LoadState<AccountPreferences> = .idle
    @State private var draft = NotificationPreferences(nil)
    @State private var original = NotificationPreferences(nil)
    @State private var runner = ActionRunner()
    @State private var pushStatus: UNAuthorizationStatus = .notDetermined

    private var service: AccountProfileService { AccountProfileService(client: session.client) }

    var body: some View {
        AccountLoadView(state: state, retry: load) { _ in
            form
        }
        .navigationTitle("Notificações")
        .navigationBarTitleDisplayMode(.inline)
        // Com escolhas por salvar, arrastar a folha da Conta para baixo não fecha e não perde as alterações.
        .interactiveDismissDisabled(draft != original)
        .toolbar {
            if draft != original {
                // Tela empilhada (não é folha): "Descartar" desfaz as escolhas, sem o X que parecia fechar a tela.
                ToolbarItem(placement: .cancellationAction) { Group {
                    Button("Descartar") { draft = original }
                        .accessibilityHint("Desfaz as alterações das preferências")
                }.orvyaHeaderTint() }
            }
        }
        .task { if state.value == nil { state = .loading; await load() } }
        .task { await refreshPush() }
    }

    private var form: some View {
        Form {
            Group {
                Section {
                    pushRow
                } header: {
                    Text("Celular")
                } footer: {
                    Text("A coluna Celular envia o aviso como notificação neste iPhone. Ele só sai quando o aviso também vai para a área de notificações.")
                }
                ForEach(NotificationPreferences.rows(odsign: session.me?.flag("odsign") == true)) { row in
                    Section {
                        Picker(row.label, selection: Binding(get: { draft.value(of: row) }, set: { draft.set($0, for: row) })) {
                            ForEach(row.options, id: \.value) { option in
                                Text(option.label).tag(option.value)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                        if row.id == "movements" {
                            Toggle("Processos que sou envolvido", isOn: Binding(get: { draft.movementsInvolved }, set: { draft.setMovementsScope(involved: $0) }))
                            Toggle("Todos os processos públicos do escritório", isOn: Binding(get: { draft.movementsAllPublic }, set: { draft.setMovementsScope(allPublic: $0) }))
                        }
                        if row.pushKeys != nil {
                            Toggle(isOn: Binding(get: { draft.pushOn(row) }, set: { draft.setPush($0, for: row) })) {
                                Label("Receber no celular", systemImage: "iphone")
                            }
                            .disabled(draft.pushDisabled(row))
                            .accessibilityLabel("\(row.label): receber no celular")
                            .accessibilityIdentifier("profile.push.\(row.id)")
                        }
                    } header: {
                        Text(row.label)
                    } footer: {
                        if row.id == "movements" {
                            Text("Além dos meus processos, incluir os marcados acima. \(row.hint ?? "")")
                        } else if let hint = row.hint {
                            Text(hint)
                        }
                    }
                }
                ProfileWhatsAppSection()
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        // "Salvar" fixo embaixo, só com as preferências carregadas (carregando ou com erro, a tela não tem a barra).
        .orvyaBottomAction("Salvar", isEnabled: draft != original && state.value != nil, isLoading: runner.isRunning,
                           identifier: "account.salvar") {
            Task { await save() }
        }
    }

    @ViewBuilder
    private var pushRow: some View {
        switch pushStatus {
        case .authorized, .provisional, .ephemeral:
            Label("Notificações permitidas neste iPhone", systemImage: "checkmark").foregroundStyle(Color.statusSuccess)
        case .denied:
            Label("Notificações desligadas nos Ajustes do iPhone", systemImage: "bell.slash")
            Button("Abrir os Ajustes") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        default:
            Button {
                Task {
                    let granted = await PushCoordinator.shared.requestAuthorization()
                    await refreshPush()
                    if granted { toasts.success("Notificações permitidas neste iPhone.") }
                }
            } label: {
                Label("Permitir notificações neste iPhone", systemImage: "bell.badge")
            }
            .accessibilityIdentifier("profile.pushAuthorize")
        }
    }

    private func refreshPush() async {
        await PushCoordinator.shared.refreshAuthorization()
        pushStatus = PushCoordinator.shared.authorization
    }

    private func load() async {
        state = await accountFetch(state) { try await service.preferences() }
        if let v = state.value {
            original = NotificationPreferences(v.notificationPrefs)
            draft = original
        }
    }

    private func save() async {
        let ok = await runner.perform(toasts, success: "Preferências de notificação salvas.") { _ in
            let saved = try await service.updatePreferences(notificationPrefs: draft.json)
            state = .loaded(saved)
            original = NotificationPreferences(saved.notificationPrefs)
            draft = original
        }
        if ok { await session.refresh() }
    }
}

/// Avisos pelo WhatsApp do Orvya (só com `features.whatsappNotices` e o canal disponível). Cada chave grava na hora.
struct ProfileWhatsAppSection: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var consent: WhatsAppConsent?
    @State private var runner = ActionRunner()

    var body: some View {
        Group {
            if session.me?.flag("whatsappNotices") == true, let c = consent, c.available {
                Section {
                    if !c.hasPhone {
                        Text("Informe o seu celular em Identificação para receber pelo WhatsApp.").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    }
                    Toggle(isOn: Binding(get: { c.account == true }, set: { v in Task { await change(account: v) } })) {
                        VStack(alignment: .leading) {
                            Text(c.accountText?.label ?? "Avisos da conta")
                            if let t = c.accountText?.text { Text(t).font(.orvya(.caption)).foregroundStyle(Color.graphite) }
                        }
                    }
                    .disabled(!c.hasPhone || runner.isRunning)
                    Toggle(isOn: Binding(get: { c.marketing == true }, set: { v in Task { await change(marketing: v) } })) {
                        VStack(alignment: .leading) {
                            Text(c.marketingText?.label ?? "Novidades e ofertas")
                            if let t = c.marketingText?.text { Text(t).font(.orvya(.caption)).foregroundStyle(Color.graphite) }
                        }
                    }
                    .disabled(!c.hasPhone || runner.isRunning)
                } header: {
                    Text("WhatsApp do Orvya")
                } footer: {
                    Text("Avisos pelo WhatsApp oficial do Orvya\(c.phone.map { " no seu celular \($0)" } ?? ""). Para parar, desligue aqui ou responda PARAR na conversa.")
                }
            }
        }
        .task {
            guard session.me?.flag("whatsappNotices") == true else { return }
            consent = try? await AccountProfileService(client: session.client).whatsApp()
        }
    }

    private func change(account: Bool? = nil, marketing: Bool? = nil) async {
        let message: String
        if let account { message = account ? "Pronto: os avisos da conta vão chegar no seu WhatsApp." : "Avisos da conta pelo WhatsApp desligados." }
        else { message = marketing == true ? "Pronto: você vai receber novidades e dicas no WhatsApp." : "Novidades pelo WhatsApp desligadas." }
        await runner.perform(toasts, success: message) { _ in
            consent = try await AccountProfileService(client: session.client).updateWhatsApp(account: account, marketing: marketing)
        }
    }
}

// MARK: - Fuso horário

struct ProfileTimeZoneView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var selected = ""
    @State private var runner = ActionRunner()

    var body: some View {
        let current = session.me?.preferences?.timezone ?? "America/Sao_Paulo"
        Form {
            Group {
                Section {
                    Picker("Fuso horário", selection: $selected) {
                        ForEach(TimeZoneOptions.options(including: current), id: \.value) { option in
                            Text(option.label).tag(option.value)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } footer: {
                    Text("As datas e horas da agenda aparecem neste fuso.")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .navigationTitle("Fuso horário")
        .navigationBarTitleDisplayMode(.inline)
        .orvyaBottomAction("Salvar", isEnabled: !selected.isEmpty && selected != current, isLoading: runner.isRunning,
                           identifier: "account.salvar") {
            Task {
                let ok = await runner.perform(toasts, success: "Fuso horário atualizado.") { _ in
                    _ = try await AccountProfileService(client: session.client).updatePreferences(timezone: selected)
                }
                if ok { await session.refresh() }
            }
        }
        .onAppear { if selected.isEmpty { selected = current } }
    }
}

// MARK: - Segurança

struct ProfileSecurityView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var state: LoadState<[SessionInfo]> = .idle
    @State private var runner = ActionRunner()
    @State private var showPassword = false
    @State private var confirmOthers = false
    @State private var settings: PublicSettings?
    @State private var googlePassword = ""
    @State private var showUnlink = false
    @State private var applePassword = ""
    @State private var showAppleLink = false
    @State private var showAppleUnlink = false
    @State private var appleSignIn = AppleSignIn()

    var body: some View {
        List {
            Group {
                Section {
                    Button("Alterar senha") { showPassword = true }
                        .accessibilityIdentifier("profile.password")
                    AppLockToggle()
                } header: {
                    Text("Acesso")
                } footer: {
                    Text("Ao alterar a senha, as demais sessões são encerradas.")
                }
                appleSection
                googleSection
                Section {
                    switch state {
                    case .idle, .loading:
                        ProgressView()
                    case let .failed(error):
                        // Erro em linha, dentro da seção (o estado de tela inteira ficava enorme no meio da lista).
                        InlineRetryRow(error: error) { await load() }
                    case let .loaded(sessions):
                        ForEach(sessions) { s in
                            sessionRow(s)
                                .swipeActions {
                                    if !s.current {
                                        Button("Encerrar", role: .destructive) { Task { await revoke([s.id]) } }
                                    }
                                }
                        }
                        if sessions.contains(where: { !$0.current }) {
                            Button("Encerrar outras sessões", role: .destructive) { confirmOthers = true }
                                .disabled(runner.isRunning)
                                .accessibilityIdentifier("profile.revokeOthers")
                        }
                    }
                } header: {
                    Text("Sessões ativas")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .navigationTitle("Segurança")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task {
            if state.value == nil { state = .loading; await load() }
            settings = try? await AccountProfileService(client: session.client).publicSettings()
        }
        .sheet(isPresented: $showPassword) { ProfilePasswordSheet() }
        .confirmationDialog("Encerrar outras sessões", isPresented: $confirmOthers, titleVisibility: .visible) {
            Button("Encerrar", role: .destructive) {
                Task { await revoke(state.value?.filter { !$0.current }.map(\.id) ?? []) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            let count = state.value?.filter { !$0.current }.count ?? 0
            Text(count == 1 ? "Encerrar 1 sessão em outro aparelho?" : "Encerrar \(count) sessões em outros aparelhos?")
        }
        .alert("Desconectar conta Google", isPresented: $showUnlink) {
            SecureField("Senha atual", text: $googlePassword)
            Button("Desconectar", role: .destructive) { Task { await unlinkGoogle() } }
            Button("Cancelar", role: .cancel) { googlePassword = "" }
        } message: {
            Text("Confirme sua senha. Depois, o login será só por e-mail e senha.")
        }
        .alert("Conectar ID Apple", isPresented: $showAppleLink) {
            SecureField("Senha atual", text: $applePassword)
            Button("Continuar") { Task { await linkApple() } }
            Button("Cancelar", role: .cancel) { applePassword = "" }
        } message: {
            Text("Confirme sua senha. Em seguida, escolha o ID Apple que vai usar para entrar.")
        }
        .alert("Desconectar ID Apple", isPresented: $showAppleUnlink) {
            SecureField("Senha atual", text: $applePassword)
            Button("Desconectar", role: .destructive) { Task { await unlinkApple() } }
            Button("Cancelar", role: .cancel) { applePassword = "" }
        } message: {
            Text("Confirme sua senha. O acesso do Orvya ao seu ID Apple será revogado.")
        }
    }

    /// Iniciar sessão com a Apple: o vínculo é feito aqui, com a senha atual (o portal do cliente não tem essa opção).
    @ViewBuilder
    private var appleSection: some View {
        if session.me?.isPortal == false, session.me?.impersonation == nil {
            let linked = session.me?.user.apple
            Section {
                if let linked {
                    LabeledContent("Conectado", value: linked.email ?? "ID Apple")
                    if let at = linked.linkedAt {
                        LabeledContent("Conectado em", value: BR.dateTime(at, timeZone: session.me?.timeZone ?? .saoPaulo))
                    }
                    Button("Desconectar", role: .destructive) { showAppleUnlink = true }
                        .accessibilityIdentifier("profile.appleUnlink")
                } else {
                    Button("Conectar ID Apple") { showAppleLink = true }
                        .disabled(runner.isRunning)
                        .accessibilityIdentifier("profile.appleLink")
                }
            } header: {
                Text("ID Apple")
            } footer: {
                if linked == nil {
                    Text("Depois de conectar, você entra no app com \"Iniciar sessão com a Apple\". As outras sessões são encerradas.")
                }
            }
        }
    }

    @ViewBuilder
    private var googleSection: some View {
        let linked = session.me?.user.google
        if linked != nil || settings?.googleLoginEnabled == true {
            Section {
                if let linked {
                    LabeledContent("Conectada", value: linked.email ?? "Conta Google")
                    if let at = linked.linkedAt {
                        LabeledContent("Conectada em", value: BR.dateTime(at, timeZone: session.me?.timeZone ?? .saoPaulo))
                    }
                    Button("Desconectar", role: .destructive) { showUnlink = true }
                        .accessibilityIdentifier("profile.googleUnlink")
                } else {
                    Text("Para conectar a conta Google usada no \"Continuar com o Google\", acesse Meu perfil › Segurança no Orvya pelo navegador do computador.")
                        .font(.orvya(.footnote))
                        .foregroundStyle(Color.graphite)
                }
            } header: {
                Text("Conta Google")
            }
        }
    }

    private func sessionRow(_ s: SessionInfo) -> some View {
        let tz = session.me?.timeZone ?? .saoPaulo
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: (s.userAgent ?? "").contains("iPhone") ? "iphone" : "desktopcomputer")
                .foregroundStyle(Color.orvyaIcon)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(ProfileRules.describeUserAgent(s.userAgent)).lineLimit(1)
                    if s.current { StatusBadge(text: "Sessão atual", tone: .success) }
                }
                Text("\(s.ip ?? "IP desconhecido") · último acesso \(BR.relative(s.lastSeenAt)) · iniciada em \(BR.dateTime(s.createdAt, timeZone: tz))")
                    .font(.orvya(.caption))
                    .foregroundStyle(Color.graphite)
            }
            Spacer(minLength: 0)
            if !s.current {
                Button("Encerrar") { Task { await revoke([s.id]) } }
                    .buttonStyle(.borderless)
                    .disabled(runner.isRunning)
                    .font(.orvya(.subheadline))
            }
        }
    }

    private func load() async {
        state = await accountFetch(state) { try await session.auth.sessions() }
    }

    private func revoke(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        var failed: [APIError] = []
        for id in ids {
            let ok = await runner.run { _ in try await session.auth.revokeSession(id: id) }
            if !ok, let e = runner.error { failed.append(e) }
        }
        if failed.isEmpty {
            toasts.success(ids.count > 1 ? "As outras sessões foram encerradas." : "Sessão encerrada.")
        } else if failed.count < ids.count {
            toasts.info("\(ids.count - failed.count) de \(ids.count) sessões encerradas; \(failed.count == 1 ? "1 continua ativa" : "\(failed.count) continuam ativas").")
        } else {
            toasts.error(failed[0].userMessage)
        }
        await load()
    }

    private func linkApple() async {
        let password = applePassword
        applePassword = ""
        guard !password.isEmpty else {
            toasts.error("Informe sua senha atual.")
            return
        }
        do {
            let start = try await session.auth.appleAppStart()
            guard let credential = try await appleSignIn.request(nonce: start.nonce) else { return }
            let ok = await runner.run { _ in
                try await AccountProfileService(client: session.client).linkApple(identityToken: credential.identityToken, authorizationCode: credential.authorizationCode, password: password)
            }
            if ok {
                toasts.success("ID Apple conectado.")
                await session.refresh()
                await load()
            } else if let e = runner.error {
                toasts.error(e.fieldMessages["password"] ?? e.userMessage)
            }
        } catch let e as APIError {
            toasts.error(e.userMessage)
        } catch {
            toasts.error(error.localizedDescription)
        }
    }

    private func unlinkApple() async {
        let password = applePassword
        applePassword = ""
        guard !password.isEmpty else {
            toasts.error("Informe sua senha atual.")
            return
        }
        let ok = await runner.run { _ in try await AccountProfileService(client: session.client).unlinkApple(password: password) }
        if ok {
            toasts.success("ID Apple desconectado.")
            await session.refresh()
        } else if let e = runner.error {
            toasts.error(e.fieldMessages["password"] ?? e.userMessage)
        }
    }

    private func unlinkGoogle() async {
        let password = googlePassword
        googlePassword = ""
        guard !password.isEmpty else {
            toasts.error("Informe sua senha atual.")
            return
        }
        let ok = await runner.run { _ in try await AccountProfileService(client: session.client).unlinkGoogle(password: password) }
        if ok {
            toasts.success("Conta Google desconectada.")
            await session.refresh()
        } else if let e = runner.error {
            toasts.error(e.fieldMessages["password"] ?? e.userMessage)
        }
    }
}

// MARK: - Privacidade

struct ProfilePrivacyView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL
    @State private var state: LoadState<PrivacySettings> = .idle
    @State private var runner = ActionRunner()

    var body: some View {
        AccountLoadView(state: state, retry: load) { p in
            Form {
                Group {
                    Section {
                        Text("O Orvya mede, sem cookie e sem pixel, quais campanhas trazem escritórios: guarda a origem do link pelo qual você chegou e, quando a medição estiver ligada, informa às plataformas de anúncio (Google, Meta e Microsoft) eventos como o cadastro e o pagamento, com o e-mail e o celular transformados em código irreversível.")
                            .font(.orvya(.footnote))
                            .foregroundStyle(Color.graphite)
                        Button("Política de Privacidade") {
                            if let url = URL(string: "https://orvya.net/privacidade") { openURL(url) }
                        }
                    }
                    Section {
                        Toggle("Não usar meus dados na medição de anúncios", isOn: Binding(get: { p.adMeasurementOptOut }, set: { v in Task { await save(v) } }))
                            .disabled(runner.isRunning)
                            .accessibilityIdentifier("profile.adOptOut")
                    } footer: {
                        if p.adMeasurementOptOut, let since = p.since {
                            Text("Escolha registrada em \(BR.dateTime(since, timeZone: session.me?.timeZone ?? .saoPaulo)). Vale para os envios a partir de agora.")
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
        }
        .navigationTitle("Privacidade")
        .navigationBarTitleDisplayMode(.inline)
        .task { if state.value == nil { state = .loading; await load() } }
    }

    private func load() async {
        state = await accountFetch(state) { try await AccountProfileService(client: session.client).privacy() }
    }

    private func save(_ optOut: Bool) async {
        await runner.perform(toasts, success: optOut ? "Seus dados não serão usados na medição de anúncios." : "Escolha salva.") { _ in
            let saved = try await AccountProfileService(client: session.client).updatePrivacy(adMeasurementOptOut: optOut)
            state = .loaded(saved)
        }
    }
}

// MARK: - Troca de escritório

struct SwitchTenantView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var switching: String?

    init() {}

    var body: some View {
        let me = session.me
        List {
            Group {
                Section {
                    ForEach(me?.memberships ?? []) { m in
                        Button {
                            Task { await choose(m) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(m.tenantName).foregroundStyle(Color.orvyaInk)
                                    if m.tenantStatus != "ACTIVE" {
                                        Text(Self.statusLabel(m.tenantStatus)).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                                    }
                                }
                                Spacer()
                                if switching == m.tenantId {
                                    ProgressView()
                                } else if m.tenantId == me?.tenant?.id {
                                    Image(systemName: "checkmark").foregroundStyle(Color.brandPrimary).accessibilityLabel("Atual")
                                }
                            }
                        }
                        .disabled(switching != nil || me?.impersonation != nil)
                        .accessibilityAddTraits(m.tenantId == me?.tenant?.id ? .isSelected : [])
                        .accessibilityIdentifier("switchTenant.\(m.tenantId)")
                    }
                } footer: {
                    if me?.impersonation != nil {
                        Text("Encerre a impersonação antes de trocar de escritório.")
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .navigationTitle("Trocar de escritório")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("account.lista")
    }

    static func statusLabel(_ s: String) -> String {
        ["TRIAL": "Em teste", "SUSPENDED": "Suspenso", "CANCELED": "Cancelado", "PENDING_PAYMENT": "Aguardando pagamento"][s] ?? s
    }

    private func choose(_ m: Me.MembershipSummary) async {
        guard m.tenantId != session.me?.tenant?.id else { return }
        switching = m.tenantId
        defer { switching = nil }
        do {
            try await session.switchTenant(m.tenantId)
            router.reset()
            toasts.success("Você está em \(m.tenantName).")
        } catch {
            toasts.error(error)
        }
    }
}
