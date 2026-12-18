import Observation
import OrvyaKit
import SwiftUI

/// Contexto de criação, como o `quickAdd(kind, context)` do web.
struct ActivityFormContext {
    var date: LocalDate?
    /// Início sugerido (eventos e audiências).
    var start: Date?
    var matter: SuggestOption?
    var parentActivityId: String?
    var taskListId: String?
    var publicationId: String?
    var movementId: String?
    var hearingSuggestion: HearingSuggestion?
    /// Título já escolhido da tabela do escritório (proposta do Assistente com o item cadastrado).
    var titleItem: ActivityTitleCatalogItem?
    /// Descrição inicial (sugestão do Assistente com o motivo e o fundamento do prazo).
    var description: String?
    var onSaved: (@MainActor (ActivityDetail) -> Void)?
}

struct ActivityFormRequest: Identifiable {
    let id = UUID()
    var type: ActivityType
    var editId: String?
    var context = ActivityFormContext()
}

struct RecordFormRequest: Identifiable {
    let id = UUID()
    var editId: String?
    var matter: SuggestOption?
    var onSaved: (@MainActor (ActivityDetail) -> Void)?
}

/// Ações de uma atividade em qualquer lista ou no detalhe: concluir, cancelar, reabrir, excluir, reagendar,
/// trocar responsável e prioridade, editar. Os diálogos são apresentados por `.activityActions(center)`.
@MainActor
@Observable
final class ActivityActionCenter {
    enum Sheet: Identifiable {
        case form(ActivityFormRequest)
        case record(RecordFormRequest)
        case close(Activity, cancel: Bool)
        case reschedule(Activity)
        case responsible(Activity)

        var id: String {
            switch self {
            case let .form(r): "form-\(r.id)"
            case let .record(r): "record-\(r.id)"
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
    /// Chamado depois de excluir (o detalhe fecha) ou concluir pelo detalhe.
    @ObservationIgnored var onDeleted: (@MainActor (Activity) -> Void)?
    @ObservationIgnored var onUpdated: (@MainActor (ActivityDetail) -> Void)?

    func create(_ type: ActivityType, context: ActivityFormContext = ActivityFormContext()) {
        sheet = .form(ActivityFormRequest(type: type, editId: nil, context: context))
    }

    func edit(_ a: Activity) {
        if a.isRecord {
            sheet = .record(RecordFormRequest(editId: a.id, matter: nil))
        } else {
            sheet = .form(ActivityFormRequest(type: a.type, editId: a.id))
        }
    }

    /// Concluir abre o diálogo de resultado; encerrada, a ação é reabrir (com confirmação).
    func toggleCompletion(_ a: Activity) {
        if a.isOpen { sheet = .close(a, cancel: false) } else { reopenTarget = a }
    }

    func cancel(_ a: Activity) { sheet = .close(a, cancel: true) }
    func reschedule(_ a: Activity) { sheet = .reschedule(a) }
    func changeResponsible(_ a: Activity) { sheet = .responsible(a) }
    func delete(_ a: Activity) { deleteTarget = a }

    /// Roda a alteração com o indicador da linha; devolve `true` quando o servidor confirmou (as folhas só fecham assim).
    @discardableResult
    func run(_ a: Activity, session: SessionStore, toasts: ToastCenter, success: String = "Atividade atualizada.",
             _ action: @escaping (ActivitiesService) async throws -> ActivityDetail) async -> Bool {
        guard !busyIds.contains(a.id) else { return false }
        busyIds.insert(a.id)
        defer { busyIds.remove(a.id) }
        do {
            let detail = try await action(ActivitiesService(client: session.client))
            toasts.success(success)
            ActivityEvents.shared.changed()
            onUpdated?(detail)
            return true
        } catch APIError.cancelled {
            return false
        } catch {
            toasts.error(error)
            return false
        }
    }

    func setPriority(_ a: Activity, _ value: Int, session: SessionStore, toasts: ToastCenter) async {
        await run(a, session: session, toasts: toasts) { try await $0.quick(id: a.id, ActivityQuickPatch(priority: value)) }
    }

    func performReopen(_ a: Activity, session: SessionStore, toasts: ToastCenter) async {
        await run(a, session: session, toasts: toasts, success: "Atividade reaberta.") { try await $0.reopen(id: a.id) }
    }

    func performDelete(_ a: Activity, session: SessionStore, toasts: ToastCenter) async {
        guard !busyIds.contains(a.id) else { return }
        busyIds.insert(a.id)
        defer { busyIds.remove(a.id) }
        do {
            try await ActivitiesService(client: session.client).delete(id: a.id)
            toasts.success(a.type == .task ? "A tarefa foi excluída." : "A atividade foi excluída.")
            ActivityEvents.shared.changed()
            onDeleted?(a)
        } catch APIError.cancelled {
        } catch {
            toasts.error(error)
        }
    }
}

extension View {
    /// Apresenta os formulários e diálogos do `ActivityActionCenter`.
    func activityActions(_ center: ActivityActionCenter) -> some View {
        modifier(ActivityActionsPresenter(center: center))
    }
}

private struct ActivityActionsPresenter: ViewModifier {
    @Bindable var center: ActivityActionCenter
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
        content
            .sheet(item: $center.sheet) { sheet in
                switch sheet {
                case let .form(request): ActivityFormView(request: request)
                case let .record(request): ActivityRecordFormView(request: request)
                case let .close(a, cancel): ActivityCloseSheet(activity: a, canceling: cancel) { detail in center.onUpdated?(detail) }
                case let .reschedule(a): ActivityRescheduleSheet(activity: a, center: center)
                case let .responsible(a): ActivityResponsibleSheet(activity: a, center: center)
                }
            }
            .confirmationDialog(reopenTitle, isPresented: Binding(get: { center.reopenTarget != nil }, set: { if !$0 { center.reopenTarget = nil } }),
                                titleVisibility: .visible, presenting: center.reopenTarget) { a in
                Button("Reabrir") { Task { await center.performReopen(a, session: session, toasts: toasts) } }
                    .accessibilityIdentifier("activities.reabrir.confirmar")
                Button("Cancelar", role: .cancel) {}
            } message: { a in
                Text("“\(a.title)” voltará para as atividades em aberto.")
            }
            .confirmationDialog("Deseja excluir esta atividade?", isPresented: Binding(get: { center.deleteTarget != nil }, set: { if !$0 { center.deleteTarget = nil } }),
                                titleVisibility: .visible, presenting: center.deleteTarget) { a in
                Button("Excluir", role: .destructive) { Task { await center.performDelete(a, session: session, toasts: toasts) } }
                    .accessibilityIdentifier("activities.excluir.confirmar")
                Button("Cancelar", role: .cancel) {}
            } message: { a in
                Text(a.isRecurring ? "Somente esta ocorrência será excluída. A atividade ficará na lixeira por 30 dias."
                    : "A atividade ficará na lixeira por 30 dias e poderá ser restaurada.")
            }
    }

    private var reopenTitle: String {
        guard let a = center.reopenTarget else { return "Reabrir" }
        return "Deseja reabrir \(a.type.article == "a" ? "esta" : "este") \(a.type.noun)?"
    }
}

/// Ações de deslizar e o menu de contexto de uma linha de atividade.
struct ActivityRowActions: ViewModifier {
    let activity: Activity
    let center: ActivityActionCenter
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
        let p = session.activityPermissions(activity)
        let a = activity
        content
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if p.canComplete, !a.isRecord {
                    Button { center.toggleCompletion(a) } label: {
                        Label(a.isOpen ? "Concluir" : "Reabrir", systemImage: a.isOpen ? OrvyaIcon.complete : OrvyaIcon.reopen)
                    }
                    .tint(a.isOpen ? Color.statusSuccess : Color.brandPrimary)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if p.canDelete {
                    // Sem `role: .destructive`: com ele a lista tira a linha antes da confirmação e ela volta se a pessoa desistir.
                    Button { center.delete(a) } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                        .tint(Color.statusDanger)
                }
                if p.canEdit, !a.isRecord {
                    Button { center.reschedule(a) } label: { Label("Reagendar", systemImage: OrvyaIcon.reschedule) }
                        .tint(Color.brandPrimary)
                }
            }
            .contextMenu {
                if p.canComplete, !a.isRecord {
                    Button { center.toggleCompletion(a) } label: { Label(ActivityText.completionLabel(a), systemImage: a.isOpen ? OrvyaIcon.complete : OrvyaIcon.reopen) }
                    if !a.isCanceled {
                        // O mesmo ícone do "Cancelar" da folha de ações do detalhe.
                        Button(role: .destructive) { center.cancel(a) } label: { DestructiveLabel("Cancelar \(a.type.noun)", systemImage: "xmark.circle") }
                    }
                }
                if p.canEdit {
                    Button { center.edit(a) } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                    if !a.isRecord {
                        Button { center.reschedule(a) } label: { Label("Reagendar", systemImage: OrvyaIcon.reschedule) }
                        Button { center.changeResponsible(a) } label: { Label("Alterar responsável", systemImage: OrvyaIcon.responsible) }
                        Menu {
                            ForEach(ActivityPriority.levels, id: \.self) { level in
                                Button(ActivityPriority.label(level)) { Task { await center.setPriority(a, level, session: session, toasts: toasts) } }
                                    .disabled(level == a.priority)
                            }
                        } label: { Label("Prioridade", systemImage: OrvyaIcon.priority) }
                    }
                }
                if p.canDelete {
                    Button(role: .destructive) { center.delete(a) } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                }
            }
    }
}

extension View {
    func activityRowActions(_ a: Activity, center: ActivityActionCenter) -> some View {
        modifier(ActivityRowActions(activity: a, center: center))
    }
}

// MARK: - Concluir ou cancelar

/// Resultado (ou motivo) opcional e documentos, enviados no mesmo pedido com a chave de idempotência.
struct ActivityCloseSheet: View {
    let activity: Activity
    let canceling: Bool
    var onDone: (ActivityDetail) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var result = ""
    @State private var files: [PickedFile] = []
    @State private var runner = ActionRunner()
    @State var confirmDiscard = false

    private static let maxResult = 5000

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Text(activity.title).font(.orvya(.headline))
                    }
                    if let error = runner.error {
                        Section {
                            BannerView(text: "\(error.userMessage) \(canceling ? "O motivo" : "O resultado") e os documentos foram mantidos. Se a conexão caiu, confira a atividade antes de tentar de novo.",
                                       tone: .danger, systemImage: "exclamationmark.triangle")
                                .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                                .listRowBackground(Color.clear)
                        }
                    }
                    Section {
                        TextField(canceling ? "Descreva o motivo do cancelamento" : "Descreva o resultado da atividade", text: $result, axis: .vertical)
                            .lineLimit(4...10)
                            .accessibilityIdentifier("activities.conclusao.resultado")
                    } header: {
                        Text(canceling ? "Motivo" : "Resultado")
                    } footer: {
                        HStack {
                            Text("Opcional.")
                            Spacer()
                            Text("\(result.count) / \(Self.maxResult)")
                                .foregroundStyle(result.count > Self.maxResult ? Color.statusDanger : Color.graphite)
                        }
                    }
                    Section("Documentos") {
                        PickedFilesList(files: $files)
                        AttachmentPicker(files: $files, label: "Adicionar documentos")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .navigationTitle("\(canceling ? "Cancelar" : "Concluir") \(activity.type.noun)")
            .navigationBarTitleDisplayMode(.inline)
            // "Concluir" ou "Cancelar tarefa" fixo embaixo, como no rodapé do web.
            .orvyaBottomAction(canceling ? "Cancelar \(activity.type.noun)" : "Concluir", role: canceling ? .destructive : nil,
                               isEnabled: result.count <= Self.maxResult,
                               isLoading: runner.isRunning, identifier: "activities.conclusao.confirmar") {
                Task { await submit() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    // O X das demais folhas; "Voltar" fica como rótulo (um "Cancelar" se confundiria com "Cancelar tarefa").
                    SheetCloseButton("Voltar") { if result.isEmpty && files.isEmpty { dismiss() } else { confirmDiscard = true } }
                        .disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .confirmationDialog("Descartar o que foi preenchido?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            }
            .interactiveDismissDisabled(runner.isRunning || !result.isEmpty || !files.isEmpty)
        }
    }

    private func submit() async {
        let uploads = files.map { ActivityUploadFile(name: $0.name, data: $0.data, mimeType: $0.mimeType) }
        var saved: ActivityDetail?
        let ok = await runner.run { key in
            let svc = ActivitiesService(client: session.client)
            let k: String? = uploads.isEmpty ? nil : key
            if canceling {
                saved = try await svc.cancel(id: activity.id, reason: result, files: uploads, idempotencyKey: k)
            } else {
                saved = try await svc.complete(id: activity.id, result: result, files: uploads, idempotencyKey: k)
            }
        }
        guard ok, let saved else { return }
        toasts.success(canceling ? "Atividade cancelada." : "Atividade concluída.")
        ActivityEvents.shared.changed()
        onDone(saved)
        dismiss()
    }
}

// MARK: - Reagendar

struct ActivityRescheduleSheet: View {
    let activity: Activity
    let center: ActivityActionCenter

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var day = Date()
    @State private var time = Date()
    @State private var saving = false

    var body: some View {
        let tz = session.activityTimeZone
        NavigationStack {
            Form {
                Group {
                    Section {
                        Text(activity.title).font(.orvya(.headline))
                        Text(ActivityText.when(activity, tz).nilIfBlank ?? "Sem data").foregroundStyle(Color.graphite)
                    }
                    Section("Atalhos") {
                        Button("Amanhã") { apply(.tomorrow) }
                        Button("Próxima segunda") { apply(.nextMonday) }
                        if activity.type == .task, activity.dueDate != nil {
                            Button("Remover a data", role: .destructive) { apply(.none) }
                        }
                    }
                    Section(activity.hasScheduledTime ? "Nova data e hora" : "Nova data") {
                        DatePicker("Data", selection: $day, displayedComponents: [.date])
                        if activity.hasScheduledTime {
                            DatePicker("Hora de início", selection: $time, displayedComponents: [.hourAndMinute])
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .environment(\.timeZone, tz)
            .disabled(saving)
            .navigationTitle("Reagendar")
            .navigationBarTitleDisplayMode(.inline)
            // A data escolhida nos seletores vale pelo botão fixo embaixo; os atalhos aplicam com um toque.
            .orvyaBottomAction("Reagendar", isLoading: saving, identifier: "activities.reagendar.aplicar") { applyPicked() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .onAppear {
                let current = activity.scheduleDay(timeZone: tz) ?? LocalDate(Date(), timeZone: tz)
                day = ActivityClock.noon(current, tz)
                time = activity.startAt ?? ActivityClock.nextHalfHour(tz)
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Com erro, a folha continua aberta com a data escolhida (o aviso sai no toast) para tentar de novo.
    private func apply(_ preset: ActivityReschedulePreset) {
        let a = activity
        saving = true
        Task {
            let ok = await center.run(a, session: session, toasts: toasts, success: "Atividade reagendada.") { svc in
                // Com hora, os atalhos mantêm o horário (o servidor desloca o início).
                try await svc.reschedule(id: a.id, preset)
            }
            saving = false
            if ok { dismiss() }
        }
    }

    private func applyPicked() {
        let tz = session.activityTimeZone
        let target = LocalDate(day, timeZone: tz)
        let a = activity
        let start: Date? = a.hasScheduledTime ? ActivityClock.moving(time, to: target, tz) : nil
        saving = true
        Task {
            let ok = await center.run(a, session: session, toasts: toasts, success: "Atividade reagendada.") { svc in
                try await svc.reschedule(id: a.id, to: target, startAt: start)
            }
            saving = false
            if ok { dismiss() }
        }
    }
}

// MARK: - Responsável

/// Escolha de um usuário ativo ou de uma equipe com membros.
enum ResponsibleChoice: Hashable {
    case user(String)
    case team(String)
}

struct ResponsibleList: View {
    let current: ResponsibleChoice?
    var popsOnSelect = false
    let onSelect: (ResponsibleChoice) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var directory = ActivityDirectory.shared
    @State private var query = ""

    var body: some View {
        let me = session.me?.user.id
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let users = directory.activeMembers.filter { q.isEmpty || $0.name.lowercased().contains(q) }
        let teams = directory.assignableTeams.filter { q.isEmpty || $0.name.lowercased().contains(q) }
        List {
            Group {
                if directory.failed && directory.members.isEmpty {
                    ErrorStateView(error: APIError.network(message: "")) { await directory.ensure(session, force: true) }
                } else if directory.members.isEmpty {
                    // Primeira carga dos membros e equipes: sem isto, a seção ficava vazia, como se não houvesse ninguém.
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                Section("Usuários") {
                    ForEach(users) { m in
                        row(m.userId == me ? "\(m.name) (eu)" : m.name, subtitle: m.email, selected: current == .user(m.userId)) { pick(.user(m.userId)) }
                    }
                }
                if !teams.isEmpty {
                    Section("Equipes") {
                        ForEach(teams) { t in
                            row(t.name, subtitle: t.memberIds.count == 1 ? "1 membro" : "\(t.memberIds.count) membros", selected: current == .team(t.id)) { pick(.team(t.id)) }
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .searchable(text: $query, prompt: "Buscar pessoa ou equipe")
        .task { await directory.ensure(session) }
    }

    private func pick(_ choice: ResponsibleChoice) {
        onSelect(choice)
        if popsOnSelect { dismiss() }
    }

    private func row(_ title: String, subtitle: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                AvatarView(name: title, size: 28)
                VStack(alignment: .leading) {
                    Text(title).foregroundStyle(Color.orvyaInk)
                    if let subtitle { Text(subtitle).font(.orvya(.caption)).foregroundStyle(Color.graphite) }
                }
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(Color.brandPrimary) }
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ActivityResponsibleSheet: View {
    let activity: Activity
    let center: ActivityActionCenter

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Enquanto o servidor confirma, a lista fica travada (um segundo toque fechava a folha antes da resposta) e o
        // indicador aparece no lugar da confirmação; com erro, a folha continua aberta.
        let busy = center.busyIds.contains(activity.id)
        NavigationStack {
            ResponsibleList(current: activity.responsibleTeamId.map(ResponsibleChoice.team) ?? activity.responsibleId.map(ResponsibleChoice.user)) { choice in
                let a = activity
                Task {
                    let patch: ActivityQuickPatch
                    switch choice {
                    case let .user(id): patch = ActivityQuickPatch(responsibleId: id)
                    case let .team(id): patch = ActivityQuickPatch(responsibleTeamId: id)
                    }
                    let ok = await center.run(a, session: session, toasts: toasts, success: "Responsável alterado.") { svc in
                        try await svc.quick(id: a.id, patch)
                    }
                    if ok { dismiss() }
                }
            }
            .disabled(busy)
            .navigationTitle("Alterar responsável")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(busy) }.orvyaHeaderTint() }
                if busy {
                    ToolbarItem(placement: .confirmationAction) { ProgressView() }
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }
}
