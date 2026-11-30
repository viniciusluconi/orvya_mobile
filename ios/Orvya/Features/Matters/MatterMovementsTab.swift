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
    @State var highlighted: String? = nil
    @State var pendingFocus: String? = nil
    @State var started = false

    private var svc: MattersService { MattersService(client: session.client) }
    private var instance: String? { instanceId.isEmpty ? nil : instanceId }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Group {
                    if !matter.instances.isEmpty {
                        Section {
                            Picker("Instância", selection: $instanceId) {
                                Text("Todas as instâncias").tag("")
                                Text("Processo principal").tag("ROOT")
                                ForEach(matter.instances) { i in Text(i.label).tag(i.id) }
                            }
                            .accessibilityIdentifier("matters.andamentos.instancia")
                        }
                    }
                    Section {
                        if loading && items.isEmpty {
                            HStack { Spacer(); ProgressView(); Spacer() }
                        } else if let error, items.isEmpty {
                            ErrorStateView(error: error) { await reload() }
                                .listRowBackground(Color.clear)
                        } else if items.isEmpty {
                            EmptyStateView(title: "Nenhum andamento", systemImage: "clock.arrow.circlepath")
                                .listRowBackground(Color.clear)
                        }
                        ForEach(items) { mv in
                            MatterMovementRow(movement: mv, matter: matter, instanceLabel: label(mv),
                                              showActions: true, open: open, onChanged: { await changed() })
                                .id(mv.id)
                                // O realce do andamento aberto por link fica no fundo com a divisória (um fundo próprio tirava a
                                // divisória de todos os andamentos).
                                .listRowBackground(OrvyaRowDividerBackground(fill: highlighted == mv.id ? Color.orvyaBlue100 : Color.orvyaCanvas))
                                .task { await loadMoreIfNeeded(mv) }
                        }
                        if loadingMore {
                            HStack { Spacer(); ProgressView(); Spacer() }
                        }
                    } header: {
                        // Mesmo padrão das abas Atividades e Documentos: total no título e "+" à direita.
                        MatterSectionHeader(title: headerTitle) {
                            if !session.matterReadOnly {
                                Button {
                                    open(.movement(nil))
                                } label: {
                                    MatterHeaderIcon("plus")
                                }
                                .accessibilityLabel("Adicionar andamento")
                                .accessibilityIdentifier("matters.andamentos.adicionar")
                            }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .listStyle(.insetGrouped)
            .refreshable { await reload() }
            .accessibilityIdentifier("matters.andamentos")
            .onChange(of: highlighted) { _, id in
                guard let id else { return }
                Task {
                    // Os andamentos chegam na mesma atualização em que o realce muda: a rolagem fica para o ciclo
                    // seguinte, com a linha já na lista (antes disso o `scrollTo` não acha o andamento e a tela fica no
                    // topo). Sem animação: numa lista longa, a animação atravessa centenas de linhas e para fora do alvo.
                    proxy.scrollTo(id, anchor: .center)
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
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

    private var headerTitle: String {
        guard let total, !items.isEmpty else { return "Andamentos" }
        return total == 1 ? "1 andamento" : "\(BR.integer(total)) andamentos"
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
}

/// Um andamento no formato das consultas dos tribunais: data, movimento (nome em destaque + complemento) e "movimentado por".
struct MatterMovementRow: View {
    let movement: MatterMovement
    /// Processo do andamento (na lista global, o processo vem no próprio andamento).
    let matter: MatterDetail?
    var instanceLabel: String?
    var showMatter = false
    var query = ""
    var showActions = true
    let open: ((MatterSheet) -> Void)?
    var onChanged: (() async -> Void)?
    /// Na lista global: editar e criar atividade abrem o formulário daqui.
    var onEdit: ((MatterMovement) -> Void)?
    var onCreateActivity: ((MatterMovement, String) -> Void)?

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(AppRouter.self) var router
    @State var askDelete = false

    private var parsed: MatterMovementText { movement.parsed }
    private var tz: TimeZone { session.matterTimeZone }
    private var readOnly: Bool { session.matterReadOnly }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(dateText).font(.orvya(.caption)).foregroundStyle(Color.graphite).monospacedDigit()
            if showMatter, let mm = movement.matter {
                // Link dentro da linha: .borderless deixa só o texto tocável (sem disputar o toque com "Ler mais"). Na
                // raiz da aba (andamentos globais), o processo sobe em folha como os demais registros; numa folha, empilha.
                RouteLink(.matter(id: mm.id, tab: "events", movementId: movement.id)) {
                    Text(mm.title)
                        .font(.orvya(.subheadline, weight: .semibold))
                        .foregroundStyle(Color.brandPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.borderless)
            }
            if movement.isManual && query.isEmpty {
                MatterExpandableText(text: MatterHTML.plainText(movement.contentHtml))
            } else {
                if !parsed.title.isEmpty {
                    Text(parsed.title).font(.orvya(.subheadline, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                }
                if !parsed.body.isEmpty {
                    MatterExpandableText(text: parsed.body, color: parsed.title.isEmpty ? Color.orvyaInk : Color.graphite, expanded: !query.isEmpty)
                }
            }
            meta
            ForEach(movement.linkedActivities ?? []) { a in
                RouteLink(.activity(id: a.id)) {
                    Label([a.title, a.startAt.map { BR.dateTime($0, timeZone: tz) }, a.status != "OPEN" ? MatterActivityLabels.status(a.status) : nil]
                        .compactMap { $0 }.joined(separator: " · "), systemImage: "calendar.badge.checkmark")
                        .font(.orvya(.caption))
                        .foregroundStyle(Color.brandPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.borderless)
            }
        }
        .contextMenu { menuItems }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if showActions, !readOnly, movement.permissions?.canDelete == true {
                Button(role: .destructive) { askDelete = true } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
            }
            if showActions, !readOnly, movement.permissions?.canEdit == true {
                Button { edit() } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                    .tint(.brandPrimary)
            }
        }
        .confirmDelete("Excluir andamento?", message: "Esta ação não poderá ser desfeita.", isPresented: $askDelete) {
            Task { await delete() }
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
        // Selos e instância numa linha; "movimentado por" na de baixo, para não espremer tudo numa só linha estreita.
        return VStack(alignment: .leading, spacing: 2) {
            if movement.isManual || movement.shareWithClient || instanceLabel != nil {
                HStack(spacing: 6) {
                    if movement.isManual { StatusBadge(text: "Registro manual") }
                    if movement.shareWithClient { StatusBadge(text: "Compartilhado com o cliente", tone: .info) }
                    if let instanceLabel { Text(instanceLabel).lineLimit(1) }
                }
            }
            if let by { Text("Movimentado por \(by)").lineLimit(1) }
        }
        .font(.orvya(.caption))
        .foregroundStyle(Color.graphite)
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
                Button { edit() } label: { Label("Editar andamento", systemImage: OrvyaIcon.edit) }
            }
            if !readOnly, movement.permissions?.canDelete == true {
                Button(role: .destructive) { askDelete = true } label: { DestructiveLabel("Excluir andamento", systemImage: OrvyaIcon.delete) }
            }
        }
        Button {
            UIPasteboard.general.string = MatterHTML.plainText(movement.contentHtml)
            toasts.success("Texto do andamento copiado.")
        } label: { Label("Copiar texto", systemImage: OrvyaIcon.copy) }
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
}
