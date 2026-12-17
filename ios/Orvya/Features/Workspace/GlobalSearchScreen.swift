import OrvyaKit
import SwiftUI

/// "Pesquisar no escritório" (HeaderSearch e a página de resultados do web, `GET /search`): campo já com o teclado,
/// abas por tipo, no mínimo 2 caracteres (ou o número da ficha do processo) e os resultados agrupados por tipo. O toque
/// fecha a pesquisa e abre o registro na seção atual.
struct GlobalSearchScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    @State private var query = ""
    @State private var type: GlobalSearchType = .all
    @State private var state: LoadState<[GlobalSearchResult]> = .idle
    @State private var autoFocused = false
    @FocusState private var fieldFocused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .oScreenBackground()
            .navigationTitle("Pesquisar")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: "\(trimmed)|\(type.rawValue)") {
                let term = trimmed
                guard GlobalSearchRules.canSearch(term) else {
                    state = .idle
                    return
                }
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                await search(term, type: type)
            }
            .task {
                // O teclado abre sozinho só na primeira vez (depois da animação de entrada da folha).
                guard !autoFocused else { return }
                autoFocused = true
                try? await Task.sleep(nanoseconds: 450_000_000)
                fieldFocused = true
            }
            .accessibilityIdentifier("search.screen")
    }

    // MARK: Cabeçalho

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                IconView(.search, size: 16).foregroundStyle(Color.oTextMuted)
                TextField("Pesquisar no escritório", text: $query)
                    .font(.oCallout)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($fieldFocused)
                    .onSubmit {
                        let term = trimmed
                        let current = type
                        Task { await search(term, type: current) }
                    }
                    .accessibilityIdentifier("search.field")
                if !query.isEmpty {
                    Button {
                        query = ""
                        fieldFocused = true
                    } label: {
                        IconView(.timesCircle, size: 16).foregroundStyle(Color.oTextSubtle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Limpar pesquisa")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Color.oSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(fieldFocused ? Color.oPrimary : .clear, lineWidth: 1)
            )
            .padding(.horizontal, OSpace.page)
            .padding(.top, OSpace.sm)
            typeChips
        }
        .background(Color.oCanvas)
    }

    private var typeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                ForEach(GlobalSearchType.allCases) { option in
                    OChip(title: option.label, icon: GlobalSearchStyle.icon(option), isSelected: option == type) {
                        type = option
                    }
                    .accessibilityIdentifier("search.type.\(option.rawValue)")
                }
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
    }

    // MARK: Resultados

    @ViewBuilder
    private var content: some View {
        if !GlobalSearchRules.canSearch(trimmed) {
            OEmptyState(icon: .search, title: "Digite ao menos 2 caracteres", message: "Ou o número da ficha do processo.")
        } else {
            switch state {
            case .idle, .loading:
                OSkeletonList(rows: 6)
                    .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
                    .padding(OSpace.page)
                    .frame(maxHeight: .infinity, alignment: .top)
            case let .failed(error):
                OErrorState(error: error) {
                    await search(trimmed, type: type)
                }
            case let .loaded(results):
                if results.isEmpty {
                    OEmptyState(icon: .search, title: "Nenhum resultado encontrado", message: "Tente outro termo ou outra aba.")
                } else {
                    resultsList(results)
                }
            }
        }
    }

    private func resultsList(_ results: [GlobalSearchResult]) -> some View {
        List {
            Section {
                EmptyView()
            } header: {
                Text("\(results.count) \(results.count == 1 ? "resultado" : "resultados") para “\(trimmed)”")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
                    .textCase(nil)
            }
            ForEach(GlobalSearchStyle.groups(results), id: \.title) { group in
                Section {
                    ForEach(group.items, id: \.key) { result in
                        GlobalSearchResultRow(result: result) { open(result) }
                            .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
                            .listRowSeparatorTint(Color.oBorderSubtle)
                            .listRowBackground(Color.oSurface)
                    }
                } header: {
                    HStack {
                        Text(group.title).font(.oFootnote).foregroundStyle(Color.oTextMuted).textCase(nil)
                        Spacer()
                        OCounter(value: group.items.count)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OSpace.md)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .scrollDismissesKeyboard(.interactively)
        .environment(\.defaultMinListRowHeight, 1)
        .accessibilityIdentifier("search.results")
    }

    // MARK: Ações

    private func search(_ term: String, type: GlobalSearchType) async {
        guard GlobalSearchRules.canSearch(term) else { return }
        if state.value == nil { state = .loading }
        do {
            let results = try await GlobalSearchService(client: session.client).search(term, type: type)
            guard term == trimmed, type == self.type else { return }
            state = .loaded(results)
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            guard term == trimmed else { return }
            state = .failed(error)
        }
    }

    private func open(_ result: GlobalSearchResult) {
        guard let comps = URLComponents(string: result.link),
              let route = AppRouter.route(fromPath: comps.path, query: comps.query) else { return }
        fieldFocused = false
        router.navigate(to: route)
    }
}

// MARK: - Peças

/// Ícone e tom de cada tipo (as abas e os selos da página de resultados do web).
enum GlobalSearchStyle {
    static func icon(_ type: GlobalSearchType) -> OIcon {
        switch type {
        case .all: .search
        case .task: .clipboardList
        case .deadline: .stopwatch
        case .hearing: .gavel
        case .event: .calendarAlt
        case .lawsuit: .landmark
        case .case: .briefcase
        case .appeal: .layerGroup
        case .incident: .sitemap
        case .consultation: .userSound
        case .contact: .user
        }
    }

    static func tone(_ type: GlobalSearchType?) -> OTone {
        switch type ?? .all {
        case .task, .lawsuit, .case: .primary
        case .deadline: .danger
        case .hearing: .warning
        case .event: .success
        case .consultation: .captain
        default: .neutral
        }
    }

    struct ResultGroup {
        let title: String
        let items: [GlobalSearchResult]
    }

    /// Resultados agrupados pelo tipo, na ordem em que o tipo aparece primeiro.
    static func groups(_ results: [GlobalSearchResult]) -> [ResultGroup] {
        var order: [String] = []
        var buckets: [String: [GlobalSearchResult]] = [:]
        for result in results {
            let title = result.typeLabel.nilIfBlank ?? result.searchType?.label ?? "Outros"
            if buckets[title] == nil { order.append(title) }
            buckets[title, default: []].append(result)
        }
        return order.map { ResultGroup(title: $0, items: buckets[$0] ?? []) }
    }
}

private struct GlobalSearchResultRow: View {
    let result: GlobalSearchResult
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: OSpace.md) {
                IconView(GlobalSearchStyle.icon(result.searchType ?? .all), size: 16)
                    .foregroundStyle(Color.oTextMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.title)
                        .font(.oHeadline)
                        .foregroundStyle(Color.oText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let subtitle = result.subtitle?.nilIfBlank {
                        Text(subtitle)
                            .font(.oFootnote)
                            .foregroundStyle(Color.oTextMuted)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: OSpace.xs)
                OBadge(result.typeLabel, tone: GlobalSearchStyle.tone(result.searchType))
                OChevron()
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search.result.\(result.key)")
    }
}
