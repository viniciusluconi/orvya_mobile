import SwiftUI

/// Campo de formulário das telas públicas, com rótulo e erro do servidor.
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
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                        .keyboardType(keyboard)
                        .textInputAutocapitalization(capitalization)
                }
            }
            .textContentType(contentType)
            .autocorrectionDisabled(secure || keyboard == .emailAddress)
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(error == nil ? Color.clear : Color.statusDanger, lineWidth: 1))
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier ?? label)
            FieldErrorText(message: error)
        }
    }
}
