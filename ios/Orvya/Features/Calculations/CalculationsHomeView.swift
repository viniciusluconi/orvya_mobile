import OrvyaKit
import SwiftUI

/// Cálculos: com os cálculos previdenciários liberados (`features.rgpsCalculations`), as calculadoras em cartões, como a
/// página inicial do web; sem eles, a lista de cálculos de atualização judicial.
struct CalculationsHomeView: View {
    @Environment(SessionStore.self) private var session
    @State private var integration: RgpsIntegrationStatus?

    init() {}

    private var rgpsEnabled: Bool { session.me?.flag("rgpsCalculations") == true }

    var body: some View {
        Group {
            if session.me?.feature("calculations") == false {
                CalcPlanUnavailable(message: "Seu plano não inclui Cálculos.")
                    .navigationTitle("Cálculos")
            } else if !rgpsEnabled {
                DebtCalculationsListView()
            } else {
                List {
                    Group {
                        if let integration, !integration.active, let message = integration.message {
                            Section { BannerView(text: message, tone: .warning) }
                                .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                                .listRowBackground(Color.clear)
                        }
                        Section {
                            card("Atualização judicial", "Correção, juros e honorários de débitos.", "doc.text.magnifyingglass", .brandNavy, id: "atualizacao") {
                                DebtCalculationsListView(pushed: true)
                            }
                            card("Utilidades", "Tempo, prescrição, simuladores e PDF.", "wrench.and.screwdriver", .graphite, id: "utilidades") {
                                RgpsUtilitiesView()
                            }
                            card("RGPS Benefícios", "Tempo de contribuição e RMI.", "clock", .brandPrimary, id: "beneficios") {
                                RgpsBenefitsView(id: nil)
                            }
                            card("RGPS Atrasados", "Atrasados e valor da causa.", "dollarsign", .statusWarning, id: "atrasados") {
                                RgpsArrearsView(id: nil)
                            }
                            card("Meus cálculos", "Cálculos salvos do escritório.", "folder", .statusSuccess, id: "meus") {
                                SavedCalculationsView()
                            }
                        }
                    }
                    .orvyaRowDividers()
                }
                .orvyaCanvas()
                .navigationTitle("Cálculos")
                .accessibilityIdentifier("calculations.home")
                .task { await loadStatus() }
                .refreshable { await loadStatus() }
            }
        }
    }

    private func loadStatus() async {
        integration = try? await CalculationsService(client: session.client).rgpsStatus()
    }

    private func card<D: View>(_ title: String, _ subtitle: String, _ icon: String, _ tint: Color, id: String, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.orvya(.body, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 32, height: 32)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(subtitle).font(.orvya(.footnote)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .accessibilityIdentifier("calculations.card.\(id)")
    }
}

// MARK: - Lista de atualização judicial

@MainActor
@Observable
final class DebtCalculationsListModel {
    var query = ""
    var status: String?
    var matterId: String?
    var contactId: String?
    private(set) var grandTotal: Int?
    var loader: PagedLoader<CalcListItem>?

    var filtering: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty || status != nil || matterId != nil || contactId != nil }

    func setup(_ client: APIClient) {
        guard loader == nil else { return }
        let service = CalculationsService(client: client)
        loader = PagedLoader { [weak self] cursor in
            let filter = CalculationsService.ListFilter(q: self?.query, status: self?.status, matterId: self?.matterId, contactId: self?.contactId)
            let page = try await service.list(filter, offset: Int(cursor ?? "0") ?? 0, limit: 25)
            return page.asCursorPage
        }
    }

    func refreshGrandTotal(_ client: APIClient) async {
        grandTotal = try? await CalculationsService(client: client).list(limit: 1).total
    }
}

/// Lista de cálculos de atualização: busca, filtro de situação, rolagem infinita, ações por linha e em lote.
struct DebtCalculationsListView: View {
    let matterId: String?
    let contactId: String?
    /// Aberta a partir do cartão "Atualização judicial" (tela empurrada, título curto em linha).
    let pushed: Bool

    init(matterId: String? = nil, contactId: String? = nil, pushed: Bool = false) {
        self.matterId = matterId
        self.contactId = contactId
        self.pushed = pushed || matterId != nil || contactId != nil
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var model = DebtCalculationsListModel()
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var showNew = false
    @State private var confirmDeleteIds: [String] = []
    @State private var confirmBulkDelete = false
    @State private var runner = ActionRunner()
    @State private var previewer = FilePreviewer()
    @State private var shareURLs: [URL] = []
    @State private var showShare = false
    @State private var openId: String?

    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var service: CalculationsService { CalculationsService(client: session.client) }

    var body: some View {
        content
            .navigationTitle(pushed && matterId == nil && contactId == nil ? "Atualização judicial" : "Cálculos")
            // Sempre o título compacto do layout (aberta por link, em folha, também).
            .navigationBarTitleDisplayMode(.inline)
            .orvyaSearch(text: $model.query, prompt: "Pesquisar cálculos")
            .hidesTabBar(editMode.isEditing)
            .toolbar { toolbar }
            .environment(\.editMode, $editMode)
            .task {
                model.matterId = matterId
                model.contactId = contactId
                model.setup(session.client)
                await model.loader?.reload()
                await model.refreshGrandTotal(session.client)
            }
            .task(id: model.query) {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled, model.loader?.loadedOnce == true else { return }
                await model.loader?.reload()
            }
            .onChange(of: model.status) { _, _ in Task { await model.loader?.reload() } }
            .refreshable {
                await model.loader?.reload()
                await model.refreshGrandTotal(session.client)
            }
            .navigationDestination(isPresented: $showNew) {
                DebtCalculationEditorView(id: nil, prefillMatterId: matterId, prefillContactId: contactId)
            }
            .navigationDestination(item: $openId) { id in DebtCalculationEditorView(id: id) }
            .confirmDelete("Excluir cálculo?", message: "As parcelas e os resultados salvos serão excluídos.", isPresented: Binding(get: { !confirmDeleteIds.isEmpty }, set: { if !$0 { confirmDeleteIds = [] } })) {
                let ids = confirmDeleteIds
                Task { await bulk("Excluindo…", ids: ids, success: "Cálculo excluído.") { try await service.delete($0) } }
            }
            .confirmDelete(selection.count == 1 ? "Excluir 1 cálculo?" : "Excluir \(selection.count) cálculos?", message: "As parcelas e os resultados salvos serão excluídos.", isPresented: $confirmBulkDelete) {
                let ids = Array(selection)
                Task { await bulk("Excluindo…", ids: ids, success: "Cálculos excluídos.") { try await service.delete($0) } }
            }
            .sheet(isPresented: $showShare) {
                CalcShareSheet(urls: shareURLs)
            }
            .filePreview(previewer)
            .overlay {
                if runner.isRunning { ProgressView().padding(20).orvyaSurface(RoundedRectangle(cornerRadius: 12)) }
            }
    }

    @ViewBuilder
    private var content: some View {
        if let loader = model.loader {
            if !loader.loadedOnce && loader.isLoading {
                LoadingStateView()
            } else if let error = loader.error, loader.items.isEmpty {
                ErrorStateView(error: error) { await loader.reload() }
            } else if loader.items.isEmpty && !model.filtering && model.grandTotal == 0 {
                OrvyaUnavailableView {
                    Label("Faça cálculos de débitos no Orvya", systemImage: "function")
                } description: {
                    Text("Corrija valores, aplique juros e gere a memória de cálculo.")
                } actions: {
                    if !readOnly {
                        Button("Adicionar cálculo") { showNew = true }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("calculations.vazio.novo")
                    }
                }
            } else if loader.items.isEmpty {
                EmptyStateView(title: "Nenhum cálculo encontrado", systemImage: "line.3.horizontal.decrease")
            } else {
                List(selection: $selection) {
                    Group {
                        if model.filtering, let total = loader.total {
                            Text("\(total) de \(model.grandTotal ?? total) cálculos")
                                .font(.orvya(.footnote))
                                .foregroundStyle(.secondary)
                                .listRowSeparator(.hidden)
                                .selectionDisabled()
                        }
                        ForEach(loader.items) { item in
                            row(item)
                                .tag(item.id)
                                .task { await loader.loadMoreIfNeeded(current: item) }
                        }
                        if loader.isLoadingMore {
                            HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
                        }
                    }
                    .orvyaRowDividers()
                }
                .orvyaCanvas()
                .listStyle(.plain)
                .accessibilityIdentifier("calculations.lista")
            }
        } else {
            LoadingStateView()
        }
    }

    private func row(_ item: CalcListItem) -> some View {
        // Na seleção em lote, a linha sem o botão (como em Configurações › Acesso): o toque marca a linha.
        Group {
            if editMode.isEditing {
                rowContent(item)
            } else {
                Button { openId = item.id } label: { rowContent(item) }
            }
        }
        .accessibilityIdentifier("calculations.item")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !readOnly && item.canManage {
                Button(role: .destructive) { confirmDeleteIds = [item.id] } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
            }
            if !readOnly {
                Button { Task { await duplicate(item.id) } } label: { Label("Duplicar", systemImage: OrvyaIcon.duplicate) }
                    .tint(.brandPrimary)
            }
        }
        .contextMenu {
            if !readOnly {
                Button { Task { await duplicate(item.id) } } label: { Label("Duplicar", systemImage: OrvyaIcon.duplicate) }
                if item.canManage {
                    Button { Task { await bulk("Calculando…", ids: [item.id], success: "Cálculo recalculado.") { _ = try await service.run($0) } } } label: {
                        Label("Recalcular", systemImage: "arrow.clockwise")
                    }
                }
            }
            if item.status != "DRAFT" {
                Button { Task { await previewer.open({ try await service.pdf(item.id) }, toasts: toasts) } } label: { Label("Baixar PDF", systemImage: "arrow.down.doc") }
            }
            if !readOnly && item.canManage {
                Button(role: .destructive) { confirmDeleteIds = [item.id] } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
            }
        }
    }

    private func rowContent(_ item: CalcListItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.title).font(.orvya(.headline)).foregroundStyle(Color.orvyaInk).lineLimit(2)
                Spacer()
                Text(item.grandTotalDisplay.map { BR.money($0) } ?? "—")
                    .font(.orvya(.subheadline).monospacedDigit())
                    .foregroundStyle(Color.orvyaInk)
            }
            if !item.links.isEmpty {
                Text(item.links).font(.orvya(.subheadline)).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(spacing: 8) {
                CalcStatusBadge(status: item.status)
                if let d = item.updateDate { Text("Atualização: \(BR.date(d))").font(.orvya(.caption)).foregroundStyle(.secondary) }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if editMode == .active {
            ToolbarItem(placement: .confirmationAction) { Group {
                Button("OK") {
                    editMode = .inactive
                    selection = []
                }
                .accessibilityIdentifier("calculations.selecionar")
            }.orvyaHeaderTint() }
        } else {
            // Filtro e "Novo cálculo" numa cápsula só.
            ToolbarItemGroup(placement: .topBarTrailing) { Group {
                Menu {
                    Picker("Situação", selection: $model.status) {
                        Text("Todas as situações").tag(String?.none)
                        ForEach(["DRAFT", "COMPUTED", "STALE"], id: \.self) { s in Text(CalcCatalog.statusLabels[s] ?? s).tag(String?.some(s)) }
                    }
                    if !readOnly {
                        Divider()
                        Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                            .disabled(model.loader?.items.isEmpty ?? true)
                    }
                } label: {
                    Label(model.status == nil ? "Filtrar" : "Filtrar (1)", systemImage: OrvyaIcon.filter)
                }
                .accessibilityIdentifier("calculations.filtro")
                if !readOnly {
                    Button { showNew = true } label: { Label("Novo cálculo", systemImage: "plus") }
                        .accessibilityIdentifier("calculations.novo")
                }
            }.orvyaHeaderTint() }
        }
        if editMode == .active {
            ToolbarItemGroup(placement: .bottomBar) {
                let items = model.loader?.items ?? []
                let allSelected = !items.isEmpty && selection.count >= items.count
                Button(allSelected ? "Limpar seleção" : "Selecionar todos") {
                    selection = allSelected ? [] : Set(items.map(\.id))
                }
                .disabled(items.isEmpty || runner.isRunning)
                .accessibilityIdentifier("calculations.selecionarTodos")
                Spacer()
                Menu {
                    Button { Task { await bulkPdfs() } } label: { Label("Baixar PDFs", systemImage: "arrow.down.doc") }
                    Button { Task { await bulk("Duplicando…", ids: Array(selection), success: "Cálculos duplicados.") { _ = try await service.duplicate($0) } } } label: {
                        Label("Duplicar cálculos", systemImage: OrvyaIcon.duplicate)
                    }
                    Button { Task { await bulk("Calculando…", ids: Array(selection), success: "Cálculos recalculados.") { _ = try await service.run($0) } } } label: {
                        Label("Recalcular", systemImage: "arrow.clockwise")
                    }
                    Button(role: .destructive) { confirmBulkDelete = true } label: { DestructiveLabel("Excluir cálculos", systemImage: OrvyaIcon.delete) }
                } label: {
                    Text(selection.isEmpty ? "Ações" : "Ações (\(selection.count))")
                }
                .disabled(selection.isEmpty || runner.isRunning)
                .accessibilityIdentifier("calculations.lote")
            }
        }
    }

    private func duplicate(_ id: String) async {
        var newId: String?
        let ok = await runner.run { _ in newId = try await service.duplicate(id) }
        if ok, let newId {
            toasts.success("Cálculo duplicado.")
            await model.loader?.reload()
            openId = newId
        } else if let e = runner.error {
            toasts.error(e)
        }
    }

    /// Ação por item com relatório de falhas parciais (como a seleção em lote do web).
    private func bulk(_ label: String, ids: [String], success: String, _ action: @escaping (String) async throws -> Void) async {
        var failures: [String] = []
        _ = await runner.run { _ in
            for id in ids {
                do { try await action(id) } catch { failures.append((error as? APIError)?.userMessage ?? APIError.genericMessage) }
            }
        }
        if failures.isEmpty {
            toasts.success(success)
        } else if failures.count == ids.count {
            toasts.error(failures[0])
        } else {
            toasts.error("\(ids.count - failures.count) de \(ids.count) concluídos. \(failures[0])")
        }
        selection = []
        editMode = .inactive
        await model.loader?.reload()
        await model.refreshGrandTotal(session.client)
    }

    /// Baixa o PDF de cada cálculo calculado (os rascunhos ficam de fora) e abre o compartilhamento.
    private func bulkPdfs() async {
        let items = (model.loader?.items ?? []).filter { selection.contains($0.id) && $0.status != "DRAFT" }
        guard !items.isEmpty else {
            toasts.error("Os rascunhos não têm PDF: calcule antes.")
            return
        }
        var urls: [URL] = []
        var failed = 0
        _ = await runner.run { _ in
            for item in items {
                do { urls.append(try TemporaryFiles.write(try await service.pdf(item.id))) } catch { failed += 1 }
            }
        }
        if failed > 0 { toasts.error(failed == 1 ? "1 PDF não pôde ser gerado. Tente de novo em instantes." : "\(failed) PDFs não puderam ser gerados. Tente de novo em instantes.") }
        guard !urls.isEmpty else { return }
        shareURLs = urls
        showShare = true
        selection = []
        editMode = .inactive
    }
}

/// Folha de compartilhamento de vários arquivos baixados (PDFs em lote, segmentos).
struct CalcShareSheet: View {
    let urls: [URL]
    @Environment(\.dismiss) private var dismiss

    init(urls: [URL]) { self.urls = urls }

    var body: some View {
        NavigationStack {
            List(urls, id: \.self) { url in
                Group {
                    ShareLink(item: url) { Label(url.lastPathComponent, systemImage: "doc.richtext") }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(urls.count == 1 ? "Arquivo pronto" : "\(urls.count) arquivos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Group { Button("OK") { dismiss() } }.orvyaHeaderTint() }
                if urls.count > 1 {
                    ToolbarItem(placement: .topBarLeading) { Group {
                        ShareLink(items: urls) { Label("Compartilhar todos", systemImage: "square.and.arrow.up") }
                    }.orvyaHeaderTint() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
