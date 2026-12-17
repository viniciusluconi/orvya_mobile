import OrvyaKit
import SwiftUI

/// Casca do escritório: menu lateral que desliza da esquerda (como no app do Claude) sobre o conteúdo da seção
/// atual. No iPhone o menu abre pelo botão do topo ou arrastando da borda esquerda; no iPad (largura regular) fica
/// fixo ao lado, como o menu do web no desktop.
struct AppShell: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var dragOffset: CGFloat = 0
    @State private var badges = Badges.shared
    @State private var showOnboarding = false

    var body: some View {
        GeometryReader { geo in
            let width = min(OSize.drawerMaxWidth, geo.size.width * 0.84)
            Group {
                if sizeClass == .regular {
                    HStack(spacing: 0) {
                        SideMenu(isPersistent: true)
                            .frame(width: OSize.sidebarWidth)
                        SectionStack(showsMenuButton: false)
                    }
                } else {
                    drawer(width: width)
                }
            }
        }
        .sheet(item: sheetBinding) { sheet in
            AppSheetView(sheet: sheet)
        }
        .fullScreenCover(isPresented: assistantBinding) {
            AssistantFullScreen()
        }
        .task(id: session.contextVersion) {
            if let me = session.me { await badges.start(client: session.client, me: me) }
        }
        .onDisappear { badges.stop() }
        .onAppear { if OnboardingOabGate.shouldAutoOpen(session) { showOnboarding = true } }
        .sheet(isPresented: $showOnboarding) { OnboardingOabSheet() }
    }

    private var sheetBinding: Binding<AppSheet?> {
        Binding(get: { router.sheet }, set: { router.sheet = $0 })
    }

    private var assistantBinding: Binding<Bool> {
        Binding(get: { router.isAssistantOpen }, set: { router.isAssistantOpen = $0 })
    }

    @ViewBuilder
    private func drawer(width: CGFloat) -> some View {
        let open = router.isMenuOpen
        let offset = max(0, min(width, (open ? width : 0) + dragOffset))
        ZStack(alignment: .leading) {
            SideMenu(isPersistent: false)
                .frame(width: width)
                .offset(x: offset - width)
                .accessibilityHidden(!open)
            SectionStack(showsMenuButton: true)
                .overlay {
                    Color.oOverlay
                        .opacity(width > 0 ? Double(offset / width) : 0)
                        .ignoresSafeArea()
                        .allowsHitTesting(open)
                        .onTapGesture { setMenu(false) }
                        .accessibilityLabel("Fechar menu")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHidden(!open)
                }
                .clipShape(RoundedRectangle(cornerRadius: offset > 0 ? 28 : 0, style: .continuous))
                .shadow(color: .black.opacity(offset > 0 ? 0.12 : 0), radius: 16)
                .offset(x: offset)
                .accessibilityHidden(open)
        }
        .simultaneousGesture(dragGesture(width: width))
        .animation(.spring(duration: 0.32, bounce: 0.08), value: router.isMenuOpen)
    }

    /// Arrasto horizontal: abre a partir da borda esquerda (só na raiz da seção, sem conflitar com o voltar do iOS) e
    /// fecha arrastando para a esquerda com o menu aberto.
    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .global)
            .onChanged { value in
                let dx = value.translation.width
                guard abs(dx) > abs(value.translation.height) * 1.3 else { return }
                if router.isMenuOpen {
                    dragOffset = min(0, dx)
                } else if router.path.isEmpty, value.startLocation.x < 36, router.sheet == nil {
                    dragOffset = max(0, dx)
                }
            }
            .onEnded { value in
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if router.isMenuOpen {
                    if dx < -width * 0.3 || predicted < -width * 0.5 { setMenu(false) }
                } else if dragOffset > 0 {
                    if dx > width * 0.35 || predicted > width * 0.6 { setMenu(true) }
                }
                withAnimation(.spring(duration: 0.3)) { dragOffset = 0 }
            }
    }

    private func setMenu(_ open: Bool) {
        withAnimation(.spring(duration: 0.32, bounce: 0.08)) { router.isMenuOpen = open }
    }
}

/// A pilha da seção atual, com a barra do topo (menu, sino e "Adicionar") na raiz e as rotas de registro.
struct SectionStack: View {
    let showsMenuButton: Bool
    @Environment(AppRouter.self) private var router
    @Environment(SessionStore.self) private var session

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            SectionRoot(section: router.section)
                .navigationTitle(router.section.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { shellToolbar }
                .safeAreaInset(edge: .bottom, spacing: 0) { AssistantCapsule() }
                .navigationDestination(for: AppRoute.self) { route in
                    RouteDestination(route: route)
                }
        }
        .id(router.section)
    }

    /// Itens da barra do topo nas raízes: o botão do menu à esquerda; o sino (com o contador vermelho) e o
    /// "Adicionar" à direita, como o cabeçalho do web.
    @ToolbarContentBuilder
    private var shellToolbar: some ToolbarContent {
        if showsMenuButton {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    withAnimation(.spring(duration: 0.32, bounce: 0.08)) { router.isMenuOpen = true }
                } label: {
                    IconView(.bars, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Abrir menu")
                .accessibilityIdentifier("shell.menu")
                .overlay(alignment: .topTrailing) {
                    if Badges.shared.alertsUnread > 0 {
                        Circle().fill(Color.oDanger).frame(width: 8, height: 8).offset(x: 2, y: 0).accessibilityHidden(true)
                    }
                }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { router.present(.search) } label: {
                IconView(.search, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .accessibilityLabel("Pesquisar no escritório")
            .accessibilityIdentifier("shell.search")
            Button { router.present(.alerts) } label: {
                IconView(.bell, size: 20)
                    .foregroundStyle(Color.oText)
                    .frame(width: 32, height: 32)
                    .overlay(alignment: .topTrailing) {
                        OCounter(value: Badges.shared.alertsUnread, tone: .danger, solid: true)
                            .offset(x: 4, y: -2)
                    }
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Badges.shared.alertsUnread > 0 ? "Notificações, \(Badges.shared.alertsUnread) não lidas" : "Notificações")
            .accessibilityIdentifier("shell.alerts")
            if session.me?.isReadOnly != true {
                Button { router.present(.quickAdd(nil)) } label: {
                    IconView(.plus, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Adicionar")
                .accessibilityIdentifier("shell.add")
            }
        }
    }
}

/// O "Adicionar" do topo, numa folha (como o "Criar" do app de referência): os registros principais em círculos no
/// alto e as atividades em lista, com as mesmas opções do "Adicionar" do web. Tocar troca a folha pelo formulário.
struct QuickAddPicker: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var selected: QuickAddKind?

    var body: some View {
        if let selected {
            QuickAddSheet(kind: selected)
        } else {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: OSpace.xl) {
                        HStack(alignment: .top, spacing: OSpace.sm) {
                            ForEach(mainKinds, id: \.self) { kind in tile(kind) }
                        }
                        .frame(maxWidth: .infinity)
                        if !activityKinds.isEmpty {
                            VStack(alignment: .leading, spacing: OSpace.sm) {
                                Text("Atividades").font(.oFootnote).foregroundStyle(Color.oTextMuted).padding(.leading, 4)
                                ORowGroup {
                                    ForEach(Array(activityKinds.enumerated()), id: \.offset) { index, kind in
                                        if index > 0 { ODivider() }
                                        ONavRow(kind.title, icon: kind.icon, showsChevron: false) { selected = kind }
                                            .accessibilityIdentifier("quickAdd.\(kind.rawValue)")
                                    }
                                }
                            }
                        }
                    }
                    .padding(OSpace.page)
                }
                .oScreenBackground()
                .navigationTitle("Adicionar")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        OCloseButton { dismiss() }.accessibilityIdentifier("sheet.close")
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var mainKinds: [QuickAddKind] {
        var out: [QuickAddKind] = [.matter, .consultation, .contact]
        if session.me?.feature("lawsuitSearch") == true { out.insert(.lawsuitSearch, at: 1) }
        return out
    }

    private var activityKinds: [QuickAddKind] {
        [QuickAddKind.task, .event, .deadline, .hearing].filter { kind in
            guard let type = kind.activityType else { return false }
            return session.member?.canCreateActivity(type) != false
        }
    }

    private func tile(_ kind: QuickAddKind) -> some View {
        Button { selected = kind } label: {
            VStack(spacing: 6) {
                IconView(kind.icon, size: 20)
                    .foregroundStyle(Color.oText)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color.oSurface))
                    .overlay(Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1))
                Text(kind.shortTitle)
                    .font(.oCaption)
                    .foregroundStyle(Color.oText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.title)
        .accessibilityIdentifier("quickAdd.\(kind.rawValue)")
    }
}

/// Folhas globais.
struct AppSheetView: View {
    let sheet: AppSheet

    var body: some View {
        switch sheet {
        case let .quickAdd(kind):
            if let kind { QuickAddSheet(kind: kind) } else { QuickAddPicker() }
        case .search: SheetNavigation { GlobalSearchScreen() }
        case .alerts: SheetNavigation { AlertsScreen() }
        }
    }
}

/// Pilha de uma folha global, com o "x" à esquerda e as rotas de registro (que fecham a folha e empilham na seção).
private struct SheetNavigation<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        OCloseButton { dismiss() }.accessibilityIdentifier("sheet.close")
                    }
                }
                .navigationDestination(for: AppRoute.self) { route in
                    RouteDestination(route: route)
                }
        }
    }
}

/// Formulário de cada item do "Adicionar".
struct QuickAddSheet: View {
    let kind: QuickAddKind

    var body: some View {
        switch kind {
        case .matter: MatterFormScreen(matterId: nil)
        case .lawsuitSearch: LawsuitSearchFormScreen()
        case .consultation: ConsultationFormScreen(consultationId: nil, contactId: nil, matterId: nil)
        case .contact: ContactFormScreen(contactId: nil)
        case .task, .event, .deadline, .hearing:
            ActivityFormScreen(activityId: nil, type: kind.activityType ?? .task, context: nil)
        }
    }
}

/// Tela raiz de cada seção do menu.
struct SectionRoot: View {
    let section: AppSection

    var body: some View {
        switch section {
        case .workspace: WorkspaceScreen()
        case .assistant: AssistantScreen()
        case .signatures: SignaturesScreen()
        case .agenda: AgendaScreen()
        case .activities: ActivitiesScreen()
        case .contacts: ContactsScreen()
        case .consultations: ConsultationsScreen()
        case .matters: MattersScreen()
        case .financial: FinancialScreen()
        case .charges: ChargesScreen()
        case .calculations: CalculationsScreen()
        case .documents: DocumentsScreen()
        case .publications: PublicationsScreen()
        case .lawsuitSearch: LawsuitSearchScreen()
        case .reports: ReportsScreen()
        case .settings: SettingsScreen()
        case .profile: ProfileScreen()
        case .plan: PlanUsageScreen()
        case .support: SupportScreen()
        }
    }
}

/// Tela de cada rota empilhada.
struct RouteDestination: View {
    let route: AppRoute

    var body: some View {
        switch route {
        case let .matter(id, tab, movementId): MatterDetailScreen(id: id, initialTab: tab, movementId: movementId)
        case let .activity(id): ActivityDetailScreen(id: id)
        case let .contact(id): ContactDetailScreen(id: id)
        case let .consultation(id): ConsultationDetailScreen(id: id)
        case let .publication(id): PublicationDetailScreen(id: id)
        case let .document(id): DocumentDetailScreen(id: id)
        case let .charge(id): ChargeDetailScreen(id: id)
        case let .calculation(id): CalculationDetailScreen(id: id)
        case let .financialEntry(id): FinancialEntryDetailScreen(id: id)
        case let .envelope(id): EnvelopeDetailScreen(id: id)
        case let .lawsuitSearch(id): LawsuitSearchDetailScreen(id: id)
        case let .assistantChat(id, draft): AssistantChatScreen(chatId: id, draft: draft)
        case let .section(section): SectionRoot(section: section).navigationTitle(section.title)
        case .alerts: AlertsScreen()
        }
    }
}
