import OrvyaKit
import SwiftUI

/// Bloco de uma resposta do Captain em Markdown: parágrafo, título, item de lista, tabela, código e o cartão de itens do
/// Orvya (bloco ```orvya, com "Tipo: [Nome](link)" na primeira linha e "Rótulo: valor" nas seguintes).
enum CaptainBlock: Hashable {
    case paragraph(String)
    case heading(String)
    case bullet(String)
    case numbered(String, String)
    case table([[String]])
    case code(String)
    case cards([[String]])
}

enum CaptainMarkdown {
    /// Divide o texto em blocos (o Markdown que o chat do Captain usa: parágrafos curtos, listas simples, tabela, ### e
    /// os blocos ```orvya).
    static func blocks(_ text: String) -> [CaptainBlock] {
        var out: [CaptainBlock] = []
        var paragraph: [String] = []
        var table: [[String]] = []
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

        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if var current = fence {
                if line.hasPrefix("```") {
                    if current.lang == "orvya" {
                        out.append(.cards(cardGroups(current.lines)))
                    } else {
                        out.append(.code(current.lines.joined(separator: "\n")))
                    }
                    fence = nil
                } else {
                    current.lines.append(raw)
                    fence = current
                }
                continue
            }
            if line.hasPrefix("```") {
                flushParagraph()
                flushTable()
                fence = (String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces).lowercased(), [])
                continue
            }
            if line.hasPrefix("|") {
                flushParagraph()
                let cells = line.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                // Linha separadora do cabeçalho (|---|:---:|).
                if cells.allSatisfy({ cell in !cell.isEmpty && cell.allSatisfy { ch in "-: ".contains(ch) } }) { continue }
                table.append(cells)
                continue
            }
            flushTable()
            if line.isEmpty {
                flushParagraph()
            } else if line.hasPrefix("#") {
                flushParagraph()
                out.append(.heading(line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                flushParagraph()
                out.append(.bullet(String(line.dropFirst(2))))
            } else if let dot = line.firstIndex(of: "."), line[..<dot].count <= 3, !line[..<dot].isEmpty, line[..<dot].allSatisfy(\.isNumber),
                      line[line.index(after: dot)...].hasPrefix(" ") {
                flushParagraph()
                out.append(.numbered(String(line[..<dot]), String(line[line.index(after: dot)...]).trimmingCharacters(in: .whitespaces)))
            } else {
                paragraph.append(line)
            }
        }
        if let open = fence {
            // Resposta ainda chegando (ou cortada) com o bloco aberto: mostra o que já veio.
            if open.lang == "orvya" { out.append(.cards(cardGroups(open.lines))) } else { out.append(.code(open.lines.joined(separator: "\n"))) }
        }
        flushTable()
        flushParagraph()
        return out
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

    /// Texto de uma linha com o Markdown em linha (negrito, itálico, links) e os destaques do Captain: !!vermelho!!
    /// (problema, pendência) e ++verde++ (resolvido).
    static func inline(_ text: String) -> AttributedString {
        var out = AttributedString()
        var rest = Substring(text)
        while !rest.isEmpty {
            let red = rest.range(of: "!!")
            let green = rest.range(of: "++")
            guard let start = [red, green].compactMap({ $0 }).min(by: { $0.lowerBound < $1.lowerBound }) else {
                out += markdown(String(rest))
                break
            }
            let marker = String(rest[start])
            let after = rest[start.upperBound...]
            guard let end = after.range(of: marker) else {
                out += markdown(String(rest))
                break
            }
            out += markdown(String(rest[..<start.lowerBound]))
            var colored = markdown(String(after[..<end.lowerBound]))
            colored.foregroundColor = marker == "!!" ? Color.statusDanger : Color.statusSuccess
            out += colored
            rest = after[end.upperBound...]
        }
        return out
    }

    private static func markdown(_ s: String) -> AttributedString {
        guard !s.isEmpty else { return AttributedString() }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        var parsed = (try? AttributedString(markdown: s, options: options)) ?? AttributedString(s)
        for run in parsed.runs where run.link != nil {
            parsed[run.range].foregroundColor = Color.brandPrimary
        }
        return parsed
    }

    /// Texto puro (sem os marcadores), para copiar e compartilhar.
    static func plain(_ text: String) -> String {
        var s = text
        for token in ["!!", "++", "**", "```orvya", "```"] { s = s.replacingOccurrences(of: token, with: "") }
        // [nome](link) vira só o nome.
        if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^)]*\)"#) {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "$1")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Resposta do Captain desenhada a partir do Markdown, com os links do Orvya abrindo as telas do app.
struct CaptainMarkdownView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(CaptainMarkdown.blocks(text).enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func blockView(_ block: CaptainBlock) -> some View {
        switch block {
        case let .paragraph(s):
            Text(CaptainMarkdown.inline(s))
                .font(.orvya(.body))
                .foregroundStyle(Color.orvyaInk)
                .textSelection(.enabled)
        case let .heading(s):
            Text(CaptainMarkdown.inline(s))
                .font(.orvya(.headline, weight: .semibold))
                .foregroundStyle(Color.orvyaInk)
                .accessibilityAddTraits(.isHeader)
        case let .bullet(s):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•").font(.orvya(.body)).foregroundStyle(Color.graphite).accessibilityHidden(true)
                Text(CaptainMarkdown.inline(s)).font(.orvya(.body)).foregroundStyle(Color.orvyaInk)
            }
        case let .numbered(n, s):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(n).").font(.orvya(.body).monospacedDigit()).foregroundStyle(Color.graphite)
                Text(CaptainMarkdown.inline(s)).font(.orvya(.body)).foregroundStyle(Color.orvyaInk)
            }
        case let .table(rows):
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(CaptainMarkdown.inline(cell))
                                    .font(.orvya(.subheadline, weight: i == 0 ? .semibold : .regular))
                                    .foregroundStyle(Color.orvyaInk)
                            }
                        }
                        if i == 0 { Divider() }
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        case let .code(s):
            Text(s)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(Color.orvyaInk)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 8))
                .textSelection(.enabled)
        case let .cards(groups):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.offset) { i, lines in
                    if i > 0 { OrvyaDivider() }
                    CaptainItemCard(lines: lines)
                }
            }
            .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.orvyaLine, lineWidth: 1))
        }
    }
}

/// Um item do bloco ```orvya: o tipo e o nome (link) em cima e as linhas "Rótulo: valor" embaixo.
private struct CaptainItemCard: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let first = lines.first {
                let (kind, value) = Self.split(first)
                if let kind { Text(kind).font(.orvya(.caption, weight: .medium)).foregroundStyle(Color.graphite) }
                Text(CaptainMarkdown.inline(value)).font(.orvya(.body, weight: .semibold)).foregroundStyle(Color.orvyaInk)
            }
            ForEach(Array(lines.dropFirst().enumerated()), id: \.offset) { _, line in
                let (label, value) = Self.split(line)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let label { Text(label).font(.orvya(.subheadline)).foregroundStyle(Color.graphite) }
                    Text(CaptainMarkdown.inline(value)).font(.orvya(.subheadline)).foregroundStyle(Color.orvyaInk)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// "Rótulo: valor" (o rótulo não tem link nem colchetes).
    static func split(_ line: String) -> (String?, String) {
        guard let colon = line.firstIndex(of: ":") else { return (nil, line) }
        let label = String(line[..<colon])
        guard !label.isEmpty, label.count <= 30, !label.contains("["), !label.contains("("), !label.contains("*") else { return (nil, line) }
        return (label, String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
    }
}

extension View {
    /// Links das respostas do Captain: os do Orvya (`/app/...`, `?activity=ID`) abrem a tela no app; os demais, o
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
