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
                        Rectangle().fill(Color.oBorderSubtle).frame(width: 1).ignoresSafeArea()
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
                .clipShape(RoundedRectangle(cornerRadius: offset > 0 ? 24 : 0, style: .continuous))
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
                    IconView(.bars, size: 22).foregroundStyle(Color.oText).frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .accessibilityLabel("Abrir menu")
                .accessibilityIdentifier("shell.menu")
                .overlay(alignment: .topTrailing) {
                    if Badges.shared.alertsUnread > 0 {
                        Circle().fill(Color.oDanger).frame(width: 8, height: 8).offset(x: -2, y: 4).accessibilityHidden(true)
                    }
                }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { router.present(.alerts) } label: {
                IconView(.bell, size: 21)
                    .foregroundStyle(Color.oText)
                    .frame(width: 36, height: 36)
                    .overlay(alignment: .topTrailing) {
                        OCounter(value: Badges.shared.alertsUnread, tone: .danger, solid: true)
                            .scaleEffect(0.8)
                            .offset(x: 6, y: -4)
                    }
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Badges.shared.alertsUnread > 0 ? "Notificações, \(Badges.shared.alertsUnread) não lidas" : "Notificações")
            .accessibilityIdentifier("shell.alerts")
            if session.me?.isReadOnly != true {
                QuickAddMenu()
            }
        }
    }
}

/// O "Adicionar" do cabeçalho do web: processo, atendimento, atividades e contato.
struct QuickAddMenu: View {
    @Environment(AppRouter.self) private var router
    @Environment(SessionStore.self) private var session

    var body: some View {
        Menu {
            Section {
                Button { router.present(.quickAdd(.matter)) } label: { Label(QuickAddKind.matter.title, icon: .folder) }
                if session.me?.feature("lawsuitSearch") == true {
                    Button { router.present(.quickAdd(.lawsuitSearch)) } label: { Label(QuickAddKind.lawsuitSearch.title, icon: .globe) }
                }
                Button { router.present(.quickAdd(.consultation)) } label: { Label(QuickAddKind.consultation.title, icon: .userSound) }
            }
            Section {
                ForEach([QuickAddKind.task, .event, .deadline, .hearing], id: \.self) { kind in
                    if let type = kind.activityType, session.member?.canCreateActivity(type) != false {
                        Button { router.present(.quickAdd(kind)) } label: { Label(kind.title, icon: kind.icon) }
                    }
                }
            }
            Section {
                Button { router.present(.quickAdd(.contact)) } label: { Label(QuickAddKind.contact.title, icon: .userPlus) }
            }
        } label: {
            IconView(.plus, size: 18)
                .foregroundStyle(Color.oOnPrimary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.oPrimary))
                .contentShape(Circle())
        }
        .accessibilityLabel("Adicionar")
        .accessibilityIdentifier("shell.add")
    }
}

/// Folhas globais.
struct AppSheetView: View {
    let sheet: AppSheet

    var body: some View {
        switch sheet {
        case let .quickAdd(kind): QuickAddSheet(kind: kind)
        case .search: SheetNavigation { GlobalSearchScreen() }
        case .alerts: SheetNavigation { AlertsScreen() }
        }
    }
}

/// Pilha de uma folha global, com o "Fechar" à esquerda e as rotas de registro (que fecham a folha e empilham na seção).
private struct SheetNavigation<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fechar") { dismiss() }.accessibilityIdentifier("sheet.close")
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
