import OrvyaKit
import SwiftUI

/// Bloco de uma resposta do Captain em Markdown: parágrafo, título (com o nível), item de lista, tabela, código e o
/// cartão de itens do Orvya (bloco ```orvya, com "Tipo: [Nome](link)" na primeira linha e "Rótulo: valor" nas seguintes).
enum CaptainMarkdownBlock: Hashable {
    case paragraph(String)
    case heading(Int, String)
    case bullet(String)
    case numbered(String, String)
    case table([[String]])
    case code(String)
    case cards([[String]])
}

enum CaptainMarkdown {
    /// Divide o texto em blocos (o Markdown que o chat do Captain usa: parágrafos curtos, listas simples, tabela, ### e
    /// os blocos ```orvya).
    static func blocks(_ text: String) -> [CaptainMarkdownBlock] {
        var out: [CaptainMarkdownBlock] = []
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
                let level = line.prefix(while: { $0 == "#" }).count
                out.append(.heading(min(level, 6), line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)))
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
    /// (problema, pendência) e ++verde++ (resolvido). Com `strong`, o negrito usa essa letra (no peso médio, o teto de
    /// 500 do chat do web); os links vão no roxo do Captain (ou em `link`).
    static func inline(_ text: String, strong: Font? = nil, link: Color = .captainAccent) -> AttributedString {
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
            guard let end = after.range(of: marker) else {
                out += markdown(String(rest), link: link)
                break
            }
            out += markdown(String(rest[..<start.lowerBound]), link: link)
            var colored = markdown(String(after[..<end.lowerBound]), link: link)
            colored.foregroundColor = marker == "!!" ? Color.statusDanger : Color.statusSuccess
            out += colored
            rest = after[end.upperBound...]
        }
        if let strong {
            let ranges = out.runs.filter { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }.map(\.range)
            for range in ranges {
                out[range].font = strong
                out[range].inlinePresentationIntent?.remove(.stronglyEmphasized)
            }
        }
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
        for token in ["!!", "++", "**", "```orvya", "```"] { s = s.replacingOccurrences(of: token, with: "") }
        // [nome](link) vira só o nome.
        if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^)]*\)"#) {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "$1")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Sem acento e em minúsculas, para reconhecer o tipo do item e compará-lo com o nome.
    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .trimmingCharacters(in: .whitespaces)
    }
}

/// Resposta do Captain desenhada a partir do Markdown, no estilo das respostas do web (10/12/2026): o texto na letra do
/// app, os títulos com serifa e no peso médio (nenhum peso acima de 500, nem nos negritos), tabelas compactas numa caixa
/// cinza e os itens do Orvya num cartão; os links abrem as telas do app.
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

    @ViewBuilder private func blockView(_ block: CaptainMarkdownBlock) -> some View {
        switch block {
        case let .paragraph(s):
            Text(CaptainMarkdown.inline(s, strong: .orvya(.body, weight: .medium)))
                .font(.orvya(.body))
                .foregroundStyle(Color.orvyaInk)
                .textSelection(.enabled)
        case let .heading(level, s):
            Text(CaptainMarkdown.inline(s, strong: Self.headingFont(level)))
                .font(Self.headingFont(level))
                .foregroundStyle(Color.orvyaInk)
                .padding(.top, level <= 2 ? 6 : 2)
                .accessibilityAddTraits(.isHeader)
        case let .bullet(s):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(Color.graphite)
                    .frame(width: 5, height: 5)
                    // O centro do ponto na metade da altura das minúsculas do corpo.
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2.5 }
                    .accessibilityHidden(true)
                Text(CaptainMarkdown.inline(s, strong: .orvya(.body, weight: .medium)))
                    .font(.orvya(.body))
                    .foregroundStyle(Color.orvyaInk)
            }
            .padding(.leading, 4)
        case let .numbered(n, s):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(n).").font(.orvya(.body).monospacedDigit()).foregroundStyle(Color.graphite)
                Text(CaptainMarkdown.inline(s, strong: .orvya(.body, weight: .medium)))
                    .font(.orvya(.body))
                    .foregroundStyle(Color.orvyaInk)
            }
        case let .table(rows):
            CaptainTable(rows: rows)
        case let .code(s):
            ScrollView(.horizontal) {
                Text(s)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color.orvyaInk)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .textSelection(.enabled)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case let .cards(groups):
            CaptainItemCards(groups: groups)
        }
    }

    /// Títulos com serifa (a Source Serif 4 do web; no iPhone, a serifa do sistema), do maior ao menor pelo nível, no
    /// peso médio.
    static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .orvyaSerif(.title2)
        case 2: .orvyaSerif(.title3)
        default: .orvyaSerif(.headline)
        }
    }
}

/// Tabela da resposta, compacta como a do web (10/12/2026): numa caixa cinza de cantos arredondados, células em letra
/// pequena e numa linha só, o cabeçalho no peso médio e uma linha fina entre as linhas; mais larga que a tela, rola de
/// lado.
private struct CaptainTable: View {
    let rows: [[String]]

    var body: some View {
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
            .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(6)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .textSelection(.enabled)
    }
}

/// Bloco ```orvya da resposta como cartão, como o `ItemCard` do web: o ícone do tipo no roxo do Captain, "Tipo · nome"
/// numa linha (o tipo some quando o nome já começa por ele, como "Audiência de Conciliação") e as linhas "Rótulo: valor"
/// em duas colunas, com os destaques. Vários itens no mesmo bloco ficam no mesmo cartão, separados por uma linha fina.
private struct CaptainItemCards: View {
    let groups: [[String]]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.offset) { i, lines in
                if i > 0 { OrvyaDivider() }
                item(lines)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orvyaLine, lineWidth: 1))
    }

    private func item(_ lines: [String]) -> some View {
        let (kind, title) = Self.split(lines.first ?? "")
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
            let rows = lines.dropFirst().map(Self.split)
            if !rows.isEmpty {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 3) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        if let label = row.0 {
                            GridRow {
                                Text(label)
                                    .foregroundStyle(Color.graphite)
                                    .fixedSize()
                                Text(CaptainMarkdown.inline(row.1, strong: .orvya(.footnote, weight: .medium)))
                                    .foregroundStyle(Color.orvyaInk)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            Text(CaptainMarkdown.inline(row.1, strong: .orvya(.footnote, weight: .medium)))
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

    private static func kindPrefix(_ kind: String) -> AttributedString {
        var a = AttributedString("\(kind) · ")
        a.foregroundColor = Color.graphite
        return a
    }

    /// O nome do item no peso médio e na cor do texto (o link abre o item, sem o roxo dos links do texto).
    private static func titleText(_ title: String) -> AttributedString {
        var a = CaptainMarkdown.inline(title, strong: .orvya(.subheadline, weight: .medium), link: .orvyaInk)
        a.font = Font.orvya(.subheadline, weight: .medium)
        return a
    }

    /// "Rótulo: valor" (o rótulo não tem link nem colchetes).
    static func split(_ line: String) -> (String?, String) {
        guard let colon = line.firstIndex(of: ":") else { return (nil, line) }
        let label = String(line[..<colon])
        guard !label.isEmpty, label.count <= 30, !label.contains("["), !label.contains("("), !label.contains("*") else { return (nil, line) }
        return (label, String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
    }

    /// Ícone de cada tipo de item, os mesmos das abas, do Menu e das atividades do app.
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
            (["publicacao", "intimacao", "citacao", "diario"], "doc.text"),
            (["calculo"], "function"),
            (["cobranca", "fatura", "boleto", "parcela"], "qrcode"),
            (["lancamento", "financeiro", "pagamento", "receita", "despesa", "honorario"], "dollarsign"),
        ]
        return table.first { entry in entry.0.contains { k.hasPrefix($0) } }?.1 ?? "doc"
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
