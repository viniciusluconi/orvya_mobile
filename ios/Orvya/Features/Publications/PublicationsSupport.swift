import Foundation
import OrvyaKit
import SwiftUI
import UIKit

// Apoio compartilhado pelas telas de Publicações e do Monitor de buscas (grupo F): texto da publicação, destaques,
// datas, estilos dos tipos de atividade e estados de bloqueio.

/// Aba, busca e período da lista de onde a publicação foi aberta (a página navega pela mesma lista).
struct PubListContext: Hashable, Sendable {
    var status: PublicationStatus
    var query: String
    var period: PublicationPeriod
}

/// Rotas internas da seção Publicações (registradas na tela raiz).
enum PubRoute: Hashable {
    case detail(id: String, context: PubListContext)
    case settings
}

// MARK: - Texto

enum PubText {
    /// Conteúdo em texto puro, sem marcação HTML nem linhas vazias acumuladas (`publicationText` do web).
    static func plain(_ value: String) -> String {
        var text = value
        let tags = #"</?(?:p|div|span|br|table|td|tr|ul|ol|li|h[1-6]|script|style)\b"#
        if text.range(of: tags, options: [.regularExpression, .caseInsensitive]) != nil {
            text = text.replacingOccurrences(of: #"<(script|style)[^>]*>[\s\S]*?</\1>"#, with: "", options: [.regularExpression, .caseInsensitive])
            text = text.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            text = text.replacingOccurrences(of: #"</(?:p|div|tr|li|h[1-6])\s*>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            let entities: [(String, String)] = [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")]
            for (entity, char) in entities {
                text = text.replacingOccurrences(of: entity, with: char)
            }
        }
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        text = text.replacingOccurrences(of: #"[ \t]+\n"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\n(?:[ \t]*\n)+"#, with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Trecho da lista (420 caracteres, como o web).
    static func excerpt(_ value: String) -> String {
        let t = plain(value)
        return t.count > 420 ? String(t.prefix(420)) + "…" : t
    }

    /// "1 processo encontrado" / "3 processos encontrados".
    static func count(_ n: Int, _ singular: String, _ plural: String) -> String {
        n == 1 ? "1 \(singular)" : "\(n) \(plural)"
    }

    enum Mark { case match, deadline, date }

    private static let deadlinePattern = #"prazo\s+(?:legal\s+|comum\s+|sucessivo\s+)?de\s+(?:\d{1,3}|[a-zà-ü]+)\s*(?:\([a-zà-ü\s]+\)\s*)?dias?(?:\s+(?:úteis|uteis|corridos))?"#
    private static let datePattern = #"\b\d{2}/\d{2}/\d{4}(?:,?\s+(?:às|as)\s+\d{1,2}\s*(?:h|:)\s*\d{0,2}(?:min)?)?"#
    private static let longDatePattern = #"\b\d{1,2}\s+de\s+(?:janeiro|fevereiro|março|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)\s+de\s+\d{4}"#

    private struct Found {
        let range: Range<String.Index>
        let mark: Mark
        let rank: Int
    }

    /// Trechos destacados: o termo pesquisado e, com `rules`, os prazos e as datas do texto.
    static func marks(in text: String, query: String?, rules: Bool) -> [(range: Range<String.Index>, mark: Mark)] {
        var found: [Found] = []
        func collect(_ pattern: String, _ mark: Mark, _ rank: Int) {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }
            let ns = NSRange(text.startIndex..<text.endIndex, in: text)
            for m in re.matches(in: text, range: ns) {
                if let r = Range(m.range, in: text), !r.isEmpty { found.append(Found(range: r, mark: mark, rank: rank)) }
            }
        }
        let term = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if term.count >= 2 { collect(NSRegularExpression.escapedPattern(for: term), .match, 0) }
        if rules {
            collect(deadlinePattern, .deadline, 1)
            collect(datePattern, .date, 2)
            collect(longDatePattern, .date, 2)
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

    /// Texto com os destaques como fundo (prazos em vermelho sublinhado, datas em azul, termo pesquisado em amarelo).
    static func highlighted(_ text: String, query: String?, rules: Bool) -> AttributedString {
        var result = AttributedString()
        var at = text.startIndex
        for item in marks(in: text, query: query, rules: rules) {
            if item.range.lowerBound > at { result += AttributedString(String(text[at..<item.range.lowerBound])) }
            var piece = AttributedString(String(text[item.range]))
            switch item.mark {
            case .match:
                piece.backgroundColor = Color.oGold.opacity(0.3)
            case .deadline:
                piece.backgroundColor = Color.oDangerSoft
                piece.foregroundColor = Color.oDangerText
                piece.underlineStyle = Text.LineStyle.single
            case .date:
                piece.backgroundColor = Color.oPrimarySoft
                piece.foregroundColor = Color.oPrimaryText
            }
            result += piece
            at = item.range.upperBound
        }
        if at < text.endIndex { result += AttributedString(String(text[at...])) }
        return result
    }

    /// "MARIA DA SILVA x BANCO" → "Maria da Silva x Banco" (`formatNameCase` simplificado).
    static func nameCase(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "" }
        let letters = value.filter(\.isLetter)
        guard !letters.isEmpty, letters == letters.uppercased() else { return value }
        let small: Set<String> = ["da", "de", "do", "das", "dos", "e", "x", "em", "na", "no", "a", "o"]
        let words = value.lowercased().split(separator: " ", omittingEmptySubsequences: false)
        var out: [String] = []
        for (i, word) in words.enumerated() {
            let w = String(word)
            if i > 0, small.contains(w) {
                out.append(w)
            } else {
                out.append(w.prefix(1).uppercased() + w.dropFirst())
            }
        }
        return out.joined(separator: " ")
    }
}

// MARK: - Datas

enum PubDates {
    /// Meio-dia no fuso, para o seletor mostrar o mesmo dia sem recuar.
    static func noon(_ local: LocalDate, in tz: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.date(from: DateComponents(year: local.year, month: local.month, day: local.day, hour: 12)) ?? Date()
    }

    /// Dia no fuso às 9h (horário padrão das audiências e eventos sugeridos).
    static func nineAM(_ local: LocalDate, in tz: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.date(from: DateComponents(year: local.year, month: local.month, day: local.day, hour: 9)) ?? Date()
    }

    static func local(_ date: Date, in tz: TimeZone) -> LocalDate { LocalDate(date, timeZone: tz) }

    /// "Vence em 11/12/2026", "Até 11/12/2026" ou "18/12/2026 às 14:30".
    static func when(type: String, dueDate: LocalDate?, startAt: Date?, allDay: Bool?, tz: TimeZone) -> String {
        let timed = type == ActivityType.hearing.rawValue || type == ActivityType.event.rawValue
        if timed, let startAt {
            return allDay == true ? BR.date(startAt, timeZone: tz) : BR.dateTime(startAt, timeZone: tz)
        }
        if let dueDate {
            return type == ActivityType.deadline.rawValue ? "Vence em \(BR.date(dueDate))" : "Até \(BR.date(dueDate))"
        }
        if let startAt { return BR.dateTime(startAt, timeZone: tz) }
        return "Sem data"
    }
}

// MARK: - Estilos

enum PubStyle {
    static func icon(_ type: ActivityType?) -> OIcon {
        switch type ?? .task {
        case .task: .checkSquare
        case .event: .calendar
        case .deadline: .clock
        case .hearing: .gavel
        case .record: .fileAlt
        }
    }

    static func tone(_ type: ActivityType?) -> OTone {
        switch type ?? .task {
        case .deadline: .danger
        case .hearing: .warning
        case .task: .primary
        case .event: .success
        case .record: .neutral
        }
    }

    static func tone(_ status: PublicationStatus?) -> OTone {
        switch status ?? .received {
        case .received: .primary
        case .assigned: .success
        case .rejected: .neutral
        }
    }

    static func tone(_ t: LawsuitSearch.Tone) -> OTone {
        switch t {
        case .success: .success
        case .warning: .warning
        case .danger: .danger
        case .info: .primary
        case .neutral: .neutral
        }
    }

    static func urgencyTone(_ u: CaptainUrgency) -> OTone {
        switch u {
        case .high: .danger
        case .medium: .warning
        case .low: .neutral
        }
    }
}

/// Rótulo de `Menu` no desenho do `OChip` com a seta "˅" (ficha branca com contorno; azul claro quando há filtro).
struct PubMenuChipLabel: View {
    let title: String
    var icon: OIcon?
    var isSelected = false

    init(_ title: String, icon: OIcon? = nil, isSelected: Bool = false) {
        self.title = title
        self.icon = icon
        self.isSelected = isSelected
    }

    var body: some View {
        HStack(spacing: 5) {
            if let icon { IconView(icon, size: 12) }
            Text(title).font(.oSubheadline).lineLimit(1)
            IconView(.angleDown, size: 12)
        }
        .foregroundStyle(isSelected ? Color.oPrimaryText : Color.oText)
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .background(Capsule().fill(isSelected ? Color.oPrimarySoft : Color.oSurface))
        .overlay(Capsule().strokeBorder(isSelected ? Color.oPrimary.opacity(0.6) : Color.oBorder, lineWidth: 1))
        .contentShape(Capsule())
    }
}

/// Ícone do tipo de atividade (solto, sem fundo).
struct PubActivityTypeIcon: View {
    let type: ActivityType?
    var body: some View {
        IconTile(icon: PubStyle.icon(type), tone: PubStyle.tone(type), size: 30)
    }
}

/// Bloco claro do Assistente (fundo e borda do `.captain-chip` do web) com a marca à esquerda.
struct PubCaptainBox<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.sm) {
            IconView(.captain, size: 16).foregroundStyle(Color.oCaptain).padding(.top, 2)
            VStack(alignment: .leading, spacing: OSpace.xs) { content() }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.oCaptainSoft, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.control, style: .continuous).strokeBorder(Color.oCaptain.opacity(0.25), lineWidth: 1))
    }
}

/// Linha da triagem do Assistente na lista: o ato, o prazo sugerido e o resumo (como o web).
enum PubTriageLine {
    static func make(_ t: CaptainTriageSummary) -> AttributedString? {
        let act = t.actDescription.nilIfBlank ?? t.actLabel.nilIfBlank
        guard act != nil || !t.summary.isEmpty else { return nil }
        var line = AttributedString()
        if let act {
            var a = AttributedString(act)
            a.font = Font.oFootnoteMedium
            a.foregroundColor = Color.oText
            line += a
        }
        if let due = t.deadline?.dueDate {
            var lead = AttributedString(act == nil ? "Prazo sugerido até " : " · prazo sugerido até ")
            lead.foregroundColor = Color.oText
            var date = AttributedString(BR.date(due))
            date.font = Font.inter(13, .semibold, relativeTo: .footnote)
            date.foregroundColor = Color.oPrimaryText
            line += lead + date
        }
        if !t.summary.isEmpty {
            var summary = AttributedString(line.characters.isEmpty ? t.summary : " — \(t.summary)")
            summary.foregroundColor = Color.oTextMuted
            line += summary
        }
        return line
    }
}

/// Estado de bloqueio (módulo fora do plano ou sem permissão).
struct PubLockedState: View {
    let title: String
    let message: String

    var body: some View {
        OEmptyState(icon: .lock, title: title, message: message)
            .oScreenBackground()
            .accessibilityIdentifier("state.locked")
    }
}

/// Copia para a área de transferência com retorno visual.
@MainActor
func pubCopy(_ text: String, message: String, toasts: ToastCenter) {
    UIPasteboard.general.string = text
    toasts.success(message)
}

/// Mensagem de erro legível.
func pubErrorText(_ error: Error) -> String {
    (error as? APIError)?.userMessage ?? (error as? LocalizedError)?.errorDescription ?? APIError.genericMessage
}
