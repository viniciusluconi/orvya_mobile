import OrvyaKit
import SwiftUI

/// Comentários e menções recentes nas atividades em que a pessoa está envolvida (painel do cabeçalho do web).
struct RecentCommentsView: View {
    @Environment(SessionStore.self) private var session
    @State private var rows: [ActivityRecentComment] = []
    @State private var error: Error?
    @State private var loaded = false

    var body: some View {
        Group {
            if let error, rows.isEmpty {
                ErrorStateView(error: error) { await load() }
            } else if !loaded {
                LoadingStateView()
            } else if rows.isEmpty {
                EmptyStateView(title: "Nenhum comentário recente", systemImage: "text.bubble")
            } else {
                List(rows) { c in
                    Group {
                        NavigationLink(value: AppRoute.activity(id: c.activity.id)) {
                            HStack(alignment: .top, spacing: 10) {
                                AvatarView(name: c.authorName ?? "Usuário", size: 32)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(c.authorName ?? "Usuário").font(.orvya(.subheadline, weight: .semibold))
                                        Text(BR.relative(c.createdAt)).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                                        if c.mentioned { StatusBadge(text: "Mencionou você", tone: .info) }
                                    }
                                    Text(c.activity.title).font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(1)
                                    Text(c.text.count > 160 ? String(c.text.prefix(160)) + "…" : c.text).font(.orvya(.subheadline)).lineLimit(4)
                                }
                            }
                        }
                    }
                    .orvyaRowDividers()
                }
                .orvyaCanvas()
                .listStyle(.plain)
            }
        }
        .navigationTitle("Comentários")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task {
            // Atualiza a cada 60 s enquanto a tela está aberta, como o painel do web.
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func load() async {
        do {
            rows = try await ActivitiesService(client: session.client).recentComments()
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
        loaded = true
    }
}
