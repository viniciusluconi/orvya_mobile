import Foundation
import OrvyaKit
import SwiftUI

/// Apoio das telas de Contatos e Atendimentos (um só nome no módulo para não colidir com os demais grupos).
enum ContactsUI {
    // MARK: Máscaras

    enum Masks {
        static func digits(_ s: String) -> String { s.filter(\.isNumber) }
        static func cpf(_ s: String) -> String { trimmed(BR.mask(String(digits(s).prefix(11)), "###.###.###-##")) }
        static func cnpj(_ s: String) -> String { trimmed(BR.mask(String(digits(s).prefix(14)), "##.###.###/####-##")) }
        static func cep(_ s: String) -> String { trimmed(BR.mask(String(digits(s).prefix(8)), "#####-###")) }
        static func cnj(_ s: String) -> String { trimmed(BR.mask(String(digits(s).prefix(20)), "#######-##.####.#.##.####")) }
        static func phone(_ s: String) -> String {
            let d = String(digits(s).prefix(11))
            return trimmed(BR.mask(d, d.count > 10 ? "(##) #####-####" : "(##) ####-####"))
        }

        /// Tira a pontuação que a máscara deixa no fim (apagar não "trava" no separador).
        private static func trimmed(_ masked: String) -> String {
            var out = masked
            while let last = out.last, !last.isNumber { out.removeLast() }
            return out
        }
    }

    // MARK: Textos

    static func contactsCount(_ n: Int) -> String { "\(n) \(n == 1 ? "contato" : "contatos")" }
    static func consultationsCount(_ n: Int) -> String { "\(n) \(n == 1 ? "atendimento" : "atendimentos")" }

    /// Junta as partes preenchidas com " · ".
    static func join(_ parts: String?...) -> String? {
        let filled = parts.compactMap { $0?.nilIfBlank }
        return filled.isEmpty ? nil : filled.joined(separator: " · ")
    }

    /// Data civil guardada como texto "YYYY-MM-DD" (documentos do contato) → "dd/mm/aaaa".
    static func dateText(_ iso: String?) -> String? {
        guard let iso, let d = LocalDate(iso: iso) else { return nil }
        return BR.date(d)
    }

    /// Selo da situação dos honorários e despesas.
    static func billingTone(_ status: String?) -> OTone {
        switch status {
        case "TO_BILL", "TO_REIMBURSE": .warning
        case "BILLED": .primary
        case "RECEIVED", "REIMBURSED": .success
        default: .neutral
        }
    }

    /// Número só com dígitos e o DDI do Brasil, para o WhatsApp (`wa.me`).
    static func whatsappURL(_ number: String) -> URL? {
        var d = Masks.digits(number)
        guard d.count >= 10 else { return nil }
        if d.count <= 11 { d = "55" + d }
        return URL(string: "https://wa.me/\(d)")
    }

    static func telURL(_ number: String) -> URL? {
        let d = Masks.digits(number)
        guard !d.isEmpty else { return nil }
        return URL(string: "tel:\(d)")
    }

    static func mapsURL(_ address: ContactAddress) -> URL? {
        var comps = URLComponents(string: "https://maps.apple.com/")
        comps?.queryItems = [URLQueryItem(name: "q", value: address.label.replacingOccurrences(of: " · ", with: ", "))]
        return comps?.url
    }

    /// Grava um arquivo gerado no aparelho (planilha modelo, linhas rejeitadas) no diretório temporário da sessão.
    static func writeLocalFile(_ data: Data, name: String) -> URL? {
        let dir = TemporaryFiles.directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(name)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        } catch {
            return nil
        }
    }

    // MARK: Texto rico dos registros

    /// HTML dos registros (já sanitizado no servidor) → texto com negrito, itálico, links e listas. Não executa nada: só
    /// reconhece um conjunto pequeno de marcas; o resto vira texto puro.
    static func attributed(_ html: String) -> AttributedString {
        var builder = ContactsRichTextBuilder()
        let pattern = try? NSRegularExpression(pattern: "<[^>]+>|[^<]+")
        let ns = html as NSString
        let matches = pattern?.matches(in: html, range: NSRange(location: 0, length: ns.length)) ?? []
        for m in matches {
            let token = ns.substring(with: m.range)
            if token.hasPrefix("<") {
                builder.tag(token)
            } else {
                builder.text(token)
            }
        }
        return builder.out
    }

    /// Valor do atributo `href` de uma marca `<a …>`.
    static func href(_ tag: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: "href\\s*=\\s*\"([^\"]*)\""),
              let m = re.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let r = Range(m.range(at: 1), in: tag) else { return nil }
        return String(tag[r])
    }
}

/// Montagem do texto rico, marca a marca.
private struct ContactsRichTextBuilder {
    var out = AttributedString()
    private var bold = 0
    private var italic = 0
    private var strike = 0
    private var links: [URL?] = []
    private var lists: [(ordered: Bool, counter: Int)] = []
    private var needsBreak = false
    private var lineStart = true

    private mutating func newline() {
        if !lineStart {
            out.append(AttributedString("\n"))
            lineStart = true
        }
    }

    mutating func text(_ raw: String) {
        let text = ConsultationHTML.decodeEntities(raw).replacingOccurrences(of: "\n", with: " ")
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty || !lineStart else { return }
        if needsBreak {
            newline()
            needsBreak = false
        }
        var piece = AttributedString(lineStart ? String(text.drop { $0 == " " }) : text)
        var intent: InlinePresentationIntent = []
        if bold > 0 { intent.insert(.stronglyEmphasized) }
        if italic > 0 { intent.insert(.emphasized) }
        if strike > 0 { intent.insert(.strikethrough) }
        if !intent.isEmpty { piece.inlinePresentationIntent = intent }
        if let link = links.last ?? nil { piece.link = link }
        out.append(piece)
        lineStart = false
    }

    mutating func tag(_ token: String) {
        let closing = token.hasPrefix("</")
        let name = token.trimmingCharacters(in: CharacterSet(charactersIn: "</>"))
            .split(whereSeparator: { $0 == " " || $0 == "/" }).first.map { $0.lowercased() } ?? ""
        switch name {
        case "strong", "b":
            bold += closing ? -1 : 1
        case "em", "i":
            italic += closing ? -1 : 1
        case "s", "del", "strike":
            strike += closing ? -1 : 1
        case "a":
            if closing {
                _ = links.popLast()
            } else {
                let url = ContactsUI.href(token).flatMap { URL(string: ConsultationHTML.decodeEntities($0)) }
                let allowed = ["http", "https", "mailto", "tel"]
                links.append(url.flatMap { allowed.contains($0.scheme?.lowercased() ?? "") ? $0 : nil })
            }
        case "br":
            newline()
            needsBreak = false
        case "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "tr":
            if closing { needsBreak = true } else { newline() }
            if name.hasPrefix("h"), name.count == 2 { bold += closing ? -1 : 1 }
        case "ul", "ol":
            if closing {
                _ = lists.popLast()
                needsBreak = true
            } else {
                newline()
                lists.append((ordered: name == "ol", counter: 0))
            }
        case "li":
            if closing {
                needsBreak = true
            } else {
                newline()
                needsBreak = false
                var marker = "• "
                if var last = lists.popLast() {
                    last.counter += 1
                    if last.ordered { marker = "\(last.counter). " }
                    lists.append(last)
                }
                let indent = String(repeating: "   ", count: max(0, lists.count - 1))
                out.append(AttributedString(indent + marker))
                lineStart = false
            }
        default:
            break
        }
        bold = max(0, bold)
        italic = max(0, italic)
        strike = max(0, strike)
    }
}

// MARK: - Componentes

extension ContactsUI {
    /// Registro em texto rico, selecionável, com links tocáveis.
    struct HTMLText: View {
        let html: String

        var body: some View {
            Text(ContactsUI.attributed(html))
                .font(.oCallout)
                .foregroundStyle(Color.oText)
                .tint(Color.oPrimaryText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Data civil opcional (`LocalDate?`) no campo de data do app.
    struct LocalDateField: View {
        let label: String
        @Binding var date: LocalDate?

        var body: some View {
            OOptionalDateField(label, date: Binding<Date?>(
                get: { date?.localDate },
                set: { date = $0.map { LocalDate($0) } }
            ))
        }
    }

    /// Data civil guardada como texto "YYYY-MM-DD" (documentos do contato).
    struct ISODateField: View {
        let label: String
        @Binding var text: String?

        var body: some View {
            OOptionalDateField(label, date: Binding<Date?>(
                get: { text.flatMap { LocalDate(iso: $0) }?.localDate },
                set: { text = $0.map { LocalDate($0).iso } }
            ))
        }
    }

    /// Vários contatos (clientes do atendimento) escolhidos pela busca `/suggest?type=contact`.
    struct MultiContactField: View {
        let label: String
        @Binding var selection: [PickedEntity]
        var required = false
        var error: String?
        var addLabel = "Adicionar cliente"
        @State private var picking = false

        init(label: String, selection: Binding<[PickedEntity]>, required: Bool = false, error: String? = nil, addLabel: String = "Adicionar cliente") {
            self.label = label
            _selection = selection
            self.required = required
            self.error = error
            self.addLabel = addLabel
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 2) {
                    Text(label).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                    if required { Text("*").font(.oSubheadlineMedium).foregroundStyle(Color.oDanger).accessibilityHidden(true) }
                }
                if !selection.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(selection.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { ODivider() }
                            selectedRow(item)
                        }
                    }
                    .padding(.horizontal, OSpace.md)
                    .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: ORadius.control, style: .continuous).strokeBorder(Color.oBorder, lineWidth: 1))
                }
                Button { picking = true } label: {
                    HStack(spacing: 8) {
                        IconView(.plus, size: 16)
                        Text(addLabel).font(.oCalloutMedium)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Color.oPrimaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: ORadius.control, style: .continuous).strokeBorder(Color.oBorder, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("picker.contacts.add")
                if let error {
                    Text(error).font(.oFootnote).foregroundStyle(Color.oDanger)
                }
            }
            .sheet(isPresented: $picking) {
                SuggestPickerSheet(title: label, type: .contact) { picked in
                    if !selection.contains(where: { $0.id == picked.id }) { selection.append(picked) }
                }
            }
        }

        private func selectedRow(_ item: PickedEntity) -> some View {
            HStack(spacing: OSpace.md) {
                OAvatar(name: item.label, size: 28)
                Text(item.label).font(.oCallout).foregroundStyle(Color.oText).lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    selection.removeAll { $0.id == item.id }
                } label: {
                    IconView(.times, size: 16).foregroundStyle(Color.oTextMuted).frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remover \(item.label)")
            }
            .frame(minHeight: 44)
        }
    }

    /// Linha de seção dentro dos cartões das abas do detalhe: carrega sob demanda, com erro e "Tentar novamente".
    struct AsyncBlock<Value, Content: View>: View {
        let reloadKey: Int
        let load: @MainActor () async throws -> Value
        @ViewBuilder let content: (Value) -> Content
        @State private var state: LoadState<Value> = .idle

        init(reloadKey: Int, load: @escaping @MainActor () async throws -> Value, @ViewBuilder content: @escaping (Value) -> Content) {
            self.reloadKey = reloadKey
            self.load = load
            self.content = content
        }

        var body: some View {
            Group {
                switch state {
                case .idle, .loading:
                    HStack { Spacer(); ProgressView().tint(Color.oPrimary); Spacer() }
                        .padding(.vertical, OSpace.xl)
                case let .failed(error):
                    OErrorState(error: error) { await run() }
                        .frame(minHeight: 220)
                case let .loaded(value):
                    content(value)
                }
            }
            .task(id: reloadKey) { await run() }
        }

        private func run() async {
            if state.value == nil { state = .loading }
            do {
                state = .loaded(try await load())
            } catch APIError.cancelled {
            } catch is CancellationError {
            } catch {
                if state.value == nil { state = .failed(error) }
            }
        }
    }

    /// Ação rápida dos cabeçalhos de detalhe (ligar, e-mail, WhatsApp...): círculo branco de 44 pt com contorno fino,
    /// ícone no centro e o rótulo embaixo. Abre `url` quando houver; senão, executa `action`.
    struct CircleAction: View {
        let title: String
        let icon: OIcon
        var url: URL?
        var action: (() -> Void)?

        init(_ title: String, icon: OIcon, url: URL? = nil, action: (() -> Void)? = nil) {
            self.title = title
            self.icon = icon
            self.url = url
            self.action = action
        }

        var body: some View {
            Group {
                if let url {
                    Link(destination: url) { label }
                } else {
                    Button { action?() } label: { label }
                        .buttonStyle(.plain)
                }
            }
            .accessibilityLabel(title)
        }

        private var label: some View {
            VStack(spacing: 6) {
                IconView(icon, size: 20)
                    .foregroundStyle(Color.oText)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.oSurface))
                    .overlay(Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1))
                Text(title)
                    .font(.oCaption)
                    .foregroundStyle(Color.oText)
                    .lineLimit(1)
            }
            .frame(minWidth: 64)
            .contentShape(Rectangle())
        }
    }

    /// Texto curto em cinza no lugar de uma lista vazia, dentro dos cartões.
    struct EmptyLine: View {
        let text: String
        var body: some View {
            Text(text)
                .font(.oSubheadline)
                .foregroundStyle(Color.oTextMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, OSpace.md)
        }
    }
}
