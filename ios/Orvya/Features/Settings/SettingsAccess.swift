import OrvyaKit
import SwiftUI

/// Configurações › Acesso: usuários do escritório (convites, perfil de acesso, permissões financeiras, desativar) e,
/// com o plano `customerPortal`, os clientes do portal.
struct CfgAccessScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var section = 0
    @State private var addingMember = false
    @State private var addingClient = false
    @State private var reload = 0

    var body: some View {
        let portal = session.me?.feature("customerPortal") != false
        let readOnly = session.me?.isReadOnly == true
        VStack(spacing: 0) {
            if portal {
                OTabs(selection: $section, tabs: [(0, "Usuários"), (1, "Clientes")])
                    .background(Color.oBackground)
                    .accessibilityIdentifier("settings.access.section")
            }
            if portal && section == 1 {
                CfgPortalClientsList(reload: reload)
            } else {
                CfgMembersList(reload: reload)
            }
        }
        .navigationTitle("Acesso")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if portal && section == 1 { addingClient = true } else { addingMember = true }
                } label: { IconView(.userPlus, size: 20) }
                .disabled(readOnly)
                .accessibilityLabel(portal && section == 1 ? "Convidar cliente" : "Adicionar usuário")
                .accessibilityIdentifier("settings.access.add")
            }
        }
        .sheet(isPresented: $addingMember) { CfgMemberFormSheet(member: nil) { reload += 1 } }
        .sheet(isPresented: $addingClient) { CfgPortalClientSheet { reload += 1 } }
    }
}

// MARK: - Usuários

private struct CfgMembersList: View {
    let reload: Int

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var members: LoadState<[OfficeMember]> = .idle
    @State private var usage: OfficeUsage?
    @State private var query = ""
    @State private var activeOnly = false
    @State private var editing: OfficeMember?
    @State private var confirmDeactivate: OfficeMember?
    @State private var confirmDelete: OfficeMember?
    @State private var runner = ActionRunner()

    private var service: OfficeAdminService { OfficeAdminService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        List {
            header
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.oBackground)
            rows
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.oBackground)
        .refreshable { await load() }
        .task(id: "\(query)|\(activeOnly)|\(reload)") {
            if members.value != nil { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard !Task.isCancelled else { return }
            await load()
        }
        .sheet(item: $editing) { m in CfgMemberFormSheet(member: m) { Task { await load() } } }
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
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            OSearchField(text: $query, placeholder: "Buscar usuário", identifier: "settings.members.search")
            HStack(spacing: OSpace.sm) {
                OChip(title: "Apenas ativos", icon: .userCheck, isSelected: activeOnly) { activeOnly.toggle() }
                Spacer()
                if let seats = usage?.seats {
                    Text("\(seats.used) de \(BR.integer(Int(seats.max))) \(seats.max == 1 ? "vaga" : "vagas")")
                        .font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted)
                }
            }
            if let seats = usage?.seats, !seats.hasAvailable {
                OBanner("Todas as vagas de usuário do plano estão ocupadas. Para convidar alguém, desative um usuário ou fale com o administrador da assinatura.",
                        tone: .warning)
            }
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.md)
    }

    @ViewBuilder
    private var rows: some View {
        switch members {
        case .idle, .loading:
            OSkeletonList().listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await load() }
                .frame(minHeight: 320).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .loaded(list):
            if list.isEmpty {
                OEmptyState(icon: .users, title: "Nenhum usuário encontrado")
                    .frame(minHeight: 280).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            }
            ForEach(list) { m in
                Button { if !readOnly { editing = m } } label: { CfgMemberRow(member: m, timeZone: session.acctTimeZone) }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                    .listRowBackground(Color.oBackground)
                    .listRowSeparatorTint(Color.oBorderSubtle)
                    .swipeActions(edge: .trailing) { trailingSwipe(m) }
                    .swipeActions(edge: .leading) {
                        if !readOnly, m.canResend {
                            Button { Task { await resend(m) } } label: { Label("Reenviar convite", icon: .paperPlane) }
                                .tint(Color.oPrimary)
                        }
                    }
                    .contextMenu { menu(m) }
            }
        }
    }

    @ViewBuilder
    private func trailingSwipe(_ m: OfficeMember) -> some View {
        if !readOnly {
            if m.canDelete {
                Button(role: .destructive) { confirmDelete = m } label: { Label("Excluir", icon: .trashAlt) }
            }
            if m.canDeactivate {
                Button { confirmDeactivate = m } label: { Label("Desativar", icon: .userSlash) }.tint(Color.oWarning)
            }
            if m.canReactivate {
                Button { Task { await setStatus(m, .active) } } label: { Label("Reativar", icon: .userCheck) }.tint(Color.oSuccess)
            }
        }
    }

    @ViewBuilder
    private func menu(_ m: OfficeMember) -> some View {
        if !readOnly {
            Button { editing = m } label: { Label("Editar", icon: .edit) }
            if m.canResend { Button { Task { await resend(m) } } label: { Label("Reenviar convite", icon: .paperPlane) } }
            if m.canReactivate { Button { Task { await setStatus(m, .active) } } label: { Label("Reativar", icon: .userCheck) } }
            if m.canDeactivate { Button(role: .destructive) { confirmDeactivate = m } label: { Label("Desativar", icon: .userSlash) } }
            if m.canDelete { Button(role: .destructive) { confirmDelete = m } label: { Label("Excluir usuário", icon: .trashAlt) } }
        }
    }

    private func load() async {
        let svc = service
        let q = query
        let only = activeOnly
        do {
            members = .loaded(try await svc.members(query: q, activeOnly: only))
        } catch APIError.cancelled {
        } catch {
            if case .loaded = members, (error as? APIError)?.isNetwork == true { return }
            members = .failed(error)
        }
        usage = try? await svc.usage()
    }

    private func setStatus(_ m: OfficeMember, _ status: MemberStatus) async {
        let svc = service
        let ok = await runner.acctPerform(toasts, success: status == .active ? "Acesso reativado." : "Acesso desativado. As sessões do usuário foram encerradas.") { _ in
            _ = try await svc.updateMember(id: m.id, MemberUpdate(status: status))
        }
        if ok {
            MembersCache.shared.reset()
            await load()
        }
    }

    private func resend(_ m: OfficeMember) async {
        let svc = service
        await runner.acctPerform(toasts, success: "Convite reenviado.") { _ in try await svc.resendInvite(memberId: m.id) }
        await load()
    }

    private func remove(_ m: OfficeMember) async {
        let svc = service
        let ok = await runner.acctPerform(toasts, success: "Usuário excluído do escritório.") { _ in try await svc.removeMember(id: m.id) }
        if ok {
            MembersCache.shared.reset()
            await load()
        }
    }
}

/// Linha do usuário: avatar, nome (você), e-mail, perfil e acessos, convite e situação.
private struct CfgMemberRow: View {
    let member: OfficeMember
    let timeZone: TimeZone

    var body: some View {
        let m = member
        HStack(alignment: .center, spacing: OSpace.md) {
            OAvatar(name: m.name, size: 38)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(m.name).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(1)
                    if m.isMe { Text("(você)").font(.oSubheadline).foregroundStyle(Color.oTextMuted) }
                }
                Text(m.email).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
                Text([m.accessProfile?.label ?? m.profile, m.extraAccess.nilIfBlank].compactMap { $0 }.joined(separator: " · "))
                    .font(.oFootnote).foregroundStyle(Color.oText)
                if m.memberStatus == .invited, let exp = m.inviteExpiresAt {
                    Text(m.inviteExpired() ? "Convite expirado" : "Convite válido até \(BR.date(exp, timeZone: timeZone))")
                        .font(.oCaption).foregroundStyle(m.inviteExpired() ? Color.oDanger : Color.oTextSubtle)
                }
            }
            Spacer(minLength: 0)
            OBadge(m.memberStatus?.label ?? m.status, tone: CfgMemberTone.of(m.memberStatus))
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.member.\(m.email)")
    }
}

enum CfgMemberTone {
    static func of(_ status: MemberStatus?) -> OTone {
        switch status {
        case .active: .success
        case .invited: .warning
        default: .neutral
        }
    }
}

// MARK: - Formulário do usuário

/// Adicionar usuário (convite por e-mail, vale 7 dias) ou editar perfil e acessos.
struct CfgMemberFormSheet: View {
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
        let isNew = member == nil
        OFormSheet(isNew ? "Adicionar usuário" : "Editar usuário", confirmTitle: isNew ? "Convidar" : "Salvar", isSaving: runner.isRunning,
                   canConfirm: !(isNew && (name.trimmingCharacters(in: .whitespaces).count < 2 || email.isEmpty)),
                   error: generalError, onConfirm: { Task { await save() } }) {
            OFormSection {
                OTextField("Nome", text: $name, required: isNew, error: runner.message(for: "name"), autocapitalization: .words,
                           identifier: "settings.member.name")
                    .disabled(!isNew)
                OTextField("E-mail", text: $email, required: isNew, error: runner.message(for: "email"), keyboard: .emailAddress,
                           contentType: .emailAddress, autocapitalization: .never, identifier: "settings.member.email")
                    .disabled(!isNew)
                if !isNew { AcctFootnote("O próprio usuário altera o nome no perfil.") }
            }
            OFormSection("Perfil de acesso") {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(AccessProfile.allCases, id: \.self) { p in
                        ProfRadio(title: p.label, isOn: profile == p) { profile = p }
                    }
                }
                if let e = runner.message(for: "profile") { Text(e).font(.oFootnote).foregroundStyle(Color.oDanger) }
                CfgProfileInfoCard(profile: profile)
            }
            OFormSection("Permissões") {
                if profile != .collaborator {
                    OToggleRow("Administrador do escritório", subtitle: "Pode configurar o Orvya, criar usuários e editar perfis de acesso.",
                               isOn: $isAdmin)
                    if let e = runner.message(for: "isAdmin") { Text(e).font(.oFootnote).foregroundStyle(Color.oDanger) }
                    ODivider()
                }
                OToggleRow("Acesso ao módulo financeiro", subtitle: "Lançamentos, faturas, fluxo de caixa, contas e centros de custo.", isOn: $financial)
                ODivider()
                OToggleRow("Acesso aos honorários fora do módulo financeiro", subtitle: "Honorários nos contatos e na aba Honorários do Financeiro.",
                           isOn: $honoraries)
                if isNew { AcctFootnote("O convite chega por e-mail e vale por 7 dias.") }
            }
        }
        .onAppear(perform: fill)
    }

    private var generalError: String? {
        guard let e = runner.error, e.fieldMessages.isEmpty else { return nil }
        return e.userMessage
    }

    private func fill() {
        guard !filled else { return }
        filled = true
        guard let m = member else { return }
        name = m.name
        email = m.email
        profile = m.accessProfile ?? .collaborator
        isAdmin = m.isAdmin
        financial = m.canAccessFinancial
        honoraries = m.canAccessHonoraries
    }

    private func save() async {
        let svc = OfficeAdminService(client: session.client)
        let target = member
        let input = MemberInvite(name: name, email: email, profile: profile, isAdmin: isAdmin, canAccessFinancial: financial, canAccessHonoraries: honoraries)
        let update = MemberUpdate(profile: profile, isAdmin: isAdmin, canAccessFinancial: financial, canAccessHonoraries: honoraries)
        let ok = await runner.run { _ in
            if let target {
                _ = try await svc.updateMember(id: target.id, update)
            } else {
                _ = try await svc.invite(input)
            }
        }
        guard ok else { return }
        toasts.success(target == nil ? "Convite enviado para \(email.trimmingCharacters(in: .whitespaces))." : "Usuário atualizado.")
        MembersCache.shared.reset()
        if target?.userId == session.me?.user.id { await session.refresh() }
        onSaved()
        dismiss()
    }
}

/// Painel explicativo do perfil de acesso (o que pode e o que não pode), como `admin/profiles.ts`.
private struct CfgProfileInfoCard: View {
    let profile: AccessProfile

    var body: some View {
        let info = AccessProfileInfo.of(profile)
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack {
                Text(profile.label).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                Spacer()
                OBadge("Nível \(info.level)", tone: .primary, style: .outline)
            }
            Text(info.usage).font(.oFootnote).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
            ForEach(info.can, id: \.self) { item in
                HStack(alignment: .top, spacing: 6) {
                    IconView(.check, size: 14).foregroundStyle(Color.oSuccess).padding(.top, 2)
                    Text(item).font(.oFootnote).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(info.cannot, id: \.self) { item in
                HStack(alignment: .top, spacing: 6) {
                    IconView(.times, size: 14).foregroundStyle(Color.oDanger).padding(.top, 2)
                    Text(item).font(.oFootnote).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(OSpace.md)
        .background(Color.oSubtle.opacity(0.6), in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
    }
}

// MARK: - Clientes do portal

private struct CfgPortalClientsList: View {
    let reload: Int

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var clients: LoadState<[OfficeMember]> = .idle
    @State private var query = ""
    @State private var confirmDeactivate: OfficeMember?
    @State private var runner = ActionRunner()

    private var service: OfficeAdminService { OfficeAdminService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OSearchField(text: $query, placeholder: "Buscar cliente", identifier: "settings.clients.search")
                AcctFootnote("Clientes do portal acompanham processos, documentos e faturas. Eles não ocupam vagas de usuário.")
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.md)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.oBackground)
            rows
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.oBackground)
        .refreshable { await load() }
        .task(id: "\(query)|\(reload)") {
            if clients.value != nil { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard !Task.isCancelled else { return }
            await load()
        }
        .confirmationDialog("Desativar acesso ao portal", isPresented: isPresent($confirmDeactivate), titleVisibility: .visible, presenting: confirmDeactivate) { c in
            Button("Desativar", role: .destructive) { Task { await setStatus(c, .inactive) } }
            Button("Cancelar", role: .cancel) {}
        } message: { c in
            Text("\(c.displayName) perderá o acesso ao Portal do Cliente.")
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch clients {
        case .idle, .loading:
            OSkeletonList().listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await load() }
                .frame(minHeight: 320).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .loaded(list):
            if list.isEmpty {
                OEmptyState(icon: .addressBook, title: "Nenhum cliente no portal",
                            message: "Convide clientes para acompanharem processos, documentos e faturas pelo portal.")
                    .frame(minHeight: 280).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            }
            ForEach(list) { c in
                CfgClientRow(client: c, timeZone: session.acctTimeZone)
                    .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                    .listRowBackground(Color.oBackground)
                    .listRowSeparatorTint(Color.oBorderSubtle)
                    .swipeActions(edge: .trailing) {
                        if !readOnly {
                            if c.status != "INACTIVE" {
                                Button(role: .destructive) { confirmDeactivate = c } label: { Label("Desativar", icon: .userSlash) }
                            }
                            if c.canReactivate {
                                Button { Task { await setStatus(c, .active) } } label: { Label("Reativar", icon: .userCheck) }.tint(Color.oSuccess)
                            }
                        }
                    }
                    .swipeActions(edge: .leading) {
                        if !readOnly, c.canResend {
                            Button { Task { await resend(c) } } label: { Label("Reenviar convite", icon: .paperPlane) }.tint(Color.oPrimary)
                        }
                    }
                    .contextMenu {
                        if !readOnly {
                            if c.canResend { Button { Task { await resend(c) } } label: { Label("Reenviar convite", icon: .paperPlane) } }
                            if c.canReactivate { Button { Task { await setStatus(c, .active) } } label: { Label("Reativar acesso", icon: .userCheck) } }
                            if c.status != "INACTIVE" {
                                Button(role: .destructive) { confirmDeactivate = c } label: { Label("Desativar acesso", icon: .userSlash) }
                            }
                        }
                    }
            }
        }
    }

    private func load() async {
        let svc = service
        let q = query
        do {
            clients = .loaded(try await svc.portalClients(query: q))
        } catch APIError.cancelled {
        } catch {
            if case .loaded = clients, (error as? APIError)?.isNetwork == true { return }
            clients = .failed(error)
        }
    }

    private func setStatus(_ c: OfficeMember, _ status: MemberStatus) async {
        let svc = service
        await runner.acctPerform(toasts, success: status == .active ? "Acesso reativado." : "Acesso desativado.") { _ in
            try await svc.setPortalClientStatus(id: c.id, status)
        }
        await load()
    }

    private func resend(_ c: OfficeMember) async {
        let svc = service
        await runner.acctPerform(toasts, success: "Convite reenviado.") { _ in try await svc.resendPortalInvite(id: c.id) }
        await load()
    }
}

private struct CfgClientRow: View {
    let client: OfficeMember
    let timeZone: TimeZone

    var body: some View {
        let c = client
        HStack(spacing: OSpace.md) {
            OAvatar(name: c.displayName, size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(c.displayName).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(1)
                Text(c.email).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
                Text("Último acesso: \(c.lastLoginAt.map { BR.date($0, timeZone: timeZone) } ?? "—") · Convidado em \(BR.date(c.createdAt, timeZone: timeZone))")
                    .font(.oCaption).foregroundStyle(Color.oTextSubtle)
            }
            Spacer(minLength: 0)
            OBadge(c.memberStatus?.label ?? c.status, tone: CfgMemberTone.of(c.memberStatus))
        }
        .padding(.vertical, OSpace.md)
        .accessibilityElement(children: .combine)
    }
}

/// Convidar um cliente ao portal: escolhe o contato (o e-mail dele vem preenchido) e envia o convite.
private struct CfgPortalClientSheet: View {
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var contact: PickedEntity?
    @State private var email = ""
    @State private var looking = false
    @State private var runner = ActionRunner()

    var body: some View {
        OFormSheet("Convidar cliente", confirmTitle: "Convidar", isSaving: runner.isRunning,
                   canConfirm: !looking && contact != nil && !email.trimmingCharacters(in: .whitespaces).isEmpty,
                   error: generalError, onConfirm: { Task { await save() } }) {
            OEntityField("Cliente", type: .client, selection: $contact, placeholder: "Encontre um cliente", required: true,
                         error: runner.message(for: "contactId"), identifier: "settings.portal.contact")
            OTextField("E-mail", text: $email, required: true, help: looking ? "Buscando o e-mail do contato…" : "O cliente recebe por e-mail o link para criar a senha.",
                       error: runner.message(for: "email"), keyboard: .emailAddress, contentType: .emailAddress, autocapitalization: .never,
                       identifier: "settings.portal.email")
        }
        .presentationDetents([.medium, .large])
        .onChange(of: contact) { _, c in
            email = ""
            guard let c else { return }
            Task {
                looking = true
                defer { looking = false }
                let found = try? await OfficeAdminService(client: session.client).contactFirstEmail(contactId: c.id)
                if contact?.id == c.id, email.isEmpty { email = found ?? "" }
            }
        }
    }

    private var generalError: String? {
        guard let e = runner.error, e.fieldMessages.isEmpty else { return nil }
        return e.userMessage
    }

    private func save() async {
        guard let contact else { return }
        let address = email.trimmingCharacters(in: .whitespaces)
        let svc = OfficeAdminService(client: session.client)
        let id = contact.id
        let ok = await runner.run { _ in _ = try await svc.invitePortalClient(contactId: id, email: address) }
        if ok {
            toasts.success("Convite enviado para \(address).")
            onSaved()
            dismiss()
        }
    }
}
