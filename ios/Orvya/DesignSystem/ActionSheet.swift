import SwiftUI

/// Uma ação da folha de ações: ícone e texto na mesma linha; a destrutiva fica em vermelho.
struct SheetAction: Identifiable {
    let id = UUID()
    let title: String
    let systemImage: String
    var role: ButtonRole?
    var identifier: String?
    let perform: @MainActor () -> Void
}

extension View {
    /// Folha de ações do Astrea (o botão "⋮"): sobe de baixo sobre a tela escurecida, com o X em círculo à esquerda, a
    /// divisória e as ações em lista. Escolhida a ação, a folha fecha e só então a ação roda (ela pode abrir outra folha ou um diálogo).
    func orvyaActionSheet(isPresented: Binding<Bool>, title: String? = nil, actions: @escaping () -> [SheetAction]) -> some View {
        modifier(OrvyaActionSheetModifier(isPresented: isPresented, title: title, actions: actions))
    }
}

private struct OrvyaActionSheetModifier: ViewModifier {
    @Binding var isPresented: Bool
    let title: String?
    let actions: () -> [SheetAction]
    @State private var pending: SheetAction?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented, onDismiss: runPending) {
                OrvyaActionSheetView(title: title, actions: actions()) { action in
                    pending = action
                    isPresented = false
                }
            }
    }

    private func runPending() {
        guard let action = pending else { return }
        pending = nil
        action.perform()
    }
}

private struct OrvyaActionSheetView: View {
    let title: String?
    let actions: [SheetAction]
    let choose: (SheetAction) -> Void

    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 56
    @ScaledMetric(relativeTo: .body) private var headerHeight: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                // O X no círculo dos botões de cabeçalho do iOS (vidro no iOS 26), como o fechar das demais folhas.
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.orvya(.body, weight: .semibold))
                        .foregroundStyle(Color.orvyaInk)
                }
                .orvyaHeaderCircle()
                .accessibilityLabel("Fechar")
                .accessibilityIdentifier("actionSheet.close")
                if let title {
                    Text(title)
                        .font(.orvya(.headline))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .frame(height: headerHeight)
            OrvyaDivider()
            // A altura da folha segue as ações; quando elas passam da tela (texto grande, iPhone deitado), rolam em vez
            // de ficarem cortadas embaixo, fora do alcance. O quadro flexível (no lugar do espaçador) entrega toda a
            // altura restante para a escolha entre a lista e a rolagem.
            ViewThatFits(in: .vertical) {
                actionList
                ScrollView { actionList }
                    .scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .presentationDetents([.height(headerHeight + 2 + 16 + rowHeight * CGFloat(actions.count) + 12)])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(OrvyaRadius.sheet)
        .presentationBackground(Color.orvyaCard)
    }

    private var actionList: some View {
        VStack(spacing: 0) {
            ForEach(actions) { action in
                Button { choose(action) } label: {
                    HStack(spacing: 20) {
                        Image(systemName: action.systemImage)
                            .font(.orvya(.title3))
                            .frame(width: 28)
                            .accessibilityHidden(true)
                        Text(action.title)
                            .font(.orvya(.body))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(action.role == .destructive ? Color.statusDanger : Color.orvyaInk)
                    .padding(.horizontal, OrvyaLayout.margin)
                    .frame(height: rowHeight)
                }
                .buttonStyle(RowPressStyle())
                .accessibilityIdentifier(action.identifier ?? "actionSheet.action")
            }
        }
        .padding(.vertical, 8)
    }
}
