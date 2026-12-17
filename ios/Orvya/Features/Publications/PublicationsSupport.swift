import Foundation
import OrvyaKit
import SwiftUI
import UIKit

/// Texto, destaques, datas e rótulos compartilhados pelas telas de Publicações, Monitor de buscas e Workflows.
enum PubText {
    /// Conteúdo importado em texto puro, sem linhas vazias acumuladas (`publicationText` do web).
    static func plain(_ value: String) -> String {
        var text = value
        if text.range(of: #"</?(?:p|div|span|br|table|td|tr|ul|ol|li|h[1-6]|script|style)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            text = text.replacingOccurrences(of: #"<(script|style)[^>]*>[\s\S]*?</\1>"#, with: "", options: [.regularExpression, .caseInsensitive])
            text = text.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            text = text.replacingOccurrences(of: #"</(?:p|div|tr|li|h[1-6])\s*>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            for (entity, char) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
                text = text.replacingOccurrences(of: entity, with: char)
            }
        }
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        text = text.replacingOccurrences(of: #"[ \t]+\n"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\n(?:[ \t]*\n)+"#, with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Trecho da lista (420 caracteres).
    static func excerpt(_ value: String) -> String {
        let t = plain(value)
        return t.count > 420 ? String(t.prefix(420)) + "…" : t
    }

    /// Contagem com a palavra no singular ou no plural ("1 processo encontrado", "3 processos encontrados"), no lugar
    /// do "processo(s) encontrado(s)".
    static func count(_ n: Int, _ singular: String, _ plural: String) -> String {
        n == 1 ? "1 \(singular)" : "\(n) \(plural)"
    }

    enum Mark { case match, deadline, date }

    private static let deadline = #"prazo\s+(?:legal\s+|comum\s+|sucessivo\s+)?de\s+(?:\d{1,3}|[a-zà-ü]+)\s*(?:\([a-zà-ü\s]+\)\s*)?dias?(?:\s+(?:úteis|uteis|corridos))?"#
    private static let date = #"\b\d{2}/\d{2}/\d{4}(?:,?\s+(?:às|as)\s+\d{1,2}\s*(?:h|:)\s*\d{0,2}(?:min)?)?"#
    private static let longDate = #"\b\d{1,2}\s+de\s+(?:janeiro|fevereiro|março|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)\s+de\s+\d{4}"#

    /// Trechos destacados: o termo pesquisado e, com `rules`, os prazos e as datas que as regras de sugestão leem.
    static func marks(in text: String, query: String?, rules: Bool) -> [(range: Range<String.Index>, mark: Mark)] {
        var found: [(range: Range<String.Index>, mark: Mark, rank: Int)] = []
        func collect(_ pattern: String, _ mark: Mark, _ rank: Int) {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }
            let ns = NSRange(text.startIndex..<text.endIndex, in: text)
            for m in re.matches(in: text, range: ns) {
                if let r = Range(m.range, in: text), !r.isEmpty { found.append((r, mark, rank)) }
            }
        }
        let term = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if term.count >= 2 { collect(NSRegularExpression.escapedPattern(for: term), .match, 0) }
        if rules {
            collect(deadline, .deadline, 1)
            collect(date, .date, 2)
            collect(longDate, .date, 2)
        }
        found.sort { a, b in
            if a.range.lowerBound != b.range.lowerBound { return a.range.lowerBound < b.range.lowerBound }
            if a.rank != b.rank { return a.rank < b.rank }
            return a.range.upperBound > b.range.upperBound
        }
        var out: [(range: Range<String.Index>, mark: Mark)] = []
        var at = text.startIndex
        for f in found where f.range.lowerBound >= at {
            out.append((f.range, f.mark))
            at = f.range.upperBound
        }
        return out
    }

    /// Texto com os destaques como fundo colorido (prazos no vermelho dos prazos, datas no azul das tarefas).
    static func highlighted(_ text: String, query: String?, rules: Bool) -> AttributedString {
        var result = AttributedString()
        var at = text.startIndex
        for item in marks(in: text, query: query, rules: rules) {
            if item.range.lowerBound > at { result += AttributedString(String(text[at..<item.range.lowerBound])) }
            var piece = AttributedString(String(text[item.range]))
            switch item.mark {
            case .match: piece.backgroundColor = Color.yellow.opacity(0.35)
            case .deadline:
                piece.backgroundColor = Color.statusDanger.opacity(0.16)
                piece.underlineStyle = Text.LineStyle.single
            case .date: piece.backgroundColor = Color.brandPrimary.opacity(0.14)
            }
            result += piece
            at = item.range.upperBound
        }
        if at < text.endIndex { result += AttributedString(String(text[at...])) }
        return result
    }
}

/// Datas civis e instantes no fuso da pessoa (padrão America/Sao_Paulo), para os seletores de data.
enum PubDates {
    /// Meio-dia no fuso, para o seletor mostrar o mesmo dia sem recuar.
    static func date(from local: LocalDate, in tz: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.date(from: DateComponents(year: local.year, month: local.month, day: local.day, hour: 12)) ?? Date()
    }

    static func local(from date: Date, in tz: TimeZone) -> LocalDate { LocalDate(date, timeZone: tz) }

    /// Dia no fuso às 9h (horário padrão das audiências e eventos sugeridos).
    static func nineAM(_ local: LocalDate, in tz: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.date(from: DateComponents(year: local.year, month: local.month, day: local.day, hour: 9)) ?? Date()
    }

    /// "Vence em 11/12/2026", "Até 11/12/2026" ou "18/12/2026 às 14:30" (quando da atividade nas listas).
    static func when(type: String, dueDate: LocalDate?, startAt: Date?, allDay: Bool?, tz: TimeZone) -> String {
        if type == ActivityType.hearing.rawValue || type == ActivityType.event.rawValue, let startAt {
            return allDay == true ? BR.date(startAt, timeZone: tz) : BR.dateTime(startAt, timeZone: tz)
        }
        if let dueDate { return type == ActivityType.deadline.rawValue ? "Vence em \(BR.date(dueDate))" : "Até \(BR.date(dueDate))" }
        return "Sem data"
    }
}

extension ActivityType {
    /// Símbolo do tipo nas listas do grupo: o mesmo das atividades (`systemImage`), para o tipo ter um só desenho no app
    /// (antes o prazo usava a bandeira, que é a prioridade, e a tarefa o visto, que é concluir).
    var pubSymbol: String { systemImage }

    var pubTone: StatusTone {
        switch self {
        case .deadline: .danger
        case .hearing: .warning
        case .task: .info
        case .event: .success
        case .record: .neutral
        }
    }
}

/// Ícone redondo do tipo de atividade.
struct PubActivityTypeIcon: View {
    let type: ActivityType?

    var body: some View {
        let t = type ?? .task
        Image(systemName: t.pubSymbol)
            .font(.orvya(.footnote))
            .foregroundStyle(t.pubTone.color)
            .frame(width: 28, height: 28)
            .background(t.pubTone.color.opacity(0.12), in: Circle())
            .accessibilityHidden(true)
    }
}

extension PublicationStatus {
    var tone: StatusTone {
        switch self {
        case .received: .info
        case .assigned: .success
        case .rejected: .neutral
        }
    }
}

extension LawsuitSearch.Tone {
    var statusTone: StatusTone {
        switch self {
        case .success: .success
        case .warning: .warning
        case .danger: .danger
        case .info: .info
        case .neutral: .neutral
        }
    }
}

/// Copia para a área de transferência com retorno visual.
@MainActor
func pubCopy(_ text: String, message: String, toasts: ToastCenter) {
    UIPasteboard.general.string = text
    toasts.success(message)
}

/// Conteúdo para módulo fora do plano ou sem permissão (o servidor também recusa).
struct PubLockedView: View {
    let title: String
    let message: String

    var body: some View {
        OrvyaUnavailableView {
            Label(title, systemImage: "lock")
        } description: {
            Text(message)
        }
        .accessibilityIdentifier("state.locked")
    }
}
