import OrvyaKit
import SwiftUI

/// Última etapa do cadastro com o Google ou a Apple, como a segunda etapa do web: o e-mail confirmado pelo provedor, o
/// nome (trazido dele) e o celular, opcional. O escritório é criado na hora, sem senha nem código, e a sessão abre. A
/// tela avisa que ainda não havia conta ligada (ela abre da folha Entrar).
struct ProviderSignupView: View {
    let signup: ProviderSignup

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var phone = ""
    @State private var runner = ActionRunner()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    AuthScreenHeader(title: "Falta pouco", subtitle: "Complete seus dados para criar a conta com \(signup.providerName).")
                        .padding(.top, 8)
                    BannerView(text: "Ainda não há uma conta do Orvya ligada a este \(signup.accountName). Complete os dados abaixo para criar a sua.",
                               tone: .info, systemImage: "info")
                        .accessibilityIdentifier("providerSignup.notice")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("E-mail")
                            .font(.orvya(.subheadline))
                            .foregroundStyle(Color.graphite)
                            .accessibilityHidden(true)
                        Text(signup.pending.email)
                            .font(.orvya(.body))
                            .foregroundStyle(Color.orvyaInk)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .orvyaFieldBackground(pill: true)
                            .accessibilityLabel("E-mail: \(signup.pending.email)")
                            .accessibilityIdentifier("providerSignup.email")
                    }
                    LabeledField(label: "Seu nome", text: $name, contentType: .name, capitalization: .words,
                                 error: runner.message(for: "name"), identifier: "providerSignup.name")
                    LabeledField(label: "Celular com DDD (opcional)", text: $phone, placeholder: "(45) 99999-9999", contentType: .telephoneNumber,
                                 keyboard: .phonePad, error: runner.message(for: "phone"), identifier: "providerSignup.phone")
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        BannerView(text: error.userMessage, tone: .danger)
                            .accessibilityIdentifier("providerSignup.error")
                    }
                    Button {
                        Task { await submit() }
                    } label: {
                        if runner.isRunning { ProgressView() } else { Text("Criar conta") }
                    }
                    .buttonStyle(.orvyaPrimary)
                    .disabled(!canSubmit || runner.isRunning)
                    .accessibilityIdentifier("providerSignup.submit")
                    LegalNotice()
                }
                .padding(.horizontal, OrvyaLayout.margin)
                .padding(.vertical, 24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.orvyaCanvas)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SheetCloseButton("Fechar") { dismiss() }
                        .accessibilityIdentifier("providerSignup.close")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if name.isEmpty { name = signup.pending.name }
            }
        }
    }

    private var canSubmit: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 && SignupRequest.isAcceptablePhone(phone)
    }

    private func submit() async {
        guard canSubmit else { return }
        let request = ProviderSignupRequest(signupToken: signup.pending.token, name: name, phone: phone)
        await runner.run { _ in
            _ = try await session.auth.completeProviderSignup(signup.provider, request)
            try await session.didOpenSession(method: signup.method)
        }
    }
}
