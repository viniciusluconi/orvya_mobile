import OrvyaKit
import SwiftUI

/// Seções do portal do cliente (menu do `PortalShell` do web).
enum PtlSection: String, CaseIterable, Hashable {
    case matters, documents, payments, news, profile

    var title: String {
        switch self {
        case .matters: "Meus processos"
        case .documents: "Documentos"
        case .payments: "Pagamentos"
        case .news: "Novidades"
        case .profile: "Meu perfil"
        }
    }

    var icon: OIcon {
        switch self {
        case .matters: .folder
        case .documents: .fileAlt
        case .payments: .receipt
        case .news: .bullhorn
        case .profile: .circleUser
        }
    }
}

/// Rotas empilhadas dentro do portal.
enum PtlRoute: Hashable {
    case matter(id: String, title: String)
    case deleteAccount
}

/// App inteiro da sessão do portal do cliente (`sessionKind == PORTAL`): a própria pilha de navegação, o menu das
/// seções no canto esquerdo (processos, documentos, pagamentos, novidades e perfil) e sair.
struct PortalRootScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var section: PtlSection = .matters
    @State private var path = NavigationPath()
    @State private var header: Loader<PortalMe>?
    @State private var confirmLogout = false

    init() {}

    var body: some View {
        Group {
            if let blocked = blockedMessage {
                PtlBlockedView(message: blocked)
            } else {
                NavigationStack(path: $path) {
                    PtlSectionView(section: section, office: header?.value?.office?.name, header: header?.value)
                        .id(section)
                        .navigationTitle(section.title)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { toolbar }
                        .navigationDestination(for: PtlRoute.self) { route in
                            switch route {
                            case let .matter(id, title): PtlMatterDetailScreen(id: id, title: title)
                            case .deleteAccount: AccountDeletionScreen()
                            }
                        }
                }
                .tint(Color.oPrimary)
            }
        }
        .task {
            if header == nil {
                let service = PortalService(client: session.client)
                header = Loader { try await service.me() }
            }
            await header?.load()
        }
        .confirmationDialog("Sair do Portal do Cliente?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { Task { await session.logout() } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var blockedMessage: String? {
        if session.me?.feature("customerPortal") == false { return "O plano atual do escritório não inclui o portal do cliente." }
        if case let .some(.failed(error)) = header?.state, let api = error as? APIError,
           api.code == "FEATURE_DISABLED" || api.code == "TENANT_BLOCKED" {
            return api.userMessage
        }
        return nil
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Section(header?.value?.office?.name ?? "Portal do Cliente") {
                    ForEach(PtlSection.allCases, id: \.self) { s in
                        Button {
                            path = NavigationPath()
                            section = s
                        } label: {
                            if s == section {
                                Label(s.title, systemImage: "checkmark")
                            } else {
                                Label(s.title, icon: s.icon)
                            }
                        }
                    }
                }
                Section {
                    Button(role: .destructive) { confirmLogout = true } label: { Label("Sair", icon: .signOut) }
                }
            } label: {
                IconView(.bars, size: 22).foregroundStyle(Color.oText).frame(width: 36, height: 36).contentShape(Rectangle())
            }
            .accessibilityLabel("Menu do portal")
            .accessibilityIdentifier("portal.menu")
        }
    }
}

/// Conteúdo de cada seção.
private struct PtlSectionView: View {
    let section: PtlSection
    let office: String?
    let header: PortalMe?

    var body: some View {
        switch section {
        case .matters: PtlMattersScreen(office: office)
        case .documents: PtlDocumentsScreen()
        case .payments: PtlPaymentsScreen()
        case .news: PtlNewsScreen()
        case .profile: PtlProfileScreen(header: header)
        }
    }
}

/// Portal bloqueado (função fora do plano, escritório suspenso): só sair.
private struct PtlBlockedView: View {
    let message: String
    @Environment(SessionStore.self) private var session

    var body: some View {
        NavigationStack {
            VStack(spacing: OSpace.lg) {
                OEmptyState(icon: .lock, title: "Portal indisponível", message: message)
                OButton("Sair", icon: .signOut, variant: .secondary) { Task { await session.logout() } }
                    .accessibilityIdentifier("portal.sair")
                Spacer()
            }
            .padding(OSpace.page)
            .oScreenBackground()
            .navigationTitle("Portal do Cliente")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
