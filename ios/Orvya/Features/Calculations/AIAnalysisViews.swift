import OrvyaKit
import SwiftUI

// Análise com IA: escolher o item (processo, documento, publicação ou andamento), ver as tarefas com a análise mais
// recente de cada uma, pedir, acompanhar (consulta a cada 2 s), avaliar, refazer, publicar a explicação ao cliente e
// salvar a minuta. Créditos só para leitura: o app não vende créditos (App Review 3.1.1).

/// Item analisado, com o rótulo para a tela.
struct AISubjectRef: Hashable, Sendable {
    let kind: AISubjectKind
    let id: String
    let title: String
}

/// Entrada da Análise com IA no app (aba Menu).
struct AIAnalysisListView: View {
    @Environment(SessionStore.self) private var session
    @State private var subjectKind: AISubjectKind = .matter
    @State private var matter: SuggestOption?
    @State private var subject: AISubjectRef?
    @State private var settings: AIOfficeSettings?
    @State private var pickingSubject = false

    init() {}

    private var enabled: Bool { session.me?.flag("aiAnalysis") == true }
    private var canPublications: Bool { session.me?.feature("publications") == true && session.member?.can(.publicationsAccess) == true }
    private var kinds: [AISubjectKind] { AISubjectKind.allCases.filter { $0 != .publication || canPublications } }

    var body: some View {
        Group {
            if !enabled {
                OrvyaUnavailableView {
                    Label("Análise com IA indisponível", systemImage: "sparkles")
                } description: {
                    Text("A análise com IA ainda não está disponível para este escritório.")
                }
                .accessibilityIdentifier("ai.indisponivel")
            } else {
                List {
                    Group {
                        Section {
                            Picker("Analisar", selection: $subjectKind) {
                                ForEach(kinds) { k in Text(k.label).tag(k) }
                            }
                            .accessibilityIdentifier("ai.tipo")
                            switch subjectKind {
                            case .matter:
                                EntityPicker(title: "Processo", type: .matter, selection: Binding(get: { matter }, set: { option in
                                    matter = option
                                    subject = option.map { AISubjectRef(kind: .matter, id: $0.id, title: $0.label) }
                                }), placeholder: "Escolher processo")
                            case .movement:
                                EntityPicker(title: "Processo", type: .matter, selection: Binding(get: { matter }, set: { option in
                                    matter = option
                                    subject = nil
                                }), placeholder: "Escolher processo")
                                if matter != nil {
                                    Button { pickingSubject = true } label: {
                                        LabeledContent("Andamento") { Text(subject?.title ?? "Escolher andamento").foregroundStyle(subject == nil ? Color.secondary : Color.orvyaInk) }
                                    }
                                    .foregroundStyle(Color.orvyaInk)
                                }
                            case .document, .publication:
                                Button { pickingSubject = true } label: {
                                    LabeledContent(subjectKind.label) { Text(subject?.title ?? "Escolher").foregroundStyle(subject == nil ? Color.secondary : Color.orvyaInk).lineLimit(1) }
                                }
                                .foregroundStyle(Color.orvyaInk)
                                .accessibilityIdentifier("ai.item")
                            }
                        } footer: {
                            if let settings, settings.offered {
                                Text("Ao pedir uma análise, os dados são enviados para \(settings.providerText). Confira o resultado antes de usá-lo.")
                            }
                        }
                        if let subject {
                            Section("Tarefas") {
                                ForEach(subject.kind.kinds) { kind in
                                    NavigationLink {
                                        AITaskView(kind: kind, subject: subject)
                                    } label: {
                                        AITaskRow(kind: kind, subject: subject)
                                    }
                                    .accessibilityIdentifier("ai.tarefa.\(kind.rawValue)")
                                }
                            }
                            .id(subject)
                        }
                        if session.me?.flag("aiCredits") == true {
                            Section {
                                NavigationLink { AICreditsView() } label: { Label("Créditos de IA", systemImage: "creditcard") }
                                    .accessibilityIdentifier("ai.creditos")
                            }
                        }
                    }
                    .orvyaRowDividers()
                }
                .orvyaCanvas()
                .accessibilityIdentifier("ai.lista")
                .onChange(of: subjectKind) { _, _ in
                    subject = nil
                    if subjectKind == .matter, let matter { subject = AISubjectRef(kind: .matter, id: matter.id, title: matter.label) }
                }
                .sheet(isPresented: $pickingSubject) {
                    NavigationStack {
                        AISubjectSearchView(kind: subjectKind, matterId: matter?.id) { item in
                            subject = AISubjectRef(kind: item.kind, id: item.id, title: item.title)
                            pickingSubject = false
                        }
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { pickingSubject = false } }.orvyaHeaderTint() } }
                    }
                }
            }
        }
        .navigationTitle("Análise com IA")
        .task { if enabled { settings = try? await AIAnalysisService(client: session.client).officeSettings() } }
    }
}

/// Linha da tarefa com a situação da análise mais recente do item.
struct AITaskRow: View {
    let kind: AIKind
    let subject: AISubjectRef

    @Environment(SessionStore.self) private var session
    @State private var latest: AILatest?
    @State private var failed = false

    init(kind: AIKind, subject: AISubjectRef) {
        self.kind = kind
        self.subject = subject
    }

    var body: some View {
        HStack {
            Label(kind.label, systemImage: icon)
            Spacer()
            if let a = latest?.analysis {
                AIStatusBadge(analysis: a)
            } else if latest?.blockedReason != nil {
                StatusBadge(text: "Bloqueada", tone: .neutral)
            } else if failed {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary).accessibilityLabel("Erro ao consultar")
            }
        }
        .task {
            do {
                latest = try await AIAnalysisService(client: session.client).latest(kind: kind, subjectId: subject.id)
            } catch {
                failed = true
            }
        }
    }

    private var icon: String {
        switch kind {
        case .publication: "newspaper"
        case .matterSummary: "text.alignleft"
        case .movementClient: "person.bubble"
        case .document: "doc.text.magnifyingglass"
        case .draft: "square.and.pencil"
        case .documentReview: "checklist"
        case .caseLaw: "building.columns"
        }
    }
}

struct AIStatusBadge: View {
    let analysis: AIAnalysis

    var body: some View {
        switch analysis.status {
        case .queued, .running: StatusBadge(text: "Analisando", tone: .ai)
        case .failed: StatusBadge(text: "Não concluída", tone: .danger)
        case .done: StatusBadge(text: analysis.stale ? "Desatualizada" : "Pronta", tone: analysis.stale ? .warning : .success)
        }
    }
}

/// Busca de documento, publicação ou andamento para analisar.
struct AISubjectSearchView: View {
    let kind: AISubjectKind
    let matterId: String?
    let onSelect: (AISubjectItem) -> Void

    @Environment(SessionStore.self) private var session
    @State private var query = ""
    @State private var items: [AISubjectItem] = []
    @State private var error: Error?
    /// Começa carregando: sem isso, "Nenhum resultado" piscava antes da primeira busca.
    @State private var loading = true

    init(kind: AISubjectKind, matterId: String?, onSelect: @escaping (AISubjectItem) -> Void) {
        self.kind = kind
        self.matterId = matterId
        self.onSelect = onSelect
    }

    var body: some View {
        List {
            Group {
                ForEach(items) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).foregroundStyle(item.readable ? Color.orvyaInk : Color.secondary)
                            if let s = item.subtitle { Text(s).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(2) }
                            if !item.readable { Text("A IA lê PDF, Word, texto e documentos do Orvya.").font(.orvya(.caption2)).foregroundStyle(.secondary) }
                        }
                    }
                    .disabled(!item.readable)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .overlay {
            // Estados fora das linhas, como na busca do `EntityPicker`: dentro do List viravam uma linha com fundo.
            if let error {
                ErrorStateView(error: error) { await search() }
            } else if items.isEmpty {
                if loading {
                    ProgressView()
                } else {
                    EmptyStateView(title: "Nenhum resultado", systemImage: "magnifyingglass")
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar \(kind.label.lowercased())")
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(kind.label)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: query) {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            await search()
        }
    }

    private func search() async {
        loading = true
        defer { loading = false }
        let svc = AIAnalysisService(client: session.client)
        do {
            switch kind {
            case .document: items = try await svc.documents(query: query)
            case .publication: items = try await svc.publications(query: query)
            case .movement:
                guard let matterId else { items = []; return }
                items = try await svc.movements(matterId: matterId, query: query)
            case .matter:
                items = try await LookupService(client: session.client).suggest(.matter, query: query, limit: 20).map {
                    AISubjectItem(id: $0.id, kind: .matter, title: $0.label, subtitle: $0.sublabel)
                }
            }
            error = nil
        } catch APIError.cancelled {
        } catch {
            items = []
            self.error = error
        }
    }
}

// MARK: - Tarefa de um item

/// A análise de uma tarefa num item: pedir, acompanhar e usar o resultado.
struct AITaskView: View {
    let kind: AIKind
    let subject: AISubjectRef

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var latest: AILatest?
    @State private var loadError: Error?
    @State private var runner = ActionRunner()
    @State private var credits: AICreditsSummary?
    @State private var pollTick = 0
    @State private var showForm = false

    init(kind: AIKind, subject: AISubjectRef) {
        self.kind = kind
        self.subject = subject
    }

    private var service: AIAnalysisService { AIAnalysisService(client: session.client) }
    private var analysis: AIAnalysis? { latest?.analysis }

    private var refreshAction: (() async -> Void)? {
        guard latest?.blockedReason == nil else { return nil }
        return { await refresh() }
    }

    private var newAction: (() -> Void)? {
        guard kind.isSnapshot, latest?.blockedReason == nil else { return nil }
        return { showForm = true }
    }

    var body: some View {
        List {
            Group {
                Section { Text(subject.title).font(.orvya(.headline)) } header: { Text(subject.kind.label) }
                if let loadError, latest == nil {
                    ErrorStateView(error: loadError) { await load() }
                } else if latest == nil {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if let reason = latest?.blockedReason, analysis == nil {
                    Section { Label(reason, systemImage: "nosign").foregroundStyle(.secondary) }
                } else if let a = analysis, !showForm {
                    AIAnalysisContent(analysis: a, blockedReason: latest?.blockedReason, onChange: { latest = AILatest(analysis: $0, blockedReason: latest?.blockedReason) },
                                      onRefresh: refreshAction, onNew: newAction)
                } else {
                    startSection
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(kind.label)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(runner.isRunning)
        .task {
            await load()
            if session.me?.flag("aiCredits") == true { credits = try? await service.credits() }
        }
        .task(id: "\(analysis?.id ?? "")-\(analysis?.status.rawValue ?? "")-\(pollTick)") {
            guard analysis?.isPending == true else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            await load()
            pollTick += 1
            if analysis?.isPending == false, session.me?.flag("aiCredits") == true { credits = try? await service.credits() }
        }
        .refreshable { await load() }
        .accessibilityIdentifier("ai.tarefa")
    }

    @ViewBuilder
    private var startSection: some View {
        switch kind {
        case .draft:
            AIDraftForm(matterId: subject.id, initial: analysis?.options, running: runner.isRunning, costText: costText) { options in
                await start(refresh: true, options: options)
            }
            if analysis?.status == .done {
                Section { Button("Ver a última minuta") { showForm = false } }
            }
        case .caseLaw:
            AICaseLawForm(initial: analysis?.question, running: runner.isRunning, costText: costText) { question in
                await start(refresh: true, options: .init(question: question))
            }
            if analysis?.status == .done {
                Section { Button("Ver a última pesquisa") { showForm = false } }
            }
        default:
            Section {
                Text(intro).font(.orvya(.subheadline)).foregroundStyle(.secondary)
                Text("Costuma levar de alguns segundos a um minuto.").font(.orvya(.footnote)).foregroundStyle(.secondary)
                if let costText { Text(costText).font(.orvya(.footnote)).foregroundStyle(.secondary) }
                Button {
                    Task { await start(refresh: false, options: nil) }
                } label: {
                    HStack { Label(startLabel, systemImage: "sparkles"); if runner.isRunning { Spacer(); ProgressView() } }
                }
                .tint(Color.aiViolet)
                .accessibilityIdentifier("ai.analisar")
            }
        }
    }

    private var intro: String {
        switch kind {
        case .publication: "Resumo, providência e prazo sugerido, para você conferir."
        case .matterSummary: "Linha do tempo e pontos de atenção, a partir do cadastro, dos andamentos e das publicações."
        case .movementClient: "A IA escreve em linguagem simples; você revisa e decide se publica no Portal do Cliente."
        case .document: "Resumo, partes, valores, datas e pontos de atenção, com o trecho e a página de cada informação."
        case .documentReview: "Pontos a corrigir, pedidos e fundamentos, datas, valores, partes, citações e linguagem, com o trecho de cada apontamento."
        case .draft, .caseLaw: ""
        }
    }

    private var startLabel: String {
        switch kind {
        case .matterSummary: "Gerar resumo com IA"
        case .movementClient: "Explicar com IA"
        case .document: "Começar leitura"
        case .documentReview: "Começar revisão"
        default: "Analisar com IA"
        }
    }

    /// Custo da tarefa e saldo, com a cobrança por créditos ligada.
    private var costText: String? {
        guard let credits, credits.active, let cost = credits.cost(for: kind) else { return nil }
        return "Usa \(cost.text) · saldo de \(AICredits.text(credits.balance))"
    }

    private func load() async {
        do {
            latest = try await service.latest(kind: kind, subjectId: subject.id)
            loadError = nil
        } catch APIError.cancelled {
        } catch {
            if latest == nil { loadError = error } else { toasts.error(error) }
        }
    }

    private func start(refresh: Bool, options: AIAnalysisService.Options?) async {
        var result: AIAnalysis?
        let svc = service
        let k = kind
        let id = subject.id
        let ok = await runner.run { _ in result = try await svc.request(kind: k, subjectId: id, refresh: refresh, options: options) }
        if ok, let result {
            latest = AILatest(analysis: result, blockedReason: latest?.blockedReason)
            showForm = false
            if session.me?.flag("aiCredits") == true { credits = try? await svc.credits() }
        } else if let e = runner.error {
            toasts.error(e)
        }
    }

    private func refresh() async {
        if kind.isSnapshot {
            showForm = true
        } else {
            await start(refresh: true, options: nil)
        }
    }
}

/// Rota `/app/ai-analysis/{id}`: uma análise específica, acompanhada até terminar.
struct AIAnalysisDetailView: View {
    let id: String

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var analysis: AIAnalysis?
    @State private var loadError: Error?
    @State private var pollTick = 0

    init(id: String) { self.id = id }

    var body: some View {
        Group {
            if session.me?.flag("aiAnalysis") != true {
                EmptyStateView(title: "Análise com IA indisponível", message: "A análise com IA ainda não está disponível para este escritório.", systemImage: "sparkles")
            } else if let analysis {
                List {
                    Group {
                        AIAnalysisContent(analysis: analysis, blockedReason: nil, onChange: { self.analysis = $0 }, onRefresh: nil, onNew: nil)
                    }
                    .orvyaRowDividers()
                }
                .orvyaCanvas()
                .refreshable { await load() }
            } else if let loadError {
                ErrorStateView(error: loadError) { await load() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(analysis?.kind.label ?? "Análise com IA")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .task(id: "\(analysis?.status.rawValue ?? "")-\(pollTick)") {
            guard analysis?.isPending == true else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            await load()
            pollTick += 1
        }
        .accessibilityIdentifier("ai.detalhe")
    }

    private func load() async {
        do {
            analysis = try await AIAnalysisService(client: session.client).get(id)
            loadError = nil
        } catch APIError.cancelled {
        } catch {
            if analysis == nil { loadError = error } else { toasts.error(error) }
        }
    }
}

// MARK: - Conteúdo da análise

/// Situação e resultado da análise, com avaliação, aviso de IA e as ações de cada tarefa.
struct AIAnalysisContent: View {
    let analysis: AIAnalysis
    let blockedReason: String?
    let onChange: (AIAnalysis) -> Void
    let onRefresh: (() async -> Void)?
    let onNew: (() -> Void)?

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var runner = ActionRunner()
    @State private var clientText: String?
    @State private var confirmPublish = false
    @State private var savedDocumentId: String?

    init(analysis: AIAnalysis, blockedReason: String?, onChange: @escaping (AIAnalysis) -> Void, onRefresh: (() async -> Void)?, onNew: (() -> Void)?) {
        self.analysis = analysis
        self.blockedReason = blockedReason
        self.onChange = onChange
        self.onRefresh = onRefresh
        self.onNew = onNew
    }

    private var service: AIAnalysisService { AIAnalysisService(client: session.client) }

    var body: some View {
        if let blockedReason {
            Section { Label(blockedReason, systemImage: "nosign").foregroundStyle(.secondary) }
        }
        switch analysis.status {
        case .queued, .running:
            Section {
                HStack(spacing: 12) {
                    ProgressView().tint(Color.aiViolet)
                    VStack(alignment: .leading) {
                        Text("\(pendingLabel)…").font(.orvya(.subheadline, weight: .semibold)).foregroundStyle(Color.aiViolet)
                        Text("Costuma levar de alguns segundos a um minuto.").font(.orvya(.footnote)).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("ai.analisando")
            }
        case .failed:
            Section {
                Label(analysis.errorMessage ?? "Tente de novo em instantes.", systemImage: "xmark.octagon").foregroundStyle(Color.statusDanger)
                if let onRefresh {
                    Button("Tentar de novo") { Task { await onRefresh() } }
                } else if let onNew {
                    Button("Tentar de novo") { onNew() }
                }
            } header: {
                Text("A análise não foi concluída")
            }
        case .done:
            if analysis.stale {
                Section {
                    Label(analysis.kind == .movementClient ? "O andamento mudou depois desta explicação" : "O item mudou depois desta análise", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.statusWarning)
                    if let onRefresh { Button(analysis.kind == .movementClient ? "Explicar de novo" : "Atualizar análise") { Task { await onRefresh() } } }
                }
            }
            result
            Section {
                HStack {
                    Label("Gerado por IA\(analysis.finishedAt.map { " em \(BR.dateTime($0, timeZone: session.me?.timeZone ?? .saoPaulo))" } ?? "").\(analysis.creditsCharged > 0 ? " Usou \(AICredits.text(analysis.creditsCharged))." : "")", systemImage: "sparkles")
                        .font(.orvya(.caption))
                        .foregroundStyle(.secondary)
                    Spacer()
                    feedbackButton("UP", "hand.thumbsup", "A análise foi útil")
                    feedbackButton("DOWN", "hand.thumbsdown", "A análise não ajudou")
                }
                if let onNew {
                    Button(analysis.kind == .draft ? "Nova minuta" : "Nova pesquisa") { onNew() }
                } else if let onRefresh, !analysis.stale {
                    Button(refreshLabel) { Task { await onRefresh() } }
                        .accessibilityIdentifier("ai.refazer")
                }
            }
        }
    }

    private var pendingLabel: String {
        switch analysis.kind {
        case .publication: "Analisando a publicação com IA"
        case .matterSummary: "Resumindo o processo com IA"
        case .movementClient: "Explicando o andamento com IA"
        case .document: "Lendo o documento com IA"
        case .documentReview: "Revisando a peça com IA"
        case .draft: "Escrevendo a minuta com IA"
        case .caseLaw: "Pesquisando a jurisprudência com IA"
        }
    }

    private var refreshLabel: String {
        switch analysis.kind {
        case .document: "Ler de novo"
        case .documentReview: "Revisar de novo"
        case .movementClient: "Gerar outra"
        default: "Atualizar"
        }
    }

    private func feedbackButton(_ value: String, _ icon: String, _ label: String) -> some View {
        let on = analysis.feedback == value
        return Button {
            Task { await sendFeedback(on ? nil : value) }
        } label: {
            Image(systemName: on ? icon + ".fill" : icon).orvyaActionIcon()
                .foregroundStyle(on ? Color.aiViolet : .secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func sendFeedback(_ value: String?) async {
        var updated: AIAnalysis?
        let svc = service
        let id = analysis.id
        let ok = await runner.run { _ in updated = try await svc.feedback(id, value: value) }
        if ok, let updated {
            onChange(updated)
            if updated.feedback != nil { toasts.success("Obrigado pela avaliação.") }
        } else if let e = runner.error {
            toasts.error(e)
        }
    }

    @ViewBuilder
    private var result: some View {
        switch analysis.kind {
        case .publication:
            if let r = analysis.publication { publicationResult(r) }
        case .matterSummary:
            if let r = analysis.matterSummary { summaryResult(r) }
        case .movementClient:
            movementResult
        case .document, .documentReview, .caseLaw:
            if let r = analysis.documentResult { sectionsResult(r) }
        case .draft:
            if let r = analysis.draft { draftResult(r) }
        }
    }

    @ViewBuilder
    private func publicationResult(_ r: AIPublicationResult) -> some View {
        Section {
            HStack {
                if let u = r.urgency { StatusBadge(text: "Urgência \(AILevel.label(u).lowercased())", tone: u == "ALTA" ? .danger : u == "MEDIA" ? .warning : .neutral) }
                if let c = r.confidence { StatusBadge(text: "Confiança \(AILevel.label(c).lowercased())", tone: c == "ALTA" ? .success : .warning) }
            }
            if !r.actDescription.isEmpty { Text(r.actDescription) }
            if !r.summary.isEmpty { Text(r.summary) }
            if !r.action.isEmpty { Text("**Providência:** \(r.action)") }
            if let d = r.deadlineText { InfoRow(label: "Prazo sugerido", value: d) }
            if let h = r.hearingText { InfoRow(label: "Audiência", value: h) }
        } header: {
            Text(r.actLabel.isEmpty ? "Análise com IA" : r.actLabel)
        }
        if !r.suggestions.isEmpty {
            Section("Sugestões para a agenda") {
                ForEach(Array(r.suggestions.enumerated()), id: \.offset) { _, s in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(s.title)\(s.dueDate.map { " · vence em \(BR.date($0))" } ?? s.startAt.map { " · \(BR.dateTime($0, timeZone: session.me?.timeZone ?? .saoPaulo))" } ?? "")")
                        if let reason = s.reason { Text(reason).font(.orvya(.caption)).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        listSection("Pontos de atenção", r.attention)
        notesSection(r.notes)
    }

    @ViewBuilder
    private func summaryResult(_ r: AIMatterSummaryResult) -> some View {
        Section("Resumo") {
            if !r.summary.isEmpty { Text(r.summary) }
            if !r.current.isEmpty { Text("**Situação atual:** \(r.current)") }
        }
        if !r.timeline.isEmpty {
            Section("Linha do tempo") {
                ForEach(Array(r.timeline.enumerated()), id: \.offset) { _, t in
                    HStack(alignment: .firstTextBaseline) {
                        Text(t.date.map { BR.date($0) } ?? "Sem data").font(.orvya(.caption).monospacedDigit()).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
                        Text(t.event)
                    }
                }
            }
        }
        listSection("Próximos passos", r.nextSteps)
        listSection("Pontos de atenção", r.attention)
        notesSection(r.notes)
    }

    @ViewBuilder
    private var movementResult: some View {
        let r = analysis.movement
        let value = clientText ?? analysis.clientText ?? r?.text ?? ""
        let published = analysis.publishedAt != nil
        if let at = analysis.publishedAt {
            Section {
                Label("Publicada no Portal do Cliente em \(BR.dateTime(at, timeZone: session.me?.timeZone ?? .saoPaulo))\(analysis.publishedByName.map { ", por \($0)" } ?? ""). As alterações salvas aparecem para o cliente.", systemImage: "checkmark.seal")
                    .foregroundStyle(Color.statusSuccess)
                    .font(.orvya(.footnote))
            }
        }
        if let note = r?.internalNote, !note.isEmpty {
            Section("Antes de publicar") { Text(note).foregroundStyle(Color.statusWarning) }
        }
        Section {
            TextField("Explicação para o cliente", text: Binding(get: { value }, set: { clientText = String($0.prefix(3000)) }), axis: .vertical)
                .lineLimit(5...14)
                .disabled(!analysis.canPublish)
                .accessibilityIdentifier("ai.textoCliente")
            if analysis.canPublish {
                if !published {
                    Button("Salvar rascunho") { Task { await saveClientText(value, publish: false) } }
                        .disabled(value.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Button(published ? "Salvar no portal" : "Publicar no portal") {
                    if published { Task { await saveClientText(value, publish: true) } } else { confirmPublish = true }
                }
                .disabled(value.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("ai.publicar")
                if published {
                    Button("Tirar do portal", role: .destructive) { Task { await unpublish() } }
                }
            }
        } header: {
            Text("Explicação para o cliente")
        } footer: {
            Text(analysis.canPublish ? "O cliente vê exatamente este texto. \(BR.integer(value.count)) de 3.000 caracteres." : "Só quem pode editar o processo publica a explicação no portal.")
        }
        .confirmationDialog("Publicar no Portal do Cliente?", isPresented: $confirmPublish, titleVisibility: .visible) {
            Button("Publicar") { Task { await saveClientText(value, publish: true) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O cliente passa a ver esta explicação no portal. O texto original do andamento continua como está.")
        }
        notesSection(r?.notes ?? [])
    }

    @ViewBuilder
    private func sectionsResult(_ r: AISectionsResult) -> some View {
        if let q = analysis.question { Section { Text("Pergunta: \(q)").foregroundStyle(.secondary) } }
        ForEach(Array(r.sections.enumerated()), id: \.offset) { _, s in
            Section(s.title) {
                ForEach(Array(s.parts.enumerated()), id: \.offset) { _, p in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p.text).textSelection(.enabled)
                        if !p.citations.isEmpty {
                            ForEach(Array(p.citations.enumerated()), id: \.offset) { _, c in
                                citation(c)
                            }
                        }
                    }
                }
            }
        }
        if r.citedParts == 0 && analysis.kind != .caseLaw {
            Section { Text("A análise não trouxe citações: confira cada informação no documento.").font(.orvya(.footnote)).foregroundStyle(.secondary) }
        }
        flagsSection(r.flags)
        if !r.sources.isEmpty {
            Section("Fontes oficiais consultadas") {
                ForEach(r.sources, id: \.url) { s in
                    if let url = URL(string: s.url) { Link(s.title, destination: url) }
                }
            }
        }
        notesSection(r.notes)
    }

    @ViewBuilder
    private func citation(_ c: AICitation) -> some View {
        if let s = c.url, let url = URL(string: s) {
            Link(destination: url) {
                Label("\(c.title.map { "\($0): " } ?? "")“\(c.quote)”", systemImage: "link").font(.orvya(.caption))
            }
        } else {
            Label("\(c.label): “\(c.quote)”", systemImage: "quote.opening").font(.orvya(.caption)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func draftResult(_ r: AIDraftResult) -> some View {
        if r.savedDocumentId != nil || savedDocumentId != nil {
            Section {
                Label("Minuta salva nos documentos do processo. Edite e exporte em Word ou PDF pelo documento.", systemImage: "checkmark.seal").foregroundStyle(Color.statusSuccess)
                if let docId = savedDocumentId ?? r.savedDocumentId {
                    RouteLink(AppRoute.document(id: docId)) { Label("Abrir documento", systemImage: "doc") }
                }
            }
        }
        if !r.remarks.isEmpty { Section("Observações para o advogado") { Text(r.remarks) } }
        Section(r.title.isEmpty ? "Minuta" : r.title) {
            Text(AIText.plain(r.html)).textSelection(.enabled)
        }
        listSection("Para completar ou conferir", r.pending)
        flagsSection(r.flags)
        notesSection(r.notes)
        if r.savedDocumentId == nil && savedDocumentId == nil && session.me?.isReadOnly != true {
            Section {
                Button {
                    Task { await saveDraft() }
                } label: {
                    HStack { Label("Salvar como documento do processo", systemImage: "folder.badge.plus"); if runner.isRunning { Spacer(); ProgressView() } }
                }
                .accessibilityIdentifier("ai.salvarMinuta")
            }
        }
    }

    @ViewBuilder
    private func flagsSection(_ flags: [AICaseLawFlag]) -> some View {
        if !flags.isEmpty {
            Section {
                ForEach(flags, id: \.text) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.text)
                        Text("\(f.kindLabel)\(f.court.map { " · \($0)" } ?? "")").font(.orvya(.caption)).foregroundStyle(.secondary)
                        if let s = f.searchURL, let url = URL(string: s) { Link("Pesquisar no tribunal", destination: url).font(.orvya(.caption)) }
                    }
                }
            } header: {
                Text("Citações a conferir")
            } footer: {
                Text("O formato certo não garante que o julgado exista ou diga o que o texto afirma: confira cada um no inteiro teor.")
            }
        }
    }

    @ViewBuilder
    private func listSection(_ title: String, _ items: [String]) -> some View {
        if !items.isEmpty {
            Section(title) { ForEach(Array(items.enumerated()), id: \.offset) { _, i in Text("• \(i)") } }
        }
    }

    @ViewBuilder
    private func notesSection(_ notes: [String]) -> some View {
        if !notes.isEmpty {
            Section("Limites desta análise") { ForEach(notes, id: \.self) { Text($0).font(.orvya(.footnote)) } }
        }
    }

    private func saveClientText(_ text: String, publish: Bool) async {
        let wasPublished = analysis.publishedAt != nil
        var updated: AIAnalysis?
        let svc = service
        let id = analysis.id
        let ok = await runner.run { _ in updated = try await svc.saveClientText(id, text: text, publish: publish || wasPublished) }
        if ok, let updated {
            onChange(updated)
            clientText = nil
            toasts.success(publish && !wasPublished ? "Explicação publicada no Portal do Cliente." : wasPublished ? "Explicação atualizada no portal." : "Rascunho salvo.")
        } else if let e = runner.error {
            toasts.error(e)
        }
    }

    private func unpublish() async {
        var updated: AIAnalysis?
        let svc = service
        let id = analysis.id
        let ok = await runner.run { _ in updated = try await svc.unpublish(id) }
        if ok, let updated {
            onChange(updated)
            toasts.success("Explicação retirada do portal.")
        } else if let e = runner.error {
            toasts.error(e)
        }
    }

    private func saveDraft() async {
        var saved: AIDraftSaved?
        let svc = service
        let id = analysis.id
        let ok = await runner.run { _ in saved = try await svc.saveDraftDocument(id) }
        if ok, let saved {
            savedDocumentId = saved.document.id
            onChange(saved.analysis)
            toasts.success("Minuta salva nos documentos do processo.")
        } else if let e = runner.error {
            toasts.error(e)
        }
    }
}

// MARK: - Formulários da minuta e da pesquisa

struct AIDraftForm: View {
    let matterId: String
    let initial: JSONValue?
    let running: Bool
    let costText: String?
    let onGenerate: (AIAnalysisService.Options) async -> Void

    @Environment(SessionStore.self) private var session
    @State private var type = ""
    @State private var instructions = ""
    @State private var documentIds: [String] = []
    @State private var templateId = ""
    @State private var documents: [AISubjectItem]?
    @State private var templates: [AIAnalysisService.Template] = []
    @State private var typeError: String?
    @State private var loaded = false

    init(matterId: String, initial: JSONValue?, running: Bool, costText: String?, onGenerate: @escaping (AIAnalysisService.Options) async -> Void) {
        self.matterId = matterId
        self.initial = initial
        self.running = running
        self.costText = costText
        self.onGenerate = onGenerate
    }

    var body: some View {
        Section {
            Picker("Tipo de documento", selection: $type) {
                Text("Escolha").tag("")
                ForEach(AIDraftTypes.all, id: \.value) { t in Text(t.label).tag(t.value) }
            }
            .accessibilityIdentifier("ai.minuta.tipo")
            if let typeError { FieldErrorText(message: typeError) }
            TextField("Orientações para a minuta", text: Binding(get: { instructions }, set: { instructions = String($0.prefix(4000)) }), axis: .vertical)
                .lineLimit(4...10)
            Picker("Modelo do escritório", selection: $templateId) {
                Text("Nenhum").tag("")
                ForEach(templates) { t in Text(t.title).tag(t.id) }
            }
        } header: {
            Text("Minuta com IA")
        } footer: {
            Text("Teses, pedidos, fatos a destacar, o que rebater. A IA não cita jurisprudência: deixa [inserir precedente] no lugar.")
        }
        Section {
            if let documents {
                let readable = documents.filter(\.readable)
                if readable.isEmpty {
                    Text("Nenhum documento em PDF, Word ou texto neste processo.").foregroundStyle(.secondary)
                }
                ForEach(readable) { d in
                    Toggle(d.title, isOn: Binding(get: { documentIds.contains(d.id) }, set: { on in
                        if on { if documentIds.count < AIDraftTypes.maxDocuments { documentIds.append(d.id) } } else { documentIds.removeAll { $0 == d.id } }
                    }))
                    .disabled(!documentIds.contains(d.id) && documentIds.count >= AIDraftTypes.maxDocuments)
                }
            } else {
                ProgressView()
            }
        } header: {
            Text("Documentos do processo para a IA ler (até \(AIDraftTypes.maxDocuments))")
        }
        Section {
            if let costText { Text(costText).font(.orvya(.footnote)).foregroundStyle(.secondary) }
            Button {
                guard !type.isEmpty else { typeError = "Escolha o tipo de documento."; return }
                typeError = nil
                Task { await onGenerate(.init(type: type, instructions: instructions, documentIds: documentIds, templateId: templateId.isEmpty ? nil : templateId)) }
            } label: {
                HStack { Label("Gerar minuta", systemImage: "sparkles"); if running { Spacer(); ProgressView() } }
            }
            .tint(Color.aiViolet)
            .disabled(running)
            .accessibilityIdentifier("ai.minuta.gerar")
        }
        .task {
            guard !loaded else { return }
            loaded = true
            if let o = initial {
                type = o["type"]?.stringValue ?? ""
                instructions = o["instructions"]?.stringValue ?? ""
                documentIds = (o["documentIds"]?.arrayValue ?? []).compactMap(\.stringValue)
                templateId = o["templateId"]?.stringValue ?? ""
            }
            let svc = AIAnalysisService(client: session.client)
            documents = (try? await svc.documents(query: nil, matterId: matterId, limit: 100)) ?? []
            templates = (try? await svc.templates()) ?? []
        }
    }
}

struct AICaseLawForm: View {
    let initial: String?
    let running: Bool
    let costText: String?
    let onSearch: (String) async -> Void

    @State private var question = ""
    @State private var error: String?
    @State private var loaded = false

    init(initial: String?, running: Bool, costText: String?, onSearch: @escaping (String) async -> Void) {
        self.initial = initial
        self.running = running
        self.costText = costText
        self.onSearch = onSearch
    }

    var body: some View {
        Section {
            TextField("O que você quer saber", text: Binding(get: { question }, set: { question = String($0.prefix(1000)) }), axis: .vertical)
                .lineLimit(3...8)
                .accessibilityIdentifier("ai.jurisprudencia.pergunta")
            if let error { FieldErrorText(message: error) }
            if let costText { Text(costText).font(.orvya(.footnote)).foregroundStyle(.secondary) }
            Button {
                guard question.trimmingCharacters(in: .whitespaces).count >= 10 else { error = "Escreva a pergunta com ao menos 10 caracteres."; return }
                error = nil
                Task { await onSearch(question) }
            } label: {
                HStack { Label("Pesquisar", systemImage: "sparkles"); if running { Spacer(); ProgressView() } }
            }
            .tint(Color.aiViolet)
            .disabled(running)
        } header: {
            Text("Pesquisa de jurisprudência com IA")
        } footer: {
            Text("Sem nomes nem dados do cliente. Ex.: prescrição intercorrente na execução fiscal no STJ. A busca roda só em sites oficiais, com a fonte de cada julgado.")
        }
        .task {
            guard !loaded else { return }
            loaded = true
            question = initial ?? ""
        }
    }
}

// MARK: - Créditos (somente leitura)

/// Saldo, origem, custos e extrato dos créditos de IA. Sem compra nem pagamento no app (App Review 3.1.1).
struct AICreditsView: View {
    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<AICreditsSummary>?

    init() {}

    var body: some View {
        Group {
            switch loader?.state ?? .idle {
            case .idle, .loading: LoadingStateView()
            case let .failed(e): ErrorStateView(error: e) { await loader?.load() }
            case let .loaded(s):
                if !s.active {
                    EmptyStateView(title: "Créditos de IA não se aplicam ao seu plano", systemImage: "sparkles")
                } else {
                    content(s)
                }
            }
        }
        .navigationTitle("Créditos de IA")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let svc = AIAnalysisService(client: session.client)
                loader = Loader { try await svc.credits() }
            }
            await loader?.load()
        }
        .refreshable { await loader?.load() }
    }

    private func content(_ s: AICreditsSummary) -> some View {
        List {
            Group {
                Section {
                    LabeledContent("Saldo", value: AICredits.text(s.balance))
                        .font(.orvya(.headline))
                        .accessibilityIdentifier("ai.creditos.saldo")
                    LabeledContent("Franquia do plano", value: s.monthly > 0 ? "\(AICredits.text(s.monthly)) por mês\(s.planName.map { " (\($0))" } ?? "")\(s.renewsAt.map { ", renova em \(BR.date($0, timeZone: .saoPaulo))" } ?? "")" : "Sem franquia mensal")
                    LabeledContent("Usados neste mês", value: AICredits.text(s.usedThisMonth))
                    if s.balance == 0 {
                        Label("O escritório está sem créditos.", systemImage: "exclamationmark.triangle").foregroundStyle(Color.statusWarning)
                    }
                }
                if !s.buckets.isEmpty {
                    Section {
                        ForEach(s.buckets) { b in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(b.sourceLabel)\(b.note.flatMap { b.source != "PLAN" ? " · \($0)" : nil } ?? "")")
                                Text("\(BR.integer(b.remaining)) de \(AICredits.text(b.amount))\(b.expiresAt.map { " · vence em \(BR.dateTime($0, timeZone: .saoPaulo))" } ?? "")")
                                    .font(.orvya(.caption)).foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text("De onde vêm os créditos")
                    } footer: {
                        Text("O uso começa pelos créditos que vencem antes. A franquia do mês não acumula.")
                    }
                }
                if !s.costs.isEmpty {
                    Section {
                        ForEach(s.costs, id: \.kind) { c in LabeledContent(c.label, value: c.text) }
                    } header: {
                        Text("Quanto cada tarefa usa")
                    } footer: {
                        Text("A análise reaproveitada (o mesmo item, sem mudança) não usa créditos de novo. A que não termina devolve os créditos.")
                    }
                }
                if !s.movements.isEmpty {
                    Section("Extrato") {
                        ForEach(s.movements) { m in
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(m.kindLabel)\(m.taskLabel.map { " · \($0)" } ?? "")").font(.orvya(.subheadline, weight: .semibold))
                                    let extra = [m.kind != "DEBIT" ? m.note : nil, m.userName].compactMap { $0 }
                                    if !extra.isEmpty { Text(extra.joined(separator: " · ")).font(.orvya(.caption)).foregroundStyle(.secondary) }
                                    if let at = m.createdAt { Text(BR.dateTime(at, timeZone: .saoPaulo)).font(.orvya(.caption2)).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                VStack(alignment: .trailing) {
                                    Text(m.amount > 0 ? "+\(m.amount)" : "\(m.amount)").monospacedDigit().foregroundStyle(m.amount > 0 ? Color.statusSuccess : Color.orvyaInk)
                                    Text("saldo \(BR.integer(m.balanceAfter))").font(.orvya(.caption2)).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .accessibilityIdentifier("ai.creditos.lista")
    }
}
