import OrvyaKit
import PhotosUI
import SwiftUI

/// Meu perfil › Identificação: foto, nome e apelido (`PUT /me/profile`), e-mail, celular (`PUT /auth/phone`) e senha.
struct ProfIdentificationScreen: View {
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

    private var dirty: Bool {
        loaded && (name != (session.me?.user.name ?? "") || nickname != (session.me?.user.nickname ?? ""))
    }

    var body: some View {
        AcctScroll {
            photoCard
            OSectionCard("Perfil", icon: .circleUser) {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    OTextField("Nome", text: $name, required: true, error: errors["name"], contentType: .name,
                               autocapitalization: .words, identifier: "profile.name")
                    OTextField("Apelido", text: $nickname, help: "O apelido aparece no lugar do nome nas saudações.",
                               error: errors["nickname"], contentType: .nickname, identifier: "profile.nickname")
                    HStack {
                        Spacer()
                        if dirty {
                            OButton("Descartar", variant: .cancel) { reset() }
                        }
                        OButton("Salvar", icon: .check, isLoading: runner.isRunning) { Task { await save() } }
                            .disabled(!dirty)
                            .accessibilityIdentifier("profile.save")
                    }
                }
            }
            OSectionCard("Contato e acesso", icon: .idCard) {
                VStack(alignment: .leading, spacing: 0) {
                    OInfoRow("E-mail", session.me?.user.email, icon: .envelope, copyable: true)
                        .padding(.vertical, OSpace.sm)
                    ODivider()
                    phoneRow.padding(.vertical, OSpace.sm)
                    ODivider()
                    passwordRow.padding(.top, OSpace.sm)
                }
            }
            AcctFootnote("Para alterar o e-mail, procure o suporte.")
        }
        .navigationTitle("Identificação")
        .navigationBarTitleDisplayMode(.inline)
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
        .sheet(isPresented: $showPhone) { ProfPhoneSheet() }
        .sheet(isPresented: $showPassword) { ProfPasswordSheet() }
    }

    private var photoCard: some View {
        let me = session.me
        return VStack(spacing: OSpace.md) {
            ZStack {
                AcctAvatar(name: me?.user.name ?? "", hasPhoto: me?.user.hasPhoto == true, size: 96, version: photoVersion)
                if photoRunner.isRunning { ProgressView().controlSize(.large) }
            }
            HStack(spacing: OSpace.sm) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    HStack(spacing: 6) {
                        IconView(.camera, size: 16)
                        Text(me?.user.hasPhoto == true ? "Alterar foto" : "Enviar foto")
                    }
                }
                .buttonStyle(.o(.secondary, size: .small))
                .disabled(photoRunner.isRunning || me?.impersonation != nil)
                .accessibilityIdentifier("profile.photo")
                if me?.user.hasPhoto == true {
                    OButton("Remover", variant: .dangerGhost, size: .small) { confirmRemovePhoto = true }
                        .disabled(photoRunner.isRunning)
                }
            }
            Text("JPG, PNG ou WEBP de até 5 MB.").font(.oCaption).foregroundStyle(Color.oTextMuted)
        }
        .frame(maxWidth: .infinity)
        .oCard()
    }

    private var phoneRow: some View {
        let phone = session.me?.user.phone?.nilIfBlank
        let canEdit = session.me?.impersonation == nil
        return HStack(spacing: OSpace.md) {
            OInfoRow("Celular", phone.map { BR.phone($0) } ?? "Não informado", icon: .mobile)
            if canEdit {
                OButton(phone == nil ? "Informar" : "Alterar", variant: .ghost, size: .small) { showPhone = true }
                    .accessibilityIdentifier("profile.phone")
            }
        }
    }

    private var passwordRow: some View {
        HStack(spacing: OSpace.md) {
            OInfoRow("Senha", session.me?.user.hasPassword == false ? "Sem senha própria (entra com o Google ou a Apple)" : "••••••••", icon: .key)
            if session.me?.user.hasPassword != false {
                OButton("Alterar", variant: .ghost, size: .small) { showPassword = true }
                    .accessibilityIdentifier("profile.password")
            }
        }
    }

    private func reset() {
        name = session.me?.user.name ?? ""
        nickname = session.me?.user.nickname ?? ""
        errors = [:]
    }

    private func save() async {
        errors = ProfileRules.profileErrors(name: name, nickname: nickname)
        guard errors.isEmpty else { return }
        let svc = service
        let n = name
        let nick = nickname
        let ok = await runner.acctPerform(toasts, success: "Perfil atualizado.") { _ in
            _ = try await svc.updateProfile(name: n, nickname: nick)
        }
        if ok {
            await session.refresh()
            reset()
            ChangeFeed.shared.bump(.profile)
        } else {
            errors = runner.error?.fieldMessages ?? [:]
        }
    }

    private func upload(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
        guard let data = await AcctImagePrep.jpeg(from: item, maxBytes: 5 * 1024 * 1024) else {
            toasts.error("Escolha uma imagem de até 5 MB.")
            return
        }
        let svc = service
        let ok = await photoRunner.acctPerform(toasts, success: "Foto atualizada.") { _ in
            try await svc.uploadPhoto(data: data, fileName: "foto.jpg", mimeType: "image/jpeg")
        }
        if ok {
            photoVersion += 1
            await session.refresh()
        }
    }

    private func removePhoto() async {
        let svc = service
        let ok = await photoRunner.acctPerform(toasts, success: "Foto removida.") { _ in try await svc.removePhoto() }
        if ok {
            photoVersion += 1
            await session.refresh()
        }
    }
}

// MARK: - Celular

/// Informar ou trocar o celular (`PUT /auth/phone`), como o modal do web (sem código de verificação).
struct ProfPhoneSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var phone = ""
    @State private var error: String?
    @State private var runner = ActionRunner()

    var body: some View {
        let current = session.me?.user.phone?.nilIfBlank
        OFormSheet(current == nil ? "Informar celular" : "Alterar celular", isSaving: runner.isRunning,
                   canConfirm: !phone.trimmingCharacters(in: .whitespaces).isEmpty, onConfirm: { Task { await save() } }) {
            if let current {
                OInfoRow("Celular atual", BR.phone(current), icon: .mobile)
            }
            OTextField(current == nil ? "Celular" : "Novo celular", text: $phone, placeholder: "(45) 99999-9999", required: true,
                       help: "Com DDD.", error: error, keyboard: .phonePad, contentType: .telephoneNumber,
                       identifier: "profile.phoneField")
        }
        .presentationDetents([.medium, .large])
        .onAppear { phone = current.map { BR.phone($0) } ?? "" }
    }

    private func save() async {
        switch ProfileRules.validateMobile(phone) {
        case let .failure(e):
            error = e.message
        case let .success(digits):
            error = nil
            let auth = session.auth
            let ok = await runner.run { _ in try await auth.updatePhone(digits) }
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

// MARK: - Senha

/// Alterar a senha (`PUT /auth/password`): as demais sessões são encerradas e o link da agenda muda.
struct ProfPasswordSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var errors: [String: String] = [:]
    @State private var runner = ActionRunner()

    var body: some View {
        OFormSheet("Alterar senha", confirmTitle: "Alterar", isSaving: runner.isRunning,
                   canConfirm: !current.isEmpty && !new.isEmpty && !confirm.isEmpty,
                   error: generalError, onConfirm: { Task { await save() } }) {
            OSecureField("Senha atual", text: $current, error: errors["currentPassword"], identifier: "profile.currentPassword")
            OSecureField("Nova senha", text: $new, error: errors["newPassword"], contentType: .newPassword, identifier: "profile.newPassword")
            OSecureField("Confirmação da nova senha", text: $confirm, error: errors["confirm"], contentType: .newPassword,
                         identifier: "profile.confirmPassword")
            AcctFootnote("Mínimo de 6 caracteres. Ao alterar a senha, as demais sessões são encerradas.")
        }
        .interactiveDismissDisabled(!current.isEmpty || !new.isEmpty)
    }

    private var generalError: String? {
        guard let e = runner.error, e.fieldMessages.isEmpty else { return nil }
        return e.userMessage
    }

    private func save() async {
        errors = ProfileRules.passwordErrors(current: current, new: new, confirm: confirm)
        guard errors.isEmpty else { return }
        let auth = session.auth
        let c = current
        let n = new
        let cf = confirm
        let ok = await runner.run { _ in try await auth.changePassword(current: c, new: n, confirm: cf) }
        if ok {
            toasts.success("Senha alterada. As outras sessões foram encerradas e o link da agenda mudou: atualize a assinatura nos seus calendários.")
            dismiss()
        } else {
            errors = runner.error?.fieldMessages ?? [:]
        }
    }
}
