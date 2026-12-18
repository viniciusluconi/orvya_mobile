import OrvyaKit
import SwiftUI
import UIKit

/// Bloco de uma resposta do Assistente em Markdown: parágrafo, título (com o nível), item de lista (com o nível de recuo),
/// citação, linha, tabela, código e o cartão de itens do Orvya (bloco ```orvya, com "Tipo: [Nome](link)" na primeira linha
/// e "Rótulo: valor" nas seguintes). Cobre o que o markdown.tsx do web cobre; marcação pela metade (a resposta chegando)
/// aparece como texto.
enum CaptainMarkdownBlock: Hashable {
    case paragraph(String)
    case heading(Int, String)
    case bullet(Int, String)
    case numbered(Int, String, String)
    case quote(String)
    case rule
    case table([[String]])
    case code(String)
    case cards([[String]])
}

enum CaptainMarkdown {
    /// Divide o texto em blocos.
    static func blocks(_ text: String) -> [CaptainMarkdownBlock] {
        var out: [CaptainMarkdownBlock] = []
        var paragraph: [String] = []
        var table: [[String]] = []
        var quote: [String] = []
        var fence: (lang: String, lines: [String])?

        func flushParagraph() {
            let joined = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { out.append(.paragraph(joined)) }
            paragraph = []
        }
        func flushTable() {
            if !table.isEmpty { out.append(.table(table)) }
            table = []
        }
        func flushQuote() {
            let joined = quote.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { out.append(.quote(joined)) }
            quote = []
        }
        func flushAll() {
            flushParagraph()
            flushTable()
            flushQuote()
        }

        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if var current = fence {
                if line.hasPrefix("```") || line.hasPrefix("~~~") {
                    out.append(current.lang == "orvya" ? .cards(cardGroups(current.lines)) : .code(current.lines.joined(separator: "\n")))
                    fence = nil
                } else {
                    current.lines.append(raw)
                    fence = current
                }
                continue
            }
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                flushAll()
                fence = (String(line.dropFirst(3)).trimmingCharacters(in: CharacterSet(charactersIn: "`~ ")).lowercased(), [])
                continue
            }
            if line.hasPrefix(">") {
                flushParagraph()
                flushTable()
                var body = line.dropFirst()
                if body.hasPrefix(" ") { body = body.dropFirst() }
                quote.append(String(body))
                continue
            }
            flushQuote()
            if line.hasPrefix("|") {
                flushParagraph()
                let cells = line.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                // Linha separadora do cabeçalho (|---|:---:|).
                if cells.allSatisfy({ cell in !cell.isEmpty && cell.allSatisfy { ch in "-: ".contains(ch) } }) { continue }
                table.append(cells)
                continue
            }
            flushTable()
            let level = min(3, indent(of: raw) / 2)
            if line.isEmpty {
                flushParagraph()
            } else if isRule(line) {
                flushParagraph()
                out.append(.rule)
            } else if line.hasPrefix("#"), let space = line.firstIndex(of: " "), line[..<space].allSatisfy({ $0 == "#" }) {
                flushParagraph()
                let hashes = line[..<space].count
                out.append(.heading(min(hashes, 6), line[space...].trimmingCharacters(in: CharacterSet(charactersIn: "# "))))
            } else if let marker = ["- ", "* ", "+ ", "• "].first(where: { line.hasPrefix($0) }) {
                flushParagraph()
                out.append(.bullet(level, String(line.dropFirst(marker.count))))
            } else if let item = numberedItem(line) {
                flushParagraph()
                out.append(.numbered(level, item.0, item.1))
            } else {
                paragraph.append(line)
            }
        }
        if let open = fence {
            // Resposta ainda chegando (ou cortada) com o bloco aberto: mostra o que já veio.
            out.append(open.lang == "orvya" ? .cards(cardGroups(open.lines)) : .code(open.lines.joined(separator: "\n")))
        }
        flushAll()
        return out
    }

    /// Recuo da linha em espaços (a tabulação vale 4).
    private static func indent(of line: String) -> Int {
        var n = 0
        for ch in line {
            if ch == " " { n += 1 } else if ch == "\t" { n += 4 } else { break }
        }
        return n
    }

    /// Linha horizontal: três ou mais "-", "*" ou "_" (com ou sem espaços entre eles).
    private static func isRule(_ line: String) -> Bool {
        let chars = line.filter { $0 != " " }
        guard chars.count >= 3, let first = chars.first, "-*_".contains(first) else { return false }
        return chars.allSatisfy { $0 == first }
    }

    /// Item numerado ("1. texto" ou "1) texto").
    private static func numberedItem(_ line: String) -> (String, String)? {
        guard let end = line.firstIndex(where: { $0 == "." || $0 == ")" }) else { return nil }
        let number = line[..<end]
        guard !number.isEmpty, number.count <= 3, number.allSatisfy(\.isNumber) else { return nil }
        let rest = line[line.index(after: end)...]
        guard rest.hasPrefix(" ") else { return nil }
        return (String(number), rest.trimmingCharacters(in: .whitespaces))
    }

    /// Itens do bloco ```orvya, separados por linha em branco (o marcador de lista que o modelo às vezes põe sai).
    static func cardGroups(_ lines: [String]) -> [[String]] {
        var groups: [[String]] = []
        var current: [String] = []
        for l in lines {
            var t = l.trimmingCharacters(in: .whitespaces)
            if let marker = ["- ", "* ", "• "].first(where: { t.hasPrefix($0) }) { t = String(t.dropFirst(marker.count)) }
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

    /// Texto de uma linha com o Markdown em linha (negrito, itálico, tachado, código e links) e os destaques do
    /// Assistente: !!vermelho!! (problema, pendência) e ++verde++ (resolvido), no peso médio. O negrito usa `strong` (no
    /// peso médio, o teto de 500 do chat do web) e, com `strongColor`, a cor dele (os valores dos cartões, em azul); os
    /// links vão no azul do Assistente (ou em `link`).
    static func inline(_ text: String, strong: Font? = nil, strongColor: Color? = nil, link: Color = .captainAccent) -> AttributedString {
        var out = AttributedString()
        var rest = Substring(text)
        while !rest.isEmpty {
            let red = rest.range(of: "!!")
            let green = rest.range(of: "++")
            guard let start = [red, green].compactMap({ $0 }).min(by: { $0.lowerBound < $1.lowerBound }) else {
                out += markdown(String(rest), link: link)
                break
            }
            let marker = String(rest[start])
            let after = rest[start.upperBound...]
            // Só vira destaque com texto colado nas marcas (o "C++" de uma frase fica como está).
            guard let end = after.range(of: marker), !after[..<end.lowerBound].isEmpty,
                  after.first?.isWhitespace == false else {
                out += markdown(String(rest[..<start.upperBound]), link: link)
                rest = after
                continue
            }
            out += markdown(String(rest[..<start.lowerBound]), link: link)
            var colored = markdown(String(after[..<end.lowerBound]), link: link)
            colored.foregroundColor = marker == "!!" ? Color.statusDanger : Color.statusSuccess
            if let strong { colored.font = strong }
            out += colored
            rest = after[end.upperBound...]
        }
        let emphasized = out.runs.filter { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }.map(\.range)
        for range in emphasized {
            if let strong {
                out[range].font = strong
                out[range].inlinePresentationIntent?.remove(.stronglyEmphasized)
            }
            if let strongColor { out[range].foregroundColor = strongColor }
        }
        // Código em linha no cinza névoa, como o `code` do web.
        let code = out.runs.filter { $0.inlinePresentationIntent?.contains(.code) == true }.map(\.range)
        for range in code { out[range].backgroundColor = Color.orvyaSoft }
        return out
    }

    private static func markdown(_ s: String, link: Color) -> AttributedString {
        guard !s.isEmpty else { return AttributedString() }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        var parsed = (try? AttributedString(markdown: s, options: options)) ?? AttributedString(s)
        for run in parsed.runs where run.link != nil {
            parsed[run.range].foregroundColor = link
        }
        return parsed
    }

    /// Texto puro (sem os marcadores), para copiar e compartilhar.
    static func plain(_ text: String) -> String {
        var s = text
        for token in ["!!", "++", "**", "~~", "```orvya", "```"] { s = s.replacingOccurrences(of: token, with: "") }
        // [nome](link) vira só o nome.
        s = replace(s, #"\[([^\]]+)\]\([^)]*\)"#, "$1")
        // Títulos sem os "#".
        s = replace(s, #"(?m)^\s{0,3}#{1,6}\s+"#, "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A minuta em HTML escapado, para salvar nos documentos do Orvya (o servidor ainda sanitiza), como o
    /// `markdownToHtml` do web.
    static func html(_ text: String) -> String {
        var out = ""
        // Listas abertas, da mais externa à mais interna, com o nível de recuo e se o último item ainda está aberto (o
        // item fica aberto até o próximo, para a lista de um nível abaixo entrar nele, como no HTML do web).
        var lists: [(tag: String, level: Int, itemOpen: Bool)] = []
        func closeLists(above level: Int) {
            while let last = lists.last, last.level > level {
                if last.itemOpen { out += "</li>" }
                out += "</\(last.tag)>"
                lists.removeLast()
            }
        }
        func closeList() { closeLists(above: -1) }
        func openList(_ tag: String, level: Int, number: String?) {
            // A numeração que não começa em 1 (cláusula 5 em diante) fica no `start` da lista.
            let start = tag == "ol" ? number.flatMap { Int($0) }.flatMap { $0 == 1 ? nil : " start=\"\($0)\"" } ?? "" : ""
            out += "<\(tag)\(start)>"
            lists.append((tag, level, false))
        }
        func listItem(_ tag: String, level: Int, number: String?, html: String) {
            closeLists(above: level)
            if let last = lists.last, last.level == level {
                if last.tag != tag {
                    closeLists(above: level - 1)
                    openList(tag, level: level, number: number)
                } else if last.itemOpen {
                    out += "</li>"
                }
            } else {
                openList(tag, level: level, number: number)
            }
            out += "<li>" + html
            lists[lists.count - 1].itemOpen = true
        }
        for block in blocks(text) {
            switch block {
            case let .paragraph(s):
                closeList()
                out += "<p>" + inlineHTML(s).replacingOccurrences(of: "\n", with: "<br>") + "</p>"
            case let .heading(level, s):
                closeList()
                out += "<h\(level)>" + inlineHTML(s) + "</h\(level)>"
            case let .bullet(level, s):
                listItem("ul", level: level, number: nil, html: inlineHTML(s))
            case let .numbered(level, number, s):
                listItem("ol", level: level, number: number, html: inlineHTML(s))
            case let .quote(s):
                closeList()
                out += "<blockquote><p>" + inlineHTML(s).replacingOccurrences(of: "\n", with: "<br>") + "</p></blockquote>"
            case .rule:
                closeList()
                out += "<hr>"
            case let .table(rows):
                closeList()
                guard let head = rows.first else { continue }
                out += "<table><thead><tr>" + head.map { "<th>" + inlineHTML($0) + "</th>" }.joined() + "</tr></thead><tbody>"
                for row in rows.dropFirst() {
                    out += "<tr>" + row.map { "<td>" + inlineHTML($0) + "</td>" }.joined() + "</tr>"
                }
                out += "</tbody></table>"
            case let .code(s):
                closeList()
                out += "<pre><code>" + escape(s) + "</code></pre>"
            case let .cards(groups):
                closeList()
                for lines in groups {
                    out += "<p>" + lines.map { inlineHTML($0) }.joined(separator: "<br>") + "</p>"
                }
            }
        }
        closeList()
        return out
    }

    private static func inlineHTML(_ s: String) -> String {
        var e = escape(s)
        e = replace(e, #"\[([^\]]+)\]\(((?:https?://|mailto:)[^)\s]+)\)"#, #"<a href="$2">$1</a>"#)
        e = replace(e, #"\[([^\]]+)\]\([^)\s]*\)"#, "$1")
        e = replace(e, #"\*\*(.+?)\*\*"#, "<strong>$1</strong>")
        e = replace(e, #"(?<![\*\w])\*(?!\s)(.+?)(?<!\s)\*(?![\*\w])"#, "<em>$1</em>")
        e = replace(e, #"~~(.+?)~~"#, "<s>$1</s>")
        e = replace(e, #"`([^`]+)`"#, "<code>$1</code>")
        e = replace(e, #"(!!|\+\+)(\S|\S.*?\S)\1"#, "$2")
        return e
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func replace(_ s: String, _ pattern: String, _ template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return s }
        return regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }

    /// Sem acento e em minúsculas, para reconhecer o tipo do item e compará-lo com o nome.
    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .trimmingCharacters(in: .whitespaces)
    }
}

/// Resposta do Assistente desenhada a partir do Markdown, no estilo das respostas do web (`.captain-response`): o texto na
/// letra do app, os títulos também na letra do app (desde 17/12/2026 no web) e no peso médio (nenhum peso acima de 500,
/// nem nos negritos), listas com níveis, citação com a barra à esquerda, linha fina, tabelas e códigos compactos numa
/// moldura cinza e os itens do Orvya num cartão; os links abrem as telas do app.
struct CaptainMarkdownView: View {
    let text: String

    /// Letra do texto do chat: o corpo um pouco menor que o do sistema, como os 13,5 px do chat do web ao lado dos 14 px
    /// do app.
    static var bodyFont: Font { .orvya(.callout) }
    static var strongFont: Font { .orvya(.callout, weight: .medium) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(CaptainMarkdown.blocks(text).enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func blockView(_ block: CaptainMarkdownBlock) -> some View {
        switch block {
        case let .paragraph(s):
            Text(CaptainMarkdown.inline(s, strong: Self.strongFont))
                .font(Self.bodyFont)
                .foregroundStyle(Color.orvyaInk)
                .lineSpacing(2)
                .textSelection(.enabled)
        case let .heading(level, s):
            Text(CaptainMarkdown.inline(s, strong: Self.headingFont(level)))
                .font(Self.headingFont(level))
                .foregroundStyle(Color.orvyaInk)
                .padding(.top, level <= 2 ? 6 : 2)
                .accessibilityAddTraits(.isHeader)
        case let .bullet(level, s):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Group {
                    if level == 0 {
                        Circle().fill(Color.orvyaInk)
                    } else {
                        Circle().strokeBorder(Color.orvyaInk, lineWidth: 1)
                    }
                }
                .frame(width: 5, height: 5)
                // O centro do ponto na metade da altura das minúsculas do corpo.
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2.5 }
                .accessibilityHidden(true)
                Text(CaptainMarkdown.inline(s, strong: Self.strongFont))
                    .font(Self.bodyFont)
                    .foregroundStyle(Color.orvyaInk)
                    .lineSpacing(2)
                    .textSelection(.enabled)
            }
            .padding(.leading, 6 + CGFloat(level) * 18)
        case let .numbered(level, n, s):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(n).").font(Self.bodyFont.monospacedDigit()).foregroundStyle(Color.graphite)
                Text(CaptainMarkdown.inline(s, strong: Self.strongFont))
                    .font(Self.bodyFont)
                    .foregroundStyle(Color.orvyaInk)
                    .lineSpacing(2)
                    .textSelection(.enabled)
            }
            .padding(.leading, 2 + CGFloat(level) * 18)
        case let .quote(s):
            Text(CaptainMarkdown.inline(s, strong: Self.strongFont))
                .font(Self.bodyFont)
                .foregroundStyle(Color.graphite)
                .lineSpacing(2)
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Color.orvyaLine).frame(width: 3)
                }
                .padding(.vertical, 2)
        case .rule:
            Rectangle()
                .fill(Color.orvyaLine)
                .frame(height: 1)
                .padding(.vertical, 6)
                .accessibilityHidden(true)
        case let .table(rows):
            CaptainTable(rows: rows)
        case let .code(s):
            CaptainCodeBlock(code: s)
        case let .cards(groups):
            CaptainItemCards(groups: groups)
        }
    }

    /// Títulos menores que os do sistema, como os do chat do web (22, 19, 17, 15 px ao lado do texto de 13,5 px), na
    /// letra do app e no peso médio.
    static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .orvya(.title2, weight: .medium)
        case 2: .orvya(.title3, weight: .medium)
        case 3: .orvya(.body, weight: .medium)
        default: .orvya(.callout, weight: .medium)
        }
    }
}

/// Moldura cinza dos blocos de código e das tabelas das respostas (`[data-streamdown='code-block']` e
/// `table-wrapper` do web): a faixa de cima baixa, com as ações, e o conteúdo num cartão branco.
private struct CaptainFrame<Content: View, Actions: View>: View {
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) {
                Spacer(minLength: 0)
                actions()
            }
            .frame(minHeight: 24)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.orvyaLine, lineWidth: 1))
        }
        .padding(6)
        .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.vertical, 4)
    }
}

/// Botão de copiar das molduras (só o ícone; o ✓ por um instante depois de copiar).
private struct CaptainCopyIcon: View {
    let text: String
    var label = "Copiar"
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                copied = false
            }
        } label: {
            Image(systemName: copied ? "checkmark" : OrvyaIcon.copy)
                .font(.orvya(.caption, weight: .medium))
                .foregroundStyle(Color.graphite)
                .frame(width: 32, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied ? "Copiado" : label)
    }
}

/// Bloco de código da resposta (textos copiáveis, como as notas de um processo): compacto, em letra pequena de largura
/// fixa, com o copiar na faixa de cima.
private struct CaptainCodeBlock: View {
    let code: String

    var body: some View {
        CaptainFrame {
            CaptainCopyIcon(text: code, label: "Copiar o código")
        } content: {
            ScrollView(.horizontal) {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color.orvyaInk)
                    .lineSpacing(3)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .textSelection(.enabled)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// Tabela da resposta, compacta como a do web (10/12/2026): na moldura cinza, células em letra pequena e numa linha só,
/// o cabeçalho no peso médio e uma linha fina entre as linhas; mais larga que a tela, rola de lado. O copiar leva a
/// tabela em texto, com as colunas separadas por tabulação.
private struct CaptainTable: View {
    let rows: [[String]]

    private var plainText: String {
        rows.map { row in row.map { CaptainMarkdown.plain($0) }.joined(separator: "\t") }.joined(separator: "\n")
    }

    var body: some View {
        CaptainFrame {
            CaptainCopyIcon(text: plainText, label: "Copiar a tabela")
        } content: {
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(CaptainMarkdown.inline(cell, strong: .orvya(.caption, weight: .medium)))
                                    .font(.orvya(.caption, weight: i == 0 ? .medium : .regular).monospacedDigit())
                                    .foregroundStyle(i == 0 ? Color.graphite : Color.orvyaInk)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                            }
                        }
                        if i < rows.count - 1 {
                            Rectangle()
                                .fill(Color.orvyaLine)
                                .frame(height: 1)
                                .gridCellUnsizedAxes(.horizontal)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .textSelection(.enabled)
        }
    }
}

/// Bloco ```orvya da resposta como cartão, como o `ItemCard` do web: no cinza bem fraco dos cartões do chat, com a borda
/// cinza e cantos de 12 pt; o ícone do tipo no azul do Assistente, "Tipo · nome" numa linha (o tipo some quando o nome já
/// começa por ele, como "Audiência de Conciliação") e as linhas "Rótulo: valor" em duas colunas, com os destaques
/// (**azul**, !!vermelho!!, ++verde++). Vários itens no mesmo bloco ficam no mesmo cartão, separados por uma linha fina.
private struct CaptainItemCards: View {
    let groups: [[String]]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.offset) { i, lines in
                if i > 0 {
                    Rectangle().fill(Color.orvyaLine).frame(height: 1)
                }
                item(lines)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.captainCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orvyaLine, lineWidth: 1))
    }

    private func item(_ lines: [String]) -> some View {
        let (kind, title) = Self.split(lines.first ?? "", head: true)
        let plainTitle = CaptainMarkdown.plain(title)
        let showsKind = kind.map { !CaptainMarkdown.fold(plainTitle).hasPrefix(CaptainMarkdown.fold($0)) } ?? false
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: Self.icon(kind ?? ""))
                    .font(.orvya(.caption, weight: .medium))
                    .foregroundStyle(Color.captainAccent)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                Text(showsKind ? Self.kindPrefix(kind ?? "") + Self.titleText(title) : Self.titleText(title))
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.orvyaInk)
                    .lineLimit(1)
            }
            let rows = lines.dropFirst().map { Self.split($0, head: false) }
            if !rows.isEmpty {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 3) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        if let label = row.0 {
                            GridRow {
                                Text(label)
                                    .foregroundStyle(Color.graphite)
                                    .fixedSize()
                                Text(Self.value(row.1))
                                    .foregroundStyle(Color.orvyaInk)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            Text(Self.value(row.1))
                                .foregroundStyle(Color.graphite)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .gridCellColumns(2)
                        }
                    }
                }
                .font(.orvya(.footnote))
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    /// Valor de uma linha: o **negrito** em azul no peso médio (o destaque principal do web) e os links sublinhados.
    private static func value(_ text: String) -> AttributedString {
        var a = CaptainMarkdown.inline(text, strong: .orvya(.footnote, weight: .medium), strongColor: .captainAccent)
        let links = a.runs.filter { $0.link != nil }.map(\.range)
        for range in links { a[range].underlineStyle = Text.LineStyle.single }
        return a
    }

    private static func kindPrefix(_ kind: String) -> AttributedString {
        var a = AttributedString("\(kind) · ")
        a.foregroundColor = Color.graphite
        return a
    }

    /// O nome do item no peso médio e na cor do texto (o link abre o item, sem o azul dos links do texto).
    private static func titleText(_ title: String) -> AttributedString {
        var a = CaptainMarkdown.inline(title, strong: .orvya(.subheadline, weight: .medium), link: .orvyaInk)
        a.font = Font.orvya(.subheadline, weight: .medium)
        return a
    }

    /// "Rótulo: valor" (o rótulo não tem link nem marcação; até 30 letras no tipo da primeira linha e 40 nos rótulos).
    static func split(_ line: String, head: Bool) -> (String?, String) {
        guard let colon = line.firstIndex(of: ":") else { return (nil, line) }
        let label = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty, label.count <= (head ? 30 : 40),
              !label.contains(where: { "[]*!+(".contains($0) }) else { return (nil, line) }
        return (label, String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
    }

    /// Ícone de cada tipo de item, os mesmos das abas, do menu e das atividades do app.
    static func icon(_ kind: String) -> String {
        let k = CaptainMarkdown.fold(kind)
        let table: [([String], String)] = [
            (["audiencia", "sessao", "pericia", "julgamento"], "building.columns"),
            (["prazo"], "hourglass"),
            (["tarefa"], "checklist"),
            (["evento", "reuniao", "compromisso", "atendimento", "atividade", "agenda"], "calendar"),
            (["processo", "caso", "acao", "recurso", "execucao", "inventario"], "folder"),
            (["contato", "cliente", "pessoa", "empresa", "parte", "advogad"], "person"),
            (["assinatura", "envelope"], "signature"),
            (["documento", "minuta", "contrato", "peticao", "procuracao", "modelo", "arquivo"], "doc.on.doc"),
            (["publicacao", "intimacao", "citacao", "diario"], "doc.text"),
            (["calculo"], "function"),
            (["cobranca", "fatura", "boleto", "parcela"], "qrcode"),
            (["lancamento", "financeiro", "pagamento", "receita", "despesa", "honorario"], "dollarsign"),
        ]
        return table.first { entry in entry.0.contains { k.hasPrefix($0) } }?.1 ?? "doc.on.doc"
    }
}

extension View {
    /// Links das respostas do Assistente: os do Orvya (`/app/...`, `?activity=ID`) abrem a tela no app; os demais, o
    /// navegador.
    func captainLinks(_ router: AppRouter) -> some View {
        environment(\.openURL, OpenURLAction { url in
            MainActor.assumeIsolated { captainOpen(url, router: router) }
        })
    }
}

@MainActor
private func captainOpen(_ url: URL, router: AppRouter) -> OpenURLAction.Result {
    if url.scheme == nil || url.host?.hasSuffix("orvya.net") == true {
        if let route = AppRouter.route(fromPath: url.path, query: url.query) {
            router.push(route)
            return .handled
        }
        return .discarded
    }
    return .systemAction
}
