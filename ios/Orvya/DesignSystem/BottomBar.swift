import SwiftUI

/// Barra fixa embaixo da tela ou da folha, com os botões em pílula em largura total (o principal em azul, `.orvyaPrimary`;
/// o secundário, `.orvyaSecondary`; o destrutivo em vermelho, `.orvyaDanger`). No iOS 26 segue o Liquid Glass do sistema
/// (pedido do dono do produto em 30/11/2026): sem fundo e sem divisória, os botões de vidro flutuam sobre o conteúdo, que
/// rola por trás deles e se esmaece na borda (`safeAreaBar`, por `.orvyaBottomInset`). Antes do iOS 26, a barra opaca com a
/// divisória de 3 pt e as pílulas preenchidas. Fica sempre à mão: sobe junto com o teclado e a lista rola até o fim. Os
/// textos longos encolhem um pouco em vez de quebrar.
struct BottomActionBar<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 12) {
                row
            }
            .environment(\.orvyaGlassButtons, true)
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.top, 8)
            .padding(.bottom, 8)
        } else {
            VStack(spacing: 0) {
                OrvyaDivider()
                row
                    .padding(.horizontal, OrvyaLayout.margin)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
            }
            .background(Color.orvyaCanvas)
        }
    }

    private var row: some View {
        HStack(spacing: 12) {
            content()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
}

/// Barra da seleção em lote (contagem, "Selecionar todos", o menu de ações, excluir). No iOS 26, uma cápsula de vidro
/// flutuante, como as barras de ferramentas de baixo do sistema; antes, a barra opaca com a divisória de 3 pt por cima.
struct SelectionBottomBar<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            HStack { content() }
                .font(.orvya(.body, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 20)
                .frame(minHeight: 50)
                .glassEffect(.regular, in: Capsule())
                .padding(.horizontal, OrvyaLayout.margin)
                .padding(.bottom, 8)
        } else {
            HStack { content() }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, OrvyaLayout.margin)
                .padding(.vertical, 10)
                .background(Color.orvyaCanvas)
                .overlay(alignment: .top) { OrvyaDivider() }
        }
    }
}

extension View {
    /// Prende uma barra embaixo da tela: no iOS 26 com `safeAreaBar` (o conteúdo rola por trás e se esmaece na borda,
    /// como no sistema); antes, com `safeAreaInset`.
    @ViewBuilder func orvyaBottomInset<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .bottom, spacing: 0, content: bar)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0, content: bar)
        }
    }

    /// Fixa os botões na parte de baixo (ex.: "Cancelar tarefa" e "Concluir"). Use `.orvyaBottomAction` quando houver só
    /// a ação principal.
    func orvyaBottomBar<Bar: View>(@ViewBuilder _ bar: @escaping () -> Bar) -> some View {
        orvyaBottomInset {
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
