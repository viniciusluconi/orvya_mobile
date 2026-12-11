import Observation
import OrvyaKit
import SwiftUI

/// Situação do Captain para a sessão e o escritório atuais (`GET /captain/status`), lida uma vez a cada troca de conta
/// ou de escritório. Decide se o botão do topo, o item do Menu e os botões dos detalhes aparecem.
@MainActor
@Observable
final class CaptainStore {
    static let shared = CaptainStore()

    private(set) var status: CaptainStatus?
    @ObservationIgnored private var token = UUID()

    /// O Captain aparece para a pessoa (plano com o Captain e a pessoa liberada para usar).
    var isVisible: Bool { status?.isVisible == true }

    func load(client: APIClient) async {
        let token = UUID()
        self.token = token
        status = nil
        let loaded = try? await CaptainService(client: client).status()
        guard token == self.token else { return }
        status = loaded
    }

    /// Releitura sem apagar a situação atual (ao voltar ao app).
    func refresh(client: APIClient) async {
        let token = self.token
        guard let loaded = try? await CaptainService(client: client).status(), token == self.token else { return }
        status = loaded
    }

    func reset() {
        token = UUID()
        status = nil
    }
}

/// O que a conversa nova já leva ao abrir: o item citado ("Perguntar ao Captain" no processo, na publicação, no
/// contato ou na atividade), a habilidade ("Explicar ao cliente") e um texto inicial. Nada é enviado sem a pessoa.
struct CaptainDraft: Hashable, Sendable {
    var mention: CaptainMention?
    var skill: String?
    var text: String?

    init(mention: CaptainMention? = nil, skill: String? = nil, text: String? = nil) {
        self.mention = mention
        self.skill = skill
        self.text = text
    }

    static func matter(id: String, title: String) -> CaptainDraft {
        CaptainDraft(mention: CaptainMention(type: "matter", id: id, label: title))
    }

    static func publication(id: String, label: String) -> CaptainDraft {
        CaptainDraft(mention: CaptainMention(type: "publication", id: id, label: label))
    }

    static func contact(id: String, name: String) -> CaptainDraft {
        CaptainDraft(mention: CaptainMention(type: "contact", id: id, label: name))
    }

    static func activity(id: String, title: String) -> CaptainDraft {
        CaptainDraft(mention: CaptainMention(type: "activity", id: id, label: title))
    }
}

extension View {
    /// Botão do Captain no topo das abas principais (não é uma aba a mais): abre o chat em tela inteira. Só aparece com
    /// o Captain no plano e a pessoa liberada.
    func captainToolbarButton() -> some View {
        modifier(CaptainToolbarButton())
    }
}

private struct CaptainToolbarButton: ViewModifier {
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content.toolbar {
            if CaptainStore.shared.isVisible {
                ToolbarItem(placement: .topBarTrailing) {
                    // Só a marca do Captain, no azul dos outros botões do cabeçalho (pedido do dono do produto em 11/12/2026:
                    // os botões do Captain no topo iguais aos do app). Abre o chat numa conversa nova, em tela inteira.
                    Button { router.present(.captain(nil)) } label: {
                        CaptainMark(size: 22, color: .brandPrimary)
                    }
                    .orvyaHeaderTint()
                    .accessibilityLabel("Captain")
                    .accessibilityHint("Abre o chat com a IA do Orvya")
                    .accessibilityIdentifier("captain.abrir")
                }
            }
        }
    }
}

/// Botão "Perguntar ao Captain" (e outras ações do Captain) para o topo dos detalhes: um menu com o ícone do Captain.
struct CaptainDetailMenu<Items: View>: View {
    @ViewBuilder var items: () -> Items

    var body: some View {
        Menu {
            items()
        } label: {
            Label {
                Text("Captain")
            } icon: {
                CaptainMark(size: 22, color: .brandPrimary)
            }
        }
        .accessibilityLabel("Captain")
        .accessibilityIdentifier("captain.detalhe")
    }
}

/// Mensagens do Captain para os erros mais comuns (teto do mês, funcionalidade desligada, segredo de justiça).
enum CaptainErrorText {
    static func message(_ error: Error) -> String {
        guard let api = error as? APIError else { return APIError.genericMessage }
        switch api.code {
        case "PLAN_LIMIT_REACHED":
            return api.userMessage + " Respostas extras são contratadas pelo administrador no Orvya, no computador."
        default:
            if case .network = api { return "Sem conexão. O Captain precisa de internet, e nada fica guardado para enviar depois." }
            return api.userMessage
        }
    }
}
