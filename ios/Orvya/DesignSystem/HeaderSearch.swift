import SwiftUI

extension View {
    /// Pesquisa no padrão do Astrea: a lupa fica no cabeçalho, junto dos demais botões, e o campo só aparece depois do
    /// toque, logo abaixo da barra (ou enquanto houver texto); "Cancelar" limpa o texto e fecha. Substitui a barra de
    /// pesquisa fixa (`.searchable`) das listas; os seletores e a Pesquisa global continuam com o campo do sistema.
    /// `onSubmit` roda na tecla de buscar do teclado.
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
        content
            // Com o campo aberto, arrastar a lista para baixo leva o teclado junto e libera os resultados que ele cobria.
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) {
                if presented || !text.isEmpty {
                    bar
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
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

    /// Campo preenchido com a lupa e o X de limpar, e o "Cancelar" ao lado.
    private var bar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.orvyaIcon)
                    .accessibilityHidden(true)
                TextField(prompt, text: $text)
                    .font(.orvya(.body))
                    .focused($focused)
                    .submitLabel(.search)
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
            .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
            Button {
                text = ""
                focused = false
                withAnimation(.snappy(duration: 0.25)) { presented = false }
            } label: {
                // Área de toque com a altura do campo (44 pt), não só a do texto.
                Text("Cancelar")
                    .font(.orvya(.body))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Color.brandPrimary)
            .accessibilityIdentifier("search.cancel")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orvyaCanvas)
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
