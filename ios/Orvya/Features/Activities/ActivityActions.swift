import Observation
import OrvyaKit
import SwiftUI

/// Ações de uma atividade em qualquer lista ou no detalhe: concluir, cancelar, reabrir, excluir, reagendar, trocar o
/// responsável e a prioridade, editar e duplicar. As folhas e confirmações são apresentadas por `.actsActions(center)`.
@MainActor
@Observable
final class ActsActionCenter {
    enum Sheet: Identifiable {
        case edit(Activity)
        case duplicate(Activity)
        case close(Activity, cancel: Bool)
        case reschedule(Activity)
        case responsible(Activity)

        var id: String {
            switch self {
            case let .edit(a): "edit-\(a.id)"
            case let .duplicate(a): "duplicate-\(a.id)"
            case let .close(a, cancel): "close-\(a.id)-\(cancel)"
            case let .reschedule(a): "reschedule-\(a.id)"
            case let .responsible(a): "responsible-\(a.id)"
            }
        }
    }

    var sheet: Sheet?
    var reopenTarget: Activity?
    var deleteTarget: Activity?
    private(set) var busyIds: Set<String> = []
    /// Chamado depois de excluir (o detalhe fecha).
    @ObservationIgnored var onDeleted: (@MainActor (Activity) -> Void)?
    /// Chamado com a versão nova depois de uma alteração.
    @ObservationIgnored var onUpdated: (@MainActor (ActivityDetail) -> Void)?

    func edit(_ a: Activity) { sheet = .edit(a) }
    func duplicate(_ a: Activity) { sheet = .duplicate(a) }
    func cancel(_ a: Activity) { sheet = .close(a, cancel: true) }
    func reschedule(_ a: Activity) { sheet = .reschedule(a) }
    func changeResponsible(_ a: Activity) { sheet = .responsible(a) }
    func delete(_ a: Activity) { deleteTarget = a }

    /// Concluir abre o diálogo de resultado; encerrada, a ação é reabrir (com confirmação).
    func toggleCompletion(_ a: Activity) {
        if a.isOpen { sheet = .close(a, cancel: false) } else { reopenTarget = a }
    }

    /// Roda a alteração com o indicador da linha; devolve `true` quando o servidor confirmou.
    @discardableResult
    func run(_ a: Activity, client: APIClient, toasts: ToastCenter, success: String = "Atividade atualizada.",
             _ action: (ActivitiesService) async throws -> ActivityDetail) async -> Bool {
        guard !busyIds.contains(a.id) else { return false }
        busyIds.insert(a.id)
        defer { busyIds.remove(a.id) }
        do {
            let detail = try await action(ActivitiesService(client: client))
            toasts.success(success)
            ChangeFeed.shared.bump(.activities)
            onUpdated?(detail)
            return true
        } catch APIError.cancelled {
            return false
        } catch {
            toasts.error(error)
            return false
        }
    }

    func setPriority(_ a: Activity, _ value: Int, client: APIClient, toasts: ToastCenter) async {
        await run(a, client: client, toasts: toasts, success: "Prioridade alterada.") { svc in
            try await svc.quick(id: a.id, ActivityQuickPatch(priority: value))
        }
    }

    func performReopen(_ a: Activity, client: APIClient, toasts: ToastCenter) async {
        await run(a, client: client, toasts: toasts, success: "Atividade reaberta.") { svc in
            try await svc.reopen(id: a.id)
        }
    }

    func performDelete(_ a: Activity, following: Bool, client: APIClient, toasts: ToastCenter) async {
        guard !busyIds.contains(a.id) else { return }
        busyIds.insert(a.id)
        defer { busyIds.remove(a.id) }
        do {
            try await ActivitiesService(client: client).delete(id: a.id, following: following)
            toasts.success(a.isRecord ? "O registro foi excluído." : (a.type == .task ? "A tarefa foi excluída." : "A atividade foi excluída."))
            ChangeFeed.shared.bump(.activities)
            onDeleted?(a)
        } catch APIError.cancelled {
        } catch {
            toasts.error(error)
        }
    }
}

extension View {
    /// Apresenta as folhas e confirmações do `ActsActionCenter`.
    func actsActions(_ center: ActsActionCenter) -> some View {
        modifier(ActsActionsPresenter(center: center))
    }

    /// Deslizar e menu de contexto de uma linha de atividade.
    func actsRowActions(_ a: Activity, center: ActsActionCenter) -> some View {
        modifier(ActsRowActions(activity: a, center: center))
    }
}

private struct ActsActionsPresenter: ViewModifier {
    @Bindable var center: ActsActionCenter
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
        content
            .sheet(item: $center.sheet) { sheet in
                sheetView(sheet)
            }
            .confirmationDialog(reopenTitle, isPresented: isPresent($center.reopenTarget), titleVisibility: .visible,
                                presenting: center.reopenTarget) { a in
                Button("Reabrir") { Task { await center.performReopen(a, client: session.client, toasts: toasts) } }
                    .accessibilityIdentifier("activity.reopen.confirm")
                Button("Cancelar", role: .cancel) {}
            } message: { a in
                Text("“\(a.title)” voltará para as atividades em aberto.")
            }
            .confirmationDialog(deleteTitle, isPresented: isPresent($center.deleteTarget), titleVisibility: .visible,
                                presenting: center.deleteTarget) { a in
                if a.isRecurring {
                    Button("Excluir somente esta", role: .destructive) {
                        Task { await center.performDelete(a, following: false, client: session.client, toasts: toasts) }
                    }
                    Button("Excluir esta e as próximas", role: .destructive) {
                        Task { await center.performDelete(a, following: true, client: session.client, toasts: toasts) }
                    }
                } else {
                    Button("Excluir", role: .destructive) {
                        Task { await center.performDelete(a, following: false, client: session.client, toasts: toasts) }
                    }
                    .accessibilityIdentifier("activity.delete.confirm")
                }
                Button("Cancelar", role: .cancel) {}
            } message: { a in
                Text(a.isRecurring ? "Esta atividade faz parte de uma série. Ela ficará na lixeira por 30 dias."
                    : "A atividade ficará na lixeira por 30 dias e poderá ser restaurada.")
            }
    }

    @ViewBuilder
    private func sheetView(_ sheet: ActsActionCenter.Sheet) -> some View {
        switch sheet {
        case let .edit(a):
            ActivityFormScreen(activityId: a.id, type: a.type, context: nil)
        case let .duplicate(a):
            ActivityFormScreen(duplicating: a)
        case let .close(a, cancel):
            ActsCloseSheet(activity: a, canceling: cancel) { detail in center.onUpdated?(detail) }
        case let .reschedule(a):
            ActsRescheduleSheet(activity: a, center: center)
        case let .responsible(a):
            ActsResponsibleSheet(activity: a, center: center)
        }
    }

    private var reopenTitle: String {
        guard let a = center.reopenTarget else { return "Reabrir" }
        return "Deseja reabrir \(a.type.article == "a" ? "esta" : "este") \(a.type.noun)?"
    }

    private var deleteTitle: String {
        guard let a = center.deleteTarget else { return "Excluir" }
        return a.isRecord ? "Deseja excluir este registro?" : "Deseja excluir esta atividade?"
    }
}

private struct ActsRowActions: ViewModifier {
    let activity: Activity
    let center: ActsActionCenter
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
        let p = ActsPerms.of(activity, session)
        let a = activity
        return content
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if p.canComplete, !a.isRecord {
                    Button { center.toggleCompletion(a) } label: {
                        Label(a.isOpen ? "Concluir" : "Reabrir", icon: a.isOpen ? OIcon.check : OIcon.undo)
                    }
                    .tint(a.isOpen ? Color.oSuccess : Color.oPrimary)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if p.canDelete {
                    // Sem `role: .destructive`: a lista tiraria a linha antes da confirmação.
                    Button { center.delete(a) } label: { Label("Excluir", icon: .trashAlt) }
                        .tint(Color.oDanger)
                }
                if p.canEdit, !a.isRecord, a.isOpen {
                    Button { center.reschedule(a) } label: { Label("Reagendar", icon: .calendarAlt) }
                        .tint(Color.oPrimary)
                }
            }
            .contextMenu { menu(a, p) }
    }

    @ViewBuilder
    private func menu(_ a: Activity, _ p: ActivityPermissions) -> some View {
        if p.canComplete, !a.isRecord {
            Button { center.toggleCompletion(a) } label: { Label(ActsText.completionLabel(a), icon: a.isOpen ? OIcon.check : OIcon.undo) }
            if a.isOpen {
                Button(role: .destructive) { center.cancel(a) } label: { Label("Cancelar \(a.type.noun)", icon: .timesCircle) }
            }
        }
        if p.canEdit {
            Button { center.edit(a) } label: { Label("Editar", icon: .edit) }
            if !a.isRecord {
                Button { center.reschedule(a) } label: { Label("Reagendar", icon: .calendarAlt) }
                Button { center.changeResponsible(a) } label: { Label("Alterar responsável", icon: .userEdit) }
                Menu {
                    ForEach(ActivityPriority.levels, id: \.self) { level in
                        Button(ActivityPriority.label(level)) {
                            Task { await center.setPriority(a, level, client: session.client, toasts: toasts) }
                        }
                        .disabled(level == a.priority)
                    }
                } label: { Label("Prioridade", icon: .flag) }
            }
        }
        if !a.isRecord, !ActsPerms.readOnly(session), session.member?.canCreateActivity(a.type) == true {
            Button { center.duplicate(a) } label: { Label("Duplicar", icon: .clone) }
        }
        if p.canDelete {
            Button(role: .destructive) { center.delete(a) } label: { Label("Excluir", icon: .trashAlt) }
        }
    }
}

// MARK: - Concluir ou cancelar

/// Resultado (ou motivo) opcional e documentos, enviados no mesmo pedido com a chave de idempotência
/// (`ActivityCompletion` do web).
struct ActsCloseSheet: View {
    let activity: Activity
    let canceling: Bool
    var onDone: (ActivityDetail) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var result = ""
    @State private var files: [PickedFile] = []
    @State private var runner = ActionRunner()

    private static let maxResult = 5000

    var body: some View {
        OFormSheet(canceling ? "Cancelar \(activity.type.noun)" : "Concluir \(activity.type.noun)",
                   confirmTitle: canceling ? "Confirmar" : "Concluir",
                   isSaving: runner.isRunning,
                   canConfirm: result.count <= Self.maxResult,
                   error: errorText,
                   onConfirm: { Task { await submit() } }) {
            HStack(alignment: .top, spacing: OSpace.sm) {
                ActsTypeStripe(type: activity.type)
                Text(activity.title).font(.oHeadline).foregroundStyle(Color.oText)
            }
            .fixedSize(horizontal: false, vertical: true)
            OTextArea(canceling ? "Motivo (opcional)" : "Resultado (opcional)", text: $result,
                      placeholder: canceling ? "Descreva o motivo do cancelamento" : "Descreva o resultado da atividade",
                      error: result.count > Self.maxResult ? "Máximo de \(Self.maxResult) caracteres" : nil,
                      identifier: "activity.close.result")
            Text("\(result.count) / \(Self.maxResult)")
                .font(.oCaption)
                .foregroundStyle(Color.oTextMuted)
                .frame(maxWidth: .infinity, alignment: .trailing)
            OFormSection("Documentos") {
                VStack(spacing: 0) { PickedFilesList(files: $files) }
                AttachmentPicker(files: $files, label: "Adicionar documentos")
            }
        }
        .interactiveDismissDisabled(runner.isRunning || !result.isEmpty || !files.isEmpty)
        .presentationDetents([.medium, .large])
    }

    private var errorText: String? {
        guard let error = runner.error else { return nil }
        return "\(error.userMessage) \(canceling ? "O motivo" : "O resultado") e os documentos foram mantidos."
    }

    private func submit() async {
        let uploads = files.map { ActivityUploadFile(name: $0.name, data: $0.data, mimeType: $0.mimeType) }
        let text = result
        let a = activity
        let isCancel = canceling
        let client = session.client
        var saved: ActivityDetail?
        let ok = await runner.run { key in
            let svc = ActivitiesService(client: client)
            let k: String? = uploads.isEmpty ? nil : key
            if isCancel {
                saved = try await svc.cancel(id: a.id, reason: text, files: uploads, idempotencyKey: k)
            } else {
                saved = try await svc.complete(id: a.id, result: text, files: uploads, idempotencyKey: k)
            }
        }
        guard ok, let saved else { return }
        toasts.success(isCancel ? "Atividade cancelada." : "Atividade concluída.")
        ChangeFeed.shared.bump(.activities)
        onDone(saved)
        dismiss()
    }
}

// MARK: - Reagendar

struct ActsRescheduleSheet: View {
    let activity: Activity
    let center: ActsActionCenter

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var day = Date()
    @State private var time = Date()
    @State private var saving = false

    private var tz: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        OFormSheet("Reagendar", confirmTitle: "Reagendar", isSaving: saving, onConfirm: { applyPicked() }) {
            VStack(alignment: .leading, spacing: 4) {
                Text(activity.title).font(.oHeadline).foregroundStyle(Color.oText)
                Text(ActsText.when(activity, tz).nilIfBlank ?? "Sem data").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            }
            OFormSection("Atalhos") {
                HStack(spacing: OSpace.sm) {
                    OButton("Amanhã", variant: .secondary, size: .small) { apply(.tomorrow) }
                    OButton("Próxima segunda", variant: .secondary, size: .small) { apply(.nextMonday) }
                }
                if activity.type == .task, activity.dueDate != nil {
                    OButton("Remover a data", icon: .times, variant: .dangerGhost, size: .small) { apply(.none) }
                }
            }
            OFormSection(activity.hasScheduledTime ? "Nova data e hora" : "Nova data") {
                ODateField("Data", date: $day)
                if activity.hasScheduledTime {
                    ODateField("Hora de início", date: $time, components: [.hourAndMinute])
                }
            }
        }
        .environment(\.timeZone, tz)
        .presentationDetents([.medium, .large])
        .onAppear {
            let current = activity.scheduleDay(timeZone: tz) ?? ActsClock.today(tz)
            day = ActsClock.noon(current, tz)
            time = activity.startAt ?? ActsClock.nextHalfHour(tz)
        }
    }

    private func apply(_ preset: ActivityReschedulePreset) {
        let a = activity
        let client = session.client
        saving = true
        Task {
            let ok = await center.run(a, client: client, toasts: toasts, success: "Atividade reagendada.") { svc in
                try await svc.reschedule(id: a.id, preset)
            }
            saving = false
            if ok { dismiss() }
        }
    }

    private func applyPicked() {
        let target = LocalDate(day, timeZone: tz)
        let a = activity
        let start: Date? = a.hasScheduledTime ? ActsClock.moving(time, to: target, tz) : nil
        let client = session.client
        saving = true
        Task {
            let ok = await center.run(a, client: client, toasts: toasts, success: "Atividade reagendada.") { svc in
                try await svc.reschedule(id: a.id, to: target, startAt: start)
            }
            saving = false
            if ok { dismiss() }
        }
    }
}

// MARK: - Responsável

/// Lista de usuários ativos e equipes com membros, com busca.
struct ActsResponsibleList: View {
    let current: ActsResponsible?
    let onSelect: (ActsResponsible) -> Void

    @Environment(SessionStore.self) private var session
    @State private var directory = ActsDirectory.shared
    @State private var query = ""

    var body: some View {
        let me = session.me?.user.id
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let users = directory.activeMembers.filter { q.isEmpty || $0.name.lowercased().contains(q) }
        let teams = directory.assignableTeams.filter { q.isEmpty || $0.name.lowercased().contains(q) }
        List {
            Section {
                OSearchField(text: $query, placeholder: "Buscar pessoa ou equipe")
                    .listRowInsets(EdgeInsets(top: OSpace.sm, leading: 0, bottom: OSpace.sm, trailing: 0))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            if directory.members.isEmpty {
                Group {
                    if directory.failed {
                        ActsInlineError(error: APIError.network(message: "")) { await directory.ensure(session, force: true) }
                    } else {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    }
                }
                .listRowBackground(Color.oSurface)
            }
            Section {
                ForEach(users) { m in
                    row(m.userId == me ? "\(m.name) (eu)" : m.name, subtitle: m.email, selected: current == .user(m.userId)) {
                        onSelect(.user(m.userId))
                    }
                }
            } header: {
                Text("Usuários").font(.oFootnote).foregroundStyle(Color.oTextMuted).textCase(nil)
            }
            if !teams.isEmpty {
                Section {
                    ForEach(teams) { t in
                        row(t.name, subtitle: t.memberIds.count == 1 ? "1 membro" : "\(t.memberIds.count) membros",
                            selected: current == .team(t.id)) { onSelect(.team(t.id)) }
                    }
                } header: {
                    Text("Equipes").font(.oFootnote).foregroundStyle(Color.oTextMuted).textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OSpace.md)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .task { await directory.ensure(session) }
    }

    private func row(_ title: String, subtitle: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            OListRow(title, subtitle: subtitle) {
                OAvatar(name: title, size: 32)
            } trailing: {
                if selected { IconView(.check, size: 16).foregroundStyle(Color.oPrimary) }
            }
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.oSurface)
        .listRowSeparatorTint(Color.oBorderSubtle)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ActsResponsibleSheet: View {
    let activity: Activity
    let center: ActsActionCenter

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let busy = center.busyIds.contains(activity.id)
        NavigationStack {
            ActsResponsibleList(current: ActsResponsible.of(activity)) { choice in
                let a = activity
                let client = session.client
                Task {
                    let ok = await center.run(a, client: client, toasts: toasts, success: "Responsável alterado.") { svc in
                        try await svc.quick(id: a.id, choice.patch)
                    }
                    if ok { dismiss() }
                }
            }
            .disabled(busy)
            .navigationTitle("Alterar responsável")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton { dismiss() }.disabled(busy)
                }
                if busy {
                    ToolbarItem(placement: .confirmationAction) { ProgressView() }
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }
}
