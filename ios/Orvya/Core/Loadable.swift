import Foundation
import Observation
import OrvyaKit
import SwiftUI

/// Estado de uma consulta.
enum LoadState<Value> {
    case idle
    case loading
    case loaded(Value)
    case failed(Error)

    var value: Value? {
        if case let .loaded(v) = self { return v }
        return nil
    }
}

/// Carrega um valor e mantém o último resultado durante a atualização (puxar para atualizar).
@MainActor
@Observable
final class Loader<Value> {
    private(set) var state: LoadState<Value> = .idle
    private let fetch: () async throws -> Value

    init(_ fetch: @escaping () async throws -> Value) {
        self.fetch = fetch
    }

    var value: Value? { state.value }

    func load() async {
        if case .loaded = state {} else { state = .loading }
        do {
            state = .loaded(try await fetch())
        } catch APIError.cancelled {
            // contexto trocado: a tela será recriada
        } catch is CancellationError {
        } catch {
            if case .loaded = state, (error as? APIError)?.isNetwork == true { return }
            state = .failed(error)
        }
    }

    func set(_ value: Value) { state = .loaded(value) }
}

/// Lista paginada por cursor (`{ items, nextCursor, total }`).
@MainActor
@Observable
final class PagedLoader<Item: Decodable & Sendable & Identifiable> {
    private(set) var items: [Item] = []
    private(set) var total: Int?
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var error: Error?
    private(set) var loadedOnce = false
    private var cursor: String?
    private(set) var hasMore = false
    /// Falha ao buscar a próxima página; a lista segue com `hasMore` e tenta de novo pelo "Tentar novamente".
    private(set) var loadMoreError: Error?
    private var generation = 0
    private let fetch: (_ cursor: String?) async throws -> Page<Item>

    init(_ fetch: @escaping (_ cursor: String?) async throws -> Page<Item>) {
        self.fetch = fetch
    }

    func reload() async {
        generation += 1
        let gen = generation
        isLoading = true
        defer { if gen == generation { isLoading = false } }
        do {
            let page = try await fetch(nil)
            guard gen == generation else { return }
            items = page.items
            total = page.total
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil
            loadMoreError = nil
            error = nil
            loadedOnce = true
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            guard gen == generation else { return }
            self.error = error
            loadedOnce = true
        }
    }

    /// Carrega a próxima página quando uma das últimas `prefetch` linhas aparece, para a rolagem seguir sem parar no
    /// fim da página. Depois de uma falha, só `loadMore()` (o "Tentar novamente") ou `reload()` buscam de novo.
    func loadMoreIfNeeded(current item: Item, prefetch: Int = 5) async {
        guard hasMore, !isLoadingMore, loadMoreError == nil,
              items.suffix(prefetch + 1).contains(where: { $0.id == item.id }) else { return }
        // Fora do `.task` da linha: a linha sair da tela (ou a List reciclar a célula) cancelaria a busca, e a lista
        // ficaria parada nesta página.
        await Task { await self.loadMore() }.value
    }

    func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        let gen = generation
        defer { isLoadingMore = false }
        do {
            let page = try await fetch(cursor)
            guard gen == generation else { return }
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil
            loadMoreError = nil
        } catch APIError.cancelled {
            // Cancelada (nova sessão, nova consulta): não é o fim da lista.
        } catch is CancellationError {
        } catch {
            // Falha passageira (rede, tempo esgotado): mantém `hasMore` para não travar a lista nesta página.
            guard gen == generation else { return }
            loadMoreError = error
        }
    }

    func remove(id: Item.ID) {
        items.removeAll { $0.id == id }
        if let t = total { total = max(0, t - 1) }
    }

    func replace(_ item: Item) {
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = item }
    }
}

/// Conteúdo padrão de uma lista paginada: carregando, erro, vazio e rolagem infinita.
struct PagedList<Item: Decodable & Sendable & Identifiable, Row: View>: View {
    let loader: PagedLoader<Item>
    var emptyTitle = "Nada por aqui"
    var emptyMessage: String?
    var emptyImage = "tray"
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        Group {
            if !loader.loadedOnce && loader.isLoading {
                LoadingStateView()
            } else if let error = loader.error, loader.items.isEmpty {
                ErrorStateView(error: error) { await loader.reload() }
            } else if loader.items.isEmpty && loader.loadedOnce {
                EmptyStateView(title: emptyTitle, message: emptyMessage, systemImage: emptyImage)
            } else {
                List {
                    Group {
                        ForEach(loader.items) { item in
                            row(item)
                                .task { await loader.loadMoreIfNeeded(current: item) }
                        }
                        if loader.isLoadingMore {
                            HStack { Spacer(); ProgressView(); Spacer() }
                                .listRowSeparator(.hidden)
                        } else if loader.hasMore, loader.loadMoreError != nil {
                            LoadMoreRetryRow { await loader.loadMore() }
                        }
                    }
                    .orvyaRowDividers()
                }
                .orvyaCanvas()
                .listStyle(.plain)
            }
        }
        .refreshable { await loader.reload() }
    }
}

/// Rodapé da lista paginada quando a próxima página falhou: aviso e "Tentar novamente".
struct LoadMoreRetryRow: View {
    let retry: () async -> Void

    var body: some View {
        VStack(spacing: 6) {
            Text("Não foi possível carregar mais itens.")
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
            Button("Tentar novamente") { Task { await retry() } }
                .font(.orvya(.footnote))
                .buttonStyle(.borderless)
                .accessibilityIdentifier("lista.carregarMais")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
    }
}

/// Executa uma ação com indicador e retorno visual; guarda a chave de idempotência até o sucesso.
@MainActor
@Observable
final class ActionRunner {
    private(set) var isRunning = false
    var error: APIError?
    private(set) var idempotencyKey = UUID().uuidString

    @discardableResult
    func run(_ action: (_ idempotencyKey: String) async throws -> Void) async -> Bool {
        guard !isRunning else { return false }
        isRunning = true
        error = nil
        defer { isRunning = false }
        do {
            try await action(idempotencyKey)
            idempotencyKey = UUID().uuidString
            return true
        } catch let e as APIError {
            error = e
            return false
        } catch {
            self.error = .network(message: String(describing: error))
            return false
        }
    }

    func message(for field: String) -> String? { error?.fieldMessages[field] }
}

/// Liga um diálogo ou folha a um opcional: aberto enquanto há valor; fechar limpa o valor. Mais leve para o compilador
/// do que o `Binding(get:set:)` escrito em cada tela.
func isPresent<T>(_ value: Binding<T?>) -> Binding<Bool> {
    Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
}
