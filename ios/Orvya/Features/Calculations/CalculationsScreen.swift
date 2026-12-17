import OrvyaKit
import SwiftUI

// Cálculos (web: modules/calculations, rota /app/calculos): as calculadoras em cartões, como a página inicial do web,
// e logo abaixo os cálculos salvos ("Meus cálculos" com os previdenciários liberados; sem eles, os de atualização
// judicial), com busca, filtro e ações por linha.

/// Telas internas da seção Cálculos (empilhadas pela tela raiz).
enum CalcsRoute: Hashable {
    case rgpsBenefits(id: String?)
    case rgpsArrears(id: String?, valueOfCause: Bool)
    case utilities
}

/// Raiz da seção "Cálculos".
struct CalculationsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: CalcsHomeModel?

    var body: some View {
        Group {
            if session.me?.feature("calculations") == false {
                CalcsPlanUnavailable(message: "Seu plano não inclui Cálculos.")
            } else if let model {
                CalcsHomeContent(model: model)
            } else {
                OLoadingView()
            }
        }
        .task {
            if model == nil {
                model = CalcsHomeModel(client: session.client, rgpsEnabled: session.me?.flag("rgpsCalculations") == true)
            }
        }
        .navigationDestination(for: CalcsRoute.self) { route in
            CalcsRouteView(route: route)
        }
    }
}

/// Destino de cada rota interna.
struct CalcsRouteView: View {
    let route: CalcsRoute

    var body: some View {
        switch route {
        case let .rgpsBenefits(id): CalcsRgpsBenefitsScreen(id: id)
        case let .rgpsArrears(id, valueOfCause): CalcsRgpsArrearsScreen(id: id, valueOfCause: valueOfCause)
        case .utilities: CalcsRgpsUtilitiesScreen()
        }
    }
}

// MARK: - Modelo

/// Linha da lista de cálculos salvos: une "Meus cálculos" (`/saved-calculations`) e a lista de atualização judicial
/// (`/calculations`) num só formato.
struct CalcsEntry: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let rawId: String
    /// `DEBT`, `BENEFICIOS`, `ATRASADOS` ou `VALOR_CAUSA`.
    let type: String
    let title: String
    let typeName: String
    let status: String
    let summaryLabel: String?
    let summaryValue: String?
    let links: String
    let updatedAt: Date?
    let updateDate: LocalDate?
    let canManage: Bool

    var isDebt: Bool { type == "DEBT" }

    init(from decoder: Decoder) throws {
        throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "CalcsEntry é montado a partir das listas do OrvyaKit."))
    }

    init(saved s: SavedCalcItem) {
        id = s.id
        rawId = s.rawId
        type = s.type
        title = s.title
        typeName = s.typeName
        status = s.status
        summaryLabel = s.summaryLabel
        summaryValue = s.summaryValue
        links = [s.matter?.title, s.contact?.name].compactMap { $0 }.joined(separator: " · ")
        updatedAt = s.updatedAt
        updateDate = nil
        canManage = s.canManage
    }

    init(debt d: CalcListItem) {
        id = "DEBT-\(d.id)"
        rawId = d.id
        type = "DEBT"
        title = d.title
        typeName = "Atualização judicial"
        status = d.status
        summaryLabel = d.grandTotalDisplay == nil ? nil : "Total geral"
        summaryValue = d.grandTotalDisplay
        links = d.links
        updatedAt = d.updatedAt
        updateDate = d.updateDate
        canManage = d.canManage
    }

    var typeTone: OTone {
        switch type {
        case "BENEFICIOS": .primary
        case "ATRASADOS", "VALOR_CAUSA": .warning
        default: .neutral
        }
    }
}

@MainActor
@Observable
final class CalcsHomeModel {
    let service: CalculationsService
    let rgpsEnabled: Bool
    var query = ""
    /// Calculadora (Meus cálculos) ou situação (atualização judicial); vazio = todas.
    var filter = ""
    private(set) var integration: RgpsIntegrationStatus?
    private(set) var grandTotal: Int?
    private(set) var loader: PagedLoader<CalcsEntry>

    init(client: APIClient, rgpsEnabled: Bool) {
        service = CalculationsService(client: client)
        self.rgpsEnabled = rgpsEnabled
        loader = PagedLoader { _ in Page(items: [], nextCursor: nil, total: 0) }
        loader = PagedLoader { [weak self] cursor in
            guard let self else { return Page(items: [], nextCursor: nil, total: 0) }
            return try await self.fetch(cursor)
        }
    }

    var filtering: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty || !filter.isEmpty }

    var filterOptions: [(String, String)] {
        if rgpsEnabled {
            return [("", "Todas")] + RgpsCatalogLabels.savedTypeLabels.map { ($0.value, $0.label) }
        }
        return [("", "Todas"), ("DRAFT", "Rascunho"), ("COMPUTED", "Calculado"), ("STALE", "Índices revisados")]
    }

    /// RGPS liberado mas a integração com a Fábrica desligada: as calculadoras dela ficam indisponíveis.
    var rgpsUnavailable: Bool { integration.map { !$0.active } ?? false }

    func fetch(_ cursor: String?) async throws -> Page<CalcsEntry> {
        let offset = Int(cursor ?? "0") ?? 0
        let q = query
        let f = filter.isEmpty ? nil : filter
        if rgpsEnabled {
            let page = try await service.library(.init(q: q, type: f), offset: offset, limit: 30)
            return page.calcsCursorPage { CalcsEntry(saved: $0) }
        }
        let page = try await service.list(.init(q: q, status: f), offset: offset, limit: 25)
        return page.calcsCursorPage { CalcsEntry(debt: $0) }
    }

    func refreshMeta() async {
        if rgpsEnabled {
            integration = try? await service.rgpsStatus()
            grandTotal = try? await service.library(limit: 1).total
        } else {
            grandTotal = try? await service.list(limit: 1).total
        }
    }

    func reloadAll() async {
        await loader.reload()
        await refreshMeta()
    }
}

// MARK: - Tela

private struct CalcsHomeContent: View {
    @Bindable var model: CalcsHomeModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var showNewDebt = false
    @State private var confirmDelete: CalcsEntry?
    @State private var runner = ActionRunner()
    @State private var previewer = FilePreviewer()

    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        OPagedList(model.loader, emptyIcon: model.filtering ? .filter : .calculator,
                   emptyTitle: model.filtering ? "Nenhum cálculo encontrado" : "Nenhum cálculo salvo",
                   emptyMessage: model.filtering ? "Tente outro termo ou filtro." : "Escolha uma calculadora acima para começar.") {
            CalcsHomeHeader(model: model, readOnly: readOnly) { showNewDebt = true }
        } row: { entry in
            row(entry)
        }
        .accessibilityIdentifier("calculations.home")
        .toolbar { toolbar }
        .task { await model.refreshMeta() }
        .task(id: model.query) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, model.loader.loadedOnce else { return }
            await model.loader.reload()
        }
        .onChange(of: model.filter) { _, _ in Task { await model.loader.reload() } }
        .onChange(of: ChangeFeed.shared.version(for: .calculations)) { _, _ in Task { await model.reloadAll() } }
        .sheet(isPresented: $showNewDebt) {
            CalcsDebtEditorSheet(existing: nil) { id in router.push(.calculation(id: id)) }
        }
        .confirmationDialog("Excluir cálculo?", isPresented: isPresent($confirmDelete), titleVisibility: .visible, presenting: confirmDelete) { entry in
            Button("Excluir", role: .destructive) { Task { await delete(entry) } }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("A entrada, o resultado e os demonstrativos salvos serão excluídos.")
        }
        .filePreview(previewer)
        .overlay {
            if runner.isRunning {
                ProgressView().padding(OSpace.xl).background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface))
            }
        }
    }

    @ViewBuilder
    private func row(_ entry: CalcsEntry) -> some View {
        Group {
            if entry.isDebt {
                NavigationLink(value: AppRoute.calculation(id: entry.rawId)) { CalcsEntryRow(entry: entry, showsType: model.rgpsEnabled) }
            } else {
                NavigationLink(value: rgpsRoute(entry)) { CalcsEntryRow(entry: entry, showsType: model.rgpsEnabled) }
            }
        }
        .accessibilityIdentifier("calculations.item")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !readOnly && entry.canManage {
                Button(role: .destructive) { confirmDelete = entry } label: { Label("Excluir", icon: .trashAlt) }
            }
            if !readOnly {
                Button { Task { await duplicate(entry) } } label: { Label("Duplicar", icon: .copy) }
                    .tint(Color.oPrimary)
            }
        }
        .contextMenu {
            if !readOnly {
                Button { Task { await duplicate(entry) } } label: { Label("Duplicar", icon: .copy) }
            }
            if entry.isDebt && entry.status != "DRAFT" {
                Button { Task { await openPdf(entry) } } label: { Label("Baixar PDF", icon: .download) }
            }
            if !readOnly && entry.canManage {
                Button(role: .destructive) { confirmDelete = entry } label: { Label("Excluir", icon: .trashAlt) }
            }
        }
    }

    private func rgpsRoute(_ entry: CalcsEntry) -> CalcsRoute {
        entry.type == "BENEFICIOS"
            ? .rgpsBenefits(id: entry.rawId)
            : .rgpsArrears(id: entry.rawId, valueOfCause: entry.type == "VALOR_CAUSA")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if !readOnly {
                    Section("Novo cálculo") {
                        Button { showNewDebt = true } label: { Label("Atualização judicial", icon: .trendUp) }
                        if model.rgpsEnabled && !model.rgpsUnavailable {
                            Button { router.path.append(CalcsRoute.rgpsBenefits(id: nil)) } label: { Label("RGPS Benefícios", icon: .userClock) }
                            Button { router.path.append(CalcsRoute.rgpsArrears(id: nil, valueOfCause: false)) } label: { Label("RGPS Atrasados", icon: .usdCircle) }
                            Button { router.path.append(CalcsRoute.rgpsArrears(id: nil, valueOfCause: true)) } label: { Label("Valor da causa", icon: .landmark) }
                        }
                    }
                }
                Section(model.rgpsEnabled ? "Calculadora" : "Situação") {
                    Picker(model.rgpsEnabled ? "Calculadora" : "Situação", selection: $model.filter) {
                        ForEach(Array(model.filterOptions.enumerated()), id: \.offset) { _, option in
                            Text(option.1).tag(option.0)
                        }
                    }
                }
            } label: {
                IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .accessibilityLabel("Mais opções de cálculos")
            .accessibilityIdentifier("calculations.menu")
        }
    }

    // MARK: Ações

    private func duplicate(_ entry: CalcsEntry) async {
        let svc = model.service
        let id = entry.rawId
        let debt = entry.isDebt
        var newId: String?
        let ok = await runner.run { _ in
            if debt { newId = try await svc.duplicate(id) } else { newId = try await svc.rgpsDuplicate(id) }
        }
        guard ok, let newId else {
            if let e = runner.error { toasts.error(e) }
            return
        }
        toasts.success("Cálculo duplicado.")
        await model.reloadAll()
        if debt {
            router.push(.calculation(id: newId))
        } else {
            router.path.append(entry.type == "BENEFICIOS"
                ? CalcsRoute.rgpsBenefits(id: newId)
                : CalcsRoute.rgpsArrears(id: newId, valueOfCause: entry.type == "VALOR_CAUSA"))
        }
    }

    private func delete(_ entry: CalcsEntry) async {
        let svc = model.service
        let id = entry.rawId
        let debt = entry.isDebt
        let ok = await runner.run { _ in
            if debt { try await svc.delete(id) } else { try await svc.rgpsDelete(id) }
        }
        if ok {
            toasts.success("Cálculo excluído.")
            model.loader.remove(id: entry.id)
            await model.refreshMeta()
        } else if let e = runner.error {
            toasts.error(e)
        }
    }

    private func openPdf(_ entry: CalcsEntry) async {
        let svc = model.service
        let id = entry.rawId
        await previewer.open({ try await svc.pdf(id) }, toasts: toasts)
    }
}

// MARK: - Cabeçalho: calculadoras, busca e filtros

private struct CalcsHomeHeader: View {
    @Bindable var model: CalcsHomeModel
    let readOnly: Bool
    let onNewDebt: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 158), spacing: OSpace.md)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.rgpsUnavailable {
                OBanner(model.integration?.message ?? "A integração com a Fábrica de Cálculos está indisponível no momento.", tone: .warning)
                    .padding(.horizontal, OSpace.page)
                    .padding(.top, OSpace.md)
            }
            OSectionHeader("Calculadoras")
            LazyVGrid(columns: columns, spacing: OSpace.md) {
                CalcsCalculatorCard(title: "Atualização judicial", description: "Correção, juros e honorários de débitos.",
                                    icon: .trendUp, disabled: readOnly, action: onNewDebt)
                    .accessibilityIdentifier("calculations.card.atualizacao")
                if model.rgpsEnabled {
                    rgpsCard("Utilidades", "Tempo, prescrição, simuladores e PDF.", .wrench, .utilities, id: "utilidades", needsIntegration: false)
                    rgpsCard("RGPS Benefícios", "Tempo de contribuição e RMI.", .userClock, .rgpsBenefits(id: nil), id: "beneficios", needsIntegration: true)
                    rgpsCard("RGPS Atrasados", "Atrasados e valor da causa.", .usdCircle, .rgpsArrears(id: nil, valueOfCause: false), id: "atrasados", needsIntegration: true)
                }
            }
            .padding(.horizontal, OSpace.page)
            if readOnly {
                Text("Escritório em modo somente leitura: os cálculos podem ser consultados, mas não criados.")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
                    .padding(.horizontal, OSpace.page)
                    .padding(.top, OSpace.sm)
            }
            savedHeader
            OSearchField(text: $model.query, placeholder: "Pesquisar cálculos", identifier: "calculations.search")
                .padding(.horizontal, OSpace.page)
            OChips(selection: $model.filter, options: model.filterOptions)
            if model.filtering, let total = model.loader.total {
                HStack(spacing: 6) {
                    IconView(.listUl, size: 14)
                    Text("\(total) de \(model.grandTotal ?? total) cálculos")
                }
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
                .padding(.horizontal, OSpace.page)
                .padding(.bottom, OSpace.sm)
            }
            ODivider()
        }
    }

    private var savedHeader: some View {
        OSectionHeader(model.rgpsEnabled ? "Meus cálculos" : "Cálculos de atualização judicial")
            .padding(.top, OSpace.md)
    }

    /// Calculadora da Fábrica: com a integração desligada, o cartão fica marcado como indisponível, sem link.
    @ViewBuilder
    private func rgpsCard(_ title: String, _ description: String, _ icon: OIcon, _ route: CalcsRoute, id: String, needsIntegration: Bool) -> some View {
        let unavailable = needsIntegration && model.rgpsUnavailable
        let blocked = unavailable || (needsIntegration && readOnly)
        if blocked {
            CalcsCalculatorCardLabel(title: title, description: description, icon: icon, unavailable: unavailable)
                .opacity(0.6)
                .accessibilityIdentifier("calculations.card.\(id)")
        } else {
            NavigationLink(value: route) {
                CalcsCalculatorCardLabel(title: title, description: description, icon: icon, unavailable: false)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("calculations.card.\(id)")
        }
    }
}

/// Cartão de calculadora (ícone, título e descrição), como os cards da página inicial do web.
private struct CalcsCalculatorCard: View {
    let title: String
    let description: String
    let icon: OIcon
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CalcsCalculatorCardLabel(title: title, description: description, icon: icon, unavailable: false)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.6 : 1)
    }
}

private struct CalcsCalculatorCardLabel: View {
    let title: String
    let description: String
    let icon: OIcon
    let unavailable: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(alignment: .top) {
                IconView(icon, size: 20)
                    .foregroundStyle(Color.oTextMuted)
                    .frame(width: 40, height: 40)
                    .background(Color.oSubtle, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                Spacer(minLength: 0)
                if unavailable { OBadge("Indisponível", tone: .warning) }
            }
            Text(title).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
            Text(description).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .oCard(padding: OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Linha de cálculo salvo: descrição, vínculos, calculadora, situação, resultado e data.
private struct CalcsEntryRow: View {
    let entry: CalcsEntry
    let showsType: Bool
    @Environment(SessionStore.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
                Text(entry.title).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                Spacer(minLength: OSpace.sm)
                if let value = entry.summaryValue {
                    Text(BR.money(value)).font(.oSubheadlineMedium).monospacedDigit().foregroundStyle(Color.oText)
                }
            }
            if !entry.links.isEmpty {
                Text(entry.links).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
            }
            HStack(spacing: 6) {
                if showsType { OBadge(entry.typeName, tone: entry.typeTone, style: .outline) }
                CalcsStatusBadge(status: entry.status, rgps: !entry.isDebt)
                if let label = entry.summaryLabel, entry.summaryValue != nil {
                    Text(label).font(.oCaption).foregroundStyle(Color.oTextSubtle).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(dateText).font(.oCaption).foregroundStyle(Color.oTextSubtle).lineLimit(1)
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
    }

    private var dateText: String {
        if let d = entry.updateDate { return "Atualização: \(BR.date(d))" }
        if let d = entry.updatedAt { return BR.date(d, timeZone: session.me?.timeZone ?? .saoPaulo) }
        return ""
    }
}
