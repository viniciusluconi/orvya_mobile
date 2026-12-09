import OrvyaKit
import SwiftUI

/// Recuperação de senha: e-mail → código de seis dígitos do e-mail + nova senha (`/auth/reset-password/code`).
struct ForgotPasswordView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts
    @State private var email = ""
    @State private var challenge: ResetChallenge?
    @State private var code = ""
    @State private var password = ""
    @State private var runner = ActionRunner()
    @State private var now = Date()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if challenge == nil {
                    Text("Informe o e-mail da sua conta. Enviaremos um código para criar uma nova senha.")
                        .font(.orvya(.body))
                        .foregroundStyle(Color.graphite)
                    LabeledField(label: "E-mail", text: $email, contentType: .username, keyboard: .emailAddress, capitalization: .never,
                                 error: runner.message(for: "email"), identifier: "forgot.email")
                    errorBanner
                    Button { Task { await request() } } label: { progressLabel("Enviar código") }
                        .buttonStyle(.orvyaPrimary)
                        .disabled(email.isEmpty || runner.isRunning)
                        .accessibilityIdentifier("forgot.submit")
                } else {
                    Text("Se houver uma conta com \(email), você receberá um código de seis dígitos por e-mail.")
                        .font(.orvya(.body))
                        .foregroundStyle(Color.graphite)
                    LabeledField(label: "Código", text: $code, placeholder: "000000", contentType: .oneTimeCode, keyboard: .numberPad,
                                 error: runner.message(for: "code"), identifier: "forgot.code")
                    LabeledField(label: "Nova senha", text: $password, secure: true, contentType: .newPassword,
                                 error: runner.message(for: "password"), identifier: "forgot.password")
                    Text("Use pelo menos 6 caracteres.").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    errorBanner
                    Button { Task { await reset() } } label: { progressLabel("Salvar nova senha") }
                        .buttonStyle(.orvyaPrimary)
                        .disabled(code.count != 6 || password.count < 6 || runner.isRunning)
                        .accessibilityIdentifier("forgot.reset")
                    resendButton
                }
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.vertical, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.orvyaCanvas)
        .navigationTitle("Recuperar senha")
        .navigationBarTitleDisplayMode(.inline)
        // Só os seis dígitos (o código colado com espaço ou traço também vale).
        .onChange(of: code) { _, value in
            let digits = String(value.filter(\.isNumber).prefix(6))
            if digits != value { code = digits }
        }
        .task(id: challenge?.token) {
            while challenge != nil, !Task.isCancelled {
                now = Date()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    @ViewBuilder private var errorBanner: some View {
        if let e = runner.error, e.fieldMessages.isEmpty { BannerView(text: e.userMessage, tone: .danger) }
    }

    @ViewBuilder private var resendButton: some View {
        let wait = max(0, Int((challenge?.resendAt ?? now).timeIntervalSince(now).rounded(.up)))
        Button { Task { await request() } } label: {
            Text(wait > 0 ? "Reenviar código em \(wait) s" : "Reenviar código")
                .font(.orvya(.body))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .disabled(wait > 0 || runner.isRunning)
    }

    /// Enquanto envia, o botão fica desabilitado (cinza): o indicador no tom padrão aparece sobre ele (o branco sumia).
    private func progressLabel(_ title: String) -> some View {
        Group { if runner.isRunning { ProgressView() } else { Text(title) } }
    }

    private func request() async {
        await runner.run { _ in challenge = try await session.auth.forgotPassword(email: email) }
    }

    private func reset() async {
        guard let token = challenge?.token else { return }
        let ok = await runner.run { _ in try await session.auth.resetPassword(token: token, code: code, password: password) }
        if ok {
            toasts.success("Senha alterada. Entre com a nova senha.")
            dismiss()
        }
    }
}
