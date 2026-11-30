import OrvyaKit
import SwiftUI

/// Pesquisa global (`GET /search`): abas por tipo, mínimo de 2 caracteres (ou o número da ficha), itens recentes por
/// usuário e escritório. Cada resultado abre a tela nativa do link da web. Abre em tela inteira, sem o topo: o campo fica
/// no alto, já com o teclado, e o fechar em círculo à direita dele encerra a pesquisa (no lugar do "Cancelar" do campo
/// do sistema).
struct GlobalSearchView: View {
    @Environment(SessionStore.self) private var session

    @State private var query = ""
    @State private var type: GlobalSearchType = .all
    @State private var state: LoadState<[GlobalSearchResult]> = .idle
    @State private var recents: [GlobalSearchResult] = []
    @FocusState private var fieldFocused: Bool
    /// O teclado abre sozinho só na primeira vez: ao voltar de um resultado, a lista aparece sem ele.
    @State private var autoFocused = false
    @Environment(\.dismiss) private var dismiss
    /// Quem abre a pesquisa pode tratar o resultado escolhido (sem isso, o resultado é empilhado na folha da pesquisa).
    private let onOpen: ((AppRoute) -> Void)?

    init(onOpen: ((AppRoute) -> Void)? = nil) {
        self.onOpen = onOpen
    }

    private var recentsKey: String {
        GlobalSearchRules.recentsKey(userId: session.me?.user.id ?? "-", tenantId: session.me?.tenant?.id)
    }

    var body: some View {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        List {
            Group {
                Section {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(GlobalSearchType.allCases) { t in
                                Button(t.label) { type = t }
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                                    .controlSize(.small)
                                    .tint(type == t ? Color.brandPrimary : Color.secondary)
                                    .accessibilityAddTraits(type == t ? .isSelected : [])
                                    .accessibilityIdentifier("search.type.\(t.rawValue)")
                            }
                        }
                        .padding(.horizontal, OrvyaLayout.margin)
                    }
                    .scrollIndicators(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                }
                if !GlobalSearchRules.canSearch(trimmed) {
                    if trimmed.isEmpty, !recents.isEmpty {
                        Section {
                            ForEach(recents, id: \.key) { r in
                                resultLink(r)
                                    .swipeActions {
                                        Button(role: .destructive) { forget(r) } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                    }
                            }
                        } header: {
                            Text("Recentes")
                        } footer: {
                            Text("Deslize para excluir um item recente.")
                        }
                    } else {
                        Section {
                            EmptyStateView(title: "Digite ao menos 2 caracteres", message: "Ou o número da ficha do processo.", systemImage: "magnifyingglass")
                                .listRowBackground(Color.clear)
                        }
                    }
                } else {
                    switch state {
                    case .idle, .loading:
                        Section { HStack { Spacer(); ProgressView(); Spacer() } }
                    case let .failed(error):
                        Section { ErrorStateView(error: error) { await search() }.listRowBackground(Color.clear) }
                    case let .loaded(results):
                        Section {
                            if results.isEmpty {
                                // O estado vazio do Orvya no lugar do `ContentUnavailableView.search`, com os mesmos textos.
                                EmptyStateView(title: "Nenhum resultado para “\(trimmed)”", message: "Confira a ortografia ou tente outra pesquisa.", systemImage: "magnifyingglass")
                                    .listRowBackground(Color.clear)
                            }
                            ForEach(results, id: \.key) { r in resultLink(r) }
                        } header: {
                            if !results.isEmpty {
                                Text("\(results.count) \(results.count == 1 ? "resultado" : "resultados") para “\(trimmed)”").textCase(nil)
                            }
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .navigationTitle("Pesquisa")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            OrvyaSearchBar(text: $query, prompt: "Pesquisar", focused: $fieldFocused) { dismiss() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: "\(trimmed)|\(type.rawValue)") {
            guard GlobalSearchRules.canSearch(trimmed) else { state = .idle; return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            state = .loading
            await search()
        }
        .onAppear(perform: loadRecents)
        .task {
            // A pesquisa abre já com o teclado (depois da animação de entrada), só na primeira vez.
            guard !autoFocused else { return }
            autoFocused = true
            try? await Task.sleep(nanoseconds: 450_000_000)
            fieldFocused = true
        }
        .accessibilityIdentifier("account.lista")
    }

    @ViewBuilder
    private func resultLink(_ r: GlobalSearchResult) -> some View {
        let route = Self.route(for: r)
        let row = HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title).foregroundStyle(Color.orvyaInk).lineLimit(2)
                if let s = r.subtitle?.nilIfBlank { Text(s).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            StatusBadge(text: r.typeLabel, tone: Self.tone(r.searchType ?? .all))
        }
        .accessibilityElement(children: .combine)
        if let route, let onOpen {
            Button {
                remember(r)
                onOpen(route)
            } label: {
                row.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("search.result.\(r.key)")
        } else if let route {
            NavigationLink(value: route) { row }
                .simultaneousGesture(TapGesture().onEnded { remember(r) })
                .accessibilityIdentifier("search.result.\(r.key)")
        } else {
            row
        }
    }

    static func route(for r: GlobalSearchResult) -> AppRoute? {
        guard let comps = URLComponents(string: r.link) else { return nil }
        return AppRouter.route(fromPath: comps.path, query: comps.query)
    }

    static func tone(_ t: GlobalSearchType) -> StatusTone {
        switch t {
        case .task, .lawsuit, .case: .info
        case .deadline: .danger
        case .hearing: .warning
        case .event: .success
        case .consultation: .ai
        default: .neutral
        }
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = type
        state = await accountFetch(state) { try await GlobalSearchService(client: session.client).search(q, type: t) }
    }

    private func loadRecents() {
        guard let data = UserDefaults.standard.data(forKey: recentsKey),
              let list = try? JSONDecoder().decode([GlobalSearchResult].self, from: data) else { recents = []; return }
        recents = Array(list.prefix(5))
    }

    private func saveRecents() {
        if let data = try? JSONEncoder().encode(recents) { UserDefaults.standard.set(data, forKey: recentsKey) }
    }

    private func remember(_ r: GlobalSearchResult) {
        recents = GlobalSearchRules.remember(r, in: recents)
        saveRecents()
    }

    private func forget(_ r: GlobalSearchResult) {
        recents.removeAll { $0.key == r.key }
        saveRecents()
    }
}
