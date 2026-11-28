import Observation
import OrvyaKit
import SwiftUI

/// Andamentos do processo com filtro de instância, realce do andamento aberto pela notificação (`movementId`) e ações.
struct MatterMovementsTab: View {
    let matter: MatterDetail
    let focusId: String?
    let refreshToken: Int
    let open: (MatterSheet) -> Void
    let onChanged: () async -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @State var instanceId = ""
    @State var items: [MatterMovement] = []
    @State var total: Int? = nil
    @State var cursor: String? = nil
    @State var loading = false
    @State var loadingMore = false
    @State var error: Error? = nil
    @State var suggestions: [MatterHearingSuggestion] = []
    @State var highlighted: String? = nil
    @State var pendingFocus: String? = nil
    @State var started = false

    private var svc: MattersService { MattersService(client: session.client) }
    private var instance: String? { instanceId.isEmpty ? nil : instanceId }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    if !matter.instances.isEmpty {
                        Picker("Instância", selection: $instanceId) {
                            Text("Todas as instâncias").tag("")
                            Text("Processo principal").tag("ROOT")
                            ForEach(matter.instances) { i in Text(i.label).tag(i.id) }
                        }
                        .accessibilityIdentifier("matters.andamentos.instancia")
                    }
                    HStack {
                        if let total, !items.isEmpty {
                            Text(total == 1 ? "1 andamento" : "\(BR.integer(total)) andamentos")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !session.matterReadOnly {
                            Button {
                                open(.movement(nil))
                            } label: {
                                Label("Adicionar andamento", systemImage: "plus")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("matters.andamentos.adicionar")
                        }
                    }
                }
                if loading && items.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if let error, items.isEmpty {
                    ErrorStateView(error: error) { await reload() }
                } else if items.isEmpty {
                    EmptyStateView(title: "Nenhum andamento encontrado", systemImage: "clock.arrow.circlepath")
                }
                ForEach(items) { mv in
                    MatterMovementRow(movement: mv, matter: matter, instanceLabel: label(mv), suggestions: suggestions.filter { $0.movementId == mv.id },
                                      showActions: true, open: open, onChanged: { await changed() }, onSuggestionsChanged: { await reloadSuggestions() })
                        .id(mv.id)
                        .listRowBackground(highlighted == mv.id ? Color.brandPrimary.opacity(0.12) : nil)
                        .task { await loadMoreIfNeeded(mv) }
                }
                if loadingMore {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
            }
            .listStyle(.insetGrouped)
            .refreshable { await reload() }
            .accessibilityIdentifier("matters.andamentos")
            .onChange(of: highlighted) { _, id in
                guard let id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
                Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if highlighted == id { highlighted = nil }
                }
            }
        }
        .task(id: "\(instanceId)-\(refreshToken)") {
            if !started {
                started = true
                pendingFocus = focusId
            }
            await reload()
        }
    }

    private func label(_ mv: MatterMovement) -> String? {
        guard let iid = mv.instanceId else { return nil }
        return matter.instances.first { $0.id == iid }?.label
    }

    /// Primeira página; com andamento a realçar, carrega até a posição dele (`/position`).
    private func reload() async {
        loading = true
        defer { loading = false }
        do {
            var limit = 30
            if let focus = pendingFocus {
                do {
                    let position = try await svc.movementPosition(matter.id, movementId: focus, instanceId: instance)
                    limit = min(200, max(30, position + 10))
                } catch {
                    toasts.error(error)
                    pendingFocus = nil
                }
            }
            let page = try await svc.movements(matter.id, limit: limit, instanceId: instance)
            items = page.items
            total = page.total
            cursor = page.nextCursor
            error = nil
            if let focus = pendingFocus {
                // Posição além da primeira página grande: continua carregando até achar (limite de segurança).
                var guardCount = 0
                while !items.contains(where: { $0.id == focus }), let next = cursor, guardCount < 20 {
                    let more = try await svc.movements(matter.id, limit: 200, cursor: next, instanceId: instance)
                    items += more.items
                    cursor = more.nextCursor
                    guardCount += 1
                }
                pendingFocus = nil
                if items.contains(where: { $0.id == focus }) { highlighted = focus }
            }
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
        await reloadSuggestions()
    }

    private func loadMoreIfNeeded(_ mv: MatterMovement) async {
        guard mv.id == items.last?.id, let next = cursor, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        if let page = try? await svc.movements(matter.id, limit: 30, cursor: next, instanceId: instance) {
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            cursor = page.nextCursor
        }
    }

    private func changed() async {
        await reload()
        await onChanged()
    }

    private func reloadSuggestions() async {
        suggestions = (try? await svc.hearingSuggestions(matter.id)) ?? suggestions
    }
}

/// Um andamento no formato das consultas dos tribunais: data, movimento (nome em destaque + complemento) e "movimentado por".
struct MatterMovementRow: View {
    let movement: MatterMovement
    /// Processo do andamento (na lista global, o processo vem no próprio andamento).
    let matter: MatterDetail?
    var instanceLabel: String?
    var suggestions: [MatterHearingSuggestion] = []
    var showMatter = false
    var query = ""
    var showActions = true
    let open: ((MatterSheet) -> Void)?
    var onChanged: (() async -> Void)?
    var onSuggestionsChanged: (() async -> Void)?
    /// Na lista global: editar e criar atividade abrem o formulário daqui.
    var onEdit: ((MatterMovement) -> Void)?
    var onCreateActivity: ((MatterMovement, String) -> Void)?

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(AppRouter.self) var router
    @State var askDelete = false
    @State var voting = false
    @State var cancelTarget: (suggestion: MatterHearingSuggestion, activityId: String)? = nil

    private var parsed: MatterMovementText { movement.parsed }
    private var tz: TimeZone { session.matterTimeZone }
    private var readOnly: Bool { session.matterReadOnly }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(dateText).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                Spacer(minLength: 0)
            }
            if showMatter, let mm = movement.matter {
                NavigationLink(value: AppRoute.matter(id: mm.id, tab: "events", movementId: movement.id)) {
                    Text(mm.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                }
            }
            if movement.isManual && query.isEmpty {
                MatterExpandableText(text: MatterHTML.plainText(movement.contentHtml))
            } else {
                if !parsed.title.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let kind = parsed.kind {
                            StatusBadge(text: kind.rawValue, tone: kind == .decision ? .info : kind == .hearing ? .neutral : .warning)
                        }
                        Text(parsed.title).font(.subheadline.weight(.semibold))
                    }
                }
                if !parsed.body.isEmpty {
                    MatterExpandableText(text: parsed.body, color: parsed.title.isEmpty ? .primary : .secondary, expanded: !query.isEmpty)
                }
            }
            meta
            ForEach(movement.linkedActivities ?? []) { a in
                NavigationLink(value: AppRoute.activity(id: a.id)) {
                    Label([a.title, a.startAt.map { BR.dateTime($0, timeZone: tz) }, a.status != "OPEN" ? MatterActivityLabels.status(a.status) : nil]
                        .compactMap { $0 }.joined(separator: " · "), systemImage: "calendar.badge.checkmark")
                        .font(.caption)
                }
            }
            ForEach(suggestions) { s in suggestionChip(s) }
        }
        .padding(.vertical, 4)
        .contextMenu { menuItems }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if showActions, !readOnly, movement.permissions?.canDelete == true {
                Button(role: .destructive) { askDelete = true } label: { Label("Excluir", systemImage: "trash") }
            }
            if showActions, !readOnly, movement.permissions?.canEdit == true {
                Button { edit() } label: { Label("Editar", systemImage: "pencil") }
                    .tint(.brandPrimary)
            }
        }
        .confirmDelete("Excluir andamento?", message: "Esta ação não poderá ser desfeita.", isPresented: $askDelete) {
            Task { await delete() }
        }
        .confirmationDialog("Cancelar audiência?", isPresented: Binding(get: { cancelTarget != nil }, set: { if !$0 { cancelTarget = nil } }), titleVisibility: .visible) {
            Button("Confirmar cancelamento", role: .destructive) { Task { await cancelHearing() } }
            Button("Fechar", role: .cancel) {}
        } message: {
            Text(cancelTarget?.suggestion.title ?? "")
        }
        .accessibilityIdentifier("matters.andamento.\(movement.id)")
    }

    private var dateText: String {
        let day = BR.date(movement.occurredAt, timeZone: tz)
        let time = BR.time(movement.occurredAt, timeZone: tz)
        // Data sem horário informado pelo tribunal chega à meia-noite: mostra só o dia.
        return time == "00:00" ? day : "\(day) · \(time)"
    }

    private var meta: some View {
        let by = movement.movedBy
        return HStack(spacing: 6) {
            if movement.isManual { StatusBadge(text: "Registro manual") }
            if movement.shareWithClient { StatusBadge(text: "Compartilhado com o cliente", tone: .info) }
            if let instanceLabel { Text(instanceLabel) }
            if let by { Text("Movimentado por: \(by)").lineLimit(1) }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var createKinds: [String] {
        guard !readOnly else { return [] }
        return ["DEADLINE", "HEARING", "TASK"].filter { t in ActivityType(rawValue: t).map { session.member?.canCreateActivity($0) ?? false } ?? false }
    }

    @ViewBuilder
    private var menuItems: some View {
        if showActions {
            ForEach(createKinds, id: \.self) { kind in
                Button {
                    if let onCreateActivity { onCreateActivity(movement, kind) } else { open?(.activity(type: kind, movementId: movement.id, suggestion: nil)) }
                } label: {
                    Label("Criar \(MatterActivityLabels.type(kind).lowercased())", systemImage: MatterActivityIcons.symbol(kind))
                }
            }
            if !readOnly, movement.permissions?.canEdit == true {
                Button { edit() } label: { Label("Editar andamento", systemImage: "pencil") }
            }
            if !readOnly, movement.permissions?.canDelete == true {
                Button(role: .destructive) { askDelete = true } label: { DestructiveLabel("Excluir andamento", systemImage: "trash") }
            }
        }
        Button {
            UIPasteboard.general.string = MatterHTML.plainText(movement.contentHtml)
            toasts.success("Texto do andamento copiado.")
        } label: { Label("Copiar texto", systemImage: "doc.on.doc") }
    }

    private func edit() {
        if let onEdit { onEdit(movement) } else { open?(.movement(movement)) }
    }

    private func delete() async {
        let svc = MattersService(client: session.client)
        if await matterPerform(toasts, success: "O andamento foi excluído.", { try await svc.deleteMovement(movement.matterId, movementId: movement.id) }) {
            await onChanged?()
        }
    }

    // MARK: - Sugestões de audiência

    private func suggestionChip(_ s: MatterHearingSuggestion) -> some View {
        HStack(spacing: 4) {
            Button {
                apply(s)
            } label: {
                Label(s.label, systemImage: "calendar.badge.checkmark")
                    .font(.caption)
                    .lineLimit(2)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Sugestão: \(s.label)")
            .accessibilityHint(s.isLowConfidence ? "Sugestão com baixa confiança: confira a data no andamento." : "")
            Button { Task { await vote(s, "UP") } } label: {
                Image(systemName: s.feedback == "UP" ? "hand.thumbsup.fill" : "hand.thumbsup").frame(minWidth: 32, minHeight: 32)
            }
            .buttonStyle(.borderless)
            .disabled(voting)
            .accessibilityLabel("Sugestão correta")
            Button { Task { await vote(s, "DOWN") } } label: {
                Image(systemName: s.feedback == "DOWN" ? "hand.thumbsdown.fill" : "hand.thumbsdown").frame(minWidth: 32, minHeight: 32)
            }
            .buttonStyle(.borderless)
            .disabled(voting)
            .accessibilityLabel("Sugestão incorreta")
        }
        .overlay(alignment: .topLeading) {
            if s.isLowConfidence {
                RoundedRectangle(cornerRadius: 8).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3])).foregroundStyle(.secondary).allowsHitTesting(false)
            }
        }
    }

    /// Criar abre o formulário preenchido; cancelar confirma; redesignar abre a audiência no módulo de Atividades.
    private func apply(_ s: MatterHearingSuggestion) {
        let candidates = s.activities.filter(\.canApply)
        guard s.canApply, !readOnly else {
            toasts.info(s.eventLabel + ": " + s.title)
            return
        }
        switch s.action {
        case "CREATE":
            open?(.activity(type: "HEARING", movementId: s.movementId, suggestion: s))
        case "CANCEL":
            if let first = candidates.first { cancelTarget = (s, first.id) } else { toasts.info("Não há audiência ativa para cancelar.") }
        default:
            if let first = candidates.first {
                router.push(.activity(id: first.id))
            } else {
                open?(.activity(type: "HEARING", movementId: s.movementId, suggestion: s))
            }
        }
    }

    private func vote(_ s: MatterHearingSuggestion, _ value: String) async {
        let matterId = movement.matterId
        voting = true
        defer { voting = false }
        let svc = MattersService(client: session.client)
        let undo = s.feedback == value
        let ok = await matterPerform(toasts) {
            if undo {
                try await svc.removeHearingVote(matterId, movementId: s.movementId)
            } else {
                try await svc.voteHearingSuggestion(matterId, movementId: s.movementId, vote: value)
            }
        }
        if ok, !undo {
            toasts.success(value == "DOWN" ? "Sugestão marcada como incorreta. Ela não será exibida novamente." : "Obrigado! A sugestão foi marcada como correta.")
        }
        await onSuggestionsChanged?()
    }

    private func cancelHearing() async {
        guard let target = cancelTarget else { return }
        let linked = MattersLinkedService(client: session.client)
        if await matterPerform(toasts, success: "Audiência cancelada.", { try await linked.cancelActivity(target.activityId, sourceMovementId: target.suggestion.movementId) }) {
            await onSuggestionsChanged?()
            await onChanged?()
        }
        cancelTarget = nil
    }
}
