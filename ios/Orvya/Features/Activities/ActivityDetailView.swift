import OrvyaKit
import SwiftUI
import UIKit

/// Página da atividade (`ActivityOverlay` do web) no padrão do Astrea: no topo, a legenda do tipo, o círculo de concluir
/// ao lado do título, o selo da data e as linhas de dados; depois as observações, o resultado e as abas Documentos,
/// Atividades, Checklists, Comentários e Histórico; embaixo, a barra de comentário. As demais ações ficam na folha do
/// "…" da barra. Registros mostram só o texto, a data e quem registrou.
struct ActivityDetailView: View {
    let id: String

    init(id: String) { self.id = id }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var state: LoadState<ActivityDetail> = .idle
    @State private var center = ActivityActionCenter()
    @State private var directory = ActivityDirectory.shared
    @State private var events = ActivityEvents.shared
    @State private var tab: DetailTab = .documents
    @State private var notes = ""
    @State private var notesSeed = ""
    @State private var savingNotes = false
    @State private var previewer = FilePreviewer()
    @State private var newFiles: [PickedFile] = []
    @State private var uploading = false
    @State private var removingAttachment: ActivityAttachment?
    @State private var showActions = false
    @State private var choosingPriority = false
    @State private var commentsRevision = 0

    /// Coluna dos ícones do cabeçalho: a mesma do `MetaRow` (ícone de 28 pt e 16 pt até o texto).
    private static let iconColumn: CGFloat = 44

    enum DetailTab: String, CaseIterable, Identifiable {
        case documents, activities, checklists, comments, history
        var id: String { rawValue }
    }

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
            // Só fecha quando a excluída é esta: as subatividades da aba Atividades usam o mesmo centro de ações.
            center.onDeleted = { deleted in if deleted.id == id { dismiss() } }
            center.onUpdated = { d in apply(d) }
            await directory.ensure(session)
            if state.value == nil { await load() }
        }
        .onChange(of: events.revision) { Task { await load() } }
        .refreshable {
            // Puxar para atualizar também relê os comentários e o histórico (eles têm carga própria).
            commentsRevision += 1
            await load()
        }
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
                Section {
                    tabBar(d)
                        .modifier(DetailPlainRow(top: 4, bottom: 4))
                }
                switch tab {
                case .documents: attachmentsSection(d, canEdit: p.canEdit)
                case .activities: childrenSection(d)
                case .checklists: ActivityChecklistsSection(detail: d, canChange: p.canEdit || p.canComplete) { apply($0) }
                case .comments: ActivityCommentsSection(activityId: a.id, revision: commentsRevision)
                case .history: ActivityHistorySection(activityId: a.id, revision: commentsRevision)
                }
            }
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("activities.detalhe")
        .safeAreaInset(edge: .bottom) {
            // Comentar fica sempre à mão, como no Astrea (fora dos registros e do modo somente leitura).
            if !a.isRecord && !session.activityReadOnly {
                ActivityCommentBar(activityId: a.id, canAttach: p.canEdit, files: $newFiles, uploading: uploading) {
                    commentsRevision += 1
                    tab = .comments
                    Task { await load() }
                }
            }
        }
        .toolbar { toolbarItems(d) }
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
        .confirmationDialog("Excluir o documento?", isPresented: Binding(get: { removingAttachment != nil }, set: { if !$0 { removingAttachment = nil } }),
                            titleVisibility: .visible, presenting: removingAttachment) { att in
            Button("Excluir", role: .destructive) { Task { await removeAttachment(d, att) } }
            Button("Cancelar", role: .cancel) {}
        } message: { att in Text(att.fileName) }
    }

    // MARK: - Cabeçalho

    /// Cabeçalho do Astrea, sem cartão: legenda do tipo, círculo de concluir e título, selo da data e linhas de dados.
    /// Quem pode editar toca na data, no responsável ou na prioridade para alterar.
    @ViewBuilder private func header(_ d: ActivityDetail, p: ActivityPermissions) -> some View {
        let a = d.activity
        let tz = session.activityTimeZone
        let when = ActivityText.when(a, tz).nilIfBlank ?? "Sem data"
        let editable = p.canEdit && !a.isRecord
        Section {
            titleRow(a, p: p)
                .modifier(DetailPlainRow(top: 4, bottom: 12))
            DetailEditableRow(editable: editable, hint: "Reagendar", action: { center.reschedule(a) }) {
                MetaRow(systemImage: "calendar") { DateChip(text: when, late: a.isLate) }
            }
            .accessibilityLabel("Data: \(when)")
            .accessibilityIdentifier("activities.detalhe.data")
            .modifier(DetailPlainRow())
            DetailEditableRow(editable: editable, hint: "Alterar responsável", action: { center.changeResponsible(a) }) {
                MetaRow(systemImage: "person", label: "Responsável") { Text(directory.responsibleName(a)) }
            }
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

    /// Legenda do tipo na cor dele e, embaixo, o círculo de concluir (ou o ícone do registro) com o título grande.
    private func titleRow(_ a: Activity, p: ActivityPermissions) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TypeCaption(text: a.type.label, tint: a.type.tint)
                .padding(.leading, Self.iconColumn)
                .accessibilityHidden(true)
            HStack(alignment: .center, spacing: 0) {
                if a.isRecord {
                    Image(systemName: a.type.systemImage)
                        .font(.orvya(.title3))
                        .foregroundStyle(Color.orvyaIcon)
                        .frame(width: 28)
                        .frame(width: Self.iconColumn, alignment: .leading)
                        .accessibilityHidden(true)
                } else {
                    completionButton(a, p: p)
                }
                Text(a.title)
                    .font(.orvya(.title, weight: .bold))
                    .strikethrough(a.isDone)
                    .foregroundStyle(Color.orvyaInk)
                    .textSelection(.enabled)
                    .accessibilityValue(a.type.label)
                    .accessibilityIdentifier("activities.detalhe.titulo")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Círculo de concluir com o contorno na cor do tipo; concluída, preenchido com o check (tocar reabre, com
    /// confirmação). Cancelada, o X em grafite.
    private func completionButton(_ a: Activity, p: ActivityPermissions) -> some View {
        let busy = center.busyIds.contains(a.id)
        let symbol = a.isOpen ? "circle" : (a.isCanceled ? "xmark.circle.fill" : "checkmark.circle.fill")
        return Button {
            center.toggleCompletion(a)
        } label: {
            ZStack {
                if busy {
                    ProgressView()
                } else {
                    Image(systemName: symbol)
                        .font(.orvya(.title2))
                        .foregroundStyle(a.isCanceled ? Color.graphite : a.type.tint)
                }
            }
            .frame(width: 28, height: 44)
            .frame(width: Self.iconColumn, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDimStyle())
        .disabled(!p.canComplete || busy)
        .opacity(p.canComplete ? 1 : 0.4)
        .accessibilityLabel(a.isOpen ? "Concluir" : "Reabrir")
        .accessibilityIdentifier(a.isOpen ? "activities.concluir" : "activities.reabrir")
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

    // MARK: - Abas

    /// Abas em botões preenchidos roláveis (a escolhida em azul), no lugar do seletor em menu.
    private func tabBar(_ d: ActivityDetail) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(DetailTab.allCases) { t in
                    tabButton(t, title: tabTitle(t, d))
                }
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("activities.abas")
    }

    private func tabButton(_ t: DetailTab, title: String) -> some View {
        let selected = tab == t
        return Button {
            tab = t
        } label: {
            Text(title)
                .font(.orvya(.subheadline, weight: .medium))
                .foregroundStyle(selected ? Color.white : Color.orvyaInk)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .background(selected ? Color.buttonPrimary : Color.orvyaSoft,
                            in: RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
        }
        .buttonStyle(PressDimStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func tabTitle(_ t: DetailTab, _ d: ActivityDetail) -> String {
        switch t {
        case .documents: "Documentos\(d.attachments.isEmpty ? "" : " (\(d.attachments.count))")"
        case .activities: "Atividades\(d.children.isEmpty ? "" : " (\(d.children.count))")"
        case .checklists: "Checklists\(d.checklists.isEmpty ? "" : " (\(d.checklists.count))")"
        case .comments: "Comentários\(d.activity.commentCount > 0 ? " (\(d.activity.commentCount))" : "")"
        case .history: "Histórico"
        }
    }

    // MARK: - Documentos

    @ViewBuilder private func attachmentsSection(_ d: ActivityDetail, canEdit: Bool) -> some View {
        Section {
            if d.attachments.isEmpty {
                Text("Nenhum documento").foregroundStyle(Color.graphite)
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
                    AttachmentPicker(files: $newFiles, label: "Anexar documentos")
                }
            }
        } header: {
            Text("Documentos")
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
            // Enviado pela barra de baixo: a aba Documentos mostra o que entrou.
            tab = .documents
            await load()
            ActivityEvents.shared.changed()
        } catch {
            toasts.error(error)
        }
    }

    private func removeAttachment(_ d: ActivityDetail, _ att: ActivityAttachment) async {
        do {
            _ = try await ActivitiesService(client: session.client).deleteAttachment(activityId: d.id, attachmentId: att.id)
            toasts.success("Documento excluído.")
            await load()
        } catch {
            toasts.error(error)
        }
    }

    // MARK: - Subatividades

    @ViewBuilder private func childrenSection(_ d: ActivityDetail) -> some View {
        let a = d.activity
        Section {
            if d.children.isEmpty {
                Text("Nenhuma atividade vinculada").foregroundStyle(Color.graphite)
            }
            ForEach(d.children) { child in
                ActivityRow(activity: child, center: center)
                    .activityRowActions(child, center: center)
            }
            AddActivityMenu(center: center, context: {
                var c = ActivityFormContext()
                c.parentActivityId = a.id
                if let m = a.matter { c.matter = SuggestOption(id: m.id, label: m.title, kind: "MATTER") }
                else if let cs = a.consultation { c.matter = SuggestOption(id: cs.id, label: cs.subject, kind: "CONSULTATION") }
                return c
            })
        } header: {
            Text("Atividades")
        }
    }

    // MARK: - Barra e folha de ações

    @ToolbarContentBuilder private func toolbarItems(_ d: ActivityDetail) -> some ToolbarContent {
        let a = d.activity
        // Como a cápsula do Astrea: o compartilhar e o "…", que abre a folha com as demais ações.
        ToolbarItemGroup(placement: .topBarTrailing) { Group {
            if !a.isRecord {
                ShareLink(item: ActivityReminder.message(d, session.activityTimeZone)) {
                    Label("Compartilhar lembrete", systemImage: "square.and.arrow.up")
                }
            }
            Button {
                showActions = true
            } label: {
                Label("Mais ações", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("activities.mais")
        }.orvyaHeaderTint() }
    }

    /// Ações do "…", com as mesmas permissões de antes (e da linha das listas); as destrutivas por último, em vermelho.
    private func sheetActions(_ d: ActivityDetail, p: ActivityPermissions) -> [SheetAction] {
        let a = d.activity
        var actions: [SheetAction] = []
        if !a.isRecord, p.canComplete, !center.busyIds.contains(a.id) {
            actions.append(SheetAction(title: a.isOpen ? "Concluir" : "Reabrir", systemImage: a.isOpen ? OrvyaIcon.complete : OrvyaIcon.reopen,
                                       identifier: a.isOpen ? "activities.acoes.concluir" : "activities.acoes.reabrir") { center.toggleCompletion(a) })
        }
        if p.canEdit {
            actions.append(SheetAction(title: "Editar", systemImage: OrvyaIcon.edit, identifier: "activities.editar") { center.edit(a) })
            if !a.isRecord {
                actions.append(SheetAction(title: "Reagendar", systemImage: OrvyaIcon.reschedule) { center.reschedule(a) })
                actions.append(SheetAction(title: "Alterar responsável", systemImage: OrvyaIcon.responsible) { center.changeResponsible(a) })
                actions.append(SheetAction(title: "Alterar prioridade", systemImage: OrvyaIcon.priority) { choosingPriority = true })
            }
        }
        if !a.isRecord, let url = ActivityReminder.whatsappURL(d, session.activityTimeZone) {
            actions.append(SheetAction(title: "Lembrete por WhatsApp", systemImage: "message") { openURL(url) })
        }
        actions.append(SheetAction(title: "Copiar título", systemImage: OrvyaIcon.copy) {
            UIPasteboard.general.string = a.title
            toasts.success("Título copiado.")
        })
        if !a.isRecord, p.canComplete, !a.isCanceled {
            actions.append(SheetAction(title: "Cancelar \(a.type.noun)", systemImage: "xmark.circle", role: .destructive,
                                       identifier: "activities.cancelar") { center.cancel(a) })
        }
        if p.canDelete {
            actions.append(SheetAction(title: "Excluir", systemImage: OrvyaIcon.delete, role: .destructive, identifier: "activities.excluir") { center.delete(a) })
        }
        return actions
    }
}

/// Linha sem cartão nem separador (cabeçalho, observações e abas), na margem do conteúdo.
private struct DetailPlainRow: ViewModifier {
    var top: CGFloat = 8
    var bottom: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// Linha de dado do cabeçalho que abre a alteração (reagendar, responsável, prioridade) quando a pessoa pode editar.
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

// MARK: - Barra de comentário

/// Barra fixa embaixo, como a do Astrea: o "+" em círculo cinza (anexa aos documentos, para quem pode editar), o
/// campo preenchido "Adicionar comentário" com o "@" de mencionar e o enviar quando há texto.
private struct ActivityCommentBar: View {
    let activityId: String
    let canAttach: Bool
    @Binding var files: [PickedFile]
    let uploading: Bool
    let onPosted: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var directory = ActivityDirectory.shared
    @State private var text = ""
    @State private var mentions: [String] = []
    @State private var sending = false

    var body: some View {
        VStack(spacing: 0) {
            OrvyaDivider()
            HStack(alignment: .bottom, spacing: 10) {
                if canAttach {
                    if uploading {
                        ProgressView()
                            .frame(width: 44, height: 44)
                            .background(Color.orvyaSoft, in: Circle())
                    } else {
                        AttachmentPicker(files: $files, label: "Anexar documentos")
                            .labelStyle(CommentAttachLabelStyle())
                    }
                }
                HStack(alignment: .bottom, spacing: 4) {
                    TextField("Adicionar comentário", text: $text, axis: .vertical)
                        .font(.orvya(.body))
                        .lineLimit(1...5)
                        .padding(.vertical, 11)
                        .accessibilityIdentifier("activities.comentario.texto")
                    Menu {
                        ForEach(directory.activeMembers) { m in
                            Button(m.name) { mention(m) }
                        }
                    } label: {
                        Image(systemName: "at")
                            .font(.orvya(.body))
                            .foregroundStyle(Color.orvyaIcon)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    // Sem a lista de pessoas (ainda carregando ou sem conexão), o menu abriria vazio.
                    .disabled(directory.activeMembers.isEmpty)
                    .accessibilityLabel("Mencionar")
                }
                .padding(.leading, 16)
                .padding(.trailing, 4)
                .frame(minHeight: 44)
                .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
                if sending {
                    ProgressView()
                        .frame(width: 44, height: 44)
                } else if text.nilIfBlank != nil {
                    Button {
                        Task { await send() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.orvya(.title))
                            .foregroundStyle(Color.buttonPrimary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressDimStyle())
                    .accessibilityLabel("Enviar")
                    .accessibilityIdentifier("activities.comentario.enviar")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color.orvyaCanvas)
    }

    private func mention(_ m: MemberLookup) {
        if !text.isEmpty, !text.hasSuffix(" "), !text.hasSuffix("\n") { text += " " }
        text += "@\(m.name) "
        if !mentions.contains(m.userId) { mentions.append(m.userId) }
    }

    private func send() async {
        guard let body = text.nilIfBlank, body.count <= 5000 else {
            toasts.error("Use até 5.000 caracteres.")
            return
        }
        // Só seguem as menções que continuam no texto.
        let ids = mentions.filter { id in body.contains("@" + directory.name(id)) }
        sending = true
        defer { sending = false }
        do {
            _ = try await ActivitiesService(client: session.client).addComment(activityId: activityId, text: body, mentions: ids)
            text = ""
            mentions = []
            onPosted()
        } catch {
            toasts.error(error)
        }
    }
}

/// O "Anexar documentos" do `AttachmentPicker` como o "+" da barra do Astrea: só o sinal, num círculo cinza de 44 pt
/// (o título continua como rótulo de acessibilidade).
private struct CommentAttachLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            Image(systemName: "plus")
                .font(.orvya(.title3))
                .foregroundStyle(Color.orvyaInk)
                .frame(width: 44, height: 44)
                .background(Color.orvyaSoft, in: Circle())
        }
        .labelStyle(.iconOnly)
        .contentShape(Circle())
    }
}

// MARK: - Checklists

struct ActivityChecklistsSection: View {
    let detail: ActivityDetail
    let canChange: Bool
    let onRefresh: (ActivityDetail) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var creating = false
    @State private var newTitle = ""
    @State private var drafts: [String: String] = [:]
    @State private var busy = false

    var body: some View {
        if detail.checklists.isEmpty {
            Section("Checklists") { Text("Nenhum checklist").foregroundStyle(Color.graphite); addButton }
        }
        ForEach(detail.checklists) { c in
            Section {
                ProgressView(value: c.items.isEmpty ? 0 : Double(c.doneCount) / Double(c.items.count))
                    .tint(Color.statusSuccess)
                    .accessibilityLabel("Progresso de \(c.title)")
                ForEach(c.items) { item in
                    Button {
                        Task { await toggle(c, item) }
                    } label: {
                        HStack {
                            Image(systemName: item.done ? "checkmark.square.fill" : "square")
                                .foregroundStyle(item.done ? Color.statusSuccess : Color.orvyaIcon)
                                .accessibilityHidden(true)
                            Text(item.text).strikethrough(item.done).foregroundStyle(item.done ? Color.graphite : Color.orvyaInk)
                        }
                    }
                    .disabled(!canChange || busy)
                    .accessibilityAddTraits(item.done ? .isSelected : [])
                    .swipeActions {
                        if canChange {
                            Button(role: .destructive) { Task { await save(c, c.items.filter { $0.id != item.id }) } } label: { Label("Remover item", systemImage: "xmark") }
                        }
                    }
                }
                if canChange {
                    HStack {
                        TextField("Adicionar item", text: Binding(get: { drafts[c.id] ?? "" }, set: { drafts[c.id] = $0 }))
                            .onSubmit { Task { await addItem(c) } }
                        Button("Adicionar") { Task { await addItem(c) } }
                            .disabled((drafts[c.id] ?? "").nilIfBlank == nil || busy)
                    }
                    .buttonStyle(.borderless)
                }
            } header: {
                HStack {
                    Text(c.title)
                    Spacer()
                    Text("\(c.doneCount) de \(c.items.count)")
                    if canChange {
                        // O menu é a confirmação: um toque em "…" e outro em "Excluir checklist".
                        Menu {
                            Button(role: .destructive) { Task { await remove(c) } } label: { DestructiveLabel("Excluir checklist", systemImage: OrvyaIcon.delete) }
                        } label: {
                            // Área de toque de 44 pt sem aumentar a altura do cabeçalho da seção.
                            Image(systemName: "ellipsis")
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                                .padding(.vertical, -12)
                        }
                        .accessibilityLabel("Opções do checklist \(c.title)")
                    }
                }
            }
        }
        if !detail.checklists.isEmpty, canChange {
            Section { addButton }
        }
    }

    /// Novo checklist: o título numa linha, como o formulário inline do web.
    @ViewBuilder private var addButton: some View {
        if canChange {
            if creating {
                TextField("Título do checklist (ex.: Documentos do cliente)", text: $newTitle)
                    .onSubmit { Task { await create() } }
                HStack {
                    Button("Cancelar", role: .cancel) { creating = false; newTitle = "" }
                    Spacer()
                    Button("Salvar") { Task { await create() } }.disabled(newTitle.nilIfBlank == nil || busy)
                }
                .buttonStyle(.borderless)
            } else {
                Button { newTitle = ""; creating = true } label: { Label("Adicionar checklist", systemImage: "plus") }
            }
        }
    }

    private var svc: ActivitiesService { ActivitiesService(client: session.client) }

    private func refresh() async {
        if let d = try? await svc.detail(id: detail.id) { onRefresh(d) }
    }

    private func create() async {
        guard let title = newTitle.nilIfBlank else { toasts.error(APIError.validationMessage); return }
        do {
            _ = try await svc.addChecklist(activityId: detail.id, title: String(title.prefix(200)))
            toasts.success("Checklist adicionado.")
            creating = false
            newTitle = ""
            await refresh()
        } catch { toasts.error(error) }
    }

    private func toggle(_ c: ActivityChecklist, _ item: ActivityChecklistItem) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await svc.toggleChecklistItem(activityId: detail.id, checklistId: c.id, itemId: item.id, done: !item.done)
        } catch { toasts.error(error) }
        await refresh()
    }

    /// Itens são salvos com a lista inteira (`PUT`), depois da última alteração confirmada.
    private func save(_ c: ActivityChecklist, _ items: [ActivityChecklistItem]) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await svc.updateChecklist(activityId: detail.id, checklistId: c.id, title: c.title, items: items)
            await refresh()
        } catch { toasts.error(error) }
    }

    private func addItem(_ c: ActivityChecklist) async {
        guard let text = drafts[c.id]?.nilIfBlank else { return }
        await save(c, c.items + [ActivityChecklistItem(text: String(text.prefix(500)))])
        drafts[c.id] = ""
    }

    private func remove(_ c: ActivityChecklist) async {
        do {
            try await svc.deleteChecklist(activityId: detail.id, checklistId: c.id)
            toasts.success("Checklist excluído.")
            await refresh()
        } catch { toasts.error(error) }
    }
}

// MARK: - Comentários

/// Comentários da atividade; o envio fica na barra de baixo do detalhe (`ActivityCommentBar`).
struct ActivityCommentsSection: View {
    let activityId: String
    /// Muda a cada comentário enviado pela barra: a lista recarrega.
    var revision = 0

    @Environment(SessionStore.self) private var session
    @State private var comments: [ActivityComment] = []
    @State private var error: Error?
    @State private var loading = true
    @State private var loadedKey: String?

    var body: some View {
        let tz = session.activityTimeZone
        Section("Comentários") {
            if let error {
                InlineRetryRow(error: error) { await load() }
            } else if loading && comments.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            } else if comments.isEmpty {
                Text("Nenhum comentário").foregroundStyle(Color.graphite)
            }
            ForEach(comments) { c in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(c.authorName ?? "Usuário removido").font(.orvya(.subheadline, weight: .semibold))
                        Spacer()
                        Text(BR.relative(c.createdAt)).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                            .accessibilityLabel(BR.dateTime(c.createdAt, timeZone: tz))
                    }
                    Text(c.text).font(.orvya(.body)).textSelection(.enabled)
                }
            }
        }
        .task(id: "\(activityId)#\(revision)") { start("\(activityId)#\(revision)") }
    }

    /// O `.task` de uma `Section` roda em cada linha dela, e de novo quando a linha volta à tela ao rolar: a carga sai
    /// uma vez por chave, numa tarefa própria (a troca das linhas durante a carga não a cancela).
    private func start(_ key: String) {
        guard loadedKey != key else { return }
        loadedKey = key
        Task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            comments = try await ActivitiesService(client: session.client).comments(activityId: activityId)
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }
}

// MARK: - Histórico

struct ActivityHistorySection: View {
    let activityId: String
    /// Muda ao puxar para atualizar o detalhe e a cada comentário enviado: o histórico recarrega.
    var revision = 0

    @Environment(SessionStore.self) private var session
    @State private var rows: [ActivityComment] = []
    @State private var error: Error?
    @State private var loading = true
    @State private var loadedKey: String?

    var body: some View {
        let tz = session.activityTimeZone
        Section {
            if let error {
                InlineRetryRow(error: error) { await load() }
            } else if loading && rows.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            } else if rows.isEmpty {
                Text("Nenhuma alteração registrada").foregroundStyle(Color.graphite)
            }
            ForEach(rows) { h in
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.text)
                    Text(BR.dateTime(h.createdAt, timeZone: tz)).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                }
            }
        } header: {
            HStack {
                Text("Histórico")
                Spacer()
                Button("Atualizar") { Task { await load() } }
                    .font(.orvya(.caption))
                    .buttonStyle(.borderless)
                    .disabled(loading)
            }
        }
        .task(id: "\(activityId)#\(revision)") { start("\(activityId)#\(revision)") }
    }

    /// Uma carga por chave, como nos comentários (o `.task` da `Section` roda em cada linha).
    private func start(_ key: String) {
        guard loadedKey != key else { return }
        loadedKey = key
        Task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            rows = try await ActivitiesService(client: session.client).history(activityId: activityId)
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }
}
