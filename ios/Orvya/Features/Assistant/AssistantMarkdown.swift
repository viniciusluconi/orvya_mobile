import OrvyaKit
import SwiftUI

/// Bloco de uma resposta do Assistente: parágrafo, título, item de lista, tabela, código e o cartão de itens do Orvya
/// (bloco ```orvya, com "Tipo: [Nome](link)" na primeira linha e "Rótulo: valor" nas seguintes).
enum AssistantMarkdownBlock: Hashable {
    case paragraph(String)
    case heading(Int, String)
    case bullet(String)
    case numbered(String, String)
    case quote(String)
    case rule
    case table([[String]])
    case code(String)
    case cards([[String]])
}

enum AssistantMarkdown {
    /// Divide o texto em blocos (o Markdown que o chat usa: parágrafos curtos, listas, tabelas, títulos e ```orvya).
    static func blocks(_ text: String) -> [AssistantMarkdownBlock] {
        var out: [AssistantMarkdownBlock] = []
        var paragraph: [String] = []
        var table: [[String]] = []
        var fenceLang: String?
        var fenceLines: [String] = []

        func flushParagraph() {
            let joined = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { out.append(.paragraph(joined)) }
            paragraph = []
        }
        func flushTable() {
            if !table.isEmpty { out.append(.table(table)) }
            table = []
        }
        func closeFence(_ lang: String) {
            if lang == "orvya" {
                out.append(.cards(cardGroups(fenceLines)))
            } else {
                out.append(.code(fenceLines.joined(separator: "\n")))
            }
            fenceLines = []
        }

        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let lang = fenceLang {
                if line.hasPrefix("```") {
                    closeFence(lang)
                    fenceLang = nil
                } else {
                    fenceLines.append(raw)
                }
                continue
            }
            if line.hasPrefix("```") {
                flushParagraph()
                flushTable()
                fenceLang = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces).lowercased()
                fenceLines = []
                continue
            }
            if line.hasPrefix("|") {
                flushParagraph()
                let cells = line.trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                    .components(separatedBy: "|")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                let isSeparator = cells.allSatisfy { cell in !cell.isEmpty && cell.allSatisfy { ch in "-: ".contains(ch) } }
                if !isSeparator { table.append(cells) }
                continue
            }
            flushTable()
            if line.isEmpty {
                flushParagraph()
            } else if line == "---" || line == "***" || line == "___" {
                flushParagraph()
                out.append(.rule)
            } else if line.hasPrefix("#") {
                flushParagraph()
                let level = line.prefix(while: { $0 == "#" }).count
                out.append(.heading(min(level, 6), line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("> ") {
                flushParagraph()
                out.append(.quote(String(line.dropFirst(2))))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                flushParagraph()
                out.append(.bullet(String(line.dropFirst(2))))
            } else if let numbered = numberedItem(line) {
                flushParagraph()
                out.append(.numbered(numbered.0, numbered.1))
            } else {
                paragraph.append(line)
            }
        }
        if let lang = fenceLang {
            // Resposta ainda chegando (ou cortada) com o bloco aberto: mostra o que já veio.
            closeFence(lang)
        }
        flushTable()
        flushParagraph()
        return out
    }

    /// "1. texto" → ("1", "texto").
    private static func numberedItem(_ line: String) -> (String, String)? {
        guard let dot = line.firstIndex(of: ".") else { return nil }
        let number = line[..<dot]
        guard !number.isEmpty, number.count <= 3, number.allSatisfy(\.isNumber) else { return nil }
        let rest = line[line.index(after: dot)...]
        guard rest.hasPrefix(" ") else { return nil }
        return (String(number), rest.trimmingCharacters(in: .whitespaces))
    }

    /// Itens do bloco ```orvya, separados por linha em branco.
    static func cardGroups(_ lines: [String]) -> [[String]] {
        var groups: [[String]] = []
        var current: [String] = []
        for l in lines {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.isEmpty {
                if !current.isEmpty { groups.append(current) }
                current = []
            } else {
                current.append(t)
            }
        }
        if !current.isEmpty { groups.append(current) }
        return groups
    }

    /// Texto de uma linha com o Markdown em linha (negrito, itálico, código e links) e os destaques do Assistente:
    /// !!vermelho!! (problema, pendência) e ++verde++ (resolvido). Os negritos usam `strong` (a Inter seminegrito).
    static func inline(_ text: String, strong: Font, link: Color = .oCaptain) -> AttributedString {
        var out = AttributedString()
        var rest = Substring(text)
        while !rest.isEmpty {
            let red = rest.range(of: "!!")
            let green = rest.range(of: "++")
            let candidates = [red, green].compactMap { $0 }
            guard let start = candidates.min(by: { $0.lowerBound < $1.lowerBound }) else {
                out += markdown(String(rest), link: link)
                break
            }
            let marker = String(rest[start])
            let after = rest[start.upperBound...]
            guard let end = after.range(of: marker) else {
                out += markdown(String(rest), link: link)
                break
            }
            out += markdown(String(rest[..<start.lowerBound]), link: link)
            var colored = markdown(String(after[..<end.lowerBound]), link: link)
            colored.foregroundColor = marker == "!!" ? Color.oDanger : Color.oSuccess
            out += colored
            rest = after[end.upperBound...]
        }
        let strongRanges = out.runs
            .filter { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }
            .map(\.range)
        for range in strongRanges {
            out[range].font = strong
        }
        return out
    }

    private static func markdown(_ s: String, link: Color) -> AttributedString {
        guard !s.isEmpty else { return AttributedString() }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                              failurePolicy: .returnPartiallyParsedIfPossible)
        var parsed = (try? AttributedString(markdown: s, options: options)) ?? AttributedString(s)
        let linkRanges = parsed.runs.filter { $0.link != nil }.map(\.range)
        for range in linkRanges {
            parsed[range].foregroundColor = link
        }
        return parsed
    }

    /// Texto puro (sem os marcadores), para copiar e compartilhar.
    static func plain(_ text: String) -> String {
        var s = text
        for token in ["!!", "++", "**", "```orvya", "```"] { s = s.replacingOccurrences(of: token, with: "") }
        if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^)]*\)"#) {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "$1")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - HTML (salvar a minuta nos documentos)

    /// Minuta em Markdown como HTML simples para o editor de documentos do Orvya.
    static func html(_ text: String) -> String {
        var out: [String] = []
        var list: String?
        func closeList() {
            if let tag = list { out.append("</\(tag)>") }
            list = nil
        }
        func open(_ tag: String) {
            if list != tag {
                closeList()
                out.append("<\(tag)>")
                list = tag
            }
        }
        for block in blocks(text) {
            switch block {
            case let .paragraph(s):
                closeList()
                out.append("<p>\(inlineHTML(s).replacingOccurrences(of: "\n", with: "<br>"))</p>")
            case let .heading(level, s):
                closeList()
                let tag = "h\(min(max(level, 1), 3))"
                out.append("<\(tag)>\(inlineHTML(s))</\(tag)>")
            case let .bullet(s):
                open("ul")
                out.append("<li>\(inlineHTML(s))</li>")
            case let .numbered(_, s):
                open("ol")
                out.append("<li>\(inlineHTML(s))</li>")
            case let .quote(s):
                closeList()
                out.append("<blockquote>\(inlineHTML(s))</blockquote>")
            case .rule:
                closeList()
                out.append("<hr>")
            case let .table(rows):
                closeList()
                let body = rows.map { row in "<tr>" + row.map { "<td>\(inlineHTML($0))</td>" }.joined() + "</tr>" }.joined()
                out.append("<table>\(body)</table>")
            case let .code(s):
                closeList()
                out.append("<pre>\(escape(s))</pre>")
            case let .cards(groups):
                closeList()
                for group in groups {
                    out.append("<p>" + group.map { inlineHTML($0) }.joined(separator: "<br>") + "</p>")
                }
            }
        }
        closeList()
        return out.joined(separator: "\n")
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func inlineHTML(_ s: String) -> String {
        var t = escape(s)
        for token in ["!!", "++"] { t = t.replacingOccurrences(of: token, with: "") }
        let rules: [(String, String)] = [
            (#"\*\*(.+?)\*\*"#, "<strong>$1</strong>"),
            (#"(?<![\*\w])\*(?!\s)(.+?)(?<!\s)\*(?![\*\w])"#, "<em>$1</em>"),
            (#"\[([^\]]+)\]\([^)]*\)"#, "$1"),
        ]
        for (pattern, template) in rules {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                t = regex.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: template)
            }
        }
        return t
    }
}

// MARK: - Visual

/// Resposta do Assistente desenhada a partir do Markdown, como as respostas do web: texto em Inter 15, títulos no peso
/// 600, listas com marcador, tabelas compactas numa caixa cinza, código em fonte fixa e os itens do Orvya num cartão.
/// Os links do Orvya abrem as telas do app (`assistantLinks`).
struct AssistantMarkdownView: View {
    let text: String
    var compact = false

    private var bodyFont: Font { compact ? .oSubheadline : .oCallout }
    private var strongFont: Font { compact ? .inter(14, .semibold, relativeTo: .subheadline) : .inter(15, .semibold, relativeTo: .callout) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(AssistantMarkdown.blocks(text).enumerated()), id: \.offset) { _, block in
                AssistantMarkdownBlockView(block: block, bodyFont: bodyFont, strongFont: strongFont)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AssistantMarkdownBlockView: View {
    let block: AssistantMarkdownBlock
    let bodyFont: Font
    let strongFont: Font

    var body: some View {
        switch block {
        case let .paragraph(s):
            Text(AssistantMarkdown.inline(s, strong: strongFont))
                .font(bodyFont)
                .foregroundStyle(Color.oText)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case let .heading(level, s):
            Text(AssistantMarkdown.inline(s, strong: Self.headingFont(level)))
                .font(Self.headingFont(level))
                .foregroundStyle(Color.oText)
                .padding(.top, level <= 2 ? 6 : 2)
                .accessibilityAddTraits(.isHeader)
        case let .bullet(s):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(Color.oTextMuted)
                    .frame(width: 5, height: 5)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                    .accessibilityHidden(true)
                Text(AssistantMarkdown.inline(s, strong: strongFont))
                    .font(bodyFont)
                    .foregroundStyle(Color.oText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 4)
        case let .numbered(n, s):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(n).").font(bodyFont).monospacedDigit().foregroundStyle(Color.oTextMuted)
                Text(AssistantMarkdown.inline(s, strong: strongFont))
                    .font(bodyFont)
                    .foregroundStyle(Color.oText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case let .quote(s):
            HStack(spacing: 10) {
                Rectangle().fill(Color.oBorder).frame(width: 3)
                Text(AssistantMarkdown.inline(s, strong: strongFont))
                    .font(bodyFont)
                    .foregroundStyle(Color.oTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .rule:
            ODivider().padding(.vertical, 4)
        case let .table(rows):
            AssistantTableView(rows: rows)
        case let .code(s):
            AssistantCodeBlock(code: s)
        case let .cards(groups):
            AssistantItemCards(groups: groups)
        }
    }

    static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .inter(20, .semibold, relativeTo: .title3)
        case 2: .inter(18, .semibold, relativeTo: .title3)
        default: .inter(16, .semibold, relativeTo: .headline)
        }
    }
}

/// Bloco de código com copiar.
private struct AssistantCodeBlock: View {
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        copied = false
                    }
                } label: {
                    IconView(copied ? .copyCheck : .copy, size: 14)
                        .foregroundStyle(Color.oTextMuted)
                        .frame(width: 32, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copied ? "Copiado" : "Copiar código")
            }
            ScrollView(.horizontal) {
                Text(code)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Color.oText)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                    .textSelection(.enabled)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.oField, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
    }
}

/// Tabela da resposta, compacta como a do web: cabeçalho no peso médio, uma linha fina entre as linhas e rolagem lateral
/// quando é mais larga que a tela.
private struct AssistantTableView: View {
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            AssistantTableCell(text: cell, header: i == 0)
                        }
                    }
                    if i < rows.count - 1 {
                        Rectangle()
                            .fill(Color.oBorderSubtle)
                            .frame(height: 1)
                            .gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
            .padding(4)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
        .textSelection(.enabled)
    }
}

private struct AssistantTableCell: View {
    let text: String
    let header: Bool

    var body: some View {
        Text(AssistantMarkdown.inline(text, strong: .oFootnoteMedium))
            .font(header ? .oFootnoteMedium : .oFootnote)
            .monospacedDigit()
            .foregroundStyle(header ? Color.oTextMuted : Color.oText)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
    }
}

/// Bloco ```orvya como cartão (o `ItemCard` do web): ícone do tipo no azul do Assistente, "Tipo · nome" e as linhas
/// "Rótulo: valor" em duas colunas. Vários itens no mesmo bloco ficam no mesmo cartão, separados por linha fina.
private struct AssistantItemCards: View {
    let groups: [[String]]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.offset) { i, lines in
                if i > 0 { ODivider() }
                AssistantItemCard(lines: lines)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oCaptain.opacity(0.25), lineWidth: 1))
    }
}

private struct AssistantItemCard: View {
    let lines: [String]

    var body: some View {
        let head = Self.split(lines.first ?? "")
        let rows = lines.dropFirst().map(Self.split)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                IconView(AssistantIcons.itemKind(head.0 ?? ""), size: 15)
                    .foregroundStyle(Color.oCaptain)
                    .frame(width: 18)
                Text(Self.title(kind: head.0, title: head.1))
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oText)
                    .lineLimit(2)
            }
            if !rows.isEmpty {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 4) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        if let label = row.0 {
                            GridRow {
                                Text(label)
                                    .foregroundStyle(Color.oTextMuted)
                                    .fixedSize()
                                Text(AssistantMarkdown.inline(row.1, strong: .oFootnoteMedium))
                                    .foregroundStyle(Color.oText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            Text(AssistantMarkdown.inline(row.1, strong: .oFootnoteMedium))
                                .foregroundStyle(Color.oTextMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .gridCellColumns(2)
                        }
                    }
                }
                .font(.oFootnote)
            }
        }
        .padding(.vertical, 10)
    }

    /// "Tipo · nome" (o tipo some quando o nome já começa por ele, como "Audiência de conciliação").
    private static func title(kind: String?, title: String) -> AttributedString {
        var name = AssistantMarkdown.inline(title, strong: .oSubheadlineMedium, link: .oText)
        name.font = .oSubheadlineMedium
        guard let kind, !AssistantText.fold(AssistantMarkdown.plain(title)).hasPrefix(AssistantText.fold(kind)) else { return name }
        var prefix = AttributedString("\(kind) · ")
        prefix.foregroundColor = Color.oTextMuted
        return prefix + name
    }

    /// "Rótulo: valor" (o rótulo não tem link nem colchetes).
    static func split(_ line: String) -> (String?, String) {
        guard let colon = line.firstIndex(of: ":") else { return (nil, line) }
        let label = String(line[..<colon])
        guard !label.isEmpty, label.count <= 30, !label.contains("["), !label.contains("("), !label.contains("*") else { return (nil, line) }
        return (label, String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
    }
}

// MARK: - Links

extension View {
    /// Links das respostas: os do Orvya (`/app/...`, `?activity=ID`, `orvya.net`) abrem a tela no app; os demais, o
    /// navegador.
    func assistantLinks(_ router: AppRouter) -> some View {
        environment(\.openURL, OpenURLAction { url in
            MainActor.assumeIsolated { assistantOpen(url, router: router) }
        })
    }
}

@MainActor
private func assistantOpen(_ url: URL, router: AppRouter) -> OpenURLAction.Result {
    let isOrvya = url.scheme == nil || url.scheme == "orvya" || url.host?.hasSuffix("orvya.net") == true
    guard isOrvya else { return .systemAction }
    guard let route = AppRouter.route(fromPath: url.path, query: url.query) else { return .discarded }
    if case .section = route {
        router.navigate(to: route)
    } else {
        router.push(route)
    }
    return .handled
}
