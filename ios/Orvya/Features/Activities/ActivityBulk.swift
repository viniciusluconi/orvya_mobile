import Observation
import OrvyaKit
import SwiftUI

/// Ações em lote sobre as atividades selecionadas (`ActivityBulk` do web): cada item vai ao mesmo endpoint da ação
/// individual, um por vez, com o progresso e o "Desfazer" depois de excluir.
@MainActor
@Observable
final class ActsBulkCenter {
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

        func note() -> String {
            var parts: [String] = []
            if denied > 0 { parts.append(" \(ActsText.plural(denied)) sem permissão \(denied == 1 ? "não foi alterada" : "não foram alteradas").") }
            if ineligible > 0 { parts.append(" \(ActsText.plural(ineligible)) \(ineligible == 1 ? "não foi alterada" : "não foram alteradas"): \(reason).") }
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

    /// Separa as atividades em que a ação se aplica das que não se aplicam e das sem permissão.
    func pick(_ chosen: [Activity], session: SessionStore, fits: (Activity) -> Bool, reason: String,
              allowed: (ActivityPermissions) -> Bool) -> ([Activity], Skip) {
        let eligible = chosen.filter(fits)
        let rows = eligible.filter { allowed(ActsPerms.of($0, session)) }
        return (rows, Skip(denied: eligible.count - rows.count, ineligible: chosen.count - eligible.count, reason: reason))
    }

    func open(_ action: Action, chosen: [Activity], session: SessionStore, toasts: ToastCenter) {
        let (rows, skip) = pick(chosen, session: session, fits: { !$0.isRecord && $0.isOpen },
                                reason: "registros e atividades encerradas não mudam por aqui", allowed: { $0.canEdit })
        guard !rows.isEmpty else {
            toasts.error(skip.denied > 0 ? "Você não tem permissão para esta ação nas atividades selecionadas."
                : "Esta ação não se aplica às atividades selecionadas.")
            return
        }
        pending = Pending(action: action, rows: rows, skip: skip)
    }

    /// Envia um a um; devolve os ids que falharam (continuam selecionados).
    @discardableResult
    func apply(_ rows: [Activity], skip: Skip, label: String, client: APIClient, toasts: ToastCenter,
               send: (ActivitiesService, Activity) async throws -> Void) async -> [String] {
        guard !rows.isEmpty else {
            toasts.error("Esta ação não se aplica às atividades selecionadas.")
            return []
        }
        running = true
        defer {
            running = false
            progress = ""
        }
        let svc = ActivitiesService(client: client)
        var ok: [String] = []
        var failed: [(String, Error)] = []
        for (i, a) in rows.enumerated() {
            progress = "\(label) \(ActsText.plural(rows.count))… \(i + 1) de \(rows.count)"
            do {
                try await send(svc, a)
                ok.append(a.id)
            } catch {
                failed.append((a.id, error))
            }
        }
        ChangeFeed.shared.bump(.activities)
        let note = skip.note()
        let firstError = failed.first.map { ActsText.errorMessage($0.1) } ?? ""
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
        let (rows, skip) = pick(chosen, session: session, fits: { $0.isOpen && !$0.isRecord }, reason: "já estava concluída ou cancelada",
                                allowed: { $0.canComplete })
        return await apply(rows, skip: skip, label: "Concluindo", client: session.client, toasts: toasts) { svc, a in
            _ = try await svc.complete(id: a.id, result: nil)
        }
    }

    func reopen(_ chosen: [Activity], session: SessionStore, toasts: ToastCenter) async -> [String] {
        let (rows, skip) = pick(chosen, session: session, fits: { !$0.isOpen && !$0.isRecord }, reason: "já estava em aberto",
                                allowed: { $0.canComplete })
        return await apply(rows, skip: skip, label: "Reabrindo", client: session.client, toasts: toasts) { svc, a in
            _ = try await svc.reopen(id: a.id)
        }
    }

    func askDelete(_ chosen: [Activity], session: SessionStore, toasts: ToastCenter) {
        let rows = chosen.filter { ActsPerms.of($0, session).canDelete }
        guard !rows.isEmpty else {
            toasts.error("Você não tem permissão para excluir as atividades selecionadas.")
            return
        }
        confirmDelete = rows
    }

    func delete(_ rows: [Activity], total: Int, client: APIClient, toasts: ToastCenter) async -> [String] {
        let failed = await apply(rows, skip: Skip(denied: total - rows.count), label: "Excluindo", client: client, toasts: toasts) { svc, a in
            _ = try await svc.delete(id: a.id)
        }
        let done = rows.map(\.id).filter { !failed.contains($0) }
        if !done.isEmpty { undo = Undo(message: "\(ActsText.plural(done.count)) na lixeira.", ids: done) }
        return failed
    }

    func performUndo(client: APIClient, toasts: ToastCenter) async {
        guard let undo else { return }
        self.undo = nil
        running = true
        defer { running = false }
        let svc = ActivitiesService(client: client)
        var failed = 0
        for id in undo.ids {
            do { _ = try await svc.restore(id: id) } catch { failed += 1 }
        }
        ChangeFeed.shared.bump(.activities)
        if failed == 0 { toasts.success("Ação desfeita.") } else { toasts.error("\(failed) de \(undo.ids.count) atividades não puderam ser restauradas.") }
    }
}

extension View {
    /// Folhas, confirmação, progresso e "Desfazer" das ações em lote; `onFinished` recebe os ids que falharam.
    func actsBulk(_ bulk: ActsBulkCenter, total: Int, onFinished: @escaping ([String]) -> Void) -> some View {
        modifier(ActsBulkPresenter(bulk: bulk, total: total, onFinished: onFinished))
    }
}

private struct ActsBulkPresenter: ViewModifier {
    @Bindable var bulk: ActsBulkCenter
    let total: Int
    let onFinished: ([String]) -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
        content
            .sheet(item: $bulk.pending) { p in
                ActsBulkSheet(pending: p) { send in
                    let client = session.client
                    Task {
                        let failed = await bulk.apply(p.rows, skip: p.skip, label: "Atualizando", client: client, toasts: toasts, send: send)
                        onFinished(failed)
                    }
                }
            }
            .confirmationDialog(bulk.confirmDelete.map { "Deseja excluir \(ActsText.plural($0.count))?" } ?? "Excluir",
                                isPresented: isPresent($bulk.confirmDelete), titleVisibility: .visible,
                                presenting: bulk.confirmDelete) { rows in
                Button("Excluir", role: .destructive) {
                    let client = session.client
                    Task {
                        let failed = await bulk.delete(rows, total: total, client: client, toasts: toasts)
                        onFinished(failed)
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: { _ in
                Text("As atividades ficarão na lixeira por 30 dias e poderão ser restauradas.")
            }
            .safeAreaInset(edge: .bottom) { overlay }
    }

    @ViewBuilder private var overlay: some View {
        VStack(spacing: OSpace.sm) {
            if bulk.running, !bulk.progress.isEmpty {
                HStack(spacing: OSpace.sm) {
                    ProgressView().tint(Color.oPrimary)
                    Text(bulk.progress).font(.oFootnote).foregroundStyle(Color.oText)
                }
                .padding(.horizontal, OSpace.lg)
                .padding(.vertical, OSpace.sm)
                .background(Capsule().fill(Color.oSurface))
                .overlay(Capsule().strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            }
            if let undo = bulk.undo {
                ActsUndoBar(message: undo.message) {
                    let client = session.client
                    Task { await bulk.performUndo(client: client, toasts: toasts) }
                } dismiss: {
                    bulk.undo = nil
                }
                .task(id: undo) {
                    try? await Task.sleep(for: .seconds(10))
                    if bulk.undo == undo { bulk.undo = nil }
                }
            }
        }
        .padding(.bottom, OSpace.sm)
    }
}

/// Barra "Desfazer" depois de uma exclusão em lote.
struct ActsUndoBar: View {
    let message: String
    let undo: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: OSpace.md) {
            Text(message).font(.oSubheadline).foregroundStyle(Color.oText).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: undo) {
                Text("Desfazer").oButtonText().foregroundStyle(Color.oPrimaryText).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("activities.undo")
            Button(action: dismiss) {
                IconView(.times, size: 20).foregroundStyle(Color.oText).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fechar")
        }
        .padding(.leading, OSpace.lg)
        .padding(.trailing, OSpace.xs)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorder, lineWidth: 1))
        .padding(.horizontal, OSpace.page)
    }
}

/// Menu "Ações" da barra inferior no modo de seleção.
struct ActsBulkMenu: View {
    let chosen: [Activity]
    let bulk: ActsBulkCenter
    let onFinished: ([String]) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        Menu {
            Button { Task { onFinished(await bulk.complete(chosen, session: session, toasts: toasts)) } } label: { Label("Concluir", icon: .check) }
                .disabled(!chosen.contains { $0.isOpen })
            Button { Task { onFinished(await bulk.reopen(chosen, session: session, toasts: toasts)) } } label: { Label("Reabrir", icon: .undo) }
                .disabled(!chosen.contains { !$0.isOpen })
            Divider()
            Button { bulk.open(.responsible, chosen: chosen, session: session, toasts: toasts) } label: { Label("Alterar responsável", icon: .userEdit) }
            Button { bulk.open(.reschedule, chosen: chosen, session: session, toasts: toasts) } label: { Label("Reagendar", icon: .calendarAlt) }
            Button { bulk.open(.priority, chosen: chosen, session: session, toasts: toasts) } label: { Label("Alterar prioridade", icon: .flag) }
            Divider()
            Button(role: .destructive) { bulk.askDelete(chosen, session: session, toasts: toasts) } label: { Label("Excluir", icon: .trashAlt) }
        } label: {
            HStack(spacing: 6) {
                Text(chosen.isEmpty ? "Ações" : "Ações (\(chosen.count))")
                IconView(.angleUp, size: 12)
            }
            .oButtonText()
            .foregroundStyle(Color.oOnPrimary)
            .padding(.horizontal, OSpace.xl)
            .frame(minHeight: OSize.control)
            .background(Capsule().fill(Color.oPrimary))
        }
        .disabled(chosen.isEmpty || bulk.running)
        .opacity(chosen.isEmpty || bulk.running ? 0.45 : 1)
        .accessibilityIdentifier("activities.bulk")
    }
}

private struct ActsBulkSheet: View {
    let pending: ActsBulkCenter.Pending
    let onApply: (@escaping (ActivitiesService, Activity) async throws -> Void) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var directory = ActsDirectory.shared
    @State private var priority = 0
    @State private var responsible: ActsResponsible?
    @State private var date = Date()
    @State private var time = Date()
    @State private var useTime = false
    @State private var clearDate = false

    private var tz: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        let rows = pending.rows
        let onlyTasks = rows.allSatisfy { $0.type == .task }
        let onlyTimed = !rows.isEmpty && rows.allSatisfy(\.hasScheduledTime)
        OFormSheet(pending.action.title, confirmTitle: "Aplicar",
                   canConfirm: !(pending.action == .responsible && responsible == nil),
                   onConfirm: { submit(onlyTimed: onlyTimed) }) {
            OBanner("\(ActsText.plural(rows.count)) \(rows.count == 1 ? "será alterada" : "serão alteradas").\(pending.skip.note())")
            switch pending.action {
            case .priority:
                OSelectField("Prioridade", selection: $priority,
                             options: ActivityPriority.levels.map { ($0, ActivityPriority.label($0)) })
            case .responsible:
                OSelectField("Responsável", selection: $responsible, options: responsibleOptions)
            case .reschedule:
                ODateField("Nova data", date: $date)
                    .disabled(clearDate)
                if onlyTimed {
                    OToggleRow("Definir hora de início", subtitle: "Sem hora, cada atividade mantém o horário atual.", isOn: $useTime)
                    if useTime { ODateField("Hora de início", date: $time, components: [.hourAndMinute]) }
                }
                if onlyTasks { OToggleRow("Remover a data", isOn: $clearDate) }
            }
        }
        .environment(\.timeZone, tz)
        .presentationDetents([.medium, .large])
        .task { await directory.ensure(session) }
    }

    private var responsibleOptions: [(ActsResponsible?, String)] {
        var list: [(ActsResponsible?, String)] = [(nil, "Selecione")]
        list += directory.activeMembers.map { (ActsResponsible.user($0.userId), $0.name) }
        list += directory.assignableTeams.map { (ActsResponsible.team($0.id), "Equipe: \($0.name)") }
        return list
    }

    private func submit(onlyTimed: Bool) {
        switch pending.action {
        case .priority:
            let value = priority
            onApply { svc, a in _ = try await svc.quick(id: a.id, ActivityQuickPatch(priority: value)) }
        case .responsible:
            guard let choice = responsible else { return }
            let patch = choice.patch
            onApply { svc, a in _ = try await svc.quick(id: a.id, patch) }
        case .reschedule:
            if clearDate {
                onApply { svc, a in _ = try await svc.reschedule(id: a.id, .none) }
            } else {
                let zone = tz
                let day = LocalDate(date, timeZone: zone)
                let hm = ActsClock.hourMinute(time, zone)
                let withTime = onlyTimed && useTime
                onApply { svc, a in
                    let start: Date? = withTime && a.hasScheduledTime ? ActsClock.instant(day, hour: hm.hour, minute: hm.minute, zone) : nil
                    _ = try await svc.reschedule(id: a.id, to: day, startAt: start)
                }
            }
        }
        dismiss()
    }
}
