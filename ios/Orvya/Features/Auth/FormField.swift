import SwiftUI

/// Campo de formulário das telas públicas, no padrão do Astrea: rótulo cinza em cima, campo preenchido (em pílula, como
/// os da entrada) e erro do servidor.
struct LabeledField: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    var secure = false
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var capitalization: TextInputAutocapitalization = .sentences
    var error: String?
    var identifier: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // O rótulo já vai no campo (`accessibilityLabel`): fora do VoiceOver, para não ser lido duas vezes.
            Text(label).font(.orvya(.subheadline)).foregroundStyle(Color.graphite)
                .accessibilityHidden(true)
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                        .keyboardType(keyboard)
                        .textInputAutocapitalization(capitalization)
                }
            }
            .font(.orvya(.body))
            .textContentType(contentType)
            .autocorrectionDisabled(secure || keyboard == .emailAddress)
            .orvyaFieldBackground(error: error != nil, pill: true)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier ?? label)
            FieldErrorText(message: error)
        }
    }
}
