import OrvyaKit
import SwiftUI

// Peças das telas públicas no fluxo da tela de boas-vindas (decisão do dono do produto em 30/11/2026, no modelo enviado
// por ele): folha Entrar com as formas de entrar, telas cheias de e-mail com o símbolo e o título centralizados, aviso
// legal embaixo e o link para a outra tela no rodapé.

/// Símbolo do Orvya e título centralizados (e o subtítulo, quando há), no alto das telas de e-mail e do cadastro.
struct AuthScreenHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(spacing: 12) {
            Image("Symbol")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .padding(.bottom, 12)
                .accessibilityHidden(true)
            Text(title)
                .font(.orvya(.title2, weight: .bold))
                .foregroundStyle(Color.orvyaInk)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.orvya(.body))
                    .foregroundStyle(Color.graphite)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Aviso do fim das folhas e das telas de cadastro: continuar vale como aceite dos Termos de Uso e ciência da Política
/// de Privacidade (links do site, em negrito sublinhado).
struct LegalNotice: View {
    var body: some View {
        Text(Self.text)
            .font(.orvya(.footnote))
            .foregroundStyle(Color.graphite)
            .tint(Color.orvyaInk)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private static var text: AttributedString {
        let markdown = "Ao continuar, você concorda com os [Termos de Uso](https://orvya.net/termos/) e reconhece que leu a "
            + "[Política de Privacidade](https://orvya.net/privacidade/) do Orvya."
        guard var text = try? AttributedString(markdown: markdown) else {
            return AttributedString("Ao continuar, você concorda com os Termos de Uso e reconhece que leu a Política de Privacidade do Orvya.")
        }
        let links = text.runs.filter { $0.link != nil }.map(\.range)
        for range in links {
            text[range].font = Font.orvya(.footnote, weight: .semibold)
            text[range].foregroundColor = Color.orvyaInk
            text[range].underlineStyle = Text.LineStyle.single
        }
        return text
    }
}

/// Botão das formas de entrar (Google, e-mail) no mesmo desenho do botão oficial da Apple ao lado: pílula branca com
/// contorno escuro no tema claro e branca preenchida no escuro, com o ícone à esquerda e o texto ao centro.
struct AuthOptionButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let dark = colorScheme == .dark
        return configuration.label
            .font(.orvya(.body, weight: .semibold))
            .foregroundStyle(dark ? Color.black : Color.orvyaInk)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(dark ? Color.white : Color.orvyaCard, in: Capsule())
            .overlay {
                if !dark {
                    Capsule().strokeBorder(Color.orvyaInk, lineWidth: 1)
                }
            }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : (isEnabled ? 1 : 0.5))
    }
}

/// Conteúdo do botão de uma forma de entrar: ícone fixo à esquerda (o indicador enquanto trabalha) e o texto ao centro.
struct AuthOptionLabel<Icon: View>: View {
    let title: String
    var busy = false
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        ZStack {
            HStack {
                Group {
                    if busy {
                        ProgressView().tint(Color.gray)
                    } else {
                        icon()
                    }
                }
                .frame(width: 24, height: 24)
                Spacer(minLength: 0)
            }
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 32)
        }
        .padding(.horizontal, 20)
    }
}

/// Selo "Último acesso" sobre a forma de entrar usada da última vez neste iPhone (o VoiceOver lê pelo valor do botão).
struct LastUsedBadge: View {
    var body: some View {
        Text("Último acesso")
            .font(.orvya(.caption2, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.buttonPrimary, in: Capsule())
            .accessibilityHidden(true)
    }
}

/// Rodapé das telas de e-mail: a divisória e o link para a outra tela ("Crie uma conta nova", "Entrar em uma conta
/// existente").
struct AuthFooterLink: View {
    let title: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            OrvyaDivider()
            Button(action: action) {
                Text(title)
                    .font(.orvya(.body, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.brandPrimary)
            .accessibilityIdentifier(identifier)
        }
        .background(Color.orvyaCanvas)
    }
}

/// Campo de senha em pílula com o olho para mostrar ou ocultar (entrada e cadastro).
struct PasswordField<Focus: Hashable>: View {
    let placeholder: String
    @Binding var text: String
    var focus: FocusState<Focus?>.Binding
    let field: Focus
    /// Nome do campo para o VoiceOver (sem ele, o texto de exemplo).
    var label: String?
    var newPassword = false
    var error = false
    let identifier: String
    let toggleIdentifier: String
    var submitLabel: SubmitLabel = .go
    var onSubmit: () -> Void = {}

    @State private var visible = false

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if visible {
                    TextField(placeholder, text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    SecureField(placeholder, text: $text)
                }
            }
            .font(.orvya(.body))
            .textContentType(newPassword ? .newPassword : .password)
            .submitLabel(submitLabel)
            .focused(focus, equals: field)
            .onSubmit(onSubmit)
            .accessibilityLabel(label ?? placeholder)
            .accessibilityIdentifier(identifier)
            Button { visible.toggle() } label: {
                Image(systemName: visible ? "eye.slash" : "eye").orvyaActionIcon()
                    .foregroundStyle(Color.orvyaIcon)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(visible ? "Ocultar senha" : "Mostrar senha")
            .accessibilityIdentifier(toggleIdentifier)
        }
        .padding(.trailing, -10)
        .orvyaFieldBackground(error: error, pill: true)
    }
}

/// Cadastro com o Google ou a Apple que falta concluir: o provedor e a identidade cifrada pelo servidor.
struct ProviderSignup: Hashable {
    let provider: SignupProvider
    let pending: ProviderSignupStart.Pending

    /// "o Google" ou "a Apple", para as frases.
    var providerName: String { provider == .google ? "o Google" : "a Apple" }
    /// "conta Google" ou "ID Apple".
    var accountName: String { provider == .google ? "conta Google" : "ID Apple" }
    var method: SignInMethod { provider == .google ? .google : .apple }
}
