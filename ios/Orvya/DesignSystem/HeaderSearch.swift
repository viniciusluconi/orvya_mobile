import SwiftUI

extension View {
    /// Pesquisa no padrão do Astrea: a lupa fica no cabeçalho, junto dos demais botões, e o toque abre a pesquisa em tela
    /// inteira: o topo e a barra de abas saem, o campo fica no alto e os resultados ocupam o resto (enquanto houver texto,
    /// também); o fechar em círculo à direita do campo limpa o texto e traz tudo de volta. Substitui a barra de pesquisa fixa (`.searchable`) das
    /// listas; os seletores e a Pesquisa global continuam com o campo do sistema. `onSubmit` roda na tecla de buscar.
    func orvyaSearch(text: Binding<String>, prompt: String, onSubmit: (() -> Void)? = nil) -> some View {
        modifier(HeaderSearchModifier(text: text, prompt: prompt, onSubmit: onSubmit))
    }
}

private struct HeaderSearchModifier: ViewModifier {
    @Binding var text: String
    let prompt: String
    let onSubmit: (() -> Void)?

    @State private var presented = false
    /// O campo acabou de ser aberto pela lupa e deve entrar com o teclado (só dessa vez: ao voltar para a tela, o campo
    /// reaparece sem puxar o teclado de novo).
    @State private var focusOnAppear = false
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        let searching = presented || !text.isEmpty
        content
            // Com o campo aberto, arrastar a lista para baixo leva o teclado junto e libera os resultados que ele cobria.
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) {
                if searching {
                    bar
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            // Pesquisando, a pesquisa ocupa a tela inteira (decisão do dono do produto em 30/11/2026): sem o topo, que
            // leva o título e os botões, e sem a barra de abas. Fora da pesquisa, `.automatic` deixa as outras regras da
            // tela valerem (ex.: `hidesTabBar` na seleção).
            .toolbar(searching ? .hidden : .automatic, for: .navigationBar)
            .toolbar(searching ? .hidden : .automatic, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if presented || !text.isEmpty {
                            // O campo já está na tela: só volta o foco para ele.
                            presented = true
                            focused = true
                        } else {
                            focusOnAppear = true
                            withAnimation(.snappy(duration: 0.25)) { presented = true }
                            focused = true
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .orvyaHeaderTint()
                    .accessibilityLabel("Pesquisar")
                    .accessibilityIdentifier("search.open")
                }
            }
    }

    /// A barra da pesquisa em tela inteira: o fechar à direita encerra a pesquisa (limpa o texto e traz o topo e as abas).
    private var bar: some View {
        OrvyaSearchBar(text: $text, prompt: prompt, focused: $focused, onSubmit: onSubmit) {
            text = ""
            focused = false
            withAnimation(.snappy(duration: 0.25)) { presented = false }
        }
        .onAppear {
            // O campo acabou de entrar pela lupa: abre já com o teclado. Ao voltar de outra tela ou aba, o campo aparece
            // de novo sem o teclado (antes ele voltava a pedir o foco e cobria a lista).
            if focusOnAppear {
                focusOnAppear = false
                Task { focused = true }
            }
        }
    }
}

/// Campo da pesquisa em tela inteira (as das listas e a Pesquisa global), como a pesquisa do Calendário do iPhone: o
/// campo preenchido com a lupa e o X de limpar e, à direita, o fechar em círculo (vidro no iOS 26), no lugar do "Cancelar"
/// (decisão do dono do produto em 30/11/2026).
struct OrvyaSearchBar: View {
    @Binding var text: String
    let prompt: String
    var focused: FocusState<Bool>.Binding
    var onSubmit: (() -> Void)?
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.orvyaIcon)
                    .accessibilityHidden(true)
                TextField(prompt, text: $text)
                    .font(.orvya(.body))
                    .focused(focused)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { onSubmit?() }
                    .accessibilityIdentifier("search.field")
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.orvyaIcon)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Limpar pesquisa")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .frame(minHeight: 44)
            .background(Color.orvyaSoft, in: Capsule())
            Button(action: onBack) {
                Image(systemName: "xmark")
                    .font(.orvya(.body, weight: .semibold))
                    .foregroundStyle(Color.orvyaInk)
            }
            .orvyaHeaderCircle()
            .accessibilityLabel("Fechar a pesquisa")
            .accessibilityIdentifier("search.cancel")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(Color.orvyaCanvas)
    }
}
