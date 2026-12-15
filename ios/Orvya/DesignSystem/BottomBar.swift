import SwiftUI

/// Barra fixa embaixo da tela ou da folha, com os botões em pílula (o principal em azul, `.orvyaPrimary`; o secundário,
/// `.orvyaSecondary`; o destrutivo em vermelho, `.orvyaDanger`). No iOS 26 segue o Liquid Glass do sistema (pedido do dono
/// do produto em 30/11/2026): sem fundo e sem divisória, as pílulas de vidro flutuam sobre o conteúdo, que rola por trás
/// delas e se esmaece na borda (`safeAreaBar`, por `.orvyaBottomInset`); têm a altura dos botões do cabeçalho (44 pt) e a
/// largura do texto, encostadas à direita, como a ação de confirmar do topo. Antes do iOS 26, a barra opaca com a
/// divisória de 1 pt e as pílulas preenchidas em largura total. Fica sempre à mão: sobe junto com o teclado e a lista rola até o fim. Os
/// textos longos encolhem um pouco em vez de quebrar.
struct BottomActionBar<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 12) {
                row
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    // No iPad, os botões encostam na borda direita da coluna central do conteúdo, não da tela.
                    .orvyaReadableColumn()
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
                    .orvyaReadableColumn()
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
/// flutuante, como as barras de ferramentas de baixo do sistema; antes, a barra opaca com a divisória de 1 pt por cima.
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
                .orvyaReadableColumn()
                .padding(.horizontal, OrvyaLayout.margin)
                .padding(.bottom, 8)
        } else {
            HStack { content() }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, OrvyaLayout.margin)
                .padding(.vertical, 10)
                .orvyaReadableColumn()
                .background(Color.orvyaCanvas)
                .overlay(alignment: .top) { OrvyaDivider() }
        }
    }
}

private struct BottomBarLeading: ViewModifier {
    @Environment(\.orvyaGlassButtons) private var glass

    func body(content: Content) -> some View {
        if glass {
            content.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content
        }
    }
}

extension View {
    /// Conteúdo que não é botão na barra fixa embaixo (ex.: o total ao lado de "Gerar fatura"): no iOS 26, quando as
    /// pílulas de vidro ficam na largura do texto e encostadas à direita, ocupa o espaço que sobra, alinhado à esquerda.
    func orvyaBottomBarLeading() -> some View {
        modifier(BottomBarLeading())
    }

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
