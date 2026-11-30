import Observation
import OrvyaKit
import SwiftUI

/// Ações em lote sobre as atividades selecionadas: cada item vai ao mesmo endpoint da ação individual (`ActivityBulk` do web).
@MainActor
@Observable
final class ActivityBulkCenter {
    enum Action: String, Identifiable {
        case priority, responsible, reschedule
        var id: String { rawValue }

        var title: String {
            switch self {
            case .priority: "Alterar prioridade"
            case .responsible: "Alterar responsável"
            case .reschedule: "Reagendar"
            }
        }
    }

    struct Skip {
        var denied = 0
        var ineligible = 0
        var reason = ""

        func note(_ verb: (Int) -> String) -> String {
            var parts: [String] = []
            if denied > 0 { parts.append(" \(ActivityText.plural(denied)) sem permissão para esta ação \(verb(denied)).") }
            if ineligible > 0 { parts.append(" \(ActivityText.plural(ineligible)) \(verb(ineligible)): \(reason).") }
            return parts.joined()
        }
    }

    struct Pending: Identifiable {
        let action: Action
        let rows: [Activity]
        let skip: Skip
        var id: String { action.rawValue }
    }

    struct Undo: Equatable {
        let message: String
        let ids: [String]
    }

    var pending: Pending?
    var confirmDelete: [Activity]?
    var undo: Undo?
    private(set) var running = false
    private(set) var progress = ""

    nonisolated static func notChanged(_ n: Int) -> String { n == 1 ? "não foi alterada" : "não foram alteradas" }

    /// Separa as atividades em que a ação se aplica das que não se aplicam e das sem permissão.
    func pick(_ chosen: [Activity], session: SessionStore, fits: (Activity) -> Bool, reason: String, allowed: (ActivityPermissions) -> Bool) -> ([Activity], Skip) {
        let eligible = chosen.filter(fits)
        let rows = eligible.filter { allowed(session.activityPermissions($0)) }
        return (rows, Skip(denied: eligible.count - rows.count, ineligible: chosen.count - eligible.count, reason: reason))
    }

    func open(_ action: Action, chosen: [Activity], session: SessionStore, toasts: ToastCenter) {
        let (rows, skip) = pick(chosen, session: session, fits: { !$0.isRecord }, reason: "registros só mudam pelo próprio formulário", allowed: { $0.canEdit })
        guard !rows.isEmpty else {
            toasts.error(skip.denied > 0 ? "Você não tem permissão para esta ação nas atividades selecionadas." : "Esta ação não se aplica às atividades selecionadas: \(skip.reason).")
            return
        }
        pending = Pending(action: action, rows: rows, skip: skip)
    }

    /// Envia um a um; devolve os ids que falharam (continuam selecionados).
    @discardableResult
    func apply(_ rows: [Activity], skip: Skip, label: String, session: SessionStore, toasts: ToastCenter,
               send: @escaping (ActivitiesService, Activity) async throws -> Void) async -> [String] {
        guard !rows.isEmpty else {
            toasts.error(skip.denied > 0 ? "Você não tem permissão para esta ação nas atividades selecionadas." : "Esta ação não se aplica às atividades selecionadas: \(skip.reason).")
            return []
        }
        running = true
        defer { running = false; progress = "" }
        let svc = ActivitiesService(client: session.client)
        var ok: [String] = []
        var failed: [(String, Error)] = []
        for (i, a) in rows.enumerated() {
            progress = "\(label) \(ActivityText.plural(rows.count))… \(i + 1) de \(rows.count)"
            do {
                try await send(svc, a)
                ok.append(a.id)
            } catch {
                failed.append((a.id, error))
            }
        }
        ActivityEvents.shared.changed()
        let note = skip.note(Self.notChanged)
        let firstError = failed.first.map { ($0.1 as? APIError)?.userMessage ?? APIError.genericMessage } ?? ""
        if failed.isEmpty {
            toasts.success("\(ok.count == 1 ? "1 atividade atualizada" : "\(ok.count) atividades atualizadas").\(note)")
        } else if !ok.isEmpty {
            toasts.error("\(ok.count) de \(ok.count + failed.count) atividades atualizadas.\(note) \(firstError)")
        } else {
            toasts.error("Nenhuma atividade pôde ser atualizada.\(note) \(firstError)")
        }
        return failed.map(\.0)
    }

    func complete(_ chosen: [Activity], session: SessionStore, toasts: ToastCenter) async -> [String] {
        let (rows, skip) = pick(chosen, session: session, fits: { $0.isOpen && !$0.isRecord }, reason: "já estava concluída ou cancelada", allowed: { $0.canComplete })
        return await apply(rows, skip: skip, label: "Concluindo", session: session, toasts: toasts) { svc, a in _ = try await svc.complete(id: a.id, result: nil) }
    }

    func reopen(_ chosen: [Activity], session: SessionStore, toasts: ToastCenter) async -> [String] {
        let (rows, skip) = pick(chosen, session: session, fits: { !$0.isOpen }, reason: "já estava em aberto", allowed: { $0.canComplete })
        return await apply(rows, skip: skip, label: "Reabrindo", session: session, toasts: toasts) { svc, a in _ = try await svc.reopen(id: a.id) }
    }

    func askDelete(_ chosen: [Activity], session: SessionStore, toasts: ToastCenter) {
        let rows = chosen.filter { session.activityPermissions($0).canDelete }
        guard !rows.isEmpty else {
            toasts.error("Você não tem permissão para excluir as atividades selecionadas.")
            return
        }
        confirmDelete = rows
    }

    func delete(_ rows: [Activity], total: Int, session: SessionStore, toasts: ToastCenter) async -> [String] {
        let failed = await apply(rows, skip: Skip(denied: total - rows.count), label: "Excluindo", session: session, toasts: toasts) { svc, a in
            _ = try await svc.delete(id: a.id)
        }
        let done = rows.map(\.id).filter { !failed.contains($0) }
        if !done.isEmpty { undo = Undo(message: "\(ActivityText.plural(done.count)) na lixeira.", ids: done) }
        return failed
    }

    func performUndo(session: SessionStore, toasts: ToastCenter) async {
        guard let undo else { return }
        self.undo = nil
        running = true
        defer { running = false }
        let svc = ActivitiesService(client: session.client)
        var failed = 0
        for id in undo.ids {
            do { _ = try await svc.restore(id: id) } catch { failed += 1 }
        }
        ActivityEvents.shared.changed()
        if failed == 0 { toasts.success("Ação desfeita.") } else { toasts.error("\(failed) de \(undo.ids.count) atividades não puderam ser restauradas.") }
    }
}

extension View {
    /// Folhas, confirmação e "Desfazer" das ações em lote; `onFinished` recebe os ids que falharam.
    func activityBulk(_ bulk: ActivityBulkCenter, total: Int, onFinished: @escaping ([String]) -> Void) -> some View {
        modifier(ActivityBulkPresenter(bulk: bulk, total: total, onFinished: onFinished))
    }
}

private struct ActivityBulkPresenter: ViewModifier {
    @Bindable var bulk: ActivityBulkCenter
    let total: Int
    let onFinished: ([String]) -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
        content
            .sheet(item: $bulk.pending) { p in
                ActivityBulkSheet(pending: p) { send in
                    Task {
                        let failed = await bulk.apply(p.rows, skip: p.skip, label: "Atualizando", session: session, toasts: toasts, send: send)
                        onFinished(failed)
                    }
                }
            }
            .confirmationDialog(bulk.confirmDelete.map { "Deseja excluir \(ActivityText.plural($0.count))?" } ?? "Excluir",
                                isPresented: Binding(get: { bulk.confirmDelete != nil }, set: { if !$0 { bulk.confirmDelete = nil } }),
                                titleVisibility: .visible, presenting: bulk.confirmDelete) { rows in
                Button("Excluir", role: .destructive) {
                    Task {
                        let failed = await bulk.delete(rows, total: total, session: session, toasts: toasts)
                        onFinished(failed)
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: { _ in
                Text("As atividades ficarão na lixeira por 30 dias e poderão ser restauradas.")
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    if bulk.running, !bulk.progress.isEmpty {
                        HStack { ProgressView(); Text(bulk.progress).font(.orvya(.footnote)) }
                            .padding(10)
                            .orvyaSurface(Capsule())
                    }
                    if let undo = bulk.undo {
                        UndoBar(message: undo.message) {
                            Task { await bulk.performUndo(session: session, toasts: toasts) }
                        } dismiss: {
                            bulk.undo = nil
                        }
                        .task(id: undo) {
                            try? await Task.sleep(for: .seconds(10))
                            if bulk.undo == undo { bulk.undo = nil }
                        }
                    }
                }
            }
    }
}

/// Menu "Ações" da barra inferior no modo de seleção.
struct ActivityBulkMenu: View {
    let chosen: [Activity]
    let bulk: ActivityBulkCenter
    let onFinished: ([String]) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        Menu {
            Button { Task { onFinished(await bulk.complete(chosen, session: session, toasts: toasts)) } } label: { Label("Concluir", systemImage: OrvyaIcon.complete) }
                .disabled(!chosen.contains { $0.isOpen })
            Button { Task { onFinished(await bulk.reopen(chosen, session: session, toasts: toasts)) } } label: { Label("Reabrir", systemImage: OrvyaIcon.reopen) }
                .disabled(!chosen.contains { !$0.isOpen })
            Divider()
            Button { bulk.open(.responsible, chosen: chosen, session: session, toasts: toasts) } label: { Label("Alterar responsável", systemImage: OrvyaIcon.responsible) }
            Button { bulk.open(.reschedule, chosen: chosen, session: session, toasts: toasts) } label: { Label("Reagendar", systemImage: OrvyaIcon.reschedule) }
            Button { bulk.open(.priority, chosen: chosen, session: session, toasts: toasts) } label: { Label("Alterar prioridade", systemImage: OrvyaIcon.priority) }
            Divider()
            Button(role: .destructive) { bulk.askDelete(chosen, session: session, toasts: toasts) } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
        } label: {
            Text(chosen.isEmpty ? "Ações" : "Ações (\(chosen.count))")
        }
        .disabled(chosen.isEmpty || bulk.running)
        .accessibilityIdentifier("activities.lote")
    }
}

private struct ActivityBulkSheet: View {
    let pending: ActivityBulkCenter.Pending
    let onApply: (@escaping (ActivitiesService, Activity) async throws -> Void) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var directory = ActivityDirectory.shared
    @State private var priority = 0
    @State private var responsible: ResponsibleChoice?
    @State private var date = Date()
    @State private var time = Date()
    @State private var useTime = false
    @State private var clearDate = false

    var body: some View {
        let rows = pending.rows
        let tz = session.activityTimeZone
        let onlyTasks = rows.allSatisfy { $0.type == .task }
        let onlyTimed = !rows.isEmpty && rows.allSatisfy(\.hasScheduledTime)
        NavigationStack {
            Form {
                Group {
                    Section {
                        Text("\(ActivityText.plural(rows.count)) \(rows.count == 1 ? "será alterada" : "serão alteradas").\(pending.skip.note { $0 == 1 ? "ficará como está" : "ficarão como estão" })")
                    }
                    switch pending.action {
                    case .priority:
                        Picker("Prioridade", selection: $priority) {
                            ForEach(ActivityPriority.levels, id: \.self) { Text(ActivityPriority.text($0)).tag($0) }
                        }
                        .pickerStyle(.inline)
                    case .responsible:
                        Section("Responsável") {
                            Picker("Responsável", selection: $responsible) {
                                Text("Selecione").tag(ResponsibleChoice?.none)
                                ForEach(directory.activeMembers) { m in Text(m.name).tag(ResponsibleChoice?.some(.user(m.userId))) }
                                ForEach(directory.assignableTeams) { t in Text(t.name).tag(ResponsibleChoice?.some(.team(t.id))) }
                            }
                        }
                    case .reschedule:
                        Section {
                            DatePicker("Nova data", selection: $date, displayedComponents: [.date]).disabled(clearDate)
                            if onlyTimed {
                                Toggle("Definir hora de início", isOn: $useTime)
                                if useTime { DatePicker("Hora de início", selection: $time, displayedComponents: [.hourAndMinute]) }
                            }
                            if onlyTasks { Toggle("Remover a data", isOn: $clearDate) }
                        } footer: {
                            Text(onlyTimed ? "Sem hora, cada atividade mantém o horário atual." : "Eventos e audiências mantêm o horário e a duração.")
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .environment(\.timeZone, tz)
            .navigationTitle(pending.action.title)
            .navigationBarTitleDisplayMode(.inline)
            // A ação fixa embaixo com o mesmo texto do título ("Alterar prioridade", "Reagendar"...); o progresso do lote
            // aparece na lista, depois que a folha fecha.
            .orvyaBottomAction(pending.action.title, isEnabled: !(pending.action == .responsible && responsible == nil),
                               identifier: "activities.lote.aplicar") {
                submit(tz: tz, onlyTimed: onlyTimed)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .task { await directory.ensure(session) }
        }
        .presentationDetents([.medium, .large])
    }

    private func submit(tz: TimeZone, onlyTimed: Bool) {
        switch pending.action {
        case .priority:
            let value = priority
            onApply { svc, a in _ = try await svc.quick(id: a.id, ActivityQuickPatch(priority: value)) }
        case .responsible:
            guard let choice = responsible else { return }
            onApply { svc, a in
                switch choice {
                case let .user(id): _ = try await svc.quick(id: a.id, ActivityQuickPatch(responsibleId: id))
                case let .team(id): _ = try await svc.quick(id: a.id, ActivityQuickPatch(responsibleTeamId: id))
                }
            }
        case .reschedule:
            if clearDate {
                onApply { svc, a in _ = try await svc.reschedule(id: a.id, .none) }
            } else {
                let day = LocalDate(date, timeZone: tz)
                let hm = ActivityClock.hourMinute(time, tz)
                let withTime = onlyTimed && useTime
                onApply { svc, a in
                    let start: Date? = withTime && a.hasScheduledTime ? ActivityClock.instant(day, hour: hm.hour, minute: hm.minute, tz) : nil
                    _ = try await svc.reschedule(id: a.id, to: day, startAt: start)
                }
            }
        }
        dismiss()
    }
}
