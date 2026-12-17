import OrvyaKit
import SwiftUI

// Peças comuns do Assistente (o Captain do web): ícones, textos, situação de acesso e componentes pequenos no tom do
// Assistente (`Color.oCaptain`).

// MARK: - Ícones

enum AssistantIcons {
    /// Ícone de cada habilidade do `/`.
    static func skill(_ id: String) -> OIcon {
        switch id {
        case "resumo": .fileAlt
        case "agenda": .calendarAlt
        case "publicacoes": .bullhorn
        case "audiencia": .gavel
        case "cliente": .user
        case "explicar": .commentLines
        case "pesquisa": .bookOpen
        case "minuta": .fileSignature
        case "email": .envelope
        case "revisar": .checkCircle
        case "prazo": .calculator
        case "tarefas": .tasks
        case "financeiro": .dollarSign
        case "analisar": .layerGroup
        default: .sparkles
        }
    }

    /// Ícone de cada tipo de item citado com @.
    static func mention(_ type: String) -> OIcon {
        switch type {
        case "matter": .folder
        case "contact": .user
        case "activity": .checkSquare
        case "document": .fileAlt
        case "publication": .bullhorn
        default: .link
        }
    }

    /// Ícone do tipo de atividade proposta (ou da minuta).
    static func proposal(_ type: String) -> OIcon {
        switch type {
        case "DEADLINE": .clock
        case "HEARING": .gavel
        case "EVENT": .calendar
        case "DOCUMENT": .fileSignature
        default: .checkSquare
        }
    }

    /// Ícone do tipo de item dos cartões ```orvya ("Prazo", "Audiência", "Processo"...).
    static func itemKind(_ kind: String) -> OIcon {
        let k = AssistantText.fold(kind)
        let table: [([String], OIcon)] = [
            (["audiencia", "sessao", "pericia", "julgamento"], .gavel),
            (["prazo"], .clock),
            (["tarefa"], .checkSquare),
            (["evento", "reuniao", "compromisso", "atividade", "agenda"], .calendar),
            (["atendimento"], .userSound),
            (["processo", "caso", "acao", "recurso", "execucao", "inventario"], .folder),
            (["contato", "cliente", "pessoa", "empresa", "parte", "advogad"], .user),
            (["assinatura", "envelope"], .odsign),
            (["publicacao", "intimacao", "citacao", "diario"], .bullhorn),
            (["documento", "minuta", "arquivo"], .fileAlt),
            (["calculo"], .calculator),
            (["cobranca", "fatura", "boleto", "parcela"], .handHoldingUsd),
            (["lancamento", "financeiro", "pagamento", "receita", "despesa", "honorario"], .dollarSign),
        ]
        for entry in table where entry.0.contains(where: { k.hasPrefix($0) }) {
            return entry.1
        }
        return .fileAlt
    }
}

// MARK: - Textos

enum AssistantText {
    static let disclaimer = "O conteúdo gerado por IA pode ser impreciso. Confira prazos e dados importantes."
    static let unavailableTitle = "O Assistente não está ativo neste escritório"
    static let unavailableMessage = "O Assistente responde perguntas sobre processos, prazos, publicações e clientes, calcula prazos e redige minutas. Quem administra o escritório liga em Configurações › Assistente."
    static let blockedMessage = "Os créditos do Assistente deste mês acabaram. Eles voltam no dia 1º do próximo mês."
    static let genericFailure = "O Assistente não pode responder agora. Tente de novo em instantes."

    /// Sem acento e em minúsculas, para comparar.
    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .trimmingCharacters(in: .whitespaces)
    }

    /// Texto vindo do servidor, com o nome "Assistente" (o servidor ainda diz "Captain") e sem nenhuma oferta de compra
    /// (proibida no iOS): uma mensagem que fale em comprar, contratar ou preços vira o aviso genérico.
    static func clean(_ text: String?) -> String? {
        guard let text = text?.nilIfBlank else { return nil }
        let folded = fold(text)
        let blocked = ["comprar", "compre ", "contrat", "r$", "preco", "upgrade", "adquir", "checkout", "mude de plano",
                       "troque de plano", "assine ", "creditos extras", "pacote de creditos"]
        if blocked.contains(where: { folded.contains($0) }) { return nil }
        return text.replacingOccurrences(of: "Captain", with: "Assistente")
    }

    /// Mensagem para os erros das chamadas do Assistente.
    static func error(_ error: Error) -> String {
        guard let api = error as? APIError else { return APIError.genericMessage }
        if case .network = api {
            return "Sem conexão. O Assistente precisa de internet, e nada fica guardado para enviar depois."
        }
        return clean(api.userMessage) ?? genericFailure
    }

    static func elapsed(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s"
    }
}

// MARK: - Situação de acesso

/// O que a pessoa pode fazer com o Assistente agora, a partir de `GET /captain/status`.
enum AssistantAccess: Equatable {
    /// Situação ainda não conhecida: o campo fica liberado (o servidor responde com o motivo, se for o caso).
    case unknown
    /// O escritório não tem o Assistente.
    case unavailable
    /// Créditos do mês acabados: dá para ler as conversas, não para perguntar.
    case blocked
    /// A pessoa ou a plataforma não pode usar agora (o motivo vem do servidor).
    case restricted(String)
    case ready

    static func of(_ status: CaptainStatus?) -> AssistantAccess {
        guard let status else { return .unknown }
        if !status.available { return .unavailable }
        if status.credits?.blocked == true { return .blocked }
        if !status.canChat { return .restricted(AssistantText.clean(status.reason) ?? AssistantText.genericFailure) }
        return .ready
    }

    var canChat: Bool {
        switch self {
        case .unknown, .ready: true
        default: false
        }
    }
}

// MARK: - Componentes

/// Marca do Assistente: o ícone do Captain no degradê azul do web.
struct AssistantMark: View {
    var size: CGFloat = 16

    var body: some View {
        IconView(.captain, size: size)
            .foregroundStyle(LinearGradient(colors: [Color.oCaptain, Color.oCaptainGlow], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

/// Marca grande da conversa nova, num círculo suave.
struct AssistantHeroMark: View {
    var size: CGFloat = 56

    var body: some View {
        AssistantMark(size: size * 0.5)
            .frame(width: size, height: size)
            .background(Circle().fill(Color.oCaptainSoft))
            .overlay(Circle().strokeBorder(Color.oCaptain.opacity(0.18), lineWidth: 1))
    }
}

/// Selo dos créditos do mês (uso, sem oferta de compra).
struct AssistantCreditsBadge: View {
    let credits: CaptainCredits

    var body: some View {
        let left = CaptainCredits.format(credits.left)
        let text = credits.blocked ? "Sem créditos" : "\(left) \(left == "1" ? "crédito restante" : "créditos restantes")"
        HStack(spacing: 5) {
            IconView(.bolt, size: 12)
            Text(text).font(.oCaptionMedium).monospacedDigit()
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 10)
        .frame(minHeight: 26)
        .background(Capsule().fill(background))
        .overlay(Capsule().strokeBorder(foreground.opacity(0.3), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Créditos do Assistente neste mês: \(CaptainCredits.format(credits.used)) usados de \(CaptainCredits.format(credits.total)). \(text).")
        .accessibilityIdentifier("assistant.credits")
    }

    private var foreground: Color {
        if credits.blocked { return .oDanger }
        if credits.low { return .oWarning }
        return .oCaptain
    }

    private var background: Color {
        if credits.blocked { return .oDangerSoft }
        if credits.low { return .oWarningSoft }
        return .oCaptainSoft
    }
}

/// Pílula removível do campo (habilidade, item citado, análise profunda).
struct AssistantChip: View {
    let text: String
    let icon: OIcon
    var tint: Color = .oCaptain
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            IconView(icon, size: 13)
            Text(text).font(.oFootnoteMedium).lineLimit(1)
            Button(action: remove) {
                IconView(.times, size: 11)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tirar \(text)")
        }
        .foregroundStyle(tint)
        .padding(.leading, 10)
        .padding(.trailing, 3)
        .frame(minHeight: 28)
        .background(Capsule().fill(Color.oCaptainSoft))
        .overlay(Capsule().strokeBorder(Color.oCaptain.opacity(0.25), lineWidth: 1))
    }
}

/// Pílula fixa (sem remover) do balão da pessoa.
struct AssistantTag: View {
    let text: String
    let icon: OIcon
    var accent = false

    var body: some View {
        HStack(spacing: 4) {
            IconView(icon, size: 12)
            Text(text).font(.oCaptionMedium).lineLimit(1)
        }
        .foregroundStyle(accent ? Color.oCaptain : Color.oText)
        .padding(.horizontal, 8)
        .frame(minHeight: 24)
        .background(Capsule().fill(Color.oSurface))
        .overlay(Capsule().strokeBorder(accent ? Color.oCaptain.opacity(0.35) : Color.oBorderSubtle, lineWidth: 1))
    }
}

/// Fileira que quebra linha quando não cabe.
struct AssistantFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + (x > 0 ? spacing : 0)
            widest = max(widest, x)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Texto com o brilho que passa enquanto o Assistente trabalha; parado com "Reduzir movimento".
struct AssistantShimmerText: View {
    let text: String
    var font: Font = .oFootnote
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let base = Text(text).font(font).foregroundStyle(Color.oTextMuted)
        if reduceMotion {
            base
        } else {
            TimelineView(.animation) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                base.overlay {
                    GeometryReader { geo in
                        LinearGradient(stops: [.init(color: Color.oText.opacity(0), location: 0),
                                               .init(color: Color.oText, location: 0.5),
                                               .init(color: Color.oText.opacity(0), location: 1)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.5)
                            .offset(x: (CGFloat(phase) * 1.5 - 0.5) * geo.size.width)
                    }
                    .mask { base }
                }
            }
        }
    }
}

/// Faixa de aviso com o "fechar".
struct AssistantNotice: View {
    let text: String
    var tone: OTone = .warning
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.xs) {
            OBanner(text, tone: tone)
            Button(action: close) {
                IconView(.times, size: 14).foregroundStyle(Color.oTextMuted).frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fechar aviso")
        }
    }
}
