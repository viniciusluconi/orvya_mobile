import OrvyaKit
import SwiftUI

/// Textos compartilhados do detalhe.
enum MatterDetailTexts {
    static let deleteMessage = "Esta operação irá excluir o processo, prazos e audiências vinculados e as demais informações dele. Os participantes das atividades serão avisados. Contatos e atendimentos serão mantidos; documentos e processos apensados serão desvinculados. Não é possível desfazer. Não é possível excluir processos com lançamentos financeiros vinculados."
}

/// Seções do processo (`tab=` do web; `summary`/`history` são os nomes antigos).
enum MatterTab: String, CaseIterable, Identifiable {
    case data, events, activities, documents, financial

    var id: String { rawValue }

    init(param: String?) {
        switch param {
        case "events", "history": self = .events
        case "activities": self = .activities
        case "documents": self = .documents
        case "financial", "values": self = .financial
        default: self = .data
        }
    }

    var label: String {
        switch self {
        case .data: "Visão geral"
        case .events: "Andamentos"
        case .activities: "Atividades"
        case .documents: "Documentos"
        case .financial: "Financeiro"
        }
    }
}

/// Formulários abertos a partir do processo.
enum MatterSheet: Identifiable {
    case edit(MatterEditGroup)
    case activity(type: String, movementId: String?, suggestion: MatterHearingSuggestion?)
    case record
    case movement(MatterMovement?)
    case instance(kind: String)
    case consultation
    case upload
    case link
    case generate
    case attachChild
    case attachParent
    case currentInstance
    case honorary(MatterHonoraryRow?)
    case expense(MatterExpenseRow?)
    /// "Resumir processo" do Assistente.
    case captainSummary

    var id: String {
        switch self {
        case let .edit(g): "edit-\(g.rawValue)"
        case let .activity(type, movementId, _): "activity-\(type)-\(movementId ?? "")"
        case .record: "record"
        case let .movement(m): "movement-\(m?.id ?? "new")"
        case let .instance(kind): "instance-\(kind)"
        case .consultation: "consultation"
        case .upload: "upload"
        case .link: "link"
        case .generate: "generate"
        case .attachChild: "attach-child"
        case .attachParent: "attach-parent"
        case .currentInstance: "current-instance"
        case let .honorary(h): "honorary-\(h?.id ?? "new")"
        case let .expense(e): "expense-\(e?.id ?? "new")"
        case .captainSummary: "captain-summary"
        }
    }
}

/// Ações do processo com confirmação.
private enum MatterAsk: Identifiable {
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

/// Detalhe do processo (`/app/matters/:id`): visão geral, andamentos, atividades, documentos e financeiro.
struct MatterDetailView: View {
    let id: String
    let initialTab: String?
    let movementId: String?

    @Environment(SessionStore.self) var session

    init(id: String, initialTab: String?, movementId: String?) {
        self.id = id
        self.initialTab = initialTab
        self.movementId = movementId
    }

    var body: some View {
        MatterDetailContent(id: id, client: session.client, initialTab: movementId != nil ? "events" : initialTab, movementId: movementId)
            .id("\(id)-\(session.contextVersion)")
    }
}

private struct MatterDetailContent: View {
    let id: String

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(AppRouter.self) var router
    @Environment(\.dismiss) var dismiss

    @State var loader: Loader<MatterOverview>
    @State var tab: MatterTab
    @State var sheet: MatterSheet? = nil
    @State var ask: MatterAsk? = nil
    @State var refreshToken = 0
    @State var activityStatus: String? = nil
    @State var previewer = FilePreviewer()
    @State var busy = false
    @State var showValues = false
    /// Andamento do link ou da notificação: realçado uma vez só; ao voltar à aba, a lista não pula de novo até ele.
    @State var focusMovementId: String?
    @State var activityEvents = ActivityEvents.shared
    @State var stripPositioned = false

    init(id: String, client: APIClient, initialTab: String?, movementId: String?) {
        self.id = id
        _loader = State(initialValue: Loader { try await MattersService(client: client).overview(id) })
        _tab = State(initialValue: MatterTab(param: initialTab))
        _focusMovementId = State(initialValue: movementId)
    }

    private var svc: MattersService { MattersService(client: session.client) }
    private var readOnly: Bool { session.matterReadOnly }

    var body: some View {
        Group {
            switch loader.state {
            case .idle, .loading:
                LoadingStateView(message: "Carregando processo…")
            case let .failed(error):
                if let api = error as? APIError, api.isNotFound || api.isForbidden {
                    OrvyaUnavailableView {
                        Label("Processo não encontrado", systemImage: "questionmark.folder")
                    } description: {
                        Text("Ele pode ter sido excluído ou você não tem acesso a ele.")
                    }
                    .accessibilityIdentifier("matters.detalhe.naoEncontrado")
                } else {
                    ErrorStateView(error: error) { await loader.load() }
                }
            case let .loaded(ov):
                loaded(ov)
            }
        }
        .task {
            if case .idle = loader.state { await loader.load() }
        }
        // Atividade criada, concluída, editada ou excluída (aqui ou no detalhe dela, empilhado nesta folha): os
        // contadores, as próximas atividades e a aba aberta se atualizam.
        .onChange(of: activityEvents.revision) { Task { await refresh() } }
    }

    // MARK: - Conteúdo carregado

    private func loaded(_ ov: MatterOverview) -> some View {
        let m = ov.matter
        return VStack(spacing: 0) {
            tabBar(ov)
            Group {
                switch tab {
                case .data:
                    MatterOverviewTab(overview: ov, refreshToken: refreshToken, open: { sheet = $0 }, select: { t, s in select(t, s) }, refresh: { await refresh() })
                case .events:
                    MatterMovementsTab(matter: m, focusId: focusMovementId, refreshToken: refreshToken, open: { sheet = $0 }, onChanged: { await refreshAndNotify() })
                case .activities:
                    MatterActivitiesTab(matter: m, initialStatus: activityStatus, refreshToken: refreshToken, open: { sheet = $0 })
                case .documents:
                    MatterDocumentsTab(matter: m, refreshToken: refreshToken, open: { sheet = $0 }, onChanged: { await refresh() })
                case .financial:
                    MatterFinancialTab(overview: ov, refreshToken: refreshToken, open: { sheet = $0 }, onChanged: { await refresh() })
                }
            }
            .frame(maxHeight: .infinity)
        }
        // Mesmo fundo das listas agrupadas das abas: a faixa de seções e a barra de navegação não viram uma tira branca.
        .background(Color.orvyaCanvas)
        .navigationTitle(m.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar(ov) }
        .sheet(item: $sheet) { s in sheetView(s, ov) }
        .confirmationDialog(askTitle(m), isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible, presenting: ask) { a in
            Button(askConfirm(a), role: a == .delete ? .destructive : nil) { Task { await perform(a, m) } }
            Button("Cancelar", role: .cancel) {}
        } message: { a in
            Text(askMessage(a, m))
        }
        .navigationDestination(isPresented: $showValues) { MatterValuesView(matterId: m.id) }
        .filePreview(previewer)
        .overlay { if busy { ProgressView().padding(20).orvyaSurface(RoundedRectangle(cornerRadius: 12)) } }
        .onChange(of: tab) { old, _ in
            if old == .events { focusMovementId = nil }
        }
        .accessibilityIdentifier("matters.detalhe")
    }

    /// Seletor das seções: faixa rolável fixa sob a barra de navegação, no mesmo fundo das listas (sem divisória), que
    /// mantém a seção escolhida à vista ao trocar por código (ex.: "Ver todas" da visão geral).
    private func tabBar(_ ov: MatterOverview) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(MatterTab.allCases) { t in
                        tabChip(t, count: tabCount(t, ov))
                            .id(t)
                    }
                }
                .padding(.horizontal, OrvyaLayout.margin)
                .padding(.vertical, 1)
            }
            .scrollIndicators(.hidden)
            .onAppear {
                // Só na primeira vez (seção do link à vista): ao voltar de uma tela empilhada, a faixa fica onde estava.
                guard !stripPositioned else { return }
                stripPositioned = true
                proxy.scrollTo(tab, anchor: .center)
            }
            .onChange(of: tab) { _, t in
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(t, anchor: .center) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Seções do processo")
    }

    private func tabChip(_ t: MatterTab, count: Int?) -> some View {
        let selected = tab == t
        return Button {
            tab = t
        } label: {
            HStack(spacing: 4) {
                Text(t.label)
                if let count {
                    Text(BR.integer(count))
                        .monospacedDigit()
                        .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.graphite)
                }
            }
            // Mesmo peso nas duas situações (o escolhido se distingue pelo azul): a cápsula não alarga ao ser escolhida
            // e a faixa não se desloca a cada toque.
            .font(.orvya(.subheadline, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .foregroundStyle(selected ? Color.white : Color.orvyaInk)
            .background(selected ? Color.buttonPrimary : Color.orvyaSoft, in: Capsule())
            // Toque de 44 pt de altura sem aumentar a cápsula.
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(count.map { "\(t.label), \($0)" } ?? t.label)
        .accessibilityIdentifier("matters.aba.\(t.rawValue)")
    }

    private func tabCount(_ t: MatterTab, _ ov: MatterOverview) -> Int? {
        let n: Int
        switch t {
        case .events: n = ov.movements.total
        case .activities: n = ov.nextActivities.open
        case .documents: n = ov.documents.total
        default: return nil
        }
        return n > 0 ? n : nil
    }

    private func select(_ t: MatterTab, _ status: String?) {
        activityStatus = status
        tab = t
    }

    private func refresh() async {
        await loader.load()
        refreshToken += 1
    }

    /// Depois de uma alteração do processo (dados, importante, situação, vínculo, apensos, andamentos): recarrega o
    /// detalhe e avisa a lista de processos aberta por baixo da folha.
    private func refreshAndNotify() async {
        MatterEvents.shared.changed()
        await refresh()
    }

    // MARK: - Barra de ferramentas

    @ToolbarContentBuilder
    private func toolbar(_ ov: MatterOverview) -> some ToolbarContent {
        let m = ov.matter
        let canChange = m.permissions.canEdit && !readOnly
        ToolbarItemGroup(placement: .topBarTrailing) { Group {
            // Assistente: perguntar sobre o processo (abre o chat com ele citado) e o resumo de resposta única. Fora dos
            // processos em segredo de justiça, que o Assistente não lê.
            if let status = CaptainStore.shared.status, status.isVisible, m.judicialSecrecy != true {
                CaptainDetailMenu {
                    if status.canChat {
                        Button { router.push(.captain(CaptainDraft.matter(id: m.id, title: m.title))) } label: {
                            Label("Conversar sobre o processo", systemImage: "bubble.left.and.text.bubble.right")
                        }
                        .accessibilityIdentifier("captain.processo.perguntar")
                    }
                    if status.canSummarizeMatters {
                        Button { sheet = .captainSummary } label: {
                            Label("Resumir processo", systemImage: "text.alignleft")
                        }
                        .accessibilityIdentifier("captain.processo.resumir")
                    }
                }
            }
            if !readOnly {
                Menu {
                    let types = ["DEADLINE", "HEARING", "TASK", "EVENT"].filter { canCreate($0) }
                    ForEach(types, id: \.self) { t in
                        Button { sheet = .activity(type: t, movementId: nil, suggestion: nil) } label: {
                            Label(MatterActivityLabels.type(t), systemImage: MatterActivityIcons.symbol(t))
                        }
                    }
                    Divider()
                    Button { sheet = .consultation } label: { Label("Atendimento", systemImage: "bubble.left.and.text.bubble.right") }
                    Divider()
                    Button { sheet = .upload } label: { Label("Documento", systemImage: "doc.badge.plus") }
                    Button { sheet = .generate } label: { Label("Gerar documento", systemImage: "doc.text") }
                    if m.isLawsuit && canChange {
                        Divider()
                        Button { sheet = .instance(kind: "APPEAL") } label: { Label("Recurso", systemImage: "arrow.up.forward.square") }
                        Button { sheet = .instance(kind: "INCIDENT") } label: { Label("Desdobramento", systemImage: "arrow.triangle.branch") }
                    }
                } label: {
                    Label("Adicionar ao processo", systemImage: "plus")
                }
                .accessibilityIdentifier("matters.detalhe.adicionar")
            }
            Menu {
                moreMenu(m)
            } label: {
                Label("Mais ações", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("matters.detalhe.mais")
        }.orvyaHeaderTint() }
    }

    @ViewBuilder
    private func moreMenu(_ m: MatterDetail) -> some View {
        let canChange = m.permissions.canEdit && !readOnly
        if canChange {
            Button { Task { await toggleImportant(m) } } label: {
                Label(m.isImportant ? "Desmarcar como importante" : "Marcar como importante", systemImage: m.isImportant ? OrvyaIcon.unimportant : OrvyaIcon.important)
            }
            .accessibilityIdentifier("matters.detalhe.importante")
            Divider()
            Button { sheet = .edit(.process) } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                .accessibilityIdentifier("matters.detalhe.editar")
            Button { if m.isActive { ask = .close } else { Task { await perform(.close, m) } } } label: {
                Label(m.isActive ? "Encerrar" : "Ativar", systemImage: m.isActive ? OrvyaIcon.complete : OrvyaIcon.reopen)
            }
            .accessibilityIdentifier("matters.detalhe.encerrar")
        }
        if m.isLawsuit && canChange {
            Divider()
            if !m.isMonitored || m.monitorStatus == "FAILED" {
                Button { ask = .link } label: { Label(m.isMonitored ? "Tentar vincular novamente" : "Vincular ao tribunal", systemImage: "wifi") }
            }
            if m.isMonitored || m.instances.contains(where: \.isMonitored) {
                Button { ask = .unlink } label: { Label("Desvincular do tribunal", systemImage: "wifi.slash") }
            }
            Button { sheet = .currentInstance } label: { Label("Alterar instância atual", systemImage: "building.columns") }
        }
        if canChange {
            Divider()
            Button { sheet = .attachChild } label: { Label("Apensar outro processo a este", systemImage: "paperclip") }
            if m.parentMatter == nil {
                Button { sheet = .attachParent } label: { Label("Apensar este processo a outro", systemImage: "link") }
            } else {
                Button { Task { await detach(m) } } label: { Label("Desapensar este processo", systemImage: "link.badge.plus") }
            }
        }
        Divider()
        Button { showValues = true } label: { Label("Valores do processo", systemImage: "chart.line.uptrend.xyaxis") }
        Button { download(.report) } label: { Label("Relatório do processo (PDF)", systemImage: "doc.richtext") }
        Button { download(.parties) } label: { Label("Exportar partes (XLSX)", systemImage: "tablecells") }
        if !readOnly && m.permissions.canDelete {
            Divider()
            Button(role: .destructive) { ask = .delete } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                .accessibilityIdentifier("matters.detalhe.excluir")
        }
    }

    private func canCreate(_ type: String) -> Bool {
        guard let t = ActivityType(rawValue: type) else { return false }
        return session.member?.canCreateActivity(t) ?? false
    }

    // MARK: - Formulários

    @ViewBuilder
    private func sheetView(_ s: MatterSheet, _ ov: MatterOverview) -> some View {
        let m = ov.matter
        switch s {
        case let .edit(group):
            MatterFormView(mode: .edit(m, group)) { saved in
                loader.set(ov.replacing(matter: saved))
                Task { await refreshAndNotify() }
            }
        // A atividade e o registro salvos avisam `ActivityEvents`, que já atualiza este processo (e a agenda).
        case let .activity(type, movementId, suggestion):
            MatterActivityFormView(matter: MatterChoice(id: m.id, title: m.title), type: type, movementId: movementId, suggestion: suggestion) {}
        case .record:
            MatterRecordFormView(matter: MatterChoice(id: m.id, title: m.title)) {}
        case let .movement(movement):
            MatterMovementFormView(matter: MatterChoice(id: m.id, title: m.title), movement: movement, instances: m.instances) { _ in
                Task { await refreshAndNotify() }
            }
        case let .instance(kind):
            MatterInstanceFormView(matter: m, kind: kind) { Task { await refresh() } }
        case .consultation:
            MatterConsultationFormView(matter: m) { Task { await refresh() } }
        case .upload:
            MatterUploadFormView(matter: m) { Task { await refresh() } }
        case .link:
            MatterLinkFormView(matter: m) { Task { await refresh() } }
        case .generate:
            MatterGenerateDocumentView(matter: m) { Task { await refresh() } }
        case .attachChild:
            MatterAttachSheet(matter: m, mode: .child) { saved in loader.set(ov.replacing(matter: saved)); Task { await refreshAndNotify() } }
        case .attachParent:
            MatterAttachSheet(matter: m, mode: .parent) { saved in loader.set(ov.replacing(matter: saved)); Task { await refreshAndNotify() } }
        case .currentInstance:
            MatterCurrentInstanceSheet(matter: m) { saved in loader.set(ov.replacing(matter: saved)); Task { await refreshAndNotify() } }
        case let .honorary(row):
            MatterHonoraryFormView(matter: m, honorary: row) { Task { await refresh() } }
        case let .expense(row):
            MatterExpenseFormView(matter: m, expense: row) { Task { await refresh() } }
        case .captainSummary:
            MatterCaptainSummarySheet(matterId: m.id, title: m.title)
        }
    }

    // MARK: - Ações

    private func askTitle(_ m: MatterDetail) -> String {
        switch ask {
        case .close: "Encerrar “\(m.title)”?"
        case .link: "Vincular ao tribunal"
        case .unlink: "Desvincular “\(m.title)” do tribunal?"
        case .delete: "Excluir \(m.title)?"
        case nil: ""
        }
    }

    private func askMessage(_ a: MatterAsk, _ m: MatterDetail) -> String {
        switch a {
        case .close:
            return "O processo será marcado como encerrado. As atividades abertas, incluindo prazos e audiências, continuam pendentes. Honorários com alerta de êxito serão sinalizados aos responsáveis."
        case .link:
            var text = "Os andamentos deste processo passam a ser buscados automaticamente. O monitoramento usa uma vaga por CNJ distinto."
            if let plan = session.me?.plan, let limit = plan.limits.monitoredLawsuits {
                let available = max(0, Int(limit) - plan.usage.monitoredLawsuits)
                text += " Vagas disponíveis: \(available) de \(Int(limit))."
            }
            return text
        case .unlink:
            return "O acompanhamento automático deste processo e de suas instâncias será interrompido. Os andamentos já importados e as atividades cadastradas serão preservados."
        case .delete:
            return (m.cnjFormatted.map { "CNJ \($0). " } ?? "") + MatterDetailTexts.deleteMessage
        }
    }

    private func askConfirm(_ a: MatterAsk) -> String {
        switch a {
        case .close: "Encerrar processo"
        case .link: "Vincular"
        case .unlink: "Desvincular do tribunal"
        case .delete: "Excluir processo"
        }
    }

    private func perform(_ a: MatterAsk, _ m: MatterDetail) async {
        busy = true
        defer { busy = false }
        let svc = svc
        switch a {
        case .close:
            let closing = m.isActive
            if await matterPerform(toasts, success: closing ? "O processo foi encerrado." : "O processo foi ativado.", {
                if closing { _ = try await svc.close(m.id) } else { _ = try await svc.reopen(m.id) }
            }) {
                MatterEvents.shared.changed()
            }
            await refresh()
        case .link:
            do {
                let r = try await svc.linkCourt(m.id)
                if r.monitorStatus == "SUSPENDED" {
                    toasts.info("O monitoramento está suspenso pela cota e será retomado quando houver vaga.")
                } else if r.monitorStatus == "FAILED" {
                    toasts.info("Processo não localizado no tribunal. O vínculo foi registrado com falha de conexão.")
                } else {
                    toasts.success("Monitoramento ativado. A primeira coleta ocorrerá em segundo plano.")
                }
                MatterEvents.shared.changed()
            } catch {
                toasts.error(error)
            }
            await session.refresh()
            await refresh()
        case .unlink:
            if await matterPerform(toasts, success: "Acompanhamento automático interrompido.", { _ = try await svc.unlinkCourt(m.id) }) {
                MatterEvents.shared.changed()
            }
            await session.refresh()
            await refresh()
        case .delete:
            if await matterPerform(toasts, success: "O processo foi excluído.", { try await svc.delete(m.id) }) {
                // A lista por baixo da folha tira o processo excluído.
                MatterEvents.shared.changed()
                dismiss()
            }
        }
    }

    private func toggleImportant(_ m: MatterDetail) async {
        let svc = svc
        let marking = !m.isImportant
        if await matterPerform(toasts, success: marking ? "Processo marcado como importante." : "Marca de importante removida.", {
            try await svc.setImportant(m.id, marking)
        }) {
            MatterEvents.shared.changed()
        }
        await refresh()
    }

    private func detach(_ m: MatterDetail) async {
        let svc = svc
        busy = true
        defer { busy = false }
        if await matterPerform(toasts, success: "Processo desapensado.", { _ = try await svc.detach(m.id) }) {
            MatterEvents.shared.changed()
        }
        await refresh()
    }

    private enum Download { case report, parties }

    private func download(_ kind: Download) {
        let svc = svc
        let id = id
        Task {
            await previewer.open({
                switch kind {
                case .report: return try await svc.report(id)
                case .parties: return try await svc.exportParties(id)
                }
            }, toasts: toasts)
        }
    }
}

/// Ícones dos tipos de atividade: os mesmos da agenda e das listas de atividades (tarefa com a lista, não com o ✓ de
/// concluir; registro com o documento).
enum MatterActivityIcons {
    static func symbol(_ type: String) -> String {
        switch type {
        case "DEADLINE": "hourglass"
        case "HEARING": "building.columns"
        case "TASK": "checklist"
        case "EVENT": "calendar"
        case "RECORD": "doc.text"
        default: "circle"
        }
    }
}
