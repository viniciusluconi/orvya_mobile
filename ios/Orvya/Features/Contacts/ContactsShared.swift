import Foundation
import OrvyaKit
import SwiftUI

// Componentes compartilhados pelas telas de Contatos, Atendimentos e Documentos.

// MARK: - Texto rico (HTML sanitizado do servidor → AttributedString)

/// Converte o HTML dos registros (já sanitizado no servidor) em texto com negrito, itálico, sublinhado, links e listas.
/// Não executa nada do HTML: só reconhece um conjunto pequeno de marcas; o resto vira texto puro.
enum ContactsRichText {
    static func attributed(_ html: String) -> AttributedString {
        var out = AttributedString()
        var bold = 0, italic = 0, strike = 0
        var links: [URL?] = []
        var lists: [(ordered: Bool, counter: Int)] = []
        var needsBreak = false
        var lineStart = true

        func newline() {
            if !lineStart { out.append(AttributedString("\n")); lineStart = true }
        }

        func appendText(_ raw: String) {
            let text = ConsultationHTML.decodeEntities(raw).replacingOccurrences(of: "\n", with: " ")
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty || !lineStart else { return }
            if needsBreak { newline(); needsBreak = false }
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

        let pattern = try? NSRegularExpression(pattern: "<[^>]+>|[^<]+")
        let ns = html as NSString
        let matches = pattern?.matches(in: html, range: NSRange(location: 0, length: ns.length)) ?? []
        for m in matches {
            let token = ns.substring(with: m.range)
            guard token.hasPrefix("<") else { appendText(token); continue }
            let closing = token.hasPrefix("</")
            let name = token.trimmingCharacters(in: CharacterSet(charactersIn: "</>"))
                .split(whereSeparator: { $0 == " " || $0 == "/" }).first.map { $0.lowercased() } ?? ""
            switch name {
            case "strong", "b": bold += closing ? -1 : 1
            case "em", "i": italic += closing ? -1 : 1
            case "u", "s", "del", "strike": strike += (name == "u" ? 0 : (closing ? -1 : 1))
            case "a":
                if closing {
                    _ = links.popLast()
                } else {
                    let url = href(token).flatMap { URL(string: ConsultationHTML.decodeEntities($0)) }
                    links.append(url.flatMap { ["http", "https", "mailto", "tel"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil })
                }
            case "br": newline(); needsBreak = false
            case "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "tr":
                if closing { needsBreak = true } else { newline() }
                if ["h1", "h2", "h3", "h4", "h5", "h6"].contains(name) { bold += closing ? -1 : 1 }
            case "ul", "ol":
                if closing { _ = lists.popLast(); needsBreak = true } else { newline(); lists.append((name == "ol", 0)) }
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
            default: break
            }
            bold = max(0, bold); italic = max(0, italic); strike = max(0, strike)
        }
        return out
    }

    /// Valor do atributo `href` de uma marca `<a …>`.
    static func href(_ tag: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: "href\\s*=\\s*\"([^\"]*)\""),
              let m = re.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let r = Range(m.range(at: 1), in: tag) else { return nil }
        return String(tag[r])
    }
}

/// Registro em texto rico, selecionável, com links tocáveis.
struct ContactsHTMLText: View {
    let html: String

    var body: some View {
        Text(ContactsRichText.attributed(html))
            .font(.body)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Campos de formulário

/// Opção de seletor a partir das tabelas de rótulos (`[(valor, rótulo)]`).
struct ContactsOption: Identifiable, Hashable {
    let value: String
    let label: String
    var id: String { value }

    static func list(_ table: [(String, String)]) -> [ContactsOption] {
        table.map { ContactsOption(value: $0.0, label: $0.1) }
    }
}

/// Campo de texto opcional (`String?`), com máscara opcional de dígitos.
struct ContactsTextField: View {
    let title: String
    @Binding var text: String?
    var prompt: String?
    var mask: ((String) -> String)?
    var keyboard: UIKeyboardType = .default
    var capitalization: TextInputAutocapitalization = .sentences
    var identifier: String?
    var contentType: UITextContentType?

    var body: some View {
        TextField(title, text: Binding(get: { text ?? "" }, set: { value in
            let masked = mask?(value) ?? value
            text = masked.isEmpty ? nil : masked
        }), prompt: prompt.map { Text($0) })
        .keyboardType(keyboard)
        .textContentType(contentType)
        .textInputAutocapitalization(capitalization)
        .accessibilityIdentifier(identifier ?? title)
    }
}

enum ContactsMasks {
    static func digits(_ s: String) -> String { s.filter(\.isNumber) }
    static func cpf(_ s: String) -> String { BR.mask(String(digits(s).prefix(11)), "###.###.###-##") }
    static func cnpj(_ s: String) -> String { BR.mask(String(digits(s).prefix(14)), "##.###.###/####-##") }
    static func cep(_ s: String) -> String { BR.mask(String(digits(s).prefix(8)), "#####-###") }
    static func phone(_ s: String) -> String {
        let d = String(digits(s).prefix(11))
        return BR.mask(d, d.count > 10 ? "(##) #####-####" : "(##) ####-####")
    }
    static func cnj(_ s: String) -> String { BR.mask(String(digits(s).prefix(20)), "#######-##.####.#.##.####") }
}

/// Data civil opcional: "Adicionar" quando vazia; seletor e "Limpar" quando preenchida.
struct ContactsOptionalDateField: View {
    let title: String
    @Binding var date: LocalDate?

    var body: some View {
        if let current = date {
            HStack {
                DatePicker(title, selection: Binding(get: { current.localDate }, set: { date = LocalDate($0) }), displayedComponents: .date)
                    .environment(\.locale, BR.locale)
                Button {
                    date = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Limpar \(title.lowercased())")
            }
        } else {
            Button {
                date = LocalDate.today
            } label: {
                LabeledContent(title) { Text("Adicionar").foregroundStyle(Color.brandPrimary) }
            }
            .foregroundStyle(.primary)
        }
    }
}

extension Binding where Value == String? {
    /// Data civil guardada como texto "YYYY-MM-DD" (documentos do contato).
    var contactsLocalDate: Binding<LocalDate?> {
        Binding<LocalDate?>(get: { wrappedValue.flatMap { LocalDate(iso: $0) } }, set: { wrappedValue = $0?.iso })
    }
}

/// Seleção de um membro do escritório (`/lookups/members`, só ativos), em menu.
struct ContactsMemberSelect: View {
    let title: String
    @Binding var selection: String?
    var allowsNone = true
    var noneLabel = "Selecione"
    var identifier: String?

    @Environment(SessionStore.self) private var session
    @State private var members: [MemberLookup] = []

    var body: some View {
        Picker(title, selection: $selection) {
            if allowsNone || selection == nil { Text(noneLabel).tag(String?.none) }
            ForEach(members.filter { $0.status == nil || $0.status == "ACTIVE" || $0.userId == selection }) { m in
                Text(m.name).tag(Optional(m.userId))
            }
        }
        .accessibilityIdentifier(identifier ?? "member.\(title)")
        .task {
            guard members.isEmpty else { return }
            members = (try? await LookupService(client: session.client).members()) ?? []
        }
    }
}

/// Seleção de vários contatos (clientes do atendimento) pela busca `/suggest?type=contact`.
struct ContactsMultiContactPicker: View {
    let title: String
    @Binding var selection: [SuggestOption]
    var addLabel = "Adicionar cliente"

    @State private var presented = false

    var body: some View {
        ForEach(selection) { option in
            HStack {
                Label(option.label, systemImage: "person")
                Spacer()
                Button(role: .destructive) {
                    selection.removeAll { $0.id == option.id }
                } label: {
                    Image(systemName: "minus.circle.fill")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remover \(option.label)")
            }
        }
        Button {
            presented = true
        } label: {
            Label(addLabel, systemImage: "plus")
        }
        .accessibilityIdentifier("picker.contacts.add")
        .sheet(isPresented: $presented) {
            NavigationStack {
                SuggestSearchList(type: .contact, title: title) { option in
                    if !selection.contains(where: { $0.id == option.id }) { selection.append(option) }
                    presented = false
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { presented = false } }
                }
            }
        }
    }
}

// MARK: - Arquivos gerados no aparelho

enum ContactsLocalFile {
    /// Grava um arquivo gerado no app (planilha modelo, linhas rejeitadas) no diretório temporário da sessão.
    static func write(_ data: Data, name: String) -> URL? {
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
}

// MARK: - Permissões e textos

extension SessionStore {
    /// Escrita bloqueada (escritório somente leitura ou impersonação só leitura).
    var contactsReadOnly: Bool { me?.isReadOnly ?? true }

    /// Honorários e despesas do contato (web: `honoraries.access`; o servidor confere o plano `billing`).
    var contactsCanSeeMoney: Bool { (member?.can(.honorariesAccess) ?? false) && (me?.feature("billing") ?? false) }

    var contactsIsAdmin: Bool { member?.can(.adminAccess) ?? false }
}

enum ContactsPlural {
    static func contacts(_ n: Int) -> String { "\(n) \(n == 1 ? "contato" : "contatos")" }
    static func documents(_ n: Int) -> String { "\(n) \(n == 1 ? "documento" : "documentos")" }
    static func consultations(_ n: Int) -> String { "\(n) \(n == 1 ? "atendimento" : "atendimentos")" }
}

/// Resultado agregado de ações em lote: "3 contatos atualizados com sucesso." / parcial / nenhum.
@MainActor
enum ContactsBatchMessage {
    static func show(ok: Int, failed: Int, total: Int, noun: (Int) -> String, done: (one: String, many: String, verb: String),
                     detail: String?, toasts: ToastCenter) {
        if failed == 0 {
            toasts.success("\(noun(ok)) \(ok == 1 ? done.one : done.many) com sucesso.")
        } else if ok > 0 {
            let reason = detail.map { " \($0)" } ?? ""
            toasts.error("\(ok) de \(total) \(done.many). \(failed) não \(failed == 1 ? "pôde ser \(done.verb)" : "puderam ser \(done.verb)s").\(reason)")
        } else {
            let reason = detail.map { " \($0)" } ?? ""
            toasts.error((failed == 1 ? "O registro não foi \(done.verb)." : "Nenhum dos \(failed) registros foi \(done.verb).") + reason)
        }
    }
}
