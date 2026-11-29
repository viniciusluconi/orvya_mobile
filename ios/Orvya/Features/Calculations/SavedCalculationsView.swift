import OrvyaKit
import SwiftUI

@MainActor
@Observable
final class SavedCalculationsModel {
    var query = ""
    var type: String?
    private(set) var grandTotal: Int?
    var loader: PagedLoader<SavedCalcItem>?

    var filtering: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty || type != nil }

    func setup(_ client: APIClient) {
        guard loader == nil else { return }
        let service = CalculationsService(client: client)
        loader = PagedLoader { [weak self] cursor in
            let page = try await service.library(.init(q: self?.query, type: self?.type), offset: Int(cursor ?? "0") ?? 0, limit: 30)
            return page.asCursorPage
        }
    }

    func refreshGrandTotal(_ client: APIClient) async {
        grandTotal = try? await CalculationsService(client: client).library(limit: 1).total
    }
}

/// Meus cálculos: os de atualização judicial e os previdenciários numa lista só, com busca e filtro por calculadora.
struct SavedCalculationsView: View {
    @Environment(SessionStore.self) private var session
    @State private var model = SavedCalculationsModel()
    @State private var newKind: String?

    init() {}

    var body: some View {
        content
            .navigationTitle("Meus cálculos")
            .navigationBarTitleDisplayMode(.inline)
            .orvyaSearch(text: $model.query, prompt: "Pesquisar cálculos")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Menu {
                        Picker("Calculadora", selection: $model.type) {
                            Text("Todas as calculadoras").tag(String?.none)
                            ForEach(RgpsCatalogLabels.savedTypeLabels, id: \.value) { t in Text(t.label).tag(String?.some(t.value)) }
                        }
                    } label: {
                        Label("Filtrar", systemImage: "line.3.horizontal.decrease")
                    }
                }.orvyaHeaderTint() }
                if session.me?.isReadOnly != true {
                    ToolbarItem(placement: .topBarTrailing) { Group {
                        Menu {
                            Button { newKind = "DEBT" } label: { Label("Atualização judicial", systemImage: "doc.text.magnifyingglass") }
                            Button { newKind = "BENEFICIOS" } label: { Label("RGPS Benefícios", systemImage: "clock") }
                            Button { newKind = "ATRASADOS" } label: { Label("RGPS Atrasados", systemImage: "dollarsign") }
                        } label: {
                            Label("Novo cálculo", systemImage: "plus")
                        }
                        .accessibilityIdentifier("calculations.meus.novo")
                    }.orvyaHeaderTint() }
                }
            }
            .task {
                model.setup(session.client)
                await model.loader?.reload()
                await model.refreshGrandTotal(session.client)
            }
            .task(id: model.query) {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled, model.loader?.loadedOnce == true else { return }
                await model.loader?.reload()
            }
            .onChange(of: model.type) { _, _ in Task { await model.loader?.reload() } }
            .navigationDestination(item: $newKind) { kind in
                switch kind {
                case "DEBT": DebtCalculationEditorView(id: nil)
                case "BENEFICIOS": RgpsBenefitsView(id: nil)
                default: RgpsArrearsView(id: nil)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if session.me?.flag("rgpsCalculations") != true {
            CalcPlanUnavailable(message: "Os cálculos previdenciários ainda não estão disponíveis para este escritório.")
        } else if let loader = model.loader {
            if loader.loadedOnce && loader.items.isEmpty && !model.filtering && model.grandTotal == 0 {
                EmptyStateView(title: "Nenhum cálculo salvo", message: "Escolha uma calculadora em Cálculos para começar.", systemImage: "folder")
            } else {
                PagedList(loader: loader, emptyTitle: "Nenhum cálculo encontrado", emptyImage: "line.3.horizontal.decrease") { item in
                    NavigationLink {
                        destination(item)
                    } label: {
                        row(item)
                    }
                    .accessibilityIdentifier("calculations.meus.item")
                }
                .accessibilityIdentifier("calculations.meus.lista")
            }
        } else {
            LoadingStateView()
        }
    }

    @ViewBuilder
    private func destination(_ item: SavedCalcItem) -> some View {
        switch item.type {
        case "DEBT": DebtCalculationEditorView(id: item.rawId)
        case "BENEFICIOS": RgpsBenefitsView(id: item.rawId)
        default: RgpsArrearsView(id: item.rawId)
        }
    }

    private func row(_ item: SavedCalcItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.title).font(.orvya(.headline)).lineLimit(2)
                Spacer()
                if let v = item.summaryValue { Text(BR.money(v)).font(.orvya(.subheadline).monospacedDigit()) }
            }
            if let links = [item.matter?.title, item.contact?.name].compactMap({ $0 }).calcNonEmpty {
                Text(links.joined(separator: " · ")).font(.orvya(.subheadline)).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(spacing: 8) {
                StatusBadge(text: item.typeName, tone: item.isDebt ? .neutral : item.type == "BENEFICIOS" ? .info : .warning)
                CalcStatusBadge(status: item.status, rgps: !item.isDebt)
                if let label = item.summaryLabel { Text(label).font(.orvya(.caption)).foregroundStyle(.secondary) }
                Spacer()
                if let d = item.updatedAt { Text(BR.date(d, timeZone: session.me?.timeZone ?? .saoPaulo)).font(.orvya(.caption)).foregroundStyle(.secondary) }
            }
        }
    }
}

extension Array {
    var calcNonEmpty: [Element]? { isEmpty ? nil : self }
}
