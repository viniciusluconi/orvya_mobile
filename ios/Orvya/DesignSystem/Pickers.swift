import OrvyaKit
import SwiftUI

/// Valor escolhido num autocomplete (id e rótulo exibido).
struct PickedEntity: Hashable, Sendable, Identifiable {
    var id: String
    var label: String
    var sublabel: String?

    init(id: String, label: String, sublabel: String? = nil) {
        self.id = id
        self.label = label
        self.sublabel = sublabel
    }

    init(_ option: SuggestOption) {
        id = option.id
        label = option.label
        sublabel = option.sublabel
    }
}

/// Campo de autocomplete do web (contato, cliente, processo, tribunal...): mostra o escolhido e abre uma folha de
/// busca em `/suggest`.
struct OEntityField: View {
    let label: String?
    let type: SuggestType
    @Binding var selection: PickedEntity?
    var placeholder = "Selecione"
    var required = false
    var error: String?
    var identifier: String?
    @State private var showPicker = false

    init(_ label: String?, type: SuggestType, selection: Binding<PickedEntity?>, placeholder: String = "Selecione",
         required: Bool = false, error: String? = nil, identifier: String? = nil) {
        self.label = label
        self.type = type
        _selection = selection
        self.placeholder = placeholder
        self.required = required
        self.error = error
        self.identifier = identifier
    }

    var body: some View {
        OFieldFrame(label: label, required: required, error: error) {
            HStack {
                Button { showPicker = true } label: {
                    HStack {
                        Text(selection?.label ?? placeholder)
                            .font(.oCallout)
                            .foregroundStyle(selection == nil ? Color.oTextSubtle : Color.oText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier ?? "")
                .accessibilityLabel(label ?? placeholder)
                .accessibilityValue(selection?.label ?? "")
                if selection != nil {
                    Button { selection = nil } label: { IconView(.timesCircle, size: 16).foregroundStyle(Color.oTextSubtle) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Limpar \(label ?? "")")
                } else {
                    IconView(.search, size: 16).foregroundStyle(Color.oTextMuted)
                }
            }
        }
        .sheet(isPresented: $showPicker) {
            SuggestPickerSheet(title: label ?? placeholder, type: type) { picked in
                selection = picked
            }
        }
    }
}

/// Folha de busca do autocomplete: digita, vê as sugestões e toca para escolher.
struct SuggestPickerSheet: View {
    let title: String
    let type: SuggestType
    let onPick: (PickedEntity) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @State private var query = ""
    @State private var results: [SuggestOption] = []
    @State private var loading = false
    @State private var failed: Error?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                OSearchField(text: $query, placeholder: "Digite para pesquisar", identifier: "picker.search")
                    .padding(OSpace.page)
                if loading && results.isEmpty {
                    OLoadingView()
                } else if let failed, results.isEmpty {
                    OErrorState(error: failed) { await search() }
                } else if results.isEmpty {
                    OEmptyState(icon: .search, title: query.isEmpty ? "Pesquise pelo nome" : "Nenhum resultado",
                                message: query.isEmpty ? nil : "Tente outro termo.")
                } else {
                    List(results) { option in
                        Button {
                            onPick(PickedEntity(option))
                            dismiss()
                        } label: {
                            OListRow(option.label, subtitle: option.sublabel)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.oBackground)
                    }
                    .listStyle(.plain)
                }
            }
            .oScreenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
            .task(id: query) {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                await search()
            }
        }
    }

    private func search() async {
        loading = true
        defer { loading = false }
        do {
            results = try await LookupService(client: session.client).suggest(type, query: query, limit: 20)
            failed = nil
        } catch is CancellationError {
        } catch APIError.cancelled {
        } catch {
            failed = error
        }
    }
}

/// Seleção de uma pessoa do escritório (responsável), pela lista de membros.
struct OMemberField: View {
    let label: String?
    @Binding var selection: String?
    var allowsNone = true
    var required = false
    var error: String?
    @Environment(SessionStore.self) private var session
    @State private var members: [MemberLookup] = []

    init(_ label: String?, selection: Binding<String?>, allowsNone: Bool = true, required: Bool = false, error: String? = nil) {
        self.label = label
        _selection = selection
        self.allowsNone = allowsNone
        self.required = required
        self.error = error
    }

    var body: some View {
        OSelectField(label, selection: $selection, options: options, required: required, error: error,
                     placeholder: members.isEmpty ? "Carregando…" : "Selecione")
            .task { await MembersCache.shared.load(client: session.client) { members = $0 } }
    }

    private var options: [(String?, String)] {
        var list: [(String?, String)] = allowsNone ? [(nil, "Ninguém")] : []
        list += members.filter { $0.status == nil || $0.status == "ACTIVE" }.map { (Optional($0.userId), $0.name) }
        return list
    }
}

/// Várias pessoas do escritório (participantes), com fichas removíveis.
struct OMembersMultiField: View {
    let label: String?
    @Binding var selection: [String]
    @Environment(SessionStore.self) private var session
    @State private var members: [MemberLookup] = []

    init(_ label: String?, selection: Binding<[String]>) {
        self.label = label
        _selection = selection
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let label { Text(label).font(.oSubheadlineMedium).foregroundStyle(Color.oText) }
            Menu {
                ForEach(members.filter { $0.status == nil || $0.status == "ACTIVE" }) { m in
                    Button {
                        if selection.contains(m.userId) { selection.removeAll { $0 == m.userId } } else { selection.append(m.userId) }
                    } label: {
                        if selection.contains(m.userId) { Label(m.name, systemImage: "checkmark") } else { Text(m.name) }
                    }
                }
            } label: {
                HStack {
                    Text(selection.isEmpty ? "Adicionar pessoas" : names)
                        .font(.oCallout)
                        .foregroundStyle(selection.isEmpty ? Color.oTextSubtle : Color.oText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    IconView(.userPlus, size: 16).foregroundStyle(Color.oTextMuted)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.control))
                .overlay(RoundedRectangle(cornerRadius: ORadius.control).strokeBorder(Color.oBorder, lineWidth: 1))
            }
        }
        .task { await MembersCache.shared.load(client: session.client) { members = $0 } }
    }

    private var names: String {
        selection.compactMap { id in members.first { $0.userId == id }?.name }.joined(separator: ", ")
    }
}

/// Membros do escritório em memória durante a sessão (usados por vários formulários).
@MainActor
final class MembersCache {
    static let shared = MembersCache()
    private var cached: [MemberLookup]?

    func load(client: APIClient, _ apply: ([MemberLookup]) -> Void) async {
        if let cached { apply(cached); return }
        if let list = try? await LookupService(client: client).members() {
            cached = list
            apply(list)
        }
    }

    func reset() { cached = nil }

    func name(for id: String?) -> String? {
        guard let id else { return nil }
        return cached?.first { $0.userId == id }?.name
    }
}
