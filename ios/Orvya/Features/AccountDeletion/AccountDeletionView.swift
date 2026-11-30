import OrvyaKit
import SwiftUI

/// Excluir minha conta (Meu perfil e Perfil do portal). Explica o que acontece antes de pedir a senha.
struct AccountDeletionView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var preview = LoadState<AccountDeletionPreview>.idle
    @State private var password = ""
    @State private var confirmEmail = ""
    @State private var reason = ""
    @State private var confirming = false
    @State private var runner = ActionRunner()
    @State private var requested = false

    var body: some View {
        Group {
            switch preview {
            case .idle, .loading: LoadingStateView()
            case let .failed(error): ErrorStateView(error: error) { await load() }
            case let .loaded(p): content(p)
            }
        }
        .navigationTitle("Excluir minha conta")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    @ViewBuilder private func content(_ p: AccountDeletionPreview) -> some View {
        Form {
            Group {
                if requested {
                    Section {
                        Label("Pedido enviado", systemImage: "checkmark.circle.fill").foregroundStyle(Color.statusSuccess)
                        Text("Enviamos a confirmação para \(session.me?.user.email ?? "o seu e-mail"). A equipe de suporte vai combinar com você o destino dos dados do escritório e concluir a exclusão em até 15 dias.")
                    }
                } else {
                    switch p.mode {
                    case .immediate:
                        Section {
                            Text("A sua conta e os seus vínculos com escritórios serão excluídos e você sairá de todos os aparelhos. Os registros que pertencem aos escritórios (processos, atividades e documentos) continuam com eles; as suas responsabilidades passam a um administrador.")
                            Text("Esta ação não pode ser desfeita.").fontWeight(.semibold)
                        }
                    case .request:
                        Section {
                            Text("Você é titular de \(p.ownedOffices.map(\.name).joined(separator: ", ")). Como o escritório tem dados de clientes e uma assinatura, a exclusão é concluída pela equipe de suporte, que vai combinar com você a exportação, a transferência da titularidade ou o encerramento do escritório, em até 15 dias.")
                        }
                    case .blocked:
                        Section("Antes de excluir") {
                            ForEach(p.reasons, id: \.message) { r in
                                Label(r.message, systemImage: "exclamationmark.triangle").foregroundStyle(Color.statusWarning)
                            }
                        }
                    }
                    if p.mode != .blocked {
                        Section("Confirmação") {
                            if p.requiresPassword {
                                SecureField("Sua senha", text: $password)
                                    .textContentType(.password)
                                    .accessibilityIdentifier("accountDeletion.password")
                                FieldErrorText(message: runner.message(for: "password"))
                            } else {
                                TextField("Digite o e-mail da conta", text: $confirmEmail)
                                    .keyboardType(.emailAddress)
                                    .textContentType(.emailAddress)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                FieldErrorText(message: runner.message(for: "confirmEmail"))
                            }
                            TextField("Motivo (opcional)", text: $reason, axis: .vertical)
                                .lineLimit(2...4)
                        }
                        if let e = runner.error, e.fieldMessages.isEmpty {
                            Section { Text(e.userMessage).foregroundStyle(Color.statusDanger) }
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        // O pedido fica fixo embaixo, em vermelho, como nas demais folhas; o diálogo confirma antes de excluir.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !requested && p.mode != .blocked {
                let title = p.mode == .immediate ? "Excluir minha conta" : "Pedir a exclusão da conta"
                BottomActionBar {
                    Button(role: .destructive) {
                        confirming = true
                    } label: {
                        if runner.isRunning { ProgressView().accessibilityLabel(title) } else { Text(title) }
                    }
                    .buttonStyle(.orvyaDanger)
                    .disabled(runner.isRunning || (p.requiresPassword ? password.isEmpty : confirmEmail.isEmpty))
                    .accessibilityIdentifier("accountDeletion.submit")
                }
            }
        }
        .confirmationDialog(p.mode == .immediate ? "Excluir a conta definitivamente?" : "Enviar o pedido de exclusão?", isPresented: $confirming, titleVisibility: .visible) {
            Button(p.mode == .immediate ? "Excluir" : "Enviar pedido", role: .destructive) { Task { await submit(p) } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func load() async {
        preview = .loading
        do { preview = .loaded(try await AccountDeletionService(client: session.client).preview()) } catch { preview = .failed(error) }
    }

    private func submit(_ p: AccountDeletionPreview) async {
        var result: AccountDeletionResult?
        let ok = await runner.run { _ in
            result = try await AccountDeletionService(client: session.client).execute(
                password: p.requiresPassword ? password : nil, confirmEmail: p.requiresPassword ? nil : confirmEmail, reason: reason.nilIfBlank)
        }
        guard ok, let result else { return }
        if result.status == "DELETED" {
            toasts.success("Sua conta foi excluída.")
            await session.didDeleteAccount()
        } else {
            requested = true
        }
    }
}
