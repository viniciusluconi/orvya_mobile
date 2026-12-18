import Observation
import OrvyaKit
import SwiftUI

/// Situação do Assistente para a sessão e o escritório atuais (`GET /captain/status`), lida uma vez a cada troca de conta
/// ou de escritório. Decide se o emblema da barra inferior e os botões dos detalhes aparecem.
@MainActor
@Observable
final class CaptainStore {
    static let shared = CaptainStore()

    private(set) var status: CaptainStatus?
    @ObservationIgnored private var token = UUID()

    /// O Assistente aparece para a pessoa (plano com o Assistente e a pessoa liberada para usar).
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

/// O que a conversa nova já leva ao abrir: o item citado ("Perguntar ao Assistente" no processo, na publicação, no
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

/// Botão do Assistente no topo dos detalhes (conversar sobre o processo, resumir o processo): um menu só com a marca.
struct CaptainDetailMenu<Items: View>: View {
    @ViewBuilder var items: () -> Items

    var body: some View {
        Menu {
            items()
        } label: {
            // Só a marca do Assistente em degradê, sem texto (pedidos do dono do produto em 11/12 e 18/12/2026); o nome fica
            // na leitura de tela.
            Label {
                Text("Assistente")
            } icon: {
                CaptainEmblemMark(size: 22)
            }
        }
        .accessibilityLabel("Assistente")
        .accessibilityIdentifier("captain.detalhe")
    }
}

/// Mensagens do Assistente para os erros mais comuns (teto do mês, funcionalidade desligada, segredo de justiça).
enum CaptainErrorText {
    static func message(_ error: Error) -> String {
        guard let api = error as? APIError else { return APIError.genericMessage }
        switch api.code {
        case "PLAN_LIMIT_REACHED":
            // Créditos do mês acabados: só o motivo (a 2.6.0 não vende créditos extras; eles voltam no dia 1º).
            return api.userMessage
        default:
            if case .network = api { return "Sem conexão. O Assistente precisa de internet, e nada fica guardado para enviar depois." }
            return api.userMessage
        }
    }
}

#if DEBUG
/// Prévia do layout sem servidor (`-ui-layout-preview`, só em Debug, LayoutPreviewTests): o Assistente responde com dados
/// fictícios (a situação com os créditos acabando, as habilidades, três conversas e uma conversa com etapas, cartão de
/// itens e proposta) e as Publicações com duas recebidas, uma delas com a triagem do Assistente, para as capturas mostrarem
/// o chat e os blocos azuis; os demais pedidos falham como sem conexão, como no resto da prévia.
struct CaptainPreviewTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let method = request.httpMethod ?? "GET"
        guard let url = request.url, method == "GET" || method == "POST",
              let body = method == "POST" ? StorePreviewData.post(url.path) : Self.body(url.path) ?? StorePreviewData.get(url.path),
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
        case "/captain/publications/triage": return #"{"items":{"preview-p1":"# + triageSummary + "}}"
        case "/captain/publications/preview-p1/triage": return #"{"triage":"# + triage + "}"
        case "/captain/publications/preview-p2/triage": return #"{"triage":null}"#
        case "/publications/counts": return #"{"RECEIVED":33,"ASSIGNED":822,"REJECTED":18,"searches":4}"#
        case "/publications": return #"{"items":["# + (publications + StorePreviewData.publications).joined(separator: ",") + #"],"nextCursor":null,"total":33}"#
        case "/publications/preview-p1": return publications[0]
        case "/publications/preview-p2": return publications[1]
        default: return nil
        }
    }

    private static let status = #"{"available":true,"ready":true,"canUse":true,"features":{"editor":true,"publications":true,"matters":true,"copilot":true,"knowledge":true,"research":true,"triage":true},"reason":null,"credits":{"total":100,"used":84.5,"left":15.5,"low":true,"blocked":false}}"#

    private static let publications = [
        #"{"id":"preview-p1","searchId":"preview-s1","source":"DJEN","publishedAt":"2026-12-10T03:00:00.000Z","journal":"TJSP","content":"Intimação. Fica a parte autora intimada, na pessoa de seu advogado, para, no prazo de 15 (quinze) dias, manifestar-se sobre a contestação e os documentos que a acompanham, sob pena de preclusão.","cnjNumber":"10045671220268260100","cnjFormatted":"1004567-12.2026.8.26.0100","status":"RECEIVED","matterId":"preview-x1","matter":{"id":"preview-x1","recordNumber":"112","label":"Silva x Souza","sublabel":null},"activitiesCount":0,"createdAt":"2026-12-10T06:00:00.000Z"}"#,
        #"{"id":"preview-p2","searchId":"preview-s1","source":"DJEN","publishedAt":"2026-12-09T03:00:00.000Z","journal":"TJMG","content":"Ato ordinatório. Vista às partes do laudo pericial juntado aos autos, pelo prazo comum de 15 dias.","cnjNumber":"50031471220268130024","cnjFormatted":"5003147-12.2026.8.13.0024","status":"RECEIVED","activitiesCount":0,"createdAt":"2026-12-09T06:00:00.000Z"}"#,
    ]

    private static let triageSummary = #"{"urgency":"ALTA","actLabel":"Intimação","actDescription":"Réplica à contestação","summary":"A autora deve se manifestar sobre a contestação e os documentos em 15 dias úteis.","deadline":{"title":"Réplica à contestação","dueDate":"2027-02-03"},"automatic":true}"#

    private static let triage = #"""
    {"result":{"summary":"A autora deve se manifestar sobre a contestação e os documentos juntados, sob pena de preclusão.","actLabel":"Intimação","actDescription":"Réplica à contestação","action":"Preparar a réplica e conferir os documentos novos juntados com a contestação.","deadline":{"days":15,"business":true,"purpose":"Réplica","basis":"CPC, art. 350"},"hearing":null,"urgency":"ALTA","attention":["O prazo fica suspenso no recesso forense, de 20/12 a 20/01.","Os documentos novos podem pedir prova em sentido contrário."],"confidence":"ALTA",
      "suggestions":[{"type":"DEADLINE","title":"Réplica à contestação","dueDate":"2027-02-03","reason":"15 dias úteis contados da publicação de 10/12, com o recesso de 20/12 a 20/01 e os feriados do escritório."}]},
     "notes":[],"automatic":true,"at":"2026-12-10T06:05:00.000Z"}
    """#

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
/// Dados fictícios das capturas da loja na prévia do layout (`-ui-layout-preview`, só em Debug, StoreScreenshotsTests):
/// Processos, Agenda (datas a partir de hoje), a nova audiência (membros, equipes e títulos), Assinaturas eletrônicas
/// (ODSign conectado) e mais publicações recebidas. Os nomes são inventados, no padrão do seed de demonstração.
enum StorePreviewData {
    static func get(_ path: String) -> String? {
        guard let range = path.range(of: "/api/v1") else { return nil }
        switch String(path[range.upperBound...]) {
        case "/auth/csrf": return #"{"csrfToken":"preview"}"#
        case "/activities": return activities
        case "/lookups/members": return members
        case "/lookups/teams": return #"[{"id":"preview-team1","name":"Contencioso cível","memberIds":["preview-user","preview-u2"]}]"#
        case "/activity-title-items/HEARING": return hearingTitles
        case "/suggest": return suggest
        case "/odsign/connection": return odsignConnection
        case "/odsign/envelopes": return #"{"items":["# + envelopes.joined(separator: ",") + #"],"nextCursor":null,"total":4}"#
        case "/odsign/counts": return #"{"all":4,"action":1,"drafts":1,"progress":2,"completed":1,"expiring":0,"closed":0,"deleted":0,"unseen":0}"#
        default: return nil
        }
    }

    static func post(_ path: String) -> String? {
        guard let range = path.range(of: "/api/v1") else { return nil }
        switch String(path[range.upperBound...]) {
        case "/matters/search": return #"{"items":["# + matters.joined(separator: ",") + #"],"nextCursor":null,"total":8,"grandTotal":57}"#
        default: return nil
        }
    }

    /// (título, CNJ, ação, juízo, cliente, ficha)
    private static let matterRows: [(String, String, String, String, String, String)] = [
        ("Comercial Bela Vista Ltda x Ricardo Alves Pinto", "00123456720268160021", "Execução de Título Extrajudicial", "1º Juizado Especial Cível de Cascavel/PR", "Comercial Bela Vista Ltda", "2841"),
        ("Distribuidora Sol Nascente Ltda x Marina Costa Ferreira", "00087124020258160021", "Execução de Título Extrajudicial", "1º Juizado Especial Cível de Cascavel/PR", "Distribuidora Sol Nascente Ltda", "2907"),
        ("Mercado Pinheiral Ltda x Paulo Henrique Duarte", "00198763320258160021", "Ação de Cobrança", "2º Juizado Especial Cível de Cascavel/PR", "Mercado Pinheiral Ltda", "3052"),
        ("Distribuidora Sol Nascente Ltda x Juliana Prates Moreira", "00045211820268160021", "Execução de Título Extrajudicial", "3º Juizado Especial Cível de Cascavel/PR", "Distribuidora Sol Nascente Ltda", "3166"),
        ("Agropecuária Campo Verde Ltda x Sérgio Lima Nunes", "00214570920258160021", "Ação Monitória", "1ª Vara Cível de Cascavel/PR", "Agropecuária Campo Verde Ltda", "3270"),
        ("Transportes Oeste Ltda x Banco Horizonte S.A.", "00033187220268160021", "Revisional de Contrato", "4ª Vara Cível de Cascavel/PR", "Transportes Oeste Ltda", "3311"),
        ("Ana Paula Ribeiro x Construtora Alvorada Ltda", "00155904420258160021", "Indenização por Danos Morais", "2ª Vara Cível de Cascavel/PR", "Ana Paula Ribeiro", "3388"),
        ("Clínica Vida Plena Ltda x Fernanda Souza Lima", "00099342520268160021", "Ação de Cobrança", "3º Juizado Especial Cível de Cascavel/PR", "Clínica Vida Plena Ltda", "3402"),
    ]

    private static var matters: [String] {
        matterRows.enumerated().map { i, m in
            #"{"id":"preview-m\#(i + 1)","recordNumber":"\#(m.5)","title":"\#(m.0)","type":"LAWSUIT","status":"ACTIVE","instance":"FIRST","cnjNumber":"\#(m.1)","clientNames":["\#(m.4)"],"clientIds":["preview-c\#(i + 1)"],"subject":null,"folder":null,"actionType":"\#(m.2)","forum":"\#(m.3)","lastMovementAt":"2026-12-0\#(9 - i % 8)T12:00:00.000Z","isImportant":false,"isMonitored":true,"monitorStatus":"ACTIVE","responsibleId":"preview-user","responsibleTeamId":null,"responsibleTeamName":null,"createdById":"preview-user","parentMatterId":null,"attachedCount":0,"createdAt":"2026-01-10T10:00:00.000Z","distributedAt":"2026-01-05","closedAt":null}"#
        }
    }

    private static let members = #"[{"userId":"preview-user","name":"Marina Duarte","email":"marina@duarte.adv.br","profile":"COORDINATOR","isAdmin":true,"status":"ACTIVE"},{"userId":"preview-u2","name":"Rafael Lima","email":"rafael@duarte.adv.br","profile":"SUPERVISED_LAWYER","isAdmin":false,"status":"ACTIVE"}]"#

    private static let hearingTitles = #"[{"id":"preview-t1","type":"HEARING","name":"Audiência de conciliação","defaultDescription":null},{"id":"preview-t2","type":"HEARING","name":"Audiência de instrução e julgamento","defaultDescription":null},{"id":"preview-t3","type":"HEARING","name":"Audiência una","defaultDescription":null}]"#

    private static var suggest: String {
        "[" + matterRows.prefix(5).enumerated().map { i, m in
            #"{"id":"preview-m\#(i + 1)","label":"\#(m.0)","sublabel":"\#(m.1)","kind":"MATTER"}"#
        }.joined(separator: ",") + "]"
    }

    /// Agenda da semana a partir de hoje, no fuso do escritório.
    private static var activities: String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .current
        let today = cal.startOfDay(for: Date())
        let iso = ISO8601DateFormatter()
        let ymd = DateFormatter()
        ymd.calendar = cal
        ymd.timeZone = cal.timeZone
        ymd.locale = Locale(identifier: "en_US_POSIX")
        ymd.dateFormat = "yyyy-MM-dd"
        func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: today) ?? today }
        func at(_ n: Int, _ h: Int, _ m: Int) -> String { iso.string(from: cal.date(bySettingHour: h, minute: m, second: 0, of: day(n)) ?? today) }
        // (dia, tipo, título, hora de início ou nil, processo)
        let rows: [(Int, String, String, (Int, Int)?, Int)] = [
            (0, "HEARING", "Audiência de conciliação", (14, 0), 0),
            (0, "DEADLINE", "Prazo: manifestação sobre o laudo", nil, 1),
            (0, "TASK", "Acordo (Confirmação de Recebimento)", nil, 3),
            (1, "EVENT", "Reunião com cliente", (16, 30), 4),
            (1, "DEADLINE", "Prazo: réplica à contestação", nil, 6),
            (2, "TASK", "Acordo em Audiência (Confirmação)", nil, 2),
            (3, "HEARING", "Audiência de instrução e julgamento", (10, 0), 5),
            (4, "DEADLINE", "Prazo: contrarrazões ao recurso", nil, 7),
            (6, "HEARING", "Audiência una", (9, 30), 1),
        ]
        let items = rows.enumerated().map { i, r -> String in
            let m = matterRows[r.4]
            let start = r.3.map { "\"" + at(r.0, $0.0, $0.1) + "\"" } ?? "null"
            let end = r.3.map { "\"" + at(r.0, $0.0 + 1, $0.1) + "\"" } ?? "null"
            let place = r.1 == "HEARING" ? #","modality":"PRESENCIAL","courthouse":"Fórum de Cascavel","courtRoom":"Sala 3""# : ""
            return #"{"id":"preview-a\#(i + 1)","type":"\#(r.1)","title":"\#(r.2)","status":"OPEN","priority":\#(r.1 == "DEADLINE" ? 2 : 1),"startAt":\#(start),"endAt":\#(end),"allDay":false,"dueDate":"\#(ymd.string(from: day(r.0)))","responsibleId":"preview-user","createdById":"preview-user","matterId":"preview-m\#(r.4 + 1)","matter":{"id":"preview-m\#(r.4 + 1)","title":"\#(m.0)","type":"LAWSUIT","cnjNumber":"\#(m.1)"},"participantIds":[],"version":1,"createdAt":"2026-12-01T12:00:00.000Z","overdue":false\#(place)}"#
        }
        return #"{"items":["# + items.joined(separator: ",") + #"],"nextCursor":null,"total":\#(items.count),"truncated":false}"#
    }

    private static let odsignConnection = #"""
    {"connected":true,"status":"ACTIVE","statusLabel":"Conectada","canManage":true,"oauthAvailable":true,"appUrl":"https://app.odsign.com.br","autoArchive":true,"lastSyncAt":"2026-12-14T12:00:00.000Z","account":{"id":"2","name":"Duarte & Associados"},
     "plan":{"plan":{"id":9,"name":"Starter","free":true,"status":"free","status_label":"Gratuito","until":"2027-12-31"},"usage":{"envelopes":{"used":0,"limit":5,"remaining":5},"whatsapp":{"used":0,"limit":null,"remaining":null},"sms":{"used":0,"limit":0,"remaining":0}},
      "capabilities":{"channels":[{"key":"email","label":"E-mail","available":true,"reason":null}],"auth_methods":[],"file_types":["PDF","JPG","JPEG","PNG","DOC","DOCX"],"max_files":10,"max_file_mb":25},"links":{"plan":"https://app.odsign.com.br/plano"}},
     "reason":null,"connectedAs":{"name":"Marina Duarte","email":"marina@duarte.adv.br","role":"admin","roleLabel":"Administrador"}}
    """#

    private static let envelopes = [
        #"{"id":"preview-e1","subject":"Contrato de honorários – Comercial Bela Vista","status":"sent","statusLabel":"Em curso","progress":50,"waitingFor":"others","recipientsText":"Ricardo Alves Pinto, Marina Duarte","senderName":"Marina Duarte","origin":"ORVYA","updatedAt":"2026-12-14T11:00:00.000Z"}"#,
        #"{"id":"preview-e2","subject":"Procuração ad judicia – Ana Paula Ribeiro","status":"completed","statusLabel":"Concluído","progress":100,"recipientsText":"Ana Paula Ribeiro","senderName":"Marina Duarte","origin":"ORVYA","completedAt":"2026-12-12T15:00:00.000Z","updatedAt":"2026-12-12T15:00:00.000Z"}"#,
        #"{"id":"preview-e3","subject":"Acordo extrajudicial – Mercado Pinheiral","status":"sent","statusLabel":"Em curso","progress":0,"waitingFor":"me","recipientsText":"Paulo Henrique Duarte, Marina Duarte","senderName":"Marina Duarte","origin":"ORVYA","updatedAt":"2026-12-11T10:00:00.000Z"}"#,
        #"{"id":"preview-e4","subject":"Contrato de prestação de serviços","status":"draft","statusLabel":"Rascunho","progress":0,"recipientsText":"","senderName":"Marina Duarte","origin":"ORVYA","updatedAt":"2026-12-10T09:00:00.000Z"}"#,
    ]

    /// Publicações recebidas além das duas da prévia do Assistente, todas sem triagem.
    static var publications: [String] {
        let texts = [
            "Intimação referente ao movimento (seq. 18) EXPEDIÇÃO DE MANDADO DE PENHORA (30/11/2026). Acesse o sistema Projudi do Paraná para visualizar o conteúdo.",
            "Intimação referente ao movimento (seq. 27) JUNTADA DE INTIMAÇÃO EXPEDIDA (30/11/2026). Acesse o sistema Projudi do Paraná para visualizar o conteúdo.",
            "Intimação referente ao movimento (seq. 41) EXPEDIDO ALVARÁ DE LEVANTAMENTO (27/11/2026). Acesse o sistema Projudi do Paraná para visualizar o conteúdo.",
            "Intimação referente ao movimento (seq. 62) JUNTADA DE ATO ORDINATÓRIO (30/11/2026). Acesse o sistema Projudi do Paraná para visualizar o conteúdo.",
            "Intimação referente ao movimento (seq. 9) DESIGNADA AUDIÊNCIA DE CONCILIAÇÃO (01/12/2026). Acesse o sistema Projudi do Paraná para visualizar o conteúdo.",
            "Intimação referente ao movimento (seq. 33) DECISÃO INTERLOCUTÓRIA (02/12/2026). Acesse o sistema Projudi do Paraná para visualizar o conteúdo.",
        ]
        return texts.enumerated().map { i, text in
            let m = matterRows[i]
            let cnj = BR.cnj(m.1)
            return #"{"id":"preview-p\#(i + 3)","searchId":"preview-s1","source":"DJEN","publishedAt":"2026-12-0\#(8 - i % 6)T03:00:00.000Z","journal":"TJPR","content":"\#(text)","cnjNumber":"\#(m.1)","cnjFormatted":"\#(cnj)","status":"RECEIVED","matterId":"preview-m\#(i + 1)","matter":{"id":"preview-m\#(i + 1)","recordNumber":"\#(m.5)","label":"\#(m.0)","sublabel":null},"activitiesCount":0,"createdAt":"2026-12-08T06:00:00.000Z"}"#
        }
    }
}
#endif
