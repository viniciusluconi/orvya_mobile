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
            .font(.orvya(.caption2, weight: .semibold))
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
            .font(.orvya(size: size * 0.4, weight: .semibold))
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
                Group {
                    if let systemImage {
                        Label(label, systemImage: systemImage)
                    } else {
                        Text(label)
                    }
                }
                .foregroundStyle(Color.orvyaInk)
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
            Text(message).font(.orvya(.subheadline)).foregroundStyle(Color.graphite)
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
    /// Nova tentativa em curso: o botão mostra o indicador e não aceita outro toque.
    @State private var retrying = false

    init(error: Error, retry: (() async -> Void)? = nil) {
        self.error = error
        self.retry = retry
    }

    var body: some View {
        let api = error as? APIError
        StateMessageView(title: title(api), message: message(api), systemImage: icon(api)) {
            if let retry, api?.isForbidden != true, api?.isNotFound != true {
                Button {
                    guard !retrying else { return }
                    retrying = true
                    Task {
                        await retry()
                        retrying = false
                    }
                } label: {
                    if retrying {
                        ProgressView().accessibilityLabel("Tentar novamente")
                    } else {
                        Text("Tentar novamente")
                    }
                }
                .buttonStyle(.orvyaSecondary)
                .disabled(retrying)
                .frame(maxWidth: 260)
                .padding(.top, 6)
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
        StateMessageView(title: title, message: message, systemImage: systemImage) { EmptyView() }
            .accessibilityIdentifier("state.empty")
    }
}

/// Estado de tela (vazio, erro): ícone num círculo cinza névoa, título em seminegrito e texto em grafite, centralizados.
struct StateMessageView<Actions: View>: View {
    let title: String
    var message: String?
    let systemImage: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.orvya(.title2))
                .foregroundStyle(Color.orvyaIcon)
                .frame(width: 64, height: 64)
                .background(Color.orvyaSoft, in: Circle())
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(title)
                .font(.orvya(.title3, weight: .semibold))
                .foregroundStyle(Color.orvyaInk)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if let message, !message.isEmpty {
                Text(message)
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.graphite)
                    .multilineTextAlignment(.center)
            }
            actions()
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

/// Faixa de aviso (somente leitura, impersonação, teste grátis).
struct BannerView: View {
    let text: String
    var tone: StatusTone = .warning
    var systemImage = "exclamationmark"

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.orvya(.footnote))
            .foregroundStyle(tone.color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(tone.color.opacity(0.1), in: RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
    }
}

/// Mensagem de erro de campo (validação do servidor).
struct FieldErrorText: View {
    let message: String?
    var body: some View {
        if let message {
            Text(message).font(.orvya(.footnote)).foregroundStyle(Color.statusDanger)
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
    /// Esconde a barra de abas (seleção em lote, edição) e a devolve depois.
    func hidesTabBar(_ hidden: Bool) -> some View {
        toolbar(hidden ? .hidden : .automatic, for: .tabBar)
    }
}

/// Rótulo das linhas de configuração e de conta, como as do menu do Astrea: ícone regular em cinza escuro.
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
                .foregroundStyle(Color.orvyaInk)
        } icon: {
            Image(systemName: systemImage)
                .imageScale(.medium)
                .foregroundStyle(Color.orvyaIcon)
        }
    }
}

/// Estado vazio ou indisponível com o rótulo, a descrição e as ações de quem chama, no visual de `StateMessageView`
/// (ícone no círculo cinza névoa, título em seminegrito e texto em grafite), no lugar do `ContentUnavailableView`.
struct OrvyaUnavailableView<LabelContent: View, Description: View, Actions: View>: View {
    private let label: LabelContent
    private let description: Description
    private let actions: Actions

    init(@ViewBuilder label: () -> LabelContent, @ViewBuilder description: () -> Description, @ViewBuilder actions: () -> Actions) {
        self.label = label()
        self.description = description()
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 12) {
            label
                .labelStyle(StateLabelStyle())
            description
                .font(.orvya(.subheadline))
                .foregroundStyle(Color.graphite)
                .multilineTextAlignment(.center)
            actions
                .padding(.top, 4)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

extension OrvyaUnavailableView where Actions == EmptyView {
    init(@ViewBuilder label: () -> LabelContent, @ViewBuilder description: () -> Description) {
        self.init(label: label, description: description, actions: { EmptyView() })
    }
}

extension OrvyaUnavailableView where Description == EmptyView {
    init(@ViewBuilder label: () -> LabelContent, @ViewBuilder actions: () -> Actions) {
        self.init(label: label, description: { EmptyView() }, actions: actions)
    }
}

extension OrvyaUnavailableView where Description == EmptyView, Actions == EmptyView {
    init(@ViewBuilder label: () -> LabelContent) {
        self.init(label: label, description: { EmptyView() }, actions: { EmptyView() })
    }
}

/// Ícone num círculo cinza névoa sobre o título em seminegrito (estados vazios e de erro).
struct StateLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 12) {
            configuration.icon
                .font(.orvya(.title2))
                .foregroundStyle(Color.orvyaIcon)
                .frame(width: 64, height: 64)
                .background(Color.orvyaSoft, in: Circle())
                .padding(.bottom, 4)
            configuration.title
                .font(.orvya(.title3, weight: .semibold))
                .foregroundStyle(Color.orvyaInk)
                .multilineTextAlignment(.center)
        }
    }
}
