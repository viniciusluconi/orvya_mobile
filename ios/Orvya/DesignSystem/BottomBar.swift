import SwiftUI

/// Barra fixa embaixo da tela ou da folha: a divisória de 2 pt e os botões em pílula, em largura total (o principal
/// em azul, `.orvyaPrimary`; o secundário em cinza, `.orvyaSecondary`). Fica sempre à mão: sobe junto com o teclado e a
/// lista rola por trás dela até o fim. Os textos longos encolhem um pouco em vez de quebrar.
struct BottomActionBar<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            OrvyaDivider()
            HStack(spacing: 12) {
                content()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
        .background(Color.orvyaCanvas)
    }
}

extension View {
    /// Fixa os botões na parte de baixo (ex.: "Cancelar tarefa" e "Concluir"). Use `.orvyaBottomAction` quando houver só
    /// a ação principal.
    func orvyaBottomBar<Bar: View>(@ViewBuilder _ bar: @escaping () -> Bar) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            BottomActionBar(content: bar)
        }
    }

    /// Ação principal da folha (Salvar, Adicionar contato, Enviar envelope...) fixa embaixo, em azul e largura total, no
    /// lugar do botão do canto do topo; o "Cancelar" continua no topo. Com `role: .destructive` (anular, cancelar a
    /// atividade, excluir), o botão fica vermelho. Enquanto `isLoading`, o botão mostra o indicador e não aceita outro
    /// toque.
    func orvyaBottomAction(_ title: String, role: ButtonRole? = nil, isEnabled: Bool = true, isLoading: Bool = false,
                           identifier: String, action: @escaping () -> Void) -> some View {
        orvyaBottomBar {
            let button = Button(role: role, action: action) {
                if isLoading {
                    ProgressView()
                        .accessibilityLabel(title)
                } else {
                    Text(title)
                }
            }
            if role == .destructive {
                button
                    .buttonStyle(.orvyaDanger)
                    .disabled(!isEnabled || isLoading)
                    .accessibilityIdentifier(identifier)
            } else {
                button
                    .buttonStyle(.orvyaPrimary)
                    .disabled(!isEnabled || isLoading)
                    .accessibilityIdentifier(identifier)
            }
        }
    }
}
