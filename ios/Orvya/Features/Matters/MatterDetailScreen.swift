import OrvyaKit
import SwiftUI

/// Abas do processo (os nomes de `?tab=` do web; `history` e `summary` são os endereços antigos de Andamentos e da
/// visão geral; `changes` é o histórico de alterações dos campos).
enum MatterDetailTab: String, CaseIterable, Hashable {
    case data, events, activities, documents, financial, changes

    var title: String {
        switch self {
        case .data: "Visão geral"
        case .events: "Andamentos"
        case .activities: "Atividades"
        case .documents: "Documentos"
        case .financial: "Financeiro"
        case .changes: "Histórico"
        }
    }

    static func from(_ param: String?) -> MatterDetailTab {
        switch param {
        case "events", "history", "movements", "publications": .events
        case "activities": .activities
        case "documents": .documents
        case "financial", "values", "honoraries": .financial
        case "changes", "fieldHistory", "audit": .changes
        default: .data
        }
    }
}

/// Formulários abertos a partir do processo.
enum MatterDetailSheet: Identifiable {
    case edit
    case activity(ActivityType, Date?)
    case record
    case movement(MatterMovement?)
    case consultation
    case upload
    case link
    case generate
    case instance(String)
    case attachChild
    case attachParent
    case currentInstance
    case honorary(MatterHonoraryRow?)
    case expense(MatterExpenseRow?)
    case demand(MatterDemand?)
    case assistantSummary

    var id: String {
        switch self {
        case .edit: "edit"
        case let .activity(type, date): "activity-\(type.rawValue)-\(date?.timeIntervalSince1970 ?? 0)"
        case .record: "record"
        case let .movement(m): "movement-\(m?.id ?? "new")"
        case .consultation: "consultation"
        case .upload: "upload"
        case .link: "link"
        case .generate: "generate"
        case let .instance(kind): "instance-\(kind)"
        case .attachChild: "attach-child"
        case .attachParent: "attach-parent"
        case .currentInstance: "current-instance"
        case let .honorary(h): "honorary-\(h?.id ?? "new")"
        case let .expense(e): "expense-\(e?.id ?? "new")"
        case let .demand(d): "demand-\(d?.id ?? "new")"
        case .assistantSummary: "assistant-summary"
        }
    }
}

/// Estado do detalhe: a visão geral carregada, a aba aberta e o andamento a realçar.
@MainActor
@Observable
final class MatterDetailModel {
    let id: String
    let service: MattersService
    let linked: MattersLinkedService
    let loader: Loader<MatterOverview>
    var tab: MatterDetailTab
    /// Andamento do link ou da notificação: realçado uma vez.
    var focusMovementId: String?
    /// Fonte inicial dos andamentos (`PUBLICATION` quando aberto pela aba Publicações do web).
    var initialSource: String?
    /// Situação inicial da aba Atividades ("Ver atividades atrasadas").
    var activityStatus: String?
    /// Muda a cada atualização: as abas relêem as listas.
    private(set) var refreshToken = 0

    init(id: String, client: APIClient, initialTab: String?, movementId: String?) {
        self.id = id
        let service = MattersService(client: client)
        self.service = service
        linked = MattersLinkedService(client: client)
        loader = Loader { try await service.overview(id) }
        tab = movementId != nil ? .events : MatterDetailTab.from(initialTab)
        focusMovementId = movementId
        initialSource = initialTab == "publications" ? "PUBLICATION" : nil
    }

    var overview: MatterOverview? { loader.value }

    func refresh() async {
        await loader.load()
        refreshToken += 1
    }

    func replace(_ matter: MatterDetail) {
        if let ov = loader.value { loader.set(ov.replacing(matter: matter)) }
    }
}

/// Detalhe do processo (`/app/matters/:id`): cabeçalho com título, número, cliente e selos; abas Visão geral,
/// Andamentos, Atividades, Documentos, Financeiro e Histórico; ações do processo no topo.
struct MatterDetailScreen: View {
    let id: String
    let initialTab: String?
    let movementId: String?
    @Environment(SessionStore.self) private var session
    @State private var model: MatterDetailModel? = nil
    @State private var version = -1

    init(id: String, initialTab: String?, movementId: String?) {
        self.id = id
        self.initialTab = initialTab
        self.movementId = movementId
    }

    var body: some View {
        Group {
            if let model {
                MatterDetailContent(model: model)
            } else {
                OLoadingView(message: "Carregando processo…")
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.contextVersion) {
            if model == nil || version != session.contextVersion {
                version = session.contextVersion
                model = MatterDetailModel(id: id, client: session.client, initialTab: initialTab, movementId: movementId)
            }
        }
    }
}

private enum MatterDetailAsk: Identifiable {
    case close, link, unlink, delete
    var id: Int {
        switch self {
        case .close: 1
        case .link: 2
        case .unlink: 3
        case .delete: 4
        }
    }
}

private struct MatterDetailContent: View {
    @Bindable var model: MatterDetailModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: MatterDetailSheet? = nil
    @State private var ask: MatterDetailAsk? = nil
    @State private var busy = false
    @State private var previewer = FilePreviewer()

    private var readOnly: Bool { session.me?.isReadOnly ?? false }

    var body: some View {
        Group {
            switch model.loader.state {
            case .idle, .loading:
                OLoadingView(message: "Carregando processo…")
            case let .failed(error):
                failed(error)
            case let .loaded(ov):
                loaded(ov)
            }
        }
        .task {
            if case .idle = model.loader.state { await model.loader.load() }
        }
        .onChange(of: ChangeFeed.shared.version(for: .matters)) { _, _ in refresh() }
        .onChange(of: ChangeFeed.shared.version(for: .activities)) { _, _ in refresh() }
        .onChange(of: ChangeFeed.shared.version(for: .documents)) { _, _ in refresh() }
        .onChange(of: ChangeFeed.shared.version(for: .consultations)) { _, _ in refresh() }
        .onChange(of: ChangeFeed.shared.version(for: .financial)) { _, _ in refresh() }
    }

    @ViewBuilder
    private func failed(_ error: Error) -> some View {
        if let api = error as? APIError, api.isNotFound || api.isForbidden {
            OEmptyState(icon: .folderOpen, title: "Processo não encontrado", message: "Ele pode ter sido excluído ou você não tem acesso a ele.")
                .accessibilityIdentifier("matter.notFound")
        } else {
            OErrorState(error: error) { await model.loader.load() }
        }
    }

    private func loaded(_ ov: MatterOverview) -> some View {
        let m = ov.matter
        return VStack(spacing: 0) {
            MatterDetailHeader(matter: m, showsActions: hasHeaderActions(m)) { headerActions(m) }
                .padding(.horizontal, OSpace.page)
                .padding(.top, OSpace.sm)
                .padding(.bottom, OSpace.xs)
            OTabs(selection: $model.tab, tabs: tabs(ov))
                .accessibilityIdentifier("matter.tabs")
            tabContent(ov)
                .frame(maxHeight: .infinity)
        }
        .navigationTitle(m.title)
        .toolbar { toolbar(ov) }
        .sheet(item: $sheet) { s in sheetView(s, ov) }
        .confirmationDialog(askTitle(m), isPresented: isPresent($ask), titleVisibility: .visible, presenting: ask) { a in
            Button(askConfirm(a), role: a == .delete ? .destructive : nil) { Task { await perform(a, m) } }
            Button("Cancelar", role: .cancel) {}
        } message: { a in
            Text(askMessage(a, m))
        }
        .filePreview(previewer)
        .overlay {
            if busy {
                ProgressView()
                    .padding(OSpace.xl)
                    .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            }
        }
        .onChange(of: model.tab) { old, _ in
            if old == .events { model.focusMovementId = nil }
        }
        .accessibilityIdentifier("matter.detail")
    }

    private func tabs(_ ov: MatterOverview) -> [(value: MatterDetailTab, title: String, count: Int?)] {
        let activities = ov.nextActivities.open
        return [
            (MatterDetailTab.data, MatterDetailTab.data.title, nil),
            (MatterDetailTab.events, MatterDetailTab.events.title, ov.movements.total > 0 ? ov.movements.total : nil),
            (MatterDetailTab.activities, MatterDetailTab.activities.title, activities > 0 ? activities : nil),
            (MatterDetailTab.documents, MatterDetailTab.documents.title, ov.documents.total > 0 ? ov.documents.total : nil),
            (MatterDetailTab.financial, MatterDetailTab.financial.title, nil),
            (MatterDetailTab.changes, MatterDetailTab.changes.title, nil),
        ]
    }

    @ViewBuilder
    private func tabContent(_ ov: MatterOverview) -> some View {
        let open: (MatterDetailSheet) -> Void = { sheet = $0 }
        switch model.tab {
        case .data:
            MatterSummaryTab(overview: ov, model: model, open: open)
        case .events:
            MatterMovementsTab(matter: ov.matter, model: model, open: open)
        case .activities:
            MatterActivitiesTab(matter: ov.matter, model: model, open: open)
        case .documents:
            MatterDocumentsTab(matter: ov.matter, model: model, open: open)
        case .financial:
            MatterFinancialTab(overview: ov, model: model, open: open)
        case .changes:
            MatterHistoryTab(matter: ov.matter, model: model)
        }
    }

    private func refresh() {
        Task { await model.refresh() }
    }

    // MARK: Ações rápidas do cabeçalho

    private func hasHeaderActions(_ m: MatterDetail) -> Bool {
        !readOnly || canChange(m) || m.tribunalUrl.flatMap(URL.init(string:)) != nil || showsAssistant(m)
    }

    private func showsAssistant(_ m: MatterDetail) -> Bool {
        Badges.shared.assistantVisible && m.judicialSecrecy != true
    }

    /// Ações em círculos com o rótulo embaixo (Adicionar, Editar, Tribunal, Assistente), como os detalhes da gravação.
    @ViewBuilder
    private func headerActions(_ m: MatterDetail) -> some View {
        if !readOnly {
            Menu { addMenu(m) } label: { MatterHeaderActionLabel(title: "Adicionar", icon: .plus) }
                .accessibilityLabel("Adicionar ao processo")
                .accessibilityIdentifier("matter.add")
        }
        if canChange(m) {
            Button { sheet = .edit } label: { MatterHeaderActionLabel(title: "Editar", icon: .edit) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("matter.header.edit")
        }
        if let url = m.tribunalUrl.flatMap(URL.init(string:)) {
            Link(destination: url) { MatterHeaderActionLabel(title: "Tribunal", icon: .externalLink) }
                .accessibilityLabel("Abrir no tribunal")
        }
        if showsAssistant(m) {
            Button {
                router.push(.assistantChat(id: nil, draft: .matter(id: m.id, title: m.title)))
            } label: { MatterHeaderActionLabel(title: "Assistente", icon: .captain) }
                .buttonStyle(.plain)
                .accessibilityLabel("Perguntar ao Assistente")
        }
    }

    // MARK: Barra do topo

    @ToolbarContentBuilder
    private func toolbar(_ ov: MatterOverview) -> some ToolbarContent {
        let m = ov.matter
        ToolbarItem(placement: .topBarTrailing) {
            Menu { moreMenu(m) } label: {
                IconView(.ellipsisV, size: 20)
                    .foregroundStyle(Color.oText)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Mais ações")
            .accessibilityIdentifier("matter.more")
        }
    }

    private func canChange(_ m: MatterDetail) -> Bool { m.permissions.canEdit && !readOnly }

    private func canCreate(_ type: ActivityType) -> Bool { session.member?.canCreateActivity(type) ?? false }

    @ViewBuilder
    private func addMenu(_ m: MatterDetail) -> some View {
        Section {
            ForEach([ActivityType.deadline, .hearing, .task, .event].filter { canCreate($0) }, id: \.self) { type in
                Button { sheet = .activity(type, nil) } label: { Label(type.label, icon: MattersActivityStyle.icon(type)) }
            }
            Button { sheet = .record } label: { Label("Registro", icon: .fileEdit) }
        }
        Section {
            Button { sheet = .movement(nil) } label: { Label("Andamento", icon: .history) }
            Button { sheet = .consultation } label: { Label("Atendimento", icon: .userSound) }
        }
        Section {
            Button { sheet = .upload } label: { Label("Documento", icon: .fileUpload) }
            Button { sheet = .link } label: { Label("Link", icon: .link) }
            Button { sheet = .generate } label: { Label("Gerar documento", icon: .fileSignature) }
        }
        if m.isLawsuit && canChange(m) {
            Section {
                Button { sheet = .instance("APPEAL") } label: { Label("Recurso", icon: .layerGroup) }
                Button { sheet = .instance("INCIDENT") } label: { Label("Desdobramento", icon: .sitemap) }
            }
        }
    }

    @ViewBuilder
    private func moreMenu(_ m: MatterDetail) -> some View {
        assistantSection(m)
        if canChange(m) {
            Section {
                Button { sheet = .edit } label: { Label("Editar", icon: .edit) }
                    .accessibilityIdentifier("matter.edit")
                Button { Task { await toggleImportant(m) } } label: {
                    Label(m.isImportant ? "Desmarcar como importante" : "Marcar como importante", icon: .star)
                }
                .accessibilityIdentifier("matter.important")
                Button { if m.isActive { ask = .close } else { Task { await perform(.close, m) } } } label: {
                    Label(m.isActive ? "Encerrar" : "Ativar", icon: m.isActive ? .archive : .undo)
                }
                .accessibilityIdentifier("matter.close")
            }
        }
        if m.isLawsuit && canChange(m) {
            Section {
                if !m.isMonitored || m.monitorStatus == "FAILED" {
                    Button { ask = .link } label: { Label(m.isMonitored ? "Tentar vincular novamente" : "Vincular ao tribunal", icon: .wifi) }
                        .accessibilityIdentifier("matter.monitor")
                }
                if m.isMonitored || m.instances.contains(where: \.isMonitored) {
                    Button { ask = .unlink } label: { Label("Desvincular do tribunal", icon: .wifiSlash) }
                }
                Button { sheet = .currentInstance } label: { Label("Alterar instância atual", icon: .landmark) }
            }
        }
        if canChange(m) {
            Section {
                Button { sheet = .attachChild } label: { Label("Apensar outro processo a este", icon: .paperclip) }
                if m.parentMatter == nil {
                    Button { sheet = .attachParent } label: { Label("Apensar este processo a outro", icon: .link) }
                } else {
                    Button { Task { await detach(m) } } label: { Label("Desapensar este processo", icon: .times) }
                }
            }
        }
        Section {
            if let cnj = m.cnjFormatted ?? m.cnjNumber.map({ BR.cnj($0) }) {
                Button {
                    UIPasteboard.general.string = cnj
                    toasts.success("Número CNJ copiado.")
                } label: { Label("Copiar número CNJ", icon: .copy) }
            }
            if let url = m.tribunalUrl.flatMap(URL.init(string:)) {
                Link(destination: url) { Label("Abrir no tribunal", icon: .externalLink) }
            }
            Button { model.tab = .changes } label: { Label("Histórico de alterações", icon: .history) }
            Button { download(.report) } label: { Label("Relatório do processo (PDF)", icon: .filePdf) }
            Button { download(.parties) } label: { Label("Exportar partes (XLSX)", icon: .fileExcel) }
        }
        if !readOnly && m.permissions.canDelete {
            Section {
                Button(role: .destructive) { ask = .delete } label: { Label("Excluir", icon: .trashAlt) }
                    .accessibilityIdentifier("matter.delete")
            }
        }
    }

    /// Assistente: "Perguntar ao Assistente" (abre a conversa com o processo citado) e o resumo de resposta única. Fora dos
    /// processos em segredo de justiça, que o Assistente não lê.
    @ViewBuilder
    private func assistantSection(_ m: MatterDetail) -> some View {
        if showsAssistant(m) {
            Section {
                Button {
                    router.push(.assistantChat(id: nil, draft: .matter(id: m.id, title: m.title)))
                } label: { Label("Perguntar ao Assistente", icon: .captain) }
                    .accessibilityIdentifier("matter.assistant.ask")
                if Badges.shared.assistantStatus?.canSummarizeMatters ?? false {
                    Button { sheet = .assistantSummary } label: { Label("Resumir processo", icon: .sparkles) }
                        .accessibilityIdentifier("matter.assistant.summary")
                }
            }
        }
    }

    // MARK: Folhas

    @ViewBuilder
    private func sheetView(_ s: MatterDetailSheet, _ ov: MatterOverview) -> some View {
        let m = ov.matter
        switch s {
        case .edit:
            MatterFormScreen(matterId: m.id)
        case let .activity(type, date):
            ActivityFormScreen(activityId: nil, type: type, context: ActivityFormContext(matterId: m.id, matterTitle: m.title, date: date))
        case .record:
            MatterRecordFormSheet(matter: m) { ChangeFeed.shared.bump(.activities) }
        case let .movement(movement):
            MatterMovementFormSheet(matter: m, movement: movement) { ChangeFeed.shared.bump(.matters) }
        case .consultation:
            ConsultationFormScreen(consultationId: nil, contactId: m.mainClient?.contactId, matterId: m.id)
        case .upload:
            MatterUploadSheet(matter: m) { ChangeFeed.shared.bump(.documents) }
        case .link:
            MatterLinkSheet(matter: m) { ChangeFeed.shared.bump(.documents) }
        case .generate:
            MatterGenerateSheet(matter: m) { ChangeFeed.shared.bump(.documents) }
        case let .instance(kind):
            MatterInstanceFormSheet(matter: m, kind: kind) { ChangeFeed.shared.bump(.matters) }
        case .attachChild:
            MatterAttachSheet(matter: m, attachChild: true) { ChangeFeed.shared.bump(.matters) }
        case .attachParent:
            MatterAttachSheet(matter: m, attachChild: false) { ChangeFeed.shared.bump(.matters) }
        case .currentInstance:
            MatterCurrentInstanceSheet(matter: m) { ChangeFeed.shared.bump(.matters) }
        case let .honorary(row):
            MatterHonoraryFormSheet(matter: m, honorary: row) {}
        case let .expense(row):
            MatterExpenseFormSheet(matter: m, expense: row) {}
        case let .demand(row):
            MatterDemandFormSheet(matterId: m.id, demand: row) {}
        case .assistantSummary:
            MatterAssistantSummarySheet(matterId: m.id, title: m.title)
        }
    }

    // MARK: Ações

    private func askTitle(_ m: MatterDetail) -> String {
        switch ask {
        case .close: "Encerrar “\(m.title)”?"
        case .link: "Vincular ao tribunal"
        case .unlink: "Desvincular “\(m.title)” do tribunal?"
        case .delete: "Excluir \(m.title)?"
        case nil: ""
        }
    }

    private func askMessage(_ a: MatterDetailAsk, _ m: MatterDetail) -> String {
        switch a {
        case .close:
            return MattersTexts.closeMessage
        case .link:
            var text = MattersTexts.linkMessage
            if let plan = session.me?.plan, let limit = plan.limits.monitoredLawsuits {
                let available = max(0, Int(limit) - plan.usage.monitoredLawsuits)
                text += " Vagas disponíveis: \(available) de \(Int(limit))."
            }
            return text
        case .unlink:
            return MattersTexts.unlinkMessage
        case .delete:
            return (m.cnjFormatted.map { "CNJ \($0). " } ?? "") + MattersTexts.deleteMessage
        }
    }

    private func askConfirm(_ a: MatterDetailAsk) -> String {
        switch a {
        case .close: "Encerrar processo"
        case .link: "Vincular"
        case .unlink: "Desvincular do tribunal"
        case .delete: "Excluir processo"
        }
    }

    private func perform(_ a: MatterDetailAsk, _ m: MatterDetail) async {
        busy = true
        defer { busy = false }
        let service = model.service
        let id = m.id
        switch a {
        case .close:
            let closing = m.isActive
            if await mattersRun(toasts, success: closing ? "O processo foi encerrado." : "O processo foi ativado.", {
                if closing { _ = try await service.close(id) } else { _ = try await service.reopen(id) }
            }) {
                ChangeFeed.shared.bump(.matters)
            }
        case .link:
            do {
                let r = try await service.linkCourt(id)
                if r.monitorStatus == "SUSPENDED" {
                    toasts.info("O monitoramento está suspenso pela cota e será retomado quando houver vaga.")
                } else if r.monitorStatus == "FAILED" {
                    toasts.info("Processo não localizado no tribunal. O vínculo foi registrado com falha de conexão.")
                } else {
                    toasts.success("Monitoramento ativado. A primeira coleta ocorrerá em segundo plano.")
                }
                ChangeFeed.shared.bump(.matters)
            } catch {
                toasts.error(error)
            }
            await session.refresh()
        case .unlink:
            if await mattersRun(toasts, success: "Acompanhamento automático interrompido.", { _ = try await service.unlinkCourt(id) }) {
                ChangeFeed.shared.bump(.matters)
            }
            await session.refresh()
        case .delete:
            if await mattersRun(toasts, success: "O processo foi excluído.", { try await service.delete(id) }) {
                ChangeFeed.shared.bump(.matters)
                dismiss()
            }
        }
    }

    private func toggleImportant(_ m: MatterDetail) async {
        let service = model.service
        let id = m.id
        let marking = !m.isImportant
        if await mattersRun(toasts, success: marking ? "Processo marcado como importante." : "Marca de importante removida.", {
            try await service.setImportant(id, marking)
        }) {
            ChangeFeed.shared.bump(.matters)
        }
    }

    private func detach(_ m: MatterDetail) async {
        busy = true
        defer { busy = false }
        let service = model.service
        let id = m.id
        if await mattersRun(toasts, success: "Processo desapensado.", { _ = try await service.detach(id) }) {
            ChangeFeed.shared.bump(.matters)
        }
    }

    private enum Download { case report, parties }

    private func download(_ kind: Download) {
        let service = model.service
        let id = model.id
        Task {
            await previewer.open({
                switch kind {
                case .report: return try await service.report(id)
                case .parties: return try await service.exportParties(id)
                }
            }, toasts: toasts)
        }
    }
}

// MARK: - Cabeçalho

/// Cabeçalho do processo num cartão branco: selos, título (partes), número CNJ com copiar, vínculo, tribunal, classe e
/// ficha, o cliente principal e as ações rápidas em círculos.
private struct MatterDetailHeader<Actions: View>: View {
    let matter: MatterDetail
    var showsActions = true
    @ViewBuilder var actions: () -> Actions
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            MattersStatusBadges(status: matter.status, isImportant: matter.isImportant, isCase: matter.isCase, showsActive: true)
            Text(matter.title)
                .font(.oTitle)
                .foregroundStyle(Color.oText)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            numberLine
            if !meta.isEmpty {
                Text(meta).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(2)
            }
            if let client = matter.mainClient {
                Button { router.push(.contact(id: client.contactId)) } label: {
                    HStack(spacing: 5) {
                        IconView(.user, size: 12).foregroundStyle(Color.oTextMuted)
                        Text(clientText(client)).font(.oFootnote).foregroundStyle(Color.oPrimaryText).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cliente: \(clientText(client))")
            }
            if showsActions {
                HStack(alignment: .top, spacing: OSpace.lg) {
                    actions()
                }
                .padding(.top, OSpace.sm)
            }
        }
        .oCard()
    }

    private var number: String {
        matter.cnjFormatted ?? matter.cnjNumber.map { BR.cnj($0) } ?? "Ficha \(matter.recordNumber)"
    }

    private var numberLine: some View {
        HStack(spacing: OSpace.sm) {
            Text(number).font(.oSubheadlineMedium).monospacedDigit().foregroundStyle(Color.oText).textSelection(.enabled)
            if matter.cnjNumber != nil {
                Button {
                    UIPasteboard.general.string = number
                    toasts.success("Número CNJ copiado.")
                } label: { IconView(.copy, size: 16).foregroundStyle(Color.oTextMuted).frame(width: 28, height: 28).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copiar número CNJ")
            }
            if matter.isLawsuit {
                MattersMonitorIcon(monitored: matter.isMonitored, status: matter.monitorStatus, size: 16, showsOff: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var meta: String {
        var parts: [String] = []
        if let court = matter.court?.code { parts.append(court) }
        if let action = matter.actionType?.nilIfBlank { parts.append(action) }
        if matter.cnjNumber != nil { parts.append("Ficha \(matter.recordNumber)") }
        return parts.joined(separator: " · ")
    }

    private func clientText(_ client: MatterParty) -> String {
        let others = Set(matter.parties.filter(\.isClient).map(\.contactId)).count - 1
        return others > 0 ? "\(client.contactName) e mais \(others)" : client.contactName
    }
}

/// Ação rápida do cabeçalho: círculo branco de 44 pt com contorno fino, ícone 20 e o rótulo embaixo.
private struct MatterHeaderActionLabel: View {
    let title: String
    let icon: OIcon

    var body: some View {
        VStack(spacing: 6) {
            IconView(icon, size: 20)
                .foregroundStyle(Color.oText)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.oSurface))
                .overlay(Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            Text(title).font(.oCaption).foregroundStyle(Color.oText).lineLimit(1)
        }
        .frame(minWidth: 56)
        .contentShape(Rectangle())
    }
}

// MARK: - Atividades: ícones e tons

/// Ícones e cores dos tipos de atividade, os mesmos do web.
enum MattersActivityStyle {
    static func icon(_ type: ActivityType) -> OIcon {
        switch type {
        case .deadline: .clock
        case .hearing: .gavel
        case .task: .checkSquare
        case .event: .calendar
        case .record: .fileEdit
        }
    }

    static func icon(raw: String) -> OIcon {
        ActivityType(rawValue: raw).map { icon($0) } ?? .circle
    }

    static func tone(raw: String) -> OTone {
        switch raw {
        case "DEADLINE": .danger
        case "HEARING": .navy
        case "EVENT": .success
        case "RECORD": .neutral
        default: .primary
        }
    }
}
