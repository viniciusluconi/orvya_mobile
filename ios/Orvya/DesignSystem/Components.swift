import OrvyaKit
import SwiftUI

/// Logo horizontal oficial (vetorial, com a versão branca no tema escuro).
struct OrvyaLogo: View {
    var height: CGFloat = 32
    var body: some View {
        Image("Logo")
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .accessibilityLabel("Orvya")
    }
}

/// Selo de status (contorno no tom, como os badges do app web), em caixa de frase como no iOS.
struct StatusBadge: View {
    let text: String
    var tone: StatusTone = .neutral
    var filled = false

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(filled ? Color.white : tone.color)
            .background {
                if filled {
                    RoundedRectangle(cornerRadius: 4).fill(tone.color)
                } else {
                    RoundedRectangle(cornerRadius: 4).strokeBorder(tone.color.opacity(0.6), lineWidth: 1)
                }
            }
            .accessibilityLabel(text)
    }
}

/// Avatar com iniciais no azul do botão primário.
struct AvatarView: View {
    let name: String
    var size: CGFloat = 32

    var body: some View {
        Text(name.initials)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color.buttonPrimary, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Linha "rótulo: valor" dos detalhes; some quando o valor está vazio.
struct InfoRow: View {
    let label: String
    let value: String?
    var systemImage: String?

    var body: some View {
        if let value, !value.isEmpty {
            LabeledContent {
                Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
            } label: {
                if let systemImage {
                    Label(label, systemImage: systemImage)
                } else {
                    Text(label)
                }
            }
        }
    }
}

/// Carregando (tela inteira).
struct LoadingStateView: View {
    var message = "Carregando…"
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(message).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.orvyaCanvas)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("state.loading")
    }
}

/// Erro com nova tentativa; diferencia falta de conexão, acesso negado e plano.
struct ErrorStateView: View {
    let error: Error
    var retry: (() async -> Void)?

    var body: some View {
        let api = error as? APIError
        ContentUnavailableView {
            Label(title(api), systemImage: icon(api))
        } description: {
            Text(message(api))
        } actions: {
            if let retry, api?.isForbidden != true, api?.isNotFound != true {
                Button("Tentar novamente") { Task { await retry() } }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("state.retry")
            }
        }
        .accessibilityIdentifier("state.error")
    }

    private func title(_ e: APIError?) -> String {
        guard let e else { return "Algo deu errado" }
        if e.isNetwork { return "Sem conexão" }
        if e.isPlanLimit { return "Indisponível no seu plano" }
        if e.isForbidden { return "Acesso negado" }
        if e.isNotFound { return "Não encontrado" }
        return "Algo deu errado"
    }

    private func icon(_ e: APIError?) -> String {
        guard let e else { return "exclamationmark.triangle" }
        if e.isNetwork { return "wifi.slash" }
        if e.isForbidden || e.isPlanLimit { return "lock" }
        if e.isNotFound { return "questionmark.folder" }
        return "exclamationmark.triangle"
    }

    private func message(_ e: APIError?) -> String {
        guard let e else { return (error as? LocalizedError)?.errorDescription ?? APIError.genericMessage }
        if e.isNotFound { return "O registro não existe ou você não tem acesso a ele." }
        return e.userMessage
    }
}

/// Lista vazia.
struct EmptyStateView: View {
    let title: String
    var message: String?
    var systemImage = "tray"

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message { Text(message) }
        }
        .accessibilityIdentifier("state.empty")
    }
}

/// Faixa de aviso (somente leitura, impersonação, teste grátis).
struct BannerView: View {
    let text: String
    var tone: StatusTone = .warning
    var systemImage = "exclamationmark"

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.footnote)
            .foregroundStyle(tone.color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(tone.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Mensagem de erro de campo (validação do servidor).
struct FieldErrorText: View {
    let message: String?
    var body: some View {
        if let message {
            Text(message).font(.footnote).foregroundStyle(Color.statusDanger)
        }
    }
}

extension View {
    /// Confirmação destrutiva padrão ("Excluir…").
    func confirmDelete(_ title: String, message: String? = nil, isPresented: Binding<Bool>, action: @escaping () -> Void) -> some View {
        confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
            Button("Excluir", role: .destructive, action: action)
            Button("Cancelar", role: .cancel) {}
        } message: {
            if let message { Text(message) }
        }
    }
}

/// Rótulo das ações destrutivas (Excluir, Remover, Cancelar a atividade…) com o ícone em vermelho, como o texto.
/// Menus e diálogos do sistema descartam a cor de um SF Symbol comum; a imagem pintada e renderizada como original
/// mantém o vermelho. Não use em swipe actions, que desenham o ícone branco sobre o fundo vermelho.
struct DestructiveLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title).foregroundStyle(Color.statusDanger)
        } icon: {
            Image(uiImage: Self.redSymbol(systemImage))
        }
    }

    static func redSymbol(_ name: String) -> UIImage {
        let color = UIColor(named: "StatusDanger") ?? .systemRed
        return (UIImage(systemName: name) ?? UIImage()).withTintColor(color, renderingMode: .alwaysOriginal)
    }
}

extension View {
    /// Seleção em lote: a navegação agora é pelo menu lateral, sem barra de abas para esconder; o modificador fica para
    /// as telas que já o declaram.
    func hidesTabBar(_ hidden: Bool) -> some View {
        self
    }
}

/// Rótulo das linhas de configuração e de conta, como no app do Claude: ícone em traço fino na cor do texto.
struct SettingsLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            // Escala média (o estilo global reduz os demais ícones): o mesmo tamanho dos ícones das linhas do Claude.
            Image(systemName: systemImage)
                .imageScale(.medium)
                .foregroundStyle(Color.orvyaInk)
        }
    }
}
