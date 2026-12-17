import OrvyaKit
import SwiftUI

// Etiquetas (`/tags`, módulo Tags do backend) e lixeira (`/trash`): o pacote de dados ainda não tem esses serviços,
// então as chamadas ficam aqui, sobre o `APIClient`.

/// Etiqueta do escritório, com o uso em cada tipo de registro (`GET /tags`).
struct CfgTag: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let color: String
    let usage: [String: Int]?

    var usageText: String {
        let parts: [(key: String, one: String, many: String)] = [("CONTACT", "contato", "contatos"), ("MATTER", "processo", "processos"),
                                                                 ("CONSULTATION", "atendimento", "atendimentos")]
        var text: [String] = []
        for part in parts {
            if let n = usage?[part.key], n > 0 { text.append("\(n) \(n == 1 ? part.one : part.many)") }
        }
        return text.isEmpty ? "Sem uso" : text.joined(separator: " · ")
    }
}

/// Paleta fixa das etiquetas (`Tags\Schemas::COLORS`).
enum CfgTagColor {
    static let all: [(value: String, label: String)] = [
        ("gray", "Cinza"), ("red", "Vermelho"), ("amber", "Laranja"), ("yellow", "Amarelo"), ("green", "Verde"), ("blue", "Azul"),
    ]

    /// Fundo da etiqueta e o texto de maior contraste (como `TAG_STYLE` do web).
    static func style(_ color: String) -> (background: Color, text: Color) {
        let hex: UInt32
        var dark = false
        switch color {
        case "red": hex = 0xDC2626
        case "amber": hex = 0xFBBF24; dark = true
        case "yellow": hex = 0xF5B000; dark = true
        case "green": hex = 0x16A34A
        case "blue": hex = 0x1D4ED8
        default: hex = 0x475569
        }
        let background = Color(uiColor: .dynamic(hex, hex))
        let text: Color = dark ? Color.black : Color.white
        return (background: background, text: text)
    }
}

struct CfgTagsService: Sendable {
    let client: APIClient

    func list() async throws -> [CfgTag] {
        try await client.send(.get("/tags"))
    }

    func create(name: String, color: String) async throws -> CfgTag {
        struct Body: Encodable { let name: String; let color: String }
        return try await client.send(.post("/tags", Body(name: name.trimmingCharacters(in: .whitespacesAndNewlines), color: color)))
    }

    func update(id: String, name: String, color: String) async throws -> CfgTag {
        struct Body: Encodable { let name: String; let color: String }
        return try await client.send(.put("/tags/\(id)", Body(name: name.trimmingCharacters(in: .whitespacesAndNewlines), color: color)))
    }

    func delete(id: String) async throws {
        try await client.execute(.delete("/tags/\(id)"))
    }
}

/// Etiqueta no desenho do web (selo sólido na cor dela).
struct CfgTagChip: View {
    let name: String
    let color: String

    var body: some View {
        let style = CfgTagColor.style(color)
        Text(name)
            .font(.oCaptionMedium)
            .foregroundStyle(style.text)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(style.background, in: RoundedRectangle(cornerRadius: ORadius.badge, style: .continuous))
    }
}

/// Configurações › Etiquetas: nome e cor das etiquetas que organizam contatos, processos e atendimentos.
struct CfgTagsScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var tags: LoadState<[CfgTag]> = .idle
    @State private var form: CfgTagTarget?
    @State private var confirmDelete: CfgTag?
    @State private var runner = ActionRunner()

    enum CfgTagTarget: Identifiable {
        case new
        case edit(CfgTag)
        var id: String {
            switch self {
            case .new: "new"
            case let .edit(t): t.id
            }
        }
    }

    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        List {
            AcctFootnote("Organize contatos, processos e atendimentos. Aplique na ficha ou em lote, pela lista.")
                .padding(.horizontal, OSpace.page)
                .padding(.vertical, OSpace.md)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.oBackground)
            rows
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.oBackground)
        .refreshable { await load() }
        .navigationTitle("Etiquetas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { form = .new } label: { IconView(.plus, size: 20) }
                    .disabled(readOnly)
                    .accessibilityLabel("Nova etiqueta")
                    .accessibilityIdentifier("settings.tags.add")
            }
        }
        .task { if case .idle = tags { await load() } }
        .sheet(item: $form) { target in
            switch target {
            case .new: CfgTagFormSheet(tag: nil) { Task { await load() } }
            case let .edit(t): CfgTagFormSheet(tag: t) { Task { await load() } }
            }
        }
        .confirmationDialog("Excluir etiqueta", isPresented: isPresent($confirmDelete), titleVisibility: .visible, presenting: confirmDelete) { t in
            Button("Excluir", role: .destructive) { Task { await remove(t) } }
            Button("Cancelar", role: .cancel) {}
        } message: { t in
            Text("Excluir “\(t.name)”? Ela sai de todos os contatos, processos e atendimentos.")
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch tags {
        case .idle, .loading:
            OSkeletonList(rows: 5).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await load() }.frame(minHeight: 300).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .loaded(list):
            if list.isEmpty {
                OEmptyState(icon: .tag, title: "Nenhuma etiqueta cadastrada", actionTitle: readOnly ? nil : "Nova etiqueta") { form = .new }
                    .frame(minHeight: 280).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            }
            ForEach(list) { t in
                Button { if !readOnly { form = .edit(t) } } label: {
                    HStack(spacing: OSpace.md) {
                        CfgTagChip(name: t.name, color: t.color)
                        Spacer(minLength: OSpace.sm)
                        Text(t.usageText).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
                    }
                    .padding(.vertical, OSpace.md)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                .listRowBackground(Color.oBackground)
                .listRowSeparatorTint(Color.oBorderSubtle)
                .swipeActions(edge: .trailing) {
                    if !readOnly {
                        Button(role: .destructive) { confirmDelete = t } label: { Label("Excluir", icon: .trashAlt) }
                    }
                }
                .contextMenu {
                    if !readOnly {
                        Button { form = .edit(t) } label: { Label("Editar", icon: .edit) }
                        Button(role: .destructive) { confirmDelete = t } label: { Label("Excluir", icon: .trashAlt) }
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            tags = .loaded(try await CfgTagsService(client: session.client).list())
        } catch APIError.cancelled {
        } catch {
            if case .loaded = tags, (error as? APIError)?.isNetwork == true { return }
            tags = .failed(error)
        }
    }

    private func remove(_ t: CfgTag) async {
        let svc = CfgTagsService(client: session.client)
        let ok = await runner.acctPerform(toasts, success: "Etiqueta excluída.") { _ in try await svc.delete(id: t.id) }
        if ok {
            for kind in [ChangeFeed.Kind.contacts, .matters, .consultations] { ChangeFeed.shared.bump(kind) }
            await load()
        }
    }
}

/// Nova etiqueta ou edição: nome e cor.
private struct CfgTagFormSheet: View {
    let tag: CfgTag?
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var color = "blue"
    @State private var runner = ActionRunner()
    @State private var filled = false

    var body: some View {
        OFormSheet(tag == nil ? "Nova etiqueta" : "Editar etiqueta", isSaving: runner.isRunning,
                   canConfirm: !name.trimmingCharacters(in: .whitespaces).isEmpty, error: generalError, onConfirm: { Task { await save() } }) {
            OTextField("Nome", text: $name, required: true, error: runner.message(for: "name"), identifier: "settings.tag.name")
            VStack(alignment: .leading, spacing: OSpace.sm) {
                Text("Cor").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: OSpace.sm)], alignment: .leading, spacing: OSpace.sm) {
                    ForEach(CfgTagColor.all, id: \.value) { option in
                        CfgColorOption(value: option.value, label: option.label, isSelected: color == option.value) { color = option.value }
                    }
                }
            }
            VStack(alignment: .leading, spacing: OSpace.sm) {
                Text("Prévia").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                CfgTagChip(name: name.nilIfBlank ?? "Etiqueta", color: color)
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard !filled else { return }
            filled = true
            name = tag?.name ?? ""
            color = tag?.color ?? "blue"
        }
    }

    private var generalError: String? {
        guard let e = runner.error, e.fieldMessages.isEmpty else { return nil }
        return e.userMessage
    }

    private func save() async {
        let svc = CfgTagsService(client: session.client)
        let n = name
        let c = color
        let id = tag?.id
        let ok = await runner.run { _ in
            if let id {
                _ = try await svc.update(id: id, name: n, color: c)
            } else {
                _ = try await svc.create(name: n, color: c)
            }
        }
        if ok {
            toasts.success(id == nil ? "Etiqueta criada." : "Etiqueta atualizada.")
            for kind in [ChangeFeed.Kind.contacts, .matters, .consultations] { ChangeFeed.shared.bump(kind) }
            onSaved()
            dismiss()
        }
    }
}

private struct CfgColorOption: View {
    let value: String
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(CfgTagColor.style(value).background).frame(width: 14, height: 14)
                Text(label).font(.oFootnoteMedium).foregroundStyle(Color.oText)
                Spacer(minLength: 0)
                if isSelected { IconView(.check, size: 14).foregroundStyle(Color.oPrimary) }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 36)
            .background(isSelected ? Color.oPrimarySoft : Color.oSubtle, in: Capsule())
            .overlay(Capsule().strokeBorder(isSelected ? Color.oPrimary.opacity(0.5) : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Lixeira

/// Registro na lixeira (`GET /trash?type=`).
struct CfgTrashItem: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let type: String
    let title: String
    let subtitle: String?
    let deletedAt: Date?
    let purgeAt: Date?
    let deletedByName: String?
}

struct CfgTrashService: Sendable {
    let client: APIClient

    func list(type: String) async throws -> [CfgTrashItem] {
        var q = Query()
        q.add("type", type)
        return try await client.send(.get("/trash", query: q.items))
    }

    /// Restaura; `wasMonitored` indica que o processo precisa ser vinculado de novo ao tribunal para voltar a monitorar.
    func restore(type: String, id: String) async throws -> Bool {
        struct R: Decodable { let wasMonitored: Bool? }
        let r: R = try await client.send(.post("/trash/\(type)/\(id)/restore"))
        return r.wasMonitored == true
    }
}

/// Configurações › Lixeira: contatos, processos e atendimentos excluídos nos últimos 30 dias, com "Restaurar".
struct CfgTrashScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var type = "CONTACT"
    @State private var items: LoadState<[CfgTrashItem]> = .idle
    @State private var restoring: String?

    private static let types: [(String, String)] = [("CONTACT", "Contatos"), ("MATTER", "Processos"), ("CONSULTATION", "Atendimentos")]

    var body: some View {
        VStack(spacing: 0) {
            OTabs(selection: $type, tabs: Self.types).background(Color.oBackground)
            List {
                AcctFootnote("Contatos, processos e atendimentos excluídos ficam aqui por 30 dias. Depois, são apagados de vez.")
                    .padding(.horizontal, OSpace.page)
                    .padding(.vertical, OSpace.md)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.oBackground)
                rows
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { await load() }
        }
        .background(Color.oBackground)
        .navigationTitle("Lixeira")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: type) {
            items = .idle
            await load()
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch items {
        case .idle, .loading:
            OSkeletonList(rows: 5).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await load() }.frame(minHeight: 300).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .loaded(list):
            if list.isEmpty {
                OEmptyState(icon: .trashAlt, title: "Nada na lixeira.")
                    .frame(minHeight: 280).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            }
            ForEach(list) { item in
                CfgTrashRow(item: item, timeZone: session.acctTimeZone, isRestoring: restoring == item.id,
                            disabled: restoring != nil || session.me?.isReadOnly == true) {
                    Task { await restore(item) }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                .listRowBackground(Color.oBackground)
                .listRowSeparatorTint(Color.oBorderSubtle)
            }
        }
    }

    private func load() async {
        let t = type
        do {
            let list = try await CfgTrashService(client: session.client).list(type: t)
            if t == type { items = .loaded(list) }
        } catch APIError.cancelled {
        } catch {
            if case .loaded = items, (error as? APIError)?.isNetwork == true { return }
            items = .failed(error)
        }
    }

    private func restore(_ item: CfgTrashItem) async {
        guard restoring == nil else { return }
        restoring = item.id
        defer { restoring = nil }
        do {
            let wasMonitored = try await CfgTrashService(client: session.client).restore(type: item.type, id: item.id)
            toasts.success(wasMonitored
                ? "\"\(item.title)\" foi restaurado. Vincule de novo ao tribunal na ficha para voltar a monitorar."
                : "\"\(item.title)\" foi restaurado.")
            switch item.type {
            case "MATTER": ChangeFeed.shared.bump(.matters)
            case "CONSULTATION": ChangeFeed.shared.bump(.consultations)
            default: ChangeFeed.shared.bump(.contacts)
            }
            await load()
        } catch {
            toasts.error(error)
        }
    }
}

private struct CfgTrashRow: View {
    let item: CfgTrashItem
    let timeZone: TimeZone
    let isRestoring: Bool
    let disabled: Bool
    let onRestore: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: OSpace.md) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
                }
                Text("Excluído em \(BR.dateTime(item.deletedAt, timeZone: timeZone))\(item.deletedByName.map { " por \($0)" } ?? "")")
                    .font(.oCaption).foregroundStyle(Color.oTextSubtle)
                if let purge = item.purgeAt {
                    Text("Apagado de vez em \(BR.date(purge, timeZone: timeZone))").font(.oCaption).foregroundStyle(Color.oWarningText)
                }
            }
            Spacer(minLength: 0)
            OButton("Restaurar", icon: .undo, variant: .secondary, size: .small, isLoading: isRestoring, action: onRestore)
                .disabled(disabled)
                .accessibilityLabel("Restaurar \(item.title)")
        }
        .padding(.vertical, OSpace.md)
    }
}
