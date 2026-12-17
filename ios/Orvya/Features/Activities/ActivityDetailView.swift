import OrvyaKit
import SwiftUI
import UIKit

/// Página da atividade (`ActivityOverlay` do web) no padrão do Astrea: no topo, só o título (com a barra na cor do tipo),
/// o selo da data e as linhas de dados; depois as observações, o resultado e os anexos. Concluir e
/// cancelar ficam fixos embaixo, editar fica na cápsula do topo e as demais ações na folha do "…". Registros mostram só o
/// texto, os anexos, a data e quem registrou.
struct ActivityDetailView: View {
    let id: String

    init(id: String) { self.id = id }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var state: LoadState<ActivityDetail> = .idle
    @State private var center = ActivityActionCenter()
    @State private var directory = ActivityDirectory.shared
    @State private var events = ActivityEvents.shared
    @State private var notes = ""
    @State private var notesSeed = ""
    @State private var savingNotes = false
    @State private var previewer = FilePreviewer()
    @State private var newFiles: [PickedFile] = []
    @State private var uploading = false
    @State private var removingAttachment: ActivityAttachment?
    @State private var showActions = false
    @State private var choosingPriority = false

    /// Coluna dos ícones do cabeçalho: a mesma do `MetaRow` (ícone de 28 pt e 16 pt até o texto).

    var body: some View {
        Group {
            switch state {
            case .idle, .loading:
                LoadingStateView()
            case let .failed(error):
                ErrorStateView(error: error) { await load() }
            case let .loaded(d):
                content(d)
            }
        }
        .navigationTitle(barTitle)
        .navigationBarTitleDisplayMode(.inline)
        .activityActions(center)
        .filePreview(previewer)
        .task {
            // Só fecha quando a excluída é esta atividade.
            center.onDeleted = { deleted in if deleted.id == id { dismiss() } }
            center.onUpdated = { d in apply(d) }
            await directory.ensure(session)
            if state.value == nil { await load() }
        }
        .onChange(of: events.revision) { Task { await load() } }
        .refreshable { await load() }
    }

    /// Carregada, a barra fica só com os botões: o tipo e o título estão no cabeçalho do conteúdo, como no Astrea.
    private var barTitle: String { state.value == nil ? "Atividade" : "" }

    private func apply(_ d: ActivityDetail) {
        guard d.id == id else { return }
        state = .loaded(d)
        if notes == notesSeed || !(d.permissions.canEdit && !session.activityReadOnly) {
            notes = d.activity.description ?? ""
            notesSeed = notes
        }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do {
            apply(try await ActivitiesService(client: session.client).detail(id: id))
        } catch APIError.cancelled {
        } catch {
            if state.value == nil || (error as? APIError)?.isNotFound == true { state = .failed(error) }
        }
    }

    private func perms(_ d: ActivityDetail) -> ActivityPermissions {
        session.activityReadOnly ? ActivityPermissions(canEdit: false, canDelete: false, canComplete: false) : d.permissions
    }

    // MARK: - Conteúdo

    @ViewBuilder private func content(_ d: ActivityDetail) -> some View {
        let a = d.activity
        let p = perms(d)
        let tz = session.activityTimeZone
        List {
            Group {
                header(d, p: p)
                if a.isRecord {
                    Section("Registro") {
                        Text(ActivityText.plainText(fromHTML: a.description)).textSelection(.enabled)
                    }
                    attachmentsSection(d, canEdit: p.canEdit)
                } else {
                    notesSection(d, canEdit: p.canEdit)
                    if !a.isOpen, let result = a.completionResult?.nilIfBlank {
                        Section(a.isCanceled ? "Motivo do cancelamento" : "Resultado") {
                            Text(result).textSelection(.enabled)
                            let sig = ActivityText.signature(a, directory, tz)
                            if !sig.isEmpty { Text(sig).font(.orvya(.footnote)).foregroundStyle(Color.graphite) }
                        }
                    }
                    attachmentsSection(d, canEdit: p.canEdit)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("activities.detalhe")
        .orvyaBottomInset { actionBar(a, p: p) }
        .toolbar { toolbarItems(d, p: p) }
        .orvyaActionSheet(isPresented: $showActions) { sheetActions(d, p: p) }
        .confirmationDialog("Prioridade", isPresented: $choosingPriority, titleVisibility: .visible) {
            ForEach(ActivityPriority.levels.filter { $0 != a.priority }, id: \.self) { level in
                Button(ActivityPriority.label(level)) { Task { await center.setPriority(a, level, session: session, toasts: toasts) } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Atual: \(ActivityPriority.text(a.priority)).")
        }
        .onChange(of: newFiles) { _, files in
            guard !files.isEmpty else { return }
            Task { await upload(d, files) }
        }
        .confirmationDialog("Excluir o anexo?", isPresented: Binding(get: { removingAttachment != nil }, set: { if !$0 { removingAttachment = nil } }),
                            titleVisibility: .visible, presenting: removingAttachment) { att in
            Button("Excluir", role: .destructive) { Task { await removeAttachment(d, att) } }
            Button("Cancelar", role: .cancel) {}
        } message: { att in Text(att.fileName) }
    }

    // MARK: - Cabeçalho

    /// Cabeçalho do Astrea, sem cartão: só o título (com a barra do tipo), o selo da data e as linhas de dados.
    /// Quem pode editar toca na data (abre o calendário ali mesmo, com a hora quando a atividade tem horário), no
    /// responsável (menu nativo com usuários e equipes) ou na prioridade para alterar — sem folha inferior.
    @ViewBuilder private func header(_ d: ActivityDetail, p: ActivityPermissions) -> some View {
        let a = d.activity
        let tz = session.activityTimeZone
        let when = ActivityText.when(a, tz).nilIfBlank ?? "Sem data"
        let editable = p.canEdit && !a.isRecord
        Section {
            titleRow(a)
                .modifier(DetailPlainRow(top: 4, bottom: 12))
            DetailDateRow(activity: a, when: when, editable: editable, center: center)
                .accessibilityLabel("Data: \(when)")
                .accessibilityIdentifier("activities.detalhe.data")
                .modifier(DetailPlainRow())
            DetailResponsibleRow(activity: a, editable: editable, center: center)
                .accessibilityIdentifier("activities.detalhe.responsavel")
                .modifier(DetailPlainRow())
            if !a.isRecord {
                DetailEditableRow(editable: editable, hint: "Alterar prioridade", action: { choosingPriority = true }) {
                    MetaRow(systemImage: Self.priorityIcon(a.priority), label: "Prioridade") { Text(ActivityPriority.text(a.priority)) }
                }
                .modifier(DetailPlainRow())
            }
            ForEach(d.breadcrumbs) { b in
                breadcrumbRow(b)
                    .modifier(DetailPlainRow())
            }
            if a.isRecord {
                metaRow(OrvyaIcon.createdBy, "Registrado por", directory.name(a.createdById))
                metaRow("clock", "Registrado em", BR.dateTime(a.createdAt, timeZone: tz))
            } else {
                detailRows(a)
            }
        }
    }

    /// Só o título grande, com a barra fina no tom claro do tipo à esquerda, como o detalhe do evento no Calendário do iPhone. Sem
    /// a legenda do tipo, o ícone e o círculo de concluir (pedido do dono do produto em 30/11/2026): concluir e reabrir
    /// ficam nos botões fixos embaixo, e o tipo vai na leitura de tela.
    private func titleRow(_ a: Activity) -> some View {
        Text(a.title)
            .font(.orvya(.title, weight: .bold))
            .strikethrough(a.isDone)
            .foregroundStyle(Color.orvyaInk)
            .textSelection(.enabled)
            .accessibilityValue(a.type.label)
            .accessibilityIdentifier("activities.detalhe.titulo")
            .frame(maxWidth: .infinity, alignment: .leading)
            // Como as listas: barra fina no tom claro do tipo, passando um pouco do texto em cima e embaixo.
            .padding(.vertical, ActivityTypeBar.inset)
            .padding(.leading, 14)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(a.type.lightTint)
                    .frame(width: ActivityTypeBar.width)
                    .accessibilityHidden(true)
            }
    }

    /// Demais dados da atividade, cada um numa linha de ícone, rótulo e valor (os vazios não aparecem).
    @ViewBuilder private func detailRows(_ a: Activity) -> some View {
        // A bandeira é o ícone da prioridade (`OrvyaIcon.priority`); a situação fica com o ícone de informação.
        metaRow("info.circle", "Situação", ActivityText.statusLabel(a))
        metaRow(OrvyaIcon.createdBy, "Criado por", directory.name(a.createdById))
        if !a.participantIds.isEmpty {
            metaRow("person.2", "Envolvidos", a.participantIds.map { directory.name($0) }.joined(separator: ", "))
        }
        metaRow("mappin.and.ellipse", "Local", [a.location, a.modality.map(ActivityModality.label)].compactMap { $0?.nilIfBlank }.joined(separator: " · "))
        metaRow("building.columns", "Fórum", [a.courthouse, a.courtRoom].compactMap { $0?.nilIfBlank }.joined(separator: " — "))
        if let link = a.meetingUrl.flatMap(URL.init(string:)) {
            Link(destination: link) {
                MetaRow(systemImage: "video", label: "Sala virtual") {
                    Text("Acessar sala virtual").foregroundStyle(Color.brandPrimary)
                }
                .contentShape(Rectangle())
            }
            .modifier(DetailPlainRow())
        }
        metaRow("bell", "Aviso", ActivityText.alert(a))
        if let rule = a.recurrenceRule {
            metaRow("repeat", "Recorrência", ActivityRecurrence.label(rule) + (a.recurrenceUntil.map { " até \(BR.date($0))" } ?? ""))
        } else if let until = a.recurrenceUntil {
            metaRow("repeat", "Repete até", BR.date(until))
        }
        if !a.externalEmails.isEmpty {
            metaRow("envelope", "Resumo enviado a", a.externalEmails.joined(separator: ", "))
        }
    }

    /// Linha de dado só de leitura; some quando o valor está vazio (como o `InfoRow`).
    @ViewBuilder private func metaRow(_ systemImage: String, _ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            MetaRow(systemImage: systemImage, label: label) {
                Text(value).textSelection(.enabled)
            }
            .modifier(DetailPlainRow())
        }
    }

    /// Vínculo (processo, atendimento ou atividade principal): abre o registro em folha nas raízes ou empilhado aqui.
    @ViewBuilder private func breadcrumbRow(_ b: ActivityBreadcrumb) -> some View {
        switch b.type {
        case "LAWSUIT", "CASE":
            RouteLink(.matter(id: b.id)) { linkRow("briefcase", "Processo", b.title) }
        case "CONSULTATION":
            RouteLink(.consultation(id: b.id)) { linkRow("bubble.left.and.text.bubble.right", "Atendimento", b.title) }
        default:
            RouteLink(.activity(id: b.id)) {
                linkRow("arrow.turn.left.up", "\(ActivityType(rawValue: b.type)?.label ?? "Atividade") principal", b.title)
            }
        }
    }

    private func linkRow(_ systemImage: String, _ label: String, _ title: String) -> some View {
        MetaRow(systemImage: systemImage, label: label) {
            Text(title).foregroundStyle(Color.brandPrimary)
        }
        .contentShape(Rectangle())
    }

    /// Ícone da prioridade na linha do cabeçalho (seta para cima na alta, para baixo na baixa).
    private static func priorityIcon(_ value: Int) -> String {
        switch value {
        case 3: "arrow.up.circle.fill"
        case 2: "equal.circle.fill"
        case 1: "arrow.down.circle.fill"
        default: "minus.circle"
        }
    }

    // MARK: - Observações

    @ViewBuilder private func notesSection(_ d: ActivityDetail, canEdit: Bool) -> some View {
        Section {
            FieldBlock(label: "Observações") {
                if canEdit {
                    TextField("Digite as observações", text: $notes, axis: .vertical)
                        .font(.orvya(.body))
                        .lineLimit(2...12)
                        .padding(.vertical, 14)
                        .orvyaFieldBackground()
                        .accessibilityIdentifier("activities.detalhe.observacoes")
                    if notes != notesSeed {
                        // Botões de texto na linha, como no iOS.
                        HStack {
                            Button("Descartar") { notes = notesSeed }
                                .foregroundStyle(Color.graphite)
                                .disabled(savingNotes)
                            Spacer()
                            if savingNotes { ProgressView() } else {
                                Button("Salvar") { Task { await saveNotes(d) } }
                                    .font(.orvya(.body, weight: .semibold))
                                    .accessibilityIdentifier("activities.detalhe.salvarObservacoes")
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                } else if let text = d.activity.description?.nilIfBlank {
                    Text(text)
                        .font(.orvya(.body))
                        .foregroundStyle(Color.orvyaInk)
                        .textSelection(.enabled)
                } else {
                    Text("Sem observações")
                        .font(.orvya(.body))
                        .foregroundStyle(Color.graphite)
                }
            }
            .modifier(DetailPlainRow())
        }
    }

    private func saveNotes(_ d: ActivityDetail) async {
        savingNotes = true
        defer { savingNotes = false }
        do {
            let saved = try await ActivitiesService(client: session.client).updateDescription(id: d.id, description: notes.nilIfBlank, version: d.activity.version)
            notesSeed = saved.activity.description ?? ""
            notes = notesSeed
            state = .loaded(saved)
            toasts.success("Observações salvas.")
            ActivityEvents.shared.changed()
        } catch let e as APIError where e.code == "VERSION_CONFLICT" {
            toasts.error(e.userMessage)
            if let fresh = try? await ActivitiesService(client: session.client).detail(id: d.id) {
                // Mantém o texto digitado; a próxima tentativa usa a versão nova.
                let typed = notes
                state = .loaded(fresh)
                notesSeed = fresh.activity.description ?? ""
                notes = typed
            }
        } catch {
            toasts.error(error)
        }
    }

    // MARK: - Anexos

    @ViewBuilder private func attachmentsSection(_ d: ActivityDetail, canEdit: Bool) -> some View {
        Section {
            if d.attachments.isEmpty {
                Text("Nenhum anexo").foregroundStyle(Color.graphite)
            }
            ForEach(d.attachments) { att in
                Button {
                    Task { await previewer.open({ try await ActivitiesService(client: session.client).downloadAttachment(activityId: d.id, attachment: att) }, toasts: toasts) }
                } label: {
                    HStack {
                        Image(systemName: att.mimeType == "application/pdf" ? "doc.richtext" : "doc")
                            .foregroundStyle(Color.orvyaIcon)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(att.fileName).foregroundStyle(Color.orvyaInk).lineLimit(2)
                            Text([att.sizeBytes.map(BR.fileSize), att.createdAt.map { BR.dateTime($0, timeZone: session.activityTimeZone) }].compactMap { $0 }.joined(separator: " · "))
                                .font(.orvya(.caption)).foregroundStyle(Color.graphite)
                        }
                    }
                }
                .swipeActions {
                    if canEdit {
                        // Sem `role: .destructive`, para a linha não sumir antes da confirmação.
                        Button { removingAttachment = att } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                            .tint(Color.statusDanger)
                    }
                }
            }
            if canEdit {
                if uploading {
                    HStack { ProgressView(); Text("Enviando…").foregroundStyle(Color.graphite) }
                } else {
                    AttachmentPicker(files: $newFiles, label: "Adicionar anexos")
                }
            }
        } header: {
            Text("Anexos")
        }
    }

    private func upload(_ d: ActivityDetail, _ files: [PickedFile]) async {
        uploading = true
        defer {
            uploading = false
            newFiles = []
        }
        do {
            _ = try await ActivitiesService(client: session.client).uploadAttachments(id: d.id, files: files.map { ActivityUploadFile(name: $0.name, data: $0.data, mimeType: $0.mimeType) })
            toasts.success(files.count > 1 ? "Anexos enviados." : "Anexo enviado.")
            await load()
            ActivityEvents.shared.changed()
        } catch {
            toasts.error(error)
        }
    }

    private func removeAttachment(_ d: ActivityDetail, _ att: ActivityAttachment) async {
        do {
            _ = try await ActivitiesService(client: session.client).deleteAttachment(activityId: d.id, attachmentId: att.id)
            toasts.success("Anexo excluído.")
            await load()
        } catch {
            toasts.error(error)
        }
    }

    // MARK: - Ações fixas

    /// Concluir (ou reabrir) e cancelar ficam fixos embaixo, sempre à mão, como os botões do rodapé do Astrea. Registros e
    /// quem não pode concluir não têm a barra.
    @ViewBuilder private func actionBar(_ a: Activity, p: ActivityPermissions) -> some View {
        if !a.isRecord && p.canComplete {
            let busy = center.busyIds.contains(a.id)
            BottomActionBar {
                if !a.isCanceled {
                    Button {
                        center.cancel(a)
                    } label: {
                        Text("Cancelar \(a.type.noun)")
                    }
                    .buttonStyle(.orvyaSecondary)
                    .disabled(busy)
                    .accessibilityIdentifier("activities.cancelar")
                }
                Button {
                    center.toggleCompletion(a)
                } label: {
                    if busy {
                        ProgressView()
                    } else {
                        Text(a.isOpen ? "Concluir" : "Reabrir")
                    }
                }
                .buttonStyle(.orvyaPrimary)
                .disabled(busy)
                .accessibilityIdentifier(a.isOpen ? "activities.acoes.concluir" : "activities.acoes.reabrir")
            }
        }
    }

    // MARK: - Barra e folha de ações

    @ToolbarContentBuilder private func toolbarItems(_ d: ActivityDetail, p: ActivityPermissions) -> some ToolbarContent {
        let a = d.activity
        // O "…" só aparece quando há ações para a folha (sem permissão de editar nem de excluir, ela ficaria vazia).
        let hasMoreActions = !sheetActions(d, p: p).isEmpty
        // Uma cápsula só, como a do Astrea: editar e o "…", que abre a folha com as demais ações. O compartilhar e o
        // lembrete por WhatsApp saíram a pedido do dono do produto (30/11/2026).
        ToolbarItemGroup(placement: .topBarTrailing) { Group {
            if CaptainStore.shared.status?.canChat == true {
                // O emblema roxo do Captain, só o ícone (pedido do dono do produto em 11/12/2026).
                Button { router.push(.captain(CaptainDraft.activity(id: a.id, title: a.title))) } label: {
                    Label { Text("Perguntar ao Captain") } icon: { CaptainEmblemMark(size: 22) }
                }
                .accessibilityIdentifier("captain.atividade.perguntar")
            }
            if p.canEdit {
                Button {
                    center.edit(a)
                } label: {
                    Label("Editar", systemImage: OrvyaIcon.edit)
                }
                .accessibilityIdentifier("activities.editar")
            }
            if hasMoreActions {
                Button {
                    showActions = true
                } label: {
                    Label("Mais ações", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("activities.mais")
            }
        }.orvyaHeaderTint() }
    }

    /// Ações do "…": as que não ficam fixas (concluir e cancelar estão embaixo e editar no topo), com as mesmas permissões
    /// da linha das listas; a destrutiva por último, em vermelho. Copiar título e o lembrete por WhatsApp saíram a pedido
    /// do dono do produto (30/11/2026).
    private func sheetActions(_ d: ActivityDetail, p: ActivityPermissions) -> [SheetAction] {
        let a = d.activity
        var actions: [SheetAction] = []
        // Reagendar e alterar responsável saíram daqui: a data e o responsável se alteram tocando nas próprias linhas do
        // cabeçalho (pedido do dono do produto em 30/11/2026).
        if p.canEdit, !a.isRecord {
            actions.append(SheetAction(title: "Alterar prioridade", systemImage: OrvyaIcon.priority) { choosingPriority = true })
        }
        if p.canDelete {
            actions.append(SheetAction(title: "Excluir", systemImage: OrvyaIcon.delete, role: .destructive, identifier: "activities.excluir") { center.delete(a) })
        }
        return actions
    }
}

/// Linha sem cartão (cabeçalho e observações), na margem do conteúdo, com a divisória de 1 pt do app embaixo.
private struct DetailPlainRow: ViewModifier {
    var top: CGFloat = 8
    var bottom: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: top, leading: OrvyaLayout.margin, bottom: bottom, trailing: OrvyaLayout.margin))
            .listRowSeparator(.hidden)
            .listRowBackground(OrvyaRowDividerBackground())
    }
}

/// Linha de dado do cabeçalho que abre a alteração (a prioridade) quando a pessoa pode editar.
private struct DetailEditableRow<Row: View>: View {
    let editable: Bool
    let hint: String
    let action: () -> Void
    @ViewBuilder var row: () -> Row

    var body: some View {
        if editable {
            Button(action: action) {
                row().contentShape(Rectangle())
            }
            .buttonStyle(PressDimStyle())
            .accessibilityHint(hint)
        } else {
            row()
        }
    }
}

/// Data do cabeçalho: com permissão, o toque abre o calendário num balão ancorado no selo (o mesmo do `DatePicker` do iOS),
/// com a hora junto quando a atividade tem horário (eventos e audiências que não são de dia inteiro). A alteração vale
/// quando o balão fecha, só se a data (ou a hora) mudou; sem horário, escolher o dia já fecha o balão. Embaixo do
/// calendário, tarefas com prazo têm "Remover a data" e tarefas sem data têm "Definir para hoje" (o calendário abre em
/// hoje e tocar no dia já marcado não conta como mudança).
private struct DetailDateRow: View {
    let activity: Activity
    let when: String
    let editable: Bool
    let center: ActivityActionCenter

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var picking = false
    @State private var pick = Date()
    @State private var initial = Date()
    /// Ação do rodapé do balão, aplicada quando ele fecha.
    @State private var footerAction: FooterAction?

    private enum FooterAction { case remove, today }

    var body: some View {
        if editable {
            Button(action: open) {
                MetaRow(systemImage: "calendar") {
                    DateChip(text: when, late: activity.isLate)
                        .popover(isPresented: $picking, arrowEdge: .top) {
                            picker.presentationCompactAdaptation(.popover)
                        }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressDimStyle())
            .disabled(center.busyIds.contains(activity.id))
            .accessibilityHint(activity.hasScheduledTime ? "Alterar data e hora" : "Alterar data")
            .onChange(of: picking) { _, isOpen in if !isOpen { commit() } }
        } else {
            MetaRow(systemImage: "calendar") { DateChip(text: when, late: activity.isLate) }
        }
    }

    private var picker: some View {
        VStack(spacing: 0) {
            DatePicker(activity.hasScheduledTime ? "Data e hora" : "Data", selection: $pick,
                       displayedComponents: activity.hasScheduledTime ? [.date, .hourAndMinute] : [.date])
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(Color.brandPrimary)
                .accessibilityIdentifier("activities.detalhe.data.seletor")
            if activity.type == .task {
                OrvyaDivider()
                if activity.dueDate != nil {
                    Button("Remover a data", role: .destructive) { close(with: .remove) }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("activities.detalhe.data.remover")
                } else {
                    Button("Definir para hoje") { close(with: .today) }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("activities.detalhe.data.hoje")
                }
            }
        }
        .onChange(of: pick) { if !activity.hasScheduledTime { picking = false } }
        .padding(8)
        .frame(width: 336)
        .environment(\.timeZone, session.activityTimeZone)
    }

    private func open() {
        let tz = session.activityTimeZone
        if activity.hasScheduledTime {
            initial = activity.startAt ?? ActivityClock.nextHalfHour(tz)
        } else {
            initial = ActivityClock.noon(activity.scheduleDay(timeZone: tz) ?? LocalDate(Date(), timeZone: tz), tz)
        }
        pick = initial
        footerAction = nil
        picking = true
    }

    private func close(with action: FooterAction) {
        footerAction = action
        picking = false
    }

    private func commit() {
        let tz = session.activityTimeZone
        let a = activity
        let action = footerAction
        footerAction = nil
        if action == .remove {
            Task { await center.run(a, session: session, toasts: toasts, success: "Data removida.") { try await $0.reschedule(id: a.id, .none) } }
            return
        }
        let target = action == .today ? LocalDate(Date(), timeZone: tz) : LocalDate(pick, timeZone: tz)
        // "Definir para hoje" sempre salva; o calendário só quando a escolha mudou.
        if action != .today {
            let changed = a.hasScheduledTime ? pick != initial : target != LocalDate(initial, timeZone: tz)
            guard changed else { return }
        }
        let start: Date? = a.hasScheduledTime ? pick : nil
        Task {
            await center.run(a, session: session, toasts: toasts, success: "Atividade reagendada.") { svc in
                try await svc.reschedule(id: a.id, to: target, startAt: start)
            }
        }
    }
}

/// Responsável do cabeçalho: com permissão, o toque abre o menu nativo do iOS com os usuários ativos e as equipes com
/// membros, com a marca no atual; escolher outro salva na hora.
private struct DetailResponsibleRow: View {
    let activity: Activity
    let editable: Bool
    let center: ActivityActionCenter

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var directory = ActivityDirectory.shared

    private var current: ResponsibleChoice? {
        activity.responsibleTeamId.map(ResponsibleChoice.team) ?? activity.responsibleId.map(ResponsibleChoice.user)
    }

    var body: some View {
        if editable {
            Menu {
                menuItems
            } label: {
                row.contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(PressDimStyle())
            .disabled(center.busyIds.contains(activity.id))
            .accessibilityHint("Alterar responsável")
        } else {
            row
        }
    }

    private var row: some View {
        MetaRow(systemImage: "person", label: "Responsável") { Text(directory.responsibleName(activity)) }
    }

    @ViewBuilder private var menuItems: some View {
        let me = session.me?.user.id
        let teams = directory.assignableTeams
        if directory.members.isEmpty {
            Text(directory.failed ? "Não foi possível carregar os usuários." : "Carregando…")
        } else {
            Section("Usuários") {
                ForEach(directory.activeMembers) { m in
                    option(m.userId == me ? "\(m.name) (eu)" : m.name, .user(m.userId))
                }
            }
            if !teams.isEmpty {
                Section("Equipes") {
                    ForEach(teams) { t in option(t.name, .team(t.id)) }
                }
            }
        }
    }

    /// `Toggle` no menu: o iOS desenha a marca à esquerda do escolhido, como num seletor.
    private func option(_ title: String, _ value: ResponsibleChoice) -> some View {
        Toggle(title, isOn: Binding(get: { current == value }, set: { _ in select(value) }))
    }

    private func select(_ value: ResponsibleChoice) {
        guard value != current else { return }
        let a = activity
        let patch: ActivityQuickPatch = switch value {
        case let .user(id): ActivityQuickPatch(responsibleId: id)
        case let .team(id): ActivityQuickPatch(responsibleTeamId: id)
        }
        Task {
            await center.run(a, session: session, toasts: toasts, success: "Responsável alterado.") { try await $0.quick(id: a.id, patch) }
        }
    }
}
