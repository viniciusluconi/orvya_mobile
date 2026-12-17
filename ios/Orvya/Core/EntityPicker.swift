import OrvyaKit
import SwiftUI

/// Seleção com busca no servidor (`/suggest`): contatos, clientes, processos, responsáveis, equipes, varas…
struct EntityPicker: View {
    let title: String
    let type: SuggestType
    @Binding var selection: SuggestOption?
    var allowsClear = true
    var placeholder = "Selecionar"

    @State private var presented = false

    var body: some View {
        Button {
            presented = true
        } label: {
            LabeledContent(title) {
                Text(selection?.label ?? placeholder)
                    .foregroundStyle(selection == nil ? Color.secondary : Color.orvyaInk)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(Color.orvyaInk)
        .sheet(isPresented: $presented) {
            NavigationStack {
                SuggestSearchList(type: type, title: title) { option in
                    selection = option
                    presented = false
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { presented = false } }.orvyaHeaderTint() }
                    if allowsClear, selection != nil {
                        ToolbarItem(placement: .destructiveAction) { Group { Button("Limpar") { selection = nil; presented = false } }.orvyaHeaderTint() }
                    }
                }
            }
            .presentationDetents([.large])
        }
        .accessibilityIdentifier("picker.\(type.rawValue)")
    }
}

/// Lista de busca reutilizável (também para seleção múltipla, pelo `onSelect`).
struct SuggestSearchList: View {
    let type: SuggestType
    let title: String
    let onSelect: (SuggestOption) -> Void

    @Environment(SessionStore.self) private var session
    @State private var query = ""
    @State private var results: [SuggestOption] = []
    @State private var error: Error?
    @State private var loading = false

    var body: some View {
        List {
            Group {
                ForEach(results) { option in
                    Button {
                        onSelect(option)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.label).foregroundStyle(Color.orvyaInk).lineLimit(2)
                            if let sub = option.sublabel, !sub.isEmpty { Text(sub).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .overlay {
            // Estados fora das linhas: dentro do List o ContentUnavailableView vira uma linha com fundo e separador.
            if let error {
                ErrorStateView(error: error) { await search() }
            } else if results.isEmpty {
                if loading {
                    ProgressView()
                } else {
                    EmptyStateView(title: query.isEmpty ? "Digite para buscar" : "Nenhum resultado", systemImage: "magnifyingglass")
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar")
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: query) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await search()
        }
    }

    private func search() async {
        loading = true
        defer { loading = false }
        do {
            results = try await LookupService(client: session.client).suggest(type, query: query, limit: 20)
            error = nil
        } catch APIError.cancelled {
        } catch {
            // Sem os resultados da busca anterior: o estado de erro fica sozinho, sem linhas por baixo.
            results = []
            self.error = error
        }
    }
}

/// Seletor de membro do escritório (responsável, envolvidos) a partir de `/lookups/members`, com o campo de busca do
/// sistema (nome ou e-mail). Na escolha única, volta à tela anterior ao tocar na pessoa.
struct MemberPicker: View {
    let title: String
    @Binding var selection: Set<String>
    var single = false
    var includeInactive = false

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var members: [MemberLookup] = []
    @State private var error: Error?
    @State private var loaded = false
    @State private var query = ""

    private var shown: [MemberLookup] {
        let available = members.filter { includeInactive || $0.status == nil || $0.status == "ACTIVE" }
        let term = query.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return available }
        return available.filter { $0.name.localizedStandardContains(term) || ($0.email ?? "").localizedStandardContains(term) }
    }

    var body: some View {
        List {
            Group {
                ForEach(shown) { m in
                    Button {
                        if single {
                            selection = [m.userId]
                            dismiss()
                        } else if selection.contains(m.userId) {
                            selection.remove(m.userId)
                        } else {
                            selection.insert(m.userId)
                        }
                    } label: {
                        HStack {
                            AvatarView(name: m.name, size: 28)
                            VStack(alignment: .leading) {
                                Text(m.name).foregroundStyle(Color.orvyaInk).lineLimit(1)
                                if let e = m.email { Text(e).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                            }
                            Spacer()
                            if selection.contains(m.userId) { Image(systemName: "checkmark").foregroundStyle(Color.brandPrimary).accessibilityHidden(true) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(selection.contains(m.userId) ? .isSelected : [])
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .overlay {
            // Estados fora das linhas, como na busca do `EntityPicker`: dentro do List viravam uma linha com fundo.
            if let error, members.isEmpty {
                ErrorStateView(error: error) { await load() }
            } else if shown.isEmpty {
                if loaded {
                    EmptyStateView(title: query.isEmpty ? "Nenhuma pessoa encontrada" : "Nenhum resultado", systemImage: "magnifyingglass")
                } else {
                    ProgressView()
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar pessoa")
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        do {
            members = try await LookupService(client: session.client).members()
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
        loaded = true
    }
}
