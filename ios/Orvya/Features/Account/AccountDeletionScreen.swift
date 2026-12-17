import OrvyaKit
import SwiftUI
import UIKit

/// Excluir minha conta (App Review 5.1.1(v)): explica o que acontece conforme o modo do servidor
/// (`GET /me/account-deletion`), pede a senha (ou o e-mail, para contas sem senha própria) e confirma antes de excluir.
/// Abre empilhada (Meu perfil, portal) ou numa folha com `NavigationStack` (conta sem escritório), quando mostra
/// "Cancelar".
struct AccountDeletionScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var loader: Loader<AccountDeletionPreview>?
    @State private var password = ""
    @State private var confirmEmail = ""
    @State private var reason = ""
    @State private var confirming = false
    @State private var runner = ActionRunner()
    @State private var requested = false
    /// Raiz de uma folha (sem tela anterior na pilha): mostra "Cancelar".
    @State private var isSheetRoot = false

    init() {}

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { p in content(p) }
            } else {
                OLoadingView()
            }
        }
        .navigationTitle("Excluir minha conta")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheetRoot {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                        .foregroundStyle(Color.oTextMuted)
                        .disabled(runner.isRunning)
                }
            }
        }
        .background(AcctSheetRootProbe(isRoot: $isSheetRoot))
        .interactiveDismissDisabled(runner.isRunning)
        .task {
            if loader == nil {
                let service = AccountDeletionService(client: session.client)
                loader = Loader { try await service.preview() }
            }
        }
        .accessibilityIdentifier("accountDeletion")
    }

    private func content(_ p: AccountDeletionPreview) -> some View {
        AcctScroll {
            if requested {
                requestedCard
            } else {
                explanation(p)
                if p.mode != .blocked { confirmationCard(p) }
            }
        }
        .confirmationDialog(p.mode == .immediate ? "Excluir a conta definitivamente?" : "Enviar o pedido de exclusão?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button(p.mode == .immediate ? "Excluir minha conta" : "Enviar pedido", role: .destructive) { Task { await submit(p) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(p.mode == .immediate ? "Esta ação não pode ser desfeita." : "A equipe de suporte vai entrar em contato pelo seu e-mail.")
        }
    }

    // MARK: Partes

    private var requestedCard: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            IconTile(icon: .checkCircle, tone: .success, size: 48)
            Text("Pedido enviado").font(.oTitle3).foregroundStyle(Color.oText)
            Text("Enviamos a confirmação para \(session.me?.user.email ?? "o seu e-mail"). A equipe de suporte vai combinar com você o destino dos dados do escritório e concluir a exclusão em até 15 dias.")
                .font(.oCallout).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
        }
        .oCard()
    }

    @ViewBuilder
    private func explanation(_ p: AccountDeletionPreview) -> some View {
        switch p.mode {
        case .immediate:
            OSectionCard("O que acontece", icon: .infoCircle) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    AcctDeletionBullet(text: "A sua conta e os seus vínculos com escritórios são excluídos, e você sai de todos os aparelhos.")
                    AcctDeletionBullet(text: "Os registros que pertencem aos escritórios (processos, atividades e documentos) continuam com eles; as suas responsabilidades passam a um administrador.")
                    AcctDeletionBullet(text: "Contas Google e ID Apple conectadas são desligadas.")
                    OBanner("Esta ação não pode ser desfeita.", tone: .danger)
                }
            }
        case .request:
            OSectionCard("Você é titular de um escritório", icon: .building) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    Text("Você é titular de \(p.ownedOffices.map(\.name).joined(separator: ", ")). Como o escritório tem dados de clientes e uma assinatura, a exclusão é concluída pela equipe de suporte, que vai combinar com você a exportação, a transferência da titularidade ou o encerramento do escritório, em até 15 dias.")
                        .font(.oCallout).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                }
            }
        case .blocked:
            OSectionCard("Antes de excluir", icon: .exclamationTriangle) {
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    ForEach(Array(p.reasons.enumerated()), id: \.offset) { _, r in
                        OBanner(r.message, title: r.tenantName, tone: .warning)
                    }
                    if p.reasons.isEmpty {
                        OBanner("A exclusão desta conta não está disponível no momento. Fale com o suporte.", tone: .warning)
                    }
                }
            }
        }
    }

    private func confirmationCard(_ p: AccountDeletionPreview) -> some View {
        let title = p.mode == .immediate ? "Excluir minha conta" : "Pedir a exclusão da conta"
        let filled = p.requiresPassword ? !password.isEmpty : !confirmEmail.trimmingCharacters(in: .whitespaces).isEmpty
        return OSectionCard("Confirmação", icon: .lock) {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                if p.requiresPassword {
                    OSecureField("Sua senha", text: $password, error: runner.message(for: "password"), identifier: "accountDeletion.password")
                } else {
                    OTextField("E-mail da conta", text: $confirmEmail, placeholder: session.me?.user.email ?? "",
                               help: "Sua conta não tem senha própria: digite o e-mail para confirmar.",
                               error: runner.message(for: "confirmEmail"), keyboard: .emailAddress, contentType: .emailAddress,
                               autocapitalization: .never, identifier: "accountDeletion.email")
                }
                OTextArea("Motivo (opcional)", text: $reason, placeholder: "Conte por que está saindo", minHeight: 72)
                if let e = runner.error, e.fieldMessages.isEmpty {
                    OBanner(e.userMessage, tone: .danger)
                }
                OButton(title, icon: .trashAlt, variant: .danger, size: .large, fullWidth: true, isLoading: runner.isRunning) {
                    confirming = true
                }
                .disabled(!filled)
                .accessibilityIdentifier("accountDeletion.submit")
            }
        }
    }

    private func submit(_ p: AccountDeletionPreview) async {
        let service = AccountDeletionService(client: session.client)
        let pw: String? = p.requiresPassword ? password : nil
        let email: String? = p.requiresPassword ? nil : confirmEmail.trimmingCharacters(in: .whitespaces)
        let why = reason.nilIfBlank
        var result: AccountDeletionResult?
        let ok = await runner.run { _ in
            result = try await service.execute(password: pw, confirmEmail: email, reason: why)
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

private struct AcctDeletionBullet: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: OSpace.sm) {
            ODot(color: .oTextMuted, size: 6).padding(.top, 7)
            Text(text).font(.oCallout).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Descobre se a tela é a raiz de uma folha: sobe pela cadeia de respondedores até o controlador que hospeda a tela; na
/// raiz de uma folha a pilha de navegação tem um só controlador e foi apresentada de forma modal.
private struct AcctSheetRootProbe: UIViewRepresentable {
    @Binding var isRoot: Bool

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.isUserInteractionEnabled = false
        v.onResolve = { root in if isRoot != root { isRoot = root } }
        return v
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.onResolve = { root in if isRoot != root { isRoot = root } }
    }

    final class ProbeView: UIView {
        var onResolve: ((Bool) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            Task { @MainActor [weak self] in self?.resolve() }
        }

        private func resolve() {
            var responder: UIResponder? = self
            while let r = responder, !(r is UIViewController) { responder = r.next }
            guard let host = responder as? UIViewController, let nav = host.navigationController else { return }
            onResolve?(nav.viewControllers.count <= 1 && nav.presentingViewController != nil)
        }
    }
}
