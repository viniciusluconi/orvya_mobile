import OrvyaKit
import SwiftUI

/// Cadastro do escritório (teste grátis): dados → código de seis dígitos por e-mail → sessão aberta.
/// O cadastro não pede pagamento; nenhum plano é vendido no app.
struct SignupView: View {
    @Environment(SessionStore.self) private var session
    @State private var name = ""
    @State private var officeName = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var password = ""
    @State private var sources: Set<String> = []
    @State private var other = ""
    @State private var acceptedTerms = false
    @State private var challenge: SignupChallenge?
    @State private var code = ""
    @State private var runner = ActionRunner()
    @State private var now = Date()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let challenge {
                    verifyStep(challenge)
                } else {
                    detailsStep
                }
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(challenge == nil ? "Criar conta" : "Confirmar e-mail")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: challenge?.token) {
            while challenge != nil, !Task.isCancelled {
                now = Date()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    @ViewBuilder private var detailsStep: some View {
        Text("Teste o Orvya gratuitamente. Não pedimos cartão no cadastro.")
            .foregroundStyle(.secondary)
        LabeledField(label: "Seu nome", text: $name, contentType: .name, capitalization: .words, error: runner.message(for: "name"), identifier: "signup.name")
        LabeledField(label: "Nome do escritório (opcional)", text: $officeName, contentType: .organizationName, capitalization: .words,
                     error: runner.message(for: "officeName"), identifier: "signup.office")
        LabeledField(label: "E-mail", text: $email, contentType: .emailAddress, keyboard: .emailAddress, capitalization: .never,
                     error: runner.message(for: "email"), identifier: "signup.email")
        LabeledField(label: "Celular com DDD", text: $phone, placeholder: "(45) 99999-9999", contentType: .telephoneNumber, keyboard: .phonePad,
                     error: runner.message(for: "phone"), identifier: "signup.phone")
        LabeledField(label: "Senha", text: $password, secure: true, contentType: .newPassword, error: runner.message(for: "password"), identifier: "signup.password")
        VStack(alignment: .leading, spacing: 8) {
            Text("Como conheceu o Orvya?").font(.subheadline).foregroundStyle(.secondary)
            ForEach(SignupRequest.sources, id: \.code) { source in
                Toggle(source.label, isOn: Binding(
                    get: { sources.contains(source.code) },
                    set: { on in if on { sources.insert(source.code) } else { sources.remove(source.code) } }))
                    .toggleStyle(CheckboxToggleStyle())
            }
            if sources.contains("OTHER") {
                LabeledField(label: "Conte como conheceu", text: $other, error: runner.message(for: "attribution.other"))
            }
            FieldErrorText(message: runner.message(for: "attribution.sources"))
        }
        Toggle(isOn: $acceptedTerms) {
            Text("Li e aceito os [Termos de Uso](https://orvya.net/termos) e a [Política de Privacidade](https://orvya.net/privacidade).")
                .font(.footnote)
        }
        .toggleStyle(CheckboxToggleStyle())
        .accessibilityIdentifier("signup.terms")
        if let e = runner.error, e.fieldMessages.isEmpty { BannerView(text: e.userMessage, tone: .danger) }
        Button {
            Task { await submit() }
        } label: {
            if runner.isRunning { ProgressView().tint(.white) } else { Text("Começar agora") }
        }
        .buttonStyle(.orvyaPrimary)
        .disabled(!acceptedTerms || name.isEmpty || email.isEmpty || phone.isEmpty || password.count < 6 || runner.isRunning)
        .accessibilityIdentifier("signup.submit")
    }

    @ViewBuilder private func verifyStep(_ c: SignupChallenge) -> some View {
        Text("Enviamos um código de seis dígitos para \(c.email ?? email).").foregroundStyle(.secondary)
        LabeledField(label: "Código", text: $code, placeholder: "000000", contentType: .oneTimeCode, keyboard: .numberPad,
                     error: runner.message(for: "code"), identifier: "signup.code")
        if let e = runner.error, e.fieldMessages.isEmpty { BannerView(text: e.userMessage, tone: .danger) }
        Button {
            Task { await verify(c) }
        } label: {
            if runner.isRunning { ProgressView().tint(.white) } else { Text("Confirmar") }
        }
        .buttonStyle(.orvyaPrimary)
        .disabled(code.count != 6 || runner.isRunning)
        let wait = max(0, Int((c.resendAt ?? now).timeIntervalSince(now).rounded(.up)))
        Button(wait > 0 ? "Reenviar código em \(wait) s" : "Reenviar código") {
            Task { await runner.run { _ in challenge = try await session.auth.resendSignup(token: c.token) } }
        }
        .disabled(wait > 0 || runner.isRunning)
        .frame(maxWidth: .infinity)
        Button("Corrigir meus dados") { challenge = nil; code = "" }
            .frame(maxWidth: .infinity)
    }

    private func submit() async {
        let attribution = sources.isEmpty ? nil : SignupRequest.Attribution(sources: Array(sources).sorted(), other: other)
        let request = SignupRequest(officeName: officeName.nilIfBlank, name: name, email: email, phone: phone, password: password, attribution: attribution)
        await runner.run { _ in challenge = try await session.auth.signup(request) }
    }

    private func verify(_ c: SignupChallenge) async {
        await runner.run { _ in
            _ = try await session.auth.verifySignup(token: c.token, code: code)
            try await session.didOpenSession()
        }
    }
}

/// Caixa de seleção (o iOS não tem um estilo nativo de checkbox para listas de opções múltiplas).
struct CheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn ? Color.brandPrimary : .secondary)
                    .font(.title3)
                configuration.label.foregroundStyle(.primary).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? [.isSelected] : [])
    }
}
