import OrvyaKit
import SwiftUI

/// Configurações › Segurança: sessões abertas de todos os usuários e "Encerrar as sessões de todos" (menos a sua).
struct CfgSecurityScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var sessions: LoadState<[OfficeSession]> = .idle
    @State private var confirm = false
    @State private var runner = ActionRunner()

    var body: some View {
        List {
            header
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.oBackground)
            rows
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.oBackground)
        .refreshable { await load() }
        .navigationTitle("Segurança")
        .navigationBarTitleDisplayMode(.inline)
        .task { if case .idle = sessions { await load() } }
        .confirmationDialog("Encerrar as sessões de todos?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Encerrar sessões", role: .destructive) { Task { await logoutAll() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os usuários precisarão entrar de novo em todos os aparelhos.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            AcctFootnote("Encerra as sessões de todos os usuários do escritório, menos a sua. Cada pessoa precisa entrar de novo.")
            OButton("Encerrar as sessões de todos", icon: .signOut, variant: .danger, size: .small, isLoading: runner.isRunning) { confirm = true }
                .disabled(session.me?.isReadOnly == true)
                .accessibilityIdentifier("settings.logoutAll")
            if let count = sessions.value?.count {
                Text("Sessões ativas (\(count))").oOverlineText().padding(.top, OSpace.sm)
            }
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.md)
    }

    @ViewBuilder
    private var rows: some View {
        switch sessions {
        case .idle, .loading:
            OSkeletonList(rows: 5).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await load() }.frame(minHeight: 300).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .loaded(list):
            if list.isEmpty {
                OEmptyState(icon: .desktop, title: "Nenhuma sessão ativa")
                    .frame(minHeight: 260).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            }
            ForEach(list) { s in
                CfgSessionRow(info: s)
                    .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                    .listRowBackground(Color.oBackground)
                    .listRowSeparatorTint(Color.oBorderSubtle)
            }
        }
    }

    private func load() async {
        do {
            sessions = .loaded(try await OfficeAdminService(client: session.client).officeSessions())
        } catch APIError.cancelled {
        } catch {
            if case .loaded = sessions, (error as? APIError)?.isNetwork == true { return }
            sessions = .failed(error)
        }
    }

    private func logoutAll() async {
        let svc = OfficeAdminService(client: session.client)
        var revoked = 0
        let ok = await runner.run { _ in revoked = try await svc.logoutAll() }
        if ok {
            toasts.success(revoked == 1 ? "1 sessão encerrada." : "\(revoked) sessões encerradas.")
        } else if let e = runner.error {
            toasts.error(e.userMessage)
        }
        await load()
    }
}

private struct CfgSessionRow: View {
    let info: OfficeSession

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            OAvatar(name: info.userName ?? info.email ?? "?", size: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(info.userName ?? info.email ?? "—").font(.oHeadline).foregroundStyle(Color.oText).lineLimit(1)
                    if info.current { OBadge("Sessão atual", tone: .success) }
                }
                Text(ProfileRules.describeUserAgent(info.userAgent)).font(.oSubheadline).foregroundStyle(Color.oText)
                Text("\(info.ip ?? "IP desconhecido") · último acesso \(BR.relative(info.lastSeenAt))")
                    .font(.oCaption).foregroundStyle(Color.oTextMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, OSpace.md)
        .accessibilityElement(children: .combine)
    }
}
