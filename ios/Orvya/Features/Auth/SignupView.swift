import OrvyaKit
import SwiftUI

/// Cadastro do escritório por e-mail ("Crie uma conta nova", no rodapé da entrada por e-mail), como no web: e-mail →
/// nome, celular e senha → código de seis dígitos enviado ao e-mail → sessão aberta. O cadastro voltou ao iPhone a
/// pedido do dono do produto (30/11/2026). Nada é vendido no app (diretriz 3.1.1): as telas não falam em preço, plano
/// nem teste grátis.
struct SignupView: View {
    let onSignIn: () -> Void

    enum Step: Hashable { case details, verify }

    @Environment(\.dismiss) private var dismiss
    @State private var model = SignupModel()
    @State private var path: [Step] = []

    var body: some View {
        NavigationStack(path: $path) {
            SignupEmailStep(model: model) { path.append(.details) }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    AuthFooterLink(title: "Entrar em uma conta existente", identifier: "signup.signin", action: onSignIn)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        SheetCloseButton("Fechar") { dismiss() }
                            .accessibilityIdentifier("signup.close")
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .details:
                        SignupDetailsStep(model: model, onEmailRejected: { path.removeAll() }, onSent: { path.append(.verify) })
                    case .verify:
                        SignupVerifyStep(model: model, onChangeEmail: { path.removeAll() })
                    }
                }
        }
    }
}

/// O que a pessoa digitou nas três etapas e o cadastro pendente (o código foi enviado ao e-mail).
@MainActor
@Observable
final class SignupModel {
    var email = ""
    /// Erro do servidor no e-mail (já cadastrado, inválido), mostrado de volta na primeira etapa.
    var emailError: String?
    var name = ""
    var phone = ""
    var password = ""
    var code = ""
    var challenge: SignupChallenge?
    let details = ActionRunner()
    let verifying = ActionRunner()
}

/// Etapa 1: o e-mail, como a primeira tela do cadastro do web.
private struct SignupEmailStep: View {
    @Bindable var model: SignupModel
    let onContinue: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                AuthScreenHeader(title: "Olá, colega! Boas-vindas ao Orvya", subtitle: "Insira seu e-mail para começar")
                    .padding(.top, 24)
                VStack(alignment: .leading, spacing: 8) {
                    TextField("E-mail", text: $model.email)
                        .font(.orvya(.body))
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.continue)
                        .focused($focused)
                        .onSubmit(next)
                        .orvyaFieldBackground(error: model.emailError != nil, pill: true)
                        .accessibilityLabel("E-mail")
                        .accessibilityIdentifier("signup.email")
                    FieldErrorText(message: model.emailError)
                        .accessibilityIdentifier("signup.email.error")
                }
                .padding(.top, 32)
                Button("Continuar", action: next)
                    .buttonStyle(.orvyaPrimary)
                    .disabled(!SignupRequest.isPlausibleEmail(model.email))
                    .padding(.top, 20)
                    .accessibilityIdentifier("signup.continue")
                LegalNotice()
                    .padding(.top, 16)
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.orvyaCanvas)
        .onChange(of: model.email) { model.emailError = nil }
    }

    private func next() {
        guard SignupRequest.isPlausibleEmail(model.email) else { return }
        focused = false
        onContinue()
    }
}

/// Etapa 2: nome, celular (obrigatório, não confirmado) e senha. O e-mail recusado pelo servidor volta à etapa 1.
private struct SignupDetailsStep: View {
    @Bindable var model: SignupModel
    let onEmailRejected: () -> Void
    let onSent: () -> Void

    enum Field { case password }

    @Environment(SessionStore.self) private var session
    @FocusState private var focus: Field?

    private var runner: ActionRunner { model.details }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Crie sua conta")
                        .font(.orvya(.title2, weight: .bold))
                        .foregroundStyle(Color.orvyaInk)
                        .accessibilityAddTraits(.isHeader)
                    Text("Com o e-mail \(SignupRequest.normalizedEmail(model.email)).")
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.graphite)
                }
                LabeledField(label: "Seu nome", text: $model.name, contentType: .name, capitalization: .words,
                             error: runner.message(for: "name"), identifier: "signup.name")
                LabeledField(label: "Celular com DDD", text: $model.phone, placeholder: "(45) 99999-9999", contentType: .telephoneNumber,
                             keyboard: .phonePad, error: runner.message(for: "phone"), identifier: "signup.phone")
                VStack(alignment: .leading, spacing: 8) {
                    Text("Crie uma senha")
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.graphite)
                        .accessibilityHidden(true)
                    PasswordField(placeholder: "Pelo menos 6 caracteres", text: $model.password, focus: $focus, field: .password,
                                  label: "Crie uma senha", newPassword: true, error: runner.message(for: "password") != nil,
                                  identifier: "signup.password", toggleIdentifier: "signup.showPassword") { Task { await submit() } }
                    if let message = runner.message(for: "password") {
                        FieldErrorText(message: message)
                    } else {
                        Text("Use pelo menos \(SignupRequest.minimumPasswordLength) caracteres.")
                            .font(.orvya(.footnote))
                            .foregroundStyle(Color.graphite)
                    }
                }
                if let error = runner.error, error.fieldMessages.isEmpty {
                    BannerView(text: error.userMessage, tone: .danger)
                        .accessibilityIdentifier("signup.error")
                }
                Button {
                    Task { await submit() }
                } label: {
                    if runner.isRunning { ProgressView() } else { Text("Criar conta") }
                }
                .buttonStyle(.orvyaPrimary)
                .disabled(!canSubmit || runner.isRunning)
                .accessibilityIdentifier("signup.submit")
                LegalNotice()
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.vertical, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.orvyaCanvas)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var canSubmit: Bool {
        model.name.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
            && ProfileRules.mobileDigits(model.phone).count >= 10
            && model.password.count >= SignupRequest.minimumPasswordLength
    }

    private func submit() async {
        guard canSubmit else { return }
        focus = nil
        let request = SignupRequest(name: model.name, email: model.email, phone: model.phone, password: model.password)
        let ok = await runner.run { _ in model.challenge = try await session.auth.signup(request) }
        if ok {
            model.code = ""
            model.verifying.error = nil
            onSent()
        } else if let message = runner.message(for: "email") {
            model.emailError = message
            onEmailRejected()
        }
    }
}

/// Etapa 3: o código de seis dígitos enviado ao e-mail. Confirmado, o escritório é criado e a sessão abre.
private struct SignupVerifyStep: View {
    @Bindable var model: SignupModel
    let onChangeEmail: () -> Void

    @Environment(SessionStore.self) private var session
    @State private var now = Date()

    private var runner: ActionRunner { model.verifying }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Confirme seu e-mail")
                        .font(.orvya(.title2, weight: .bold))
                        .foregroundStyle(Color.orvyaInk)
                        .accessibilityAddTraits(.isHeader)
                    Text("Enviamos um código de seis dígitos para \(model.challenge?.email ?? SignupRequest.normalizedEmail(model.email)). Confira também a caixa de spam.")
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.graphite)
                }
                LabeledField(label: "Código", text: $model.code, placeholder: "000000", contentType: .oneTimeCode, keyboard: .numberPad,
                             error: runner.message(for: "code"), identifier: "signup.code")
                if let error = runner.error, error.fieldMessages.isEmpty {
                    BannerView(text: error.userMessage, tone: .danger)
                        .accessibilityIdentifier("signup.verify.error")
                }
                Button {
                    Task { await verify() }
                } label: {
                    if runner.isRunning { ProgressView() } else { Text("Confirmar") }
                }
                .buttonStyle(.orvyaPrimary)
                .disabled(model.code.filter(\.isNumber).count != 6 || runner.isRunning)
                .accessibilityIdentifier("signup.verify")
                VStack(spacing: 0) {
                    let wait = max(0, Int((model.challenge?.resendAt ?? now).timeIntervalSince(now).rounded(.up)))
                    Button { Task { await resend() } } label: {
                        Text(wait > 0 ? "Reenviar código em \(wait) s" : "Reenviar código")
                            .font(.orvya(.body))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(wait > 0 || runner.isRunning)
                    .accessibilityIdentifier("signup.resend")
                    Button(action: onChangeEmail) {
                        Text("Alterar e-mail")
                            .font(.orvya(.body))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("signup.changeEmail")
                }
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.vertical, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.orvyaCanvas)
        .navigationBarTitleDisplayMode(.inline)
        // Só os seis dígitos (o código colado com espaço ou traço também vale).
        .onChange(of: model.code) { _, value in
            let digits = String(value.filter(\.isNumber).prefix(6))
            if digits != value { model.code = digits }
        }
        .task(id: model.challenge?.token) {
            while model.challenge != nil, !Task.isCancelled {
                now = Date()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func verify() async {
        guard let challenge = model.challenge else { return }
        let code = model.code
        await runner.run { _ in
            _ = try await session.auth.verifySignup(token: challenge.token, code: code)
            try await session.didOpenSession(method: .email)
        }
    }

    private func resend() async {
        guard let challenge = model.challenge else { return }
        await runner.run { _ in model.challenge = try await session.auth.resendSignup(token: challenge.token) }
    }
}
