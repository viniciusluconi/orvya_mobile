import OrvyaKit
import SwiftUI

/// Configurações › Acesso: Usuários e Clientes (portal, com o plano `customerPortal`).
struct AdminAccessView: View {
    @Environment(SessionStore.self) private var session
    @State private var section = 0

    var body: some View {
        let portal = session.me?.feature("customerPortal") != false
        VStack(spacing: 0) {
            if portal {
                Picker("Tipo de acesso", selection: $section) {
                    Text("Usuários").tag(0)
                    Text("Clientes").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .accessibilityIdentifier("admin.access.section")
            }
            if portal && section == 1 {
                AdminPortalClientsList()
            } else {
                AdminMembersList()
            }
        }
        // Mesmo fundo da lista agrupada, para o seletor não ficar numa faixa de outra cor.
        .background(Color.orvyaCanvas)
        .navigationTitle("Acesso")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Ação em lote sobre os itens marcados (só nos que a aceitam, como o `BulkTable` do web).
struct AccountBulkAction<Item: Identifiable>: Identifiable {
    let id: String
    let label: String
    let destructive: Bool
    let confirmation: String?
    let applies: (Item) -> Bool
}

// MARK: - Usuários

struct AdminMembersList: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var state: LoadState<[OfficeMember]> = .idle
    @State private var usage: OfficeUsage?
    @State private var query = ""
    @State private var activeOnly = false
    @State private var form: MemberFormTarget?
    @State private var confirmDeactivate: OfficeMember?
    @State private var confirmDelete: OfficeMember?
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive
    @State private var pendingBulk: AccountBulkAction<OfficeMember>?
    @State private var runner = ActionRunner()

    enum MemberFormTarget: Identifiable {
        case new
        case edit(OfficeMember)
        var id: String {
            switch self {
            case .new: "new"
            case let .edit(m): m.id
            }
        }
    }

    private var service: OfficeAdminService { OfficeAdminService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    private var bulkActions: [AccountBulkAction<OfficeMember>] {
        [
            AccountBulkAction<OfficeMember>(id: "resend", label: "Reenviar convites", destructive: false, confirmation: nil) { $0.canResend },
            AccountBulkAction<OfficeMember>(id: "deactivate", label: "Desativar usuários", destructive: true,
                              confirmation: "O acesso ao escritório e as sessões dos usuários selecionados serão encerrados.") { $0.canDeactivate },
            AccountBulkAction<OfficeMember>(id: "reactivate", label: "Reativar usuários", destructive: false, confirmation: nil) { $0.canReactivate },
            AccountBulkAction<OfficeMember>(id: "delete", label: "Excluir usuários", destructive: true,
                              confirmation: "Os vínculos com o escritório serão removidos. Registros serão mantidos e responsabilidades transferidas para um administrador.") { $0.canDelete },
        ]
    }

    var body: some View {
        let seats = usage?.seats
        AccountLoadView(state: state, retry: load) { members in
            List(selection: $selection) {
                Group {
                    Section {
                        Toggle("Apenas ativos", isOn: $activeOnly)
                        if let seats {
                            LabeledContent("Vagas", value: "\(seats.used) de \(Int(seats.max)) \(seats.max == 1 ? "usuário" : "usuários")")
                            if !seats.hasAvailable {
                                Text("Para adicionar mais usuários, é preciso um plano com mais vagas. Fale com o administrador da assinatura.")
                                    .font(.orvya(.footnote)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section {
                        if members.isEmpty {
                            Text("Nenhum usuário encontrado").foregroundStyle(.secondary)
                        }
                        ForEach(members) { m in
                            // Botão em vez de onTapGesture: o gesto de toque bloqueava a seleção da linha no modo de edição.
                            Group {
                                if editMode.isEditing || readOnly {
                                    row(m)
                                } else {
                                    Button { form = .edit(m) } label: { row(m) }
                                        .foregroundStyle(Color.orvyaInk)
                                }
                            }
                                .tag(m.id)
                                // Ícones e cores das mesmas ações do menu de contexto, nas cores do Orvya.
                                .swipeActions(edge: .trailing) {
                                    if !readOnly {
                                        if m.canDelete {
                                            Button(role: .destructive) { confirmDelete = m } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                        }
                                        if m.canDeactivate {
                                            Button { confirmDeactivate = m } label: { Label("Desativar", systemImage: "person.fill.xmark") }
                                                .tint(Color.statusWarning)
                                        }
                                        if m.canReactivate {
                                            Button { Task { await setStatus(m, .active) } } label: { Label("Reativar", systemImage: "person.fill.checkmark") }
                                                .tint(Color.statusSuccess)
                                        }
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    if !readOnly, m.canResend {
                                        Button { Task { await resend(m) } } label: { Label("Reenviar convite", systemImage: "paperplane") }
                                            .tint(Color.brandPrimary)
                                    }
                                }
                                .contextMenu { menu(m) }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .environment(\.editMode, $editMode)
            .refreshable { await load() }
        }
        .orvyaSearch(text: $query, prompt: "Buscar usuário")
        .task(id: "\(query)|\(activeOnly)") {
            if state.value != nil { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard !Task.isCancelled else { return }
            if state.value == nil { state = .loading }
            await load()
        }
        .hidesTabBar(editMode.isEditing)
        .toolbar { toolbarContent }
        .sheet(item: $form) { target in
            switch target {
            case .new: AdminMemberFormSheet(member: nil) { Task { await load() } }
            case let .edit(m): AdminMemberFormSheet(member: m) { Task { await load() } }
            }
        }
        .confirmationDialog("Desativar usuário", isPresented: isPresent($confirmDeactivate), titleVisibility: .visible, presenting: confirmDeactivate) { m in
            Button("Desativar", role: .destructive) { Task { await setStatus(m, .inactive) } }
            Button("Cancelar", role: .cancel) {}
        } message: { m in
            Text("\(m.name) perderá o acesso ao escritório imediatamente e suas sessões serão encerradas. Os registros dele serão mantidos.")
        }
        .confirmationDialog("Excluir usuário do escritório", isPresented: isPresent($confirmDelete), titleVisibility: .visible, presenting: confirmDelete) { m in
            Button("Excluir usuário", role: .destructive) { Task { await remove(m) } }
            Button("Cancelar", role: .cancel) {}
        } message: { m in
            Text("Excluir o vínculo de \(m.name) agora? O acesso será encerrado imediatamente. Os registros serão mantidos e as responsabilidades serão transferidas para um administrador. O acesso a outros escritórios será preservado.")
        }
        .confirmationDialog(pendingBulk?.label ?? "", isPresented: isPresent($pendingBulk), titleVisibility: .visible, presenting: pendingBulk) { action in
            Button(action.label, role: Self.role(action)) { Task { await runBulk(action) } }
            Button("Cancelar", role: .cancel) {}
        } message: { action in
            Text(action.confirmation ?? "")
        }
    }

    /// Adicionar, Selecionar e o menu das ações em lote (fora do `body` para o compilador conferir os tipos a tempo).
    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) { Group {
            Button { form = .new } label: { Label("Adicionar usuário", systemImage: "person.badge.plus") }
                .disabled(readOnly || usage?.seats.hasAvailable == false)
                .accessibilityIdentifier("account.novo")
        }.orvyaHeaderTint() }
        ToolbarItem(placement: .topBarLeading) { Group {
            if !readOnly {
                Button(editMode == .active ? "OK" : "Selecionar") {
                    editMode = editMode == EditMode.active ? EditMode.inactive : EditMode.active
                    selection = []
                }
            }
        }.orvyaHeaderTint() }
        ToolbarItemGroup(placement: .bottomBar) {
            if editMode == .active {
                Menu("Ações (\(selection.count))") {
                    ForEach(bulkActions) { action in bulkButton(action) }
                }
                .disabled(selection.isEmpty || runner.isRunning)
            }
        }
    }

    private var selected: [OfficeMember] {
        (state.value ?? []).filter { selection.contains($0.id) }
    }

    private func row(_ m: OfficeMember) -> some View {
        HStack(spacing: 12) {
            AvatarView(name: m.name, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(m.name).font(.orvya(.body, weight: .semibold)).lineLimit(1)
                    if m.isMe { Text("(você)").foregroundStyle(.secondary) }
                }
                Text(m.email).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1)
                Text([m.accessProfile?.label ?? m.profile, m.extraAccess.nilIfBlank].compactMap { $0 }.joined(separator: " · "))
                    .font(.orvya(.caption))
                if m.memberStatus == .invited, let exp = m.inviteExpiresAt {
                    Text(m.inviteExpired() ? "Convite expirado" : "Válido até \(BR.date(exp, timeZone: session.me?.timeZone ?? .saoPaulo))")
                        .font(.orvya(.caption2)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            StatusBadge(text: m.memberStatus?.label ?? m.status, tone: m.memberStatus == .active ? .success : m.memberStatus == .invited ? .warning : .neutral)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("admin.member.\(m.email)")
    }

    @ViewBuilder
    private func menu(_ m: OfficeMember) -> some View {
        if !readOnly {
            Button { form = .edit(m) } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
            if m.canResend { Button { Task { await resend(m) } } label: { Label("Reenviar convite", systemImage: "paperplane") } }
            if m.canDeactivate { Button(role: .destructive) { confirmDeactivate = m } label: { DestructiveLabel("Desativar", systemImage: "person.fill.xmark") } }
            if m.canReactivate { Button { Task { await setStatus(m, .active) } } label: { Label("Reativar", systemImage: "person.fill.checkmark") } }
            if m.canDelete { Button(role: .destructive) { confirmDelete = m } label: { DestructiveLabel("Excluir usuário", systemImage: OrvyaIcon.delete) } }
        }
    }

    private func load() async {
        let q = query
        let only = activeOnly
        state = await accountFetch(state) { try await service.members(query: q, activeOnly: only) }
        usage = try? await service.usage()
    }

    private func setStatus(_ m: OfficeMember, _ status: MemberStatus) async {
        let ok = await runner.perform(toasts, success: status == .active ? "Acesso reativado." : "Acesso desativado. As sessões do usuário foram encerradas.") { _ in
            _ = try await service.updateMember(id: m.id, MemberUpdate(status: status))
        }
        if ok { await load(); await session.refresh() }
    }

    private func resend(_ m: OfficeMember) async {
        await runner.perform(toasts, success: "Convite reenviado.") { _ in try await service.resendInvite(memberId: m.id) }
        await load()
    }

    private func remove(_ m: OfficeMember) async {
        let ok = await runner.perform(toasts, success: "Usuário excluído do escritório.") { _ in try await service.removeMember(id: m.id) }
        if ok { await load() }
    }

    /// Ação do menu em lote com a quantidade a que se aplica (fora do `body` para o compilador conferir os tipos a tempo).
    private func bulkButton(_ action: AccountBulkAction<OfficeMember>) -> some View {
        let count: Int = selected.filter(action.applies).count
        let role: ButtonRole? = Self.role(action)
        let title: String = "\(action.label) (\(count))"
        return Button(title, role: role) {
            if action.confirmation != nil {
                pendingBulk = action
            } else {
                Task { await runBulk(action) }
            }
        }
        .disabled(count == 0)
    }

    private static func role(_ action: AccountBulkAction<OfficeMember>) -> ButtonRole? {
        action.destructive ? ButtonRole.destructive : nil
    }

    private func runBulk(_ action: AccountBulkAction<OfficeMember>) async {
        let targets = selected.filter(action.applies)
        var failures: [String] = []
        for m in targets {
            let ok = await runner.run { _ in
                switch action.id {
                case "resend": try await service.resendInvite(memberId: m.id)
                case "deactivate": _ = try await service.updateMember(id: m.id, MemberUpdate(status: .inactive))
                case "reactivate": _ = try await service.updateMember(id: m.id, MemberUpdate(status: .active))
                default: try await service.removeMember(id: m.id)
                }
            }
            if !ok { failures.append(runner.error?.userMessage ?? APIError.genericMessage) }
        }
        accountBulkToast(toasts, done: targets.count - failures.count, total: targets.count, failure: failures.first)
        selection = []
        editMode = .inactive
        await load()
    }
}

@MainActor
func accountBulkToast(_ toasts: ToastCenter, done: Int, total: Int, failure: String?) {
    if failure == nil {
        toasts.success(done == 1 ? "1 item atualizado." : "\(done) itens atualizados.")
    } else if done > 0 {
        toasts.info("\(done) de \(total) concluídos. \(failure ?? "")")
    } else {
        toasts.error(failure ?? APIError.genericMessage)
    }
}

/// Adicionar usuário (convite) ou editar perfil e acessos.
struct AdminMemberFormSheet: View {
    let member: OfficeMember?
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var profile: AccessProfile = .collaborator
    @State private var isAdmin = false
    @State private var financial = false
    @State private var honoraries = false
    @State private var runner = ActionRunner()
    @State private var filled = false

    var body: some View {
        let info = AccessProfileInfo.of(profile)
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Nome", text: $name)
                            .textInputAutocapitalization(.words)
                            .disabled(member != nil)
                            .accessibilityIdentifier("admin.member.name")
                        FieldErrorText(message: runner.message(for: "name"))
                        TextField("E-mail", text: $email)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .disabled(member != nil)
                            .accessibilityIdentifier("admin.member.email")
                        FieldErrorText(message: runner.message(for: "email"))
                    } footer: {
                        if member != nil { Text("O próprio usuário altera o nome no perfil.") }
                    }
                    Section {
                        Picker("Perfil de acesso", selection: $profile) {
                            ForEach(AccessProfile.allCases, id: \.self) { p in Text(p.label).tag(p) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                        FieldErrorText(message: runner.message(for: "profile"))
                    } header: {
                        Text("Perfil de acesso")
                    }
                    Section {
                        Text("\(profile.label) — \(info.usage)").font(.orvya(.footnote))
                        LabeledContent("Nível de permissões", value: info.level).font(.orvya(.footnote))
                        ForEach(info.can, id: \.self) { Label($0, systemImage: "checkmark").font(.orvya(.footnote)) }
                        ForEach(info.cannot, id: \.self) { Label($0, systemImage: "xmark").font(.orvya(.footnote)).foregroundStyle(Color.statusDanger) }
                    }
                    Section {
                        if profile != .collaborator {
                            Toggle(isOn: $isAdmin) {
                                VStack(alignment: .leading) {
                                    Text("Administrador do escritório")
                                    Text("Pode configurar o Orvya, criar usuários e editar perfis de acesso.").font(.orvya(.caption)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        FieldErrorText(message: runner.message(for: "isAdmin"))
                        Toggle(isOn: $financial) {
                            VStack(alignment: .leading) {
                                Text("Acesso ao módulo financeiro")
                                Text("Lançamentos, faturas, fluxo de caixa, contas e centros de custo.").font(.orvya(.caption)).foregroundStyle(.secondary)
                            }
                        }
                        Toggle(isOn: $honoraries) {
                            VStack(alignment: .leading) {
                                Text("Acesso aos honorários fora do módulo financeiro")
                                Text("Honorários nos contatos e na aba Honorários do Financeiro.").font(.orvya(.caption)).foregroundStyle(.secondary)
                            }
                        }
                    } footer: {
                        if member == nil { Text("O convite chega por e-mail e vale por 7 dias.") }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(member == nil ? "Adicionar usuário" : "Editar usuário")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(member == nil ? "Enviar convite" : "Salvar",
                               isEnabled: !(member == nil && (name.trimmingCharacters(in: .whitespaces).count < 2 || email.isEmpty)),
                               isLoading: runner.isRunning, identifier: "account.salvar") {
                Task { await save() }
            }
            .onAppear {
                guard !filled else { return }
                filled = true
                if let m = member {
                    name = m.name
                    email = m.email
                    profile = m.accessProfile ?? .collaborator
                    isAdmin = m.isAdmin
                    financial = m.canAccessFinancial
                    honoraries = m.canAccessHonoraries
                }
            }
        }
    }

    private func save() async {
        let svc = OfficeAdminService(client: session.client)
        let success = member == nil ? "Convite enviado para \(email.trimmingCharacters(in: .whitespaces))." : "Usuário atualizado."
        let ok = await runner.perform(toasts, success: success) { _ in
            if let m = member {
                _ = try await svc.updateMember(id: m.id, MemberUpdate(profile: profile, isAdmin: isAdmin, canAccessFinancial: financial, canAccessHonoraries: honoraries))
            } else {
                _ = try await svc.invite(MemberInvite(name: name, email: email, profile: profile, isAdmin: isAdmin, canAccessFinancial: financial, canAccessHonoraries: honoraries))
            }
        }
        if ok {
            if member?.userId == session.me?.user.id { await session.refresh() }
            onSaved()
            dismiss()
        }
    }
}

// MARK: - Clientes do portal

struct AdminPortalClientsList: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var state: LoadState<[OfficeMember]> = .idle
    @State private var query = ""
    @State private var adding = false
    @State private var confirmDeactivate: OfficeMember?
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive
    @State private var pendingBulk: AccountBulkAction<OfficeMember>?
    @State private var runner = ActionRunner()

    private var service: OfficeAdminService { OfficeAdminService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    private var bulkActions: [AccountBulkAction<OfficeMember>] {
        [
            AccountBulkAction<OfficeMember>(id: "resend", label: "Reenviar convites", destructive: false, confirmation: nil) { $0.canResend },
            AccountBulkAction<OfficeMember>(id: "deactivate", label: "Desativar acessos", destructive: true, confirmation: "Os clientes selecionados perderão o acesso ao Portal do Cliente.") { $0.status != "INACTIVE" },
            AccountBulkAction<OfficeMember>(id: "reactivate", label: "Reativar acessos", destructive: false, confirmation: nil) { $0.canReactivate },
        ]
    }

    var body: some View {
        AccountLoadView(state: state, retry: load) { clients in
            List(selection: $selection) {
                Group {
                    Section {
                        if clients.isEmpty {
                            EmptyStateView(title: "Nenhum cliente no portal", message: "Convide clientes para acompanharem processos, documentos e faturas pelo portal.", systemImage: "person.crop.rectangle")
                                .listRowBackground(Color.clear)
                        }
                        ForEach(clients) { c in
                            row(c)
                                .tag(c.id)
                                .swipeActions(edge: .trailing) {
                                    if !readOnly {
                                        if c.status != "INACTIVE" {
                                            Button(role: .destructive) { confirmDeactivate = c } label: { Label("Desativar", systemImage: "person.fill.xmark") }
                                        }
                                        if c.canReactivate {
                                            Button { Task { await setStatus(c, .active) } } label: { Label("Reativar", systemImage: "person.fill.checkmark") }
                                                .tint(Color.statusSuccess)
                                        }
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    if !readOnly, c.canResend {
                                        Button { Task { await resend(c) } } label: { Label("Reenviar convite", systemImage: "paperplane") }
                                            .tint(Color.brandPrimary)
                                    }
                                }
                                .contextMenu {
                                    if !readOnly {
                                        if c.canResend { Button { Task { await resend(c) } } label: { Label("Reenviar convite", systemImage: "paperplane") } }
                                        if c.status != "INACTIVE" { Button(role: .destructive) { confirmDeactivate = c } label: { DestructiveLabel("Desativar acesso", systemImage: "person.fill.xmark") } }
                                        if c.canReactivate { Button { Task { await setStatus(c, .active) } } label: { Label("Reativar acesso", systemImage: "person.fill.checkmark") } }
                                    }
                                }
                        }
                    } footer: {
                        Text("Clientes do portal não ocupam vagas de usuário.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .environment(\.editMode, $editMode)
            .refreshable { await load() }
        }
        .orvyaSearch(text: $query, prompt: "Buscar cliente")
        .task(id: query) {
            if state.value != nil { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard !Task.isCancelled else { return }
            if state.value == nil { state = .loading }
            await load()
        }
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Group {
                Button { adding = true } label: { Label("Adicionar cliente", systemImage: "plus") }
                    .disabled(readOnly)
                    .accessibilityIdentifier("account.novoCliente")
            }.orvyaHeaderTint() }
            ToolbarItem(placement: .topBarLeading) { Group {
                if !readOnly {
                    Button(editMode == .active ? "OK" : "Selecionar") {
                        editMode = editMode == EditMode.active ? EditMode.inactive : EditMode.active
                        selection = []
                    }
                }
            }.orvyaHeaderTint() }
            ToolbarItemGroup(placement: .bottomBar) {
                if editMode == .active {
                    Menu("Ações (\(selection.count))") {
                        ForEach(bulkActions) { action in bulkButton(action) }
                    }
                    .disabled(selection.isEmpty || runner.isRunning)
                }
            }
        }
        .sheet(isPresented: $adding) { AdminPortalClientSheet { Task { await load() } } }
        .confirmationDialog("Desativar acesso ao portal", isPresented: isPresent($confirmDeactivate), titleVisibility: .visible, presenting: confirmDeactivate) { c in
            Button("Desativar", role: .destructive) { Task { await setStatus(c, .inactive) } }
            Button("Cancelar", role: .cancel) {}
        } message: { c in
            Text("\(c.displayName) perderá o acesso ao Portal do Cliente.")
        }
        .confirmationDialog(pendingBulk?.label ?? "", isPresented: isPresent($pendingBulk), titleVisibility: .visible, presenting: pendingBulk) { action in
            Button(action.label, role: Self.role(action)) { Task { await runBulk(action) } }
            Button("Cancelar", role: .cancel) {}
        } message: { action in
            Text(action.confirmation ?? "")
        }
    }

    private var selected: [OfficeMember] { (state.value ?? []).filter { selection.contains($0.id) } }

    private func row(_ c: OfficeMember) -> some View {
        let tz = session.me?.timeZone ?? .saoPaulo
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(c.displayName).font(.orvya(.body, weight: .semibold)).lineLimit(1)
                Text(c.email).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1)
                Text("Último acesso: \(c.lastLoginAt.map { BR.date($0, timeZone: tz) } ?? "—") · Convidado em \(BR.date(c.createdAt, timeZone: tz))")
                    .font(.orvya(.caption2)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            StatusBadge(text: c.memberStatus?.label ?? c.status, tone: c.memberStatus == .active ? .success : c.memberStatus == .invited ? .warning : .neutral)
        }
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        let q = query
        state = await accountFetch(state) { try await service.portalClients(query: q) }
    }

    private func setStatus(_ c: OfficeMember, _ status: MemberStatus) async {
        await runner.perform(toasts, success: status == .active ? "Acesso reativado." : "Acesso desativado.") { _ in
            try await service.setPortalClientStatus(id: c.id, status)
        }
        await load()
    }

    private func resend(_ c: OfficeMember) async {
        await runner.perform(toasts, success: "Convite reenviado.") { _ in try await service.resendPortalInvite(id: c.id) }
        await load()
    }

    /// Ação do menu em lote com a quantidade a que se aplica (fora do `body` para o compilador conferir os tipos a tempo).
    private func bulkButton(_ action: AccountBulkAction<OfficeMember>) -> some View {
        let count: Int = selected.filter(action.applies).count
        let role: ButtonRole? = Self.role(action)
        let title: String = "\(action.label) (\(count))"
        return Button(title, role: role) {
            if action.confirmation != nil {
                pendingBulk = action
            } else {
                Task { await runBulk(action) }
            }
        }
        .disabled(count == 0)
    }

    private static func role(_ action: AccountBulkAction<OfficeMember>) -> ButtonRole? {
        action.destructive ? ButtonRole.destructive : nil
    }

    private func runBulk(_ action: AccountBulkAction<OfficeMember>) async {
        let targets = selected.filter(action.applies)
        var failures: [String] = []
        for c in targets {
            let ok = await runner.run { _ in
                switch action.id {
                case "resend": try await service.resendPortalInvite(id: c.id)
                case "deactivate": try await service.setPortalClientStatus(id: c.id, .inactive)
                default: try await service.setPortalClientStatus(id: c.id, .active)
                }
            }
            if !ok { failures.append(runner.error?.userMessage ?? APIError.genericMessage) }
        }
        accountBulkToast(toasts, done: targets.count - failures.count, total: targets.count, failure: failures.first)
        selection = []
        editMode = .inactive
        await load()
    }
}

/// Convidar um cliente ao portal: escolhe o contato (o e-mail dele vem preenchido) e envia o convite.
struct AdminPortalClientSheet: View {
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var contact: SuggestOption?
    @State private var email = ""
    @State private var manual = false
    @State private var looking = false
    @State private var runner = ActionRunner()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        EntityPicker(title: "Cliente", type: .client, selection: $contact, placeholder: "Encontre um cliente")
                        FieldErrorText(message: runner.message(for: "contactId"))
                        HStack {
                            TextField("E-mail", text: Binding(get: { email }, set: { email = $0; manual = true }))
                                .keyboardType(.emailAddress)
                                .textContentType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .accessibilityIdentifier("admin.portal.email")
                            if looking { ProgressView() }
                        }
                        FieldErrorText(message: runner.message(for: "email"))
                    } footer: {
                        Text("O cliente recebe por e-mail o link para criar a senha.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Convidar cliente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Enviar convite", isEnabled: !looking && contact != nil && !email.trimmingCharacters(in: .whitespaces).isEmpty,
                               isLoading: runner.isRunning, identifier: "account.salvar") {
                Task { await save() }
            }
            .presentationDetents([.medium, .large])
            .onChange(of: contact) { _, c in
                manual = false
                email = ""
                guard let c else { return }
                Task {
                    looking = true
                    defer { looking = false }
                    let found = try? await OfficeAdminService(client: session.client).contactFirstEmail(contactId: c.id)
                    if contact?.id == c.id, !manual { email = found ?? "" }
                }
            }
        }
    }

    private func save() async {
        guard let contact else { return }
        let address = email.trimmingCharacters(in: .whitespaces)
        let ok = await runner.perform(toasts, success: "Convite enviado para \(address).") { _ in
            _ = try await OfficeAdminService(client: session.client).invitePortalClient(contactId: contact.id, email: address)
        }
        if ok {
            onSaved()
            dismiss()
        }
    }
}
