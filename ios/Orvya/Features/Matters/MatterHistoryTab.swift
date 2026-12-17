import OrvyaKit
import SwiftUI

/// Uma alteração de campo da ficha (`GET /history/MATTER/{id}`, módulo History do web): quem mudou, quando, o valor
/// anterior e o novo, e por onde (pessoa, Assistente, monitoramento, importação ou sistema).
struct MattersFieldChange: Decodable, Sendable, Identifiable, Hashable {
    let auditId: String
    let at: Date?
    let kind: String
    let field: String?
    let label: String
    let beforeText: String?
    let afterText: String?
    let actorName: String?
    let source: String
    let restored: Bool?
    let restorable: Bool?

    var id: String { "\(auditId)-\(field ?? "create")" }

    var sourceLabel: String {
        switch source {
        case "PERSON": "Pessoa"
        case "CAPTAIN": "Assistente"
        case "MONITOR": "Monitoramento"
        case "IMPORT": "Importação"
        case "SYSTEM": "Sistema"
        default: source
        }
    }
}

private struct MatterHistoryRestoreBody: Encodable, Sendable {
    let auditId: String
    let field: String?
}

/// Aba Histórico: as alterações de cada campo do processo, com filtro por campo e "Restaurar" o valor anterior.
struct MatterHistoryTab: View {
    let matter: MatterDetail
    let model: MatterDetailModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var items: [MattersFieldChange] = []
    @State private var loaded = false
    @State private var error: Error? = nil
    @State private var field = ""
    @State private var restoring: MattersFieldChange? = nil
    @State private var busy = false

    private var readOnly: Bool { session.me?.isReadOnly ?? false }
    private var tz: TimeZone { session.me?.timeZone ?? .current }

    private var fields: [(String, String)] {
        var seen = Set<String>()
        var out: [(String, String)] = []
        for item in items {
            if let f = item.field, seen.insert(f).inserted { out.append((f, item.label)) }
        }
        return out
    }

    private var shown: [MattersFieldChange] { field.isEmpty ? items : items.filter { $0.field == field } }

    var body: some View {
        List {
            if fields.count > 1 {
                Section {
                    OSelectField("Campo", selection: $field, options: [("", "Todos os campos")] + fields)
                        .padding(.vertical, OSpace.xs)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }
            content
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OSpace.md)
        .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .environment(\.defaultMinListRowHeight, 1)
        .refreshable { await load() }
        .task(id: model.refreshToken) { await load() }
        .confirmationDialog(restoreTitle, isPresented: isPresent($restoring), titleVisibility: .visible, presenting: restoring) { item in
            Button("Restaurar") { Task { await restore(item) } }
            Button("Cancelar", role: .cancel) {}
        } message: { item in
            Text("O campo volta a “\(item.beforeText ?? "(vazio)")”. A restauração também fica no histórico.")
        }
        .overlay { if busy { ProgressView() } }
        .accessibilityIdentifier("matter.history")
    }

    private var restoreTitle: String {
        "Restaurar \(restoring?.label.lowercased() ?? "campo")?"
    }

    @ViewBuilder
    private var content: some View {
        if !loaded {
            Section {
                OSkeletonList(rows: 5)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.oSurface)
            }
        } else if let error, items.isEmpty {
            OErrorState(error: error) { await load() }
                .frame(minHeight: 300)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else if shown.isEmpty {
            OEmptyState(icon: .history, title: "Nenhuma alteração registrada")
                .frame(minHeight: 300)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else {
            Section {
                ForEach(shown) { item in
                    row(item)
                        .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
                        .listRowSeparatorTint(Color.oBorderSubtle)
                        .listRowBackground(Color.oSurface)
                }
            }
        }
    }

    private func row(_ item: MattersFieldChange) -> some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.label).font(.oHeadline).foregroundStyle(Color.oText)
                    if item.restored == true { OBadge("Restaurado", tone: .primary) }
                    if item.kind == "CREATE" { OBadge("Cadastro", tone: .neutral) }
                }
                if item.kind == "CHANGE" {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        valueText(item.beforeText)
                        IconView(.arrowRight, size: 12).foregroundStyle(Color.oTextMuted).accessibilityLabel("para")
                        valueText(item.afterText)
                    }
                    .font(.oSubheadline)
                }
                Text(meta(item)).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            Spacer(minLength: 0)
            if item.restorable == true && !readOnly {
                OButton("Restaurar", icon: .undo, variant: .ghost, size: .small) { restoring = item }
                    .accessibilityLabel("Restaurar \(item.label): voltar a \(item.beforeText ?? "vazio")")
            }
        }
        .padding(.vertical, OSpace.md)
    }

    private func valueText(_ text: String?) -> some View {
        Text(text?.nilIfBlank ?? "(vazio)")
            .foregroundStyle(text?.nilIfBlank == nil ? Color.oTextSubtle : Color.oText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func meta(_ item: MattersFieldChange) -> String {
        var parts: [String] = []
        if let at = item.at { parts.append(BR.dateTime(at, timeZone: tz)) }
        parts.append(item.actorName ?? item.sourceLabel)
        if item.source != "PERSON", item.actorName != nil { parts.append(item.sourceLabel) }
        return parts.joined(separator: " · ")
    }

    private func load() async {
        let client = session.client
        let path = "/history/MATTER/\(matter.id)"
        do {
            items = try await client.send(.get(path), as: [MattersFieldChange].self)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
        loaded = true
    }

    private func restore(_ item: MattersFieldChange) async {
        busy = true
        defer { busy = false }
        let client = session.client
        let path = "/history/MATTER/\(matter.id)/restore"
        let body = MatterHistoryRestoreBody(auditId: item.auditId, field: item.field)
        if await mattersRun(toasts, success: "\(item.label) restaurado.", {
            _ = try await client.send(.post(path, body), as: [MattersFieldChange].self)
        }) {
            ChangeFeed.shared.bump(.matters)
            await load()
        }
    }
}
