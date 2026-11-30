import OrvyaKit
import SwiftUI

/// Convite para um escritório ou para o portal do cliente (`/auth/invite/{token}` e `/auth/accept-invite`).
struct AcceptInviteView: View {
    let token: String
    @Environment(SessionStore.self) private var session
    @State private var info: LoadState<InviteInfo> = .idle
    @State private var name = ""
    @State private var password = ""
    @State private var runner = ActionRunner()

    var body: some View {
        Group {
            switch info {
            case .idle, .loading:
                LoadingStateView()
            case let .failed(error):
                ErrorStateView(error: error) { await load() }
            case let .loaded(invite):
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(invite.portal ? "Portal do cliente de \(invite.tenantName)" : "Convite para \(invite.tenantName)")
                            .font(.orvya(.title2, weight: .bold))
                            .foregroundStyle(Color.orvyaInk)
                            .accessibilityAddTraits(.isHeader)
                        Text(invite.email)
                            .font(.orvya(.body))
                            .foregroundStyle(Color.graphite)
                        if invite.requiresGoogle {
                            BannerView(text: "Esta conta entra com o Google. No iPhone, use \"Esqueceu a senha? Recupere aqui.\" na tela de entrada para criar uma senha e depois aceite o convite.", tone: .info)
                        } else {
                            LabeledField(label: "Seu nome", text: $name, contentType: .name, capitalization: .words, error: runner.message(for: "name"))
                            LabeledField(label: invite.hasPassword ? "Sua senha" : "Crie uma senha", text: $password, secure: true,
                                         contentType: invite.hasPassword ? .password : .newPassword, error: runner.message(for: "password"))
                            if !invite.hasPassword {
                                // O botão só habilita com 6 caracteres: a regra fica à vista, como na recuperação de senha.
                                Text("Use pelo menos 6 caracteres.").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                            }
                            if let e = runner.error, e.fieldMessages.isEmpty { BannerView(text: e.userMessage, tone: .danger) }
                            Button {
                                Task { await accept() }
                            } label: {
                                // Enquanto envia, o botão fica desabilitado (cinza): o indicador no tom padrão aparece sobre ele.
                                if runner.isRunning { ProgressView() } else { Text("Aceitar convite") }
                            }
                            .buttonStyle(.orvyaPrimary)
                            .disabled(name.count < 2 || password.count < 6 || runner.isRunning)
                        }
                    }
                    .padding(.horizontal, OrvyaLayout.margin)
                    .padding(.vertical, 24)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { if name.isEmpty { name = invite.name ?? "" } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.orvyaCanvas)
        .navigationTitle("Convite")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        info = .loading
        do { info = .loaded(try await session.auth.inviteInfo(token: token)) } catch { info = .failed(error) }
    }

    private func accept() async {
        await runner.run { _ in
            _ = try await session.auth.acceptInvite(token: token, name: name, password: password)
            try await session.didOpenSession()
        }
    }
}
