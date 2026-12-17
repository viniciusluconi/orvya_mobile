import OrvyaKit
import SwiftUI
import UIKit

// Telas auxiliares do grupo: lixeira, comentários recentes, histórico da atividade e assinatura do calendário (iCal).

// MARK: - Lixeira

/// Atividades excluídas nos últimos 30 dias, com Restaurar (uma ou várias).
struct ActsTrashScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var items: [Activity] = []
    @State private var error: Error?
    @State private var loaded = false
    @State private var selecting = false
    @State private var selection: Set<String> = []
    @State private var busy = false

    private var tz: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        let readOnly = ActsPerms.readOnly(session)
        Group {
            if let error, items.isEmpty {
                OErrorState(error: error) { await load() }
            } else if !loaded {
                ActsSkeletonCard()
            } else if items.isEmpty {
                OEmptyState(icon: .trashAlt, title: "Lixeira vazia", message: "As atividades excluídas ficam aqui por 30 dias.")
            } else {
                list(readOnly: readOnly)
            }
        }
        .oScreenBackground()
        .navigationTitle("Lixeira")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !readOnly && !items.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selecting ? "OK" : "Selecionar") {
                        selecting.toggle()
                        selection = []
                    }
                    .disabled(busy)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selecting { selectionBar }
        }
        .refreshable { await load() }
        .task { await load() }
        .accessibilityIdentifier("activities.trash")
    }

    private func list(readOnly: Bool) -> some View {
        List {
            Section {
                ForEach(items) { a in
                    row(a, readOnly: readOnly)
                        .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
                        .listRowBackground(Color.oSurface)
                        .listRowSeparatorTint(Color.oBorderSubtle)
                }
            } footer: {
                Text("As atividades ficam aqui por 30 dias e depois são removidas definitivamente.")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
                    .padding(.top, OSpace.xs)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .disabled(busy)
    }

    @ViewBuilder
    private func row(_ a: Activity, readOnly: Bool) -> some View {
        let content = HStack(alignment: .top, spacing: OSpace.md) {
            if selecting {
                IconView(selection.contains(a.id) ? OIcon.checkSquare : OIcon.square, size: 16)
                    .foregroundStyle(selection.contains(a.id) ? Color.oPrimary : Color.oTextMuted)
                    .padding(.top, 2)
            } else {
                IconTile(icon: ActsStyle.icon(a.type), tone: .neutral, size: 24)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(a.title).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                Text("\(a.type.label) · Exclusão definitiva em \(BR.date(a.purgeAt, timeZone: tz))")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        if selecting {
            Button {
                if selection.contains(a.id) { selection.remove(a.id) } else { selection.insert(a.id) }
            } label: { content }
            .buttonStyle(.plain)
        } else {
            content
                .swipeActions {
                    if !readOnly {
                        Button { Task { await restore([a]) } } label: { Label("Restaurar", icon: .undo) }
                            .tint(Color.oPrimary)
                    }
                }
                .contextMenu {
                    if !readOnly {
                        Button { Task { await restore([a]) } } label: { Label("Restaurar", icon: .undo) }
                    }
                }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: OSpace.md) {
            OButton(selection.count == items.count ? "Limpar seleção" : "Selecionar todas", variant: .ghost, size: .small) {
                selection = selection.count == items.count ? [] : Set(items.map(\.id))
            }
            .disabled(busy)
            Spacer()
            OButton(selection.isEmpty ? "Restaurar" : "Restaurar (\(selection.count))", icon: .undo, size: .small, isLoading: busy) {
                Task { await restore(items.filter { selection.contains($0.id) }) }
            }
            .disabled(selection.isEmpty)
            .accessibilityIdentifier("activities.trash.restore")
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.sm)
        .background(Color.oSurface.ignoresSafeArea())
        .overlay(alignment: .top) { ODivider() }
    }

    private func load() async {
        do {
            items = try await ActivitiesService(client: session.client).trash().items
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
        loaded = true
    }

    private func restore(_ rows: [Activity]) async {
        busy = true
        defer { busy = false }
        var ok = 0
        var firstError: Error?
        let svc = ActivitiesService(client: session.client)
        for a in rows {
            do {
                _ = try await svc.restore(id: a.id)
                ok += 1
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError, ok == 0 {
            toasts.error(firstError)
        } else if firstError != nil {
            toasts.error("\(ok) de \(rows.count) atividades restauradas.")
        } else {
            toasts.success(ok == 1 ? "A atividade foi restaurada." : "\(ok) atividades restauradas.")
        }
        selection = []
        selecting = false
        ChangeFeed.shared.bump(.activities)
        await load()
    }
}

// MARK: - Comentários recentes

/// Comentários e menções recentes nas atividades em que a pessoa está envolvida (painel de comentários do web).
struct ActsRecentCommentsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var rows: [ActivityRecentComment] = []
    @State private var error: Error?
    @State private var loaded = false

    var body: some View {
        Group {
            if let error, rows.isEmpty {
                OErrorState(error: error) { await load() }
            } else if !loaded {
                ActsSkeletonCard()
            } else if rows.isEmpty {
                OEmptyState(icon: .comments, title: "Nenhum comentário recente",
                            message: "Comentários e menções nas suas atividades aparecem aqui.")
            } else {
                List(rows) { c in
                    NavigationLink(value: AppRoute.activity(id: c.activity.id)) {
                        ActsRecentCommentRow(comment: c)
                    }
                    .listRowBackground(Color.oSurface)
                    .listRowSeparatorTint(Color.oBorderSubtle)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(Color.oCanvas)
            }
        }
        .oScreenBackground()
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

private struct ActsRecentCommentRow: View {
    let comment: ActivityRecentComment

    var body: some View {
        let c = comment
        HStack(alignment: .top, spacing: OSpace.md) {
            OAvatar(name: c.authorName ?? "Usuário", size: 34)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(c.authorName ?? "Usuário").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                    Text(BR.relative(c.createdAt)).font(.oCaption).foregroundStyle(Color.oTextMuted)
                    Spacer(minLength: 0)
                    if c.mentioned { OBadge("Mencionou você", tone: .primary) }
                }
                HStack(spacing: 6) {
                    ODot(color: ActsStyle.color(c.activity.type), size: 7)
                    Text(c.activity.title).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
                }
                Text(c.text.count > 200 ? String(c.text.prefix(200)) + "…" : c.text)
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oText)
                    .lineLimit(4)
            }
        }
        .padding(.vertical, OSpace.sm)
    }
}

// MARK: - Histórico

/// Registros automáticos da atividade (criação, alterações, conclusão).
struct ActsHistoryScreen: View {
    let activityId: String

    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<[ActivityComment]>?

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { rows in
                    if rows.isEmpty {
                        OEmptyState(icon: .history, title: "Sem histórico", message: "As alterações da atividade aparecem aqui.")
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { index, c in
                                    ActsHistoryRow(entry: c, isLast: index == rows.count - 1)
                                }
                            }
                            .oCard()
                            .padding(OSpace.page)
                            .oReadableWidth()
                        }
                        .refreshable { await loader.load() }
                    }
                }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .navigationTitle("Histórico")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let svc = ActivitiesService(client: session.client)
                let id = activityId
                loader = Loader { try await svc.history(activityId: id) }
            }
        }
    }
}

private struct ActsHistoryRow: View {
    let entry: ActivityComment
    let isLast: Bool
    @Environment(SessionStore.self) private var session

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            VStack(spacing: 0) {
                Circle().fill(Color.oTextMuted).frame(width: 8, height: 8).padding(.top, 5)
                if !isLast { Rectangle().fill(Color.oBorderSubtle).frame(width: 1).frame(maxHeight: .infinity) }
            }
            .frame(width: 12)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.text).font(.oCallout).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                Text([entry.authorName, BR.dateTime(entry.createdAt, timeZone: session.me?.timeZone ?? .current)]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
            }
            .padding(.bottom, OSpace.lg)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Assinar o calendário (iCal)

/// Link do feed iCal pessoal, para assinar no Calendário do iPhone, no Google ou no Outlook.
struct ActsIcalSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var feed: ActivityIcalFeed?
    @State private var error: Error?
    @State private var rotating = false
    @State private var confirmRotate = false

    var body: some View {
        NavigationStack {
            Group {
                if let error, feed == nil {
                    OErrorState(error: error) { await load() }
                } else if let feed {
                    content(feed)
                } else {
                    OLoadingView()
                }
            }
            .oScreenBackground()
            .navigationTitle("Assinar no calendário")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { OCloseButton { dismiss() } }
            }
            .confirmationDialog("Gerar novo link", isPresented: $confirmRotate, titleVisibility: .visible) {
                Button("Gerar novo link", role: .destructive) { Task { await rotate() } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("O link atual deixará de funcionar e será necessário assinar novamente nos seus calendários.")
            }
            .task { await load() }
        }
    }

    private func content(_ feed: ActivityIcalFeed) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                Text("Eventos, audiências e prazos em que você é responsável ou envolvido. Somente leitura; os calendários atualizam periodicamente.")
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oTextMuted)
                OSectionCard("Link da sua agenda", icon: .link) {
                    Text(feed.url).font(.oFootnote).foregroundStyle(Color.oText).textSelection(.enabled).lineLimit(3)
                    HStack(spacing: OSpace.sm) {
                        OButton("Copiar link", icon: .copy, variant: .secondary, size: .small) {
                            UIPasteboard.general.string = feed.url
                            toasts.success("Link copiado.")
                        }
                        if let outlook = outlookURL(feed.url) {
                            OButton("Outlook", icon: .externalLink, variant: .outline, size: .small) { openURL(outlook) }
                        }
                    }
                }
                OButton("Assinar no Calendário do iPhone", icon: .calendarPlus, fullWidth: true) {
                    if let url = URL(string: feed.webcalUrl) { openURL(url) }
                }
                .disabled(URL(string: feed.webcalUrl) == nil)
                .accessibilityIdentifier("activities.ical.subscribe")
                OSectionCard("Google Agenda", icon: .calendar) {
                    Text("1. Copie o link acima.\n2. No computador, abra calendar.google.com.\n3. Ao lado de Outras agendas, toque em + e escolha Do URL.\n4. Cole o link e escolha Adicionar agenda.")
                        .font(.oFootnote)
                        .foregroundStyle(Color.oText)
                }
                VStack(alignment: .leading, spacing: OSpace.xs) {
                    OButton("Gerar novo link", icon: .syncAlt, variant: .dangerGhost, size: .small, isLoading: rotating) {
                        confirmRotate = true
                    }
                    Text("O link atual deixará de funcionar.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
    }

    private func outlookURL(_ url: String) -> URL? {
        var c = URLComponents(string: "https://outlook.live.com/calendar/0/addfromweb")
        c?.queryItems = [URLQueryItem(name: "url", value: url), URLQueryItem(name: "name", value: "Orvya")]
        return c?.url
    }

    private func load() async {
        do {
            feed = try await ActivitiesService(client: session.client).icalFeed()
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }

    private func rotate() async {
        rotating = true
        defer { rotating = false }
        do {
            feed = try await ActivitiesService(client: session.client).rotateIcalFeed()
            toasts.success("Novo link gerado. Atualize a assinatura nos seus calendários.")
        } catch {
            toasts.error(error)
        }
    }
}
