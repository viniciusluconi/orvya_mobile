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

#if DEBUG
/// Prévia do layout sem servidor (`-ui-layout-preview`, só em Debug, LayoutPreviewTests): o Captain responde com dados
/// fictícios (a situação, as habilidades, três conversas e uma conversa com etapas, cartão de itens e proposta), para as
/// capturas mostrarem o chat; os demais pedidos falham como sem conexão, como no resto da prévia.
struct CaptainPreviewTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, (request.httpMethod ?? "GET") == "GET", let body = Self.body(url.path),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) else {
            throw URLError(.cannotConnectToHost)
        }
        return (Data(body.utf8), response)
    }

    private static func body(_ path: String) -> String? {
        guard let range = path.range(of: "/api/v1") else { return nil }
        switch String(path[range.upperBound...]) {
        case "/captain/status": return status
        case "/captain/chat/config": return #"{"status":"# + status + #","skills":"# + skills + #","mentionTypes":["matter","contact","activity","document","publication"]}"#
        case "/captain/chats": return "[" + chats.joined(separator: ",") + "]"
        case "/captain/chats/preview-1": return #"{"chat":"# + chats[0] + #","messages":"# + messages + "}"
        case "/captain/account": return #"{"usage":{"month":"2026-12","actions":38,"includedActions":100,"extraActions":0},"monthlyActionLimit":null}"#
        default: return nil
        }
    }

    private static let status = #"{"available":true,"ready":true,"canUse":true,"features":{"editor":true,"publications":true,"matters":true,"copilot":true,"knowledge":true,"research":true,"triage":true},"reason":null}"#

    private static let skills = #"""
    [{"id":"resumo","label":"Resumir processo","group":"Processos e agenda","description":"Situação atual, linha do tempo, próximos passos e pontos de atenção.","mention":"matter","placeholder":"Cite o processo com @ e, se quiser, o foco do resumo"},
     {"id":"agenda","label":"Minha semana","group":"Processos e agenda","description":"Prazos, audiências e tarefas dos próximos 7 dias, por dia e por urgência.","mention":null,"placeholder":"Pergunte sobre a sua agenda ou peça um período"},
     {"id":"publicacoes","label":"Triagem de publicações","group":"Processos e agenda","description":"O que cada publicação nova pede, a urgência e o prazo calculado.","mention":"publication","placeholder":"Cite uma publicação com @ ou peça a triagem do dia"},
     {"id":"audiencia","label":"Preparar audiência","group":"Processos e agenda","description":"Roteiro, perguntas, documentos e checklist do dia.","mention":"matter","placeholder":"Cite o processo ou a audiência com @"},
     {"id":"cliente","label":"Panorama do cliente","group":"Processos e agenda","description":"Processos, próximas atividades e pendências de um cliente.","mention":"contact","placeholder":"Cite o cliente com @"},
     {"id":"explicar","label":"Explicar ao cliente","group":"Redação","description":"Mensagem simples, sem juridiquês, pronta para o WhatsApp ou e-mail.","mention":"matter","placeholder":"Cite o processo ou a publicação com @"},
     {"id":"minuta","label":"Redigir minuta","group":"Redação","description":"Petição simples, notificação, procuração, contrato ou parecer, pronta para revisar.","mention":"matter","placeholder":"Diga o documento e cite o processo ou o cliente com @"},
     {"id":"email","label":"Escrever e-mail","group":"Redação","description":"E-mail profissional com assunto, para cliente, colega ou cartório.","mention":null,"placeholder":"Para quem e sobre o quê?"},
     {"id":"prazo","label":"Calcular prazo","group":"Cálculos e organização","description":"Vencimento em dias úteis com os feriados do escritório (CPC, arts. 219, 220 e 224).","mention":null,"placeholder":"Ex.: 15 dias úteis a partir da publicação de 02/12"},
     {"id":"tarefas","label":"Transformar em tarefas","group":"Cálculos e organização","description":"Providências com data viram prazos, tarefas e compromissos para conferir.","mention":null,"placeholder":"Cole o texto (ata, e-mail, despacho) ou cite um item com @"}]
    """#

    private static let chats = [
        #"{"id":"preview-1","title":"Prazos da semana","pinned":true,"lastMessageAt":"2026-12-10T18:31:00.000Z","createdAt":"2026-12-10T18:30:00.000Z"}"#,
        #"{"id":"preview-2","title":"Minuta de manifestação sobre o laudo pericial","pinned":false,"lastMessageAt":"2026-12-09T14:05:00.000Z","createdAt":"2026-12-09T13:50:00.000Z"}"#,
        #"{"id":"preview-3","title":"Panorama da cliente Ana Paula Ribeiro","pinned":false,"lastMessageAt":"2026-12-08T11:20:00.000Z","createdAt":"2026-12-08T11:10:00.000Z"}"#,
    ]

    private static let messages = #"""
    [{"id":"preview-m1","role":"USER","content":"O que vence esta semana?","parts":[],"mentions":[],"skill":"agenda","proposals":[],"status":"OK","createdAt":"2026-12-10T18:30:00.000Z"},
     {"id":"preview-m2","role":"ASSISTANT","content":"Esta semana vencem **2 prazos** e há **1 audiência**.","parts":[
       {"type":"tool","name":"listar_prazos","label":"Consultando prazos e audiências","summary":"3 resultados"},
       {"type":"tool","name":"buscar_atividades","label":"Buscando atividades","summary":"2 resultados"},
       {"type":"text","text":"Esta semana vencem **2 prazos** e há **1 audiência**.\n\n```orvya\nPrazo: [Réplica à contestação](?activity=preview-a1)\nQuando: **Segunda, 15/12**\nProcesso: [Silva x Souza](/app/matters/preview-x1)\nResponsável: !!ninguém definido!!\n\nAudiência: [Conciliação](?activity=preview-a2)\nQuando: **Quarta, 17/12, 14h30**\nLocal: 2ª Vara Cível\n```\n\n**Próximo passo:** defina hoje quem cuida da réplica."}],
      "mentions":[],"skill":null,
      "proposals":[{"type":"DEADLINE","title":"Réplica à contestação","date":"2026-12-15","matterTitle":"Silva x Souza","description":"Prazo de 15 dias úteis contado da publicação de 24/11."}],
      "status":"OK","createdAt":"2026-12-10T18:30:20.000Z"}]
    """#
}
#endif
