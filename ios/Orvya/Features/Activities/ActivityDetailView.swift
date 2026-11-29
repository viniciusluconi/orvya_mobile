import OrvyaKit
import SwiftUI
import UIKit

/// Página da atividade (`ActivityOverlay` do web): dados, observações, resultado e as abas Documentos,
/// Atividades, Checklists, Comentários e Histórico. Registros mostram só o texto, a data e quem registrou.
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
        .navigationTitle(state.value?.activity.type.label ?? "Atividade")
        .recordsRecent(.activity, id: id, title: state.value?.activity.title)
        .navigationBarTitleDisplayMode(.inline)
        .activityActions(center)
        .filePreview(previewer)
        .task {
            center.onDeleted = { _ in dismiss() }
            center.onUpdated = { d in apply(d) }
            await directory.ensure(session)
            if state.value == nil { await load() }
        }
        .onChange(of: events.revision) { Task { await load() } }
        .refreshable { await load() }
    }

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
            header(d)
            if a.isRecord {
                Section {
                    InfoRow(label: "Data", value: ActivityText.when(a, tz))
                    InfoRow(label: "Responsável", value: directory.responsibleName(a))
                    InfoRow(label: "Registrado por", value: directory.name(a.createdById))
                    InfoRow(label: "Registrado em", value: BR.dateTime(a.createdAt, timeZone: tz))
                }
                Section("Registro") {
                    Text(ActivityText.plainText(fromHTML: a.description)).textSelection(.enabled)
                }
                attachmentsSection(d, canEdit: p.canEdit)
            } else {
                infoSection(d, p: p)
                notesSection(d, canEdit: p.canEdit)
                if !a.isOpen, let result = a.completionResult?.nilIfBlank {
                    Section(a.isCanceled ? "Motivo do cancelamento" : "Resultado") {
                        Text(result).textSelection(.enabled)
                        let sig = ActivityText.signature(a, directory, tz)
                        if !sig.isEmpty { Text(sig).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                Section {
                    Picker("Exibir", selection: $tab) {
                        Text("Documentos\(d.attachments.isEmpty ? "" : " (\(d.attachments.count))")").tag(DetailTab.documents)
                        Text("Atividades\(d.children.isEmpty ? "" : " (\(d.children.count))")").tag(DetailTab.activities)
                        Text("Checklists\(d.checklists.isEmpty ? "" : " (\(d.checklists.count))")").tag(DetailTab.checklists)
                        Text("Comentários\(a.commentCount > 0 ? " (\(a.commentCount))" : "")").tag(DetailTab.comments)
                        Text("Histórico").tag(DetailTab.history)
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("activities.abas")
                }
                switch tab {
                case .documents: attachmentsSection(d, canEdit: p.canEdit)
                case .activities: childrenSection(d)
                case .checklists: ActivityChecklistsSection(detail: d, canChange: p.canEdit || p.canComplete) { apply($0) }
                case .comments: ActivityCommentsSection(activityId: a.id) { Task { await load() } }
                case .history: ActivityHistorySection(activityId: a.id)
                }
            }
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("activities.detalhe")
        .toolbar { toolbar(d, p: p) }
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

    @ViewBuilder private func header(_ d: ActivityDetail) -> some View {
        let a = d.activity
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(a.title)
                    .font(.title3.weight(.semibold))
                    .strikethrough(a.isDone)
                    .textSelection(.enabled)
                    .accessibilityValue(a.type.label)
                    .accessibilityIdentifier("activities.detalhe.titulo")
                HStack(spacing: 6) {
                    if a.isDone { StatusBadge(text: "Concluída", tone: .success, filled: true) }
                    if a.isCanceled { StatusBadge(text: "Cancelada", tone: .danger, filled: true) }
                    if a.isLate { StatusBadge(text: "Atrasada", tone: .danger) }
                    if let rule = a.recurrenceRule {
                        Label(ActivityRecurrence.label(rule), systemImage: "repeat").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(d.breadcrumbs) { b in
                switch b.type {
                case "LAWSUIT", "CASE":
                    NavigationLink(value: AppRoute.matter(id: b.id)) { Label(b.title, systemImage: "briefcase") }
                case "CONSULTATION":
                    NavigationLink(value: AppRoute.consultation(id: b.id)) { Label(b.title, systemImage: "bubble.left.and.text.bubble.right") }
                default:
                    NavigationLink(value: AppRoute.activity(id: b.id)) {
                        Label("\(ActivityType(rawValue: b.type)?.label ?? "Atividade"): \(b.title)", systemImage: "arrow.turn.left.up")
                    }
                }
            }
        }
    }

    @ViewBuilder private func infoSection(_ d: ActivityDetail, p: ActivityPermissions) -> some View {
        let a = d.activity
        let tz = session.activityTimeZone
        Section {
            if p.canEdit {
                Button { center.reschedule(a) } label: {
                    LabeledContent("Data") {
                        Text(ActivityText.when(a, tz).nilIfBlank ?? "Sem data").foregroundStyle(a.isLate ? Color.statusDanger : .primary)
                    }
                }
                .foregroundStyle(.primary)
                .accessibilityIdentifier("activities.detalhe.data")
                Button { center.changeResponsible(a) } label: {
                    LabeledContent("Responsável", value: directory.responsibleName(a))
                }
                .foregroundStyle(.primary)
                Menu {
                    ForEach(ActivityPriority.levels, id: \.self) { level in
                        Button(ActivityPriority.label(level)) { Task { await center.setPriority(a, level, session: session, toasts: toasts) } }
                            .disabled(level == a.priority)
                    }
                } label: {
                    LabeledContent("Prioridade") {
                        HStack(spacing: 4) { PriorityMark(value: a.priority); Text(ActivityPriority.label(a.priority)) }
                    }
                }
                .foregroundStyle(.primary)
            } else {
                LabeledContent("Data") { Text(ActivityText.when(a, tz).nilIfBlank ?? "Sem data").foregroundStyle(a.isLate ? Color.statusDanger : .primary) }
                LabeledContent("Responsável", value: directory.responsibleName(a))
                LabeledContent("Prioridade") { HStack(spacing: 4) { PriorityMark(value: a.priority); Text(ActivityPriority.label(a.priority)) } }
            }
            LabeledContent("Situação", value: ActivityText.statusLabel(a))
            InfoRow(label: "Criado por", value: directory.name(a.createdById))
            if !a.participantIds.isEmpty {
                InfoRow(label: "Envolvidos", value: a.participantIds.map { directory.name($0) }.joined(separator: ", "))
            }
            InfoRow(label: "Local", value: [a.location, a.modality.map(ActivityModality.label)].compactMap { $0?.nilIfBlank }.joined(separator: " · "))
            InfoRow(label: "Fórum", value: [a.courthouse, a.courtRoom].compactMap { $0?.nilIfBlank }.joined(separator: " — "))
            if let link = a.meetingUrl.flatMap(URL.init(string:)) {
                Link(destination: link) { Label("Acessar sala virtual", systemImage: "video") }
            }
            InfoRow(label: "Aviso", value: ActivityText.alert(a))
            if let until = a.recurrenceUntil { InfoRow(label: "Repete até", value: BR.date(until)) }
            if !a.externalEmails.isEmpty { InfoRow(label: "Resumo enviado a", value: a.externalEmails.joined(separator: ", ")) }
        }
    }

    @ViewBuilder private func notesSection(_ d: ActivityDetail, canEdit: Bool) -> some View {
        Section {
            if canEdit {
                TextField("Digite as observações", text: $notes, axis: .vertical)
                    .lineLimit(2...12)
                    .accessibilityIdentifier("activities.detalhe.observacoes")
                if notes != notesSeed {
                    // Botões de texto na linha, como no iOS; o destaque fica só no "Concluir" do topo.
                    HStack {
                        Button("Descartar") { notes = notesSeed }
                            .foregroundStyle(.secondary)
                        Spacer()
                        if savingNotes { ProgressView() } else {
                            Button("Salvar") { Task { await saveNotes(d) } }
                                .fontWeight(.semibold)
                                .accessibilityIdentifier("activities.detalhe.salvarObservacoes")
                        }
                    }
                    .buttonStyle(.borderless)
                }
            } else if let text = d.activity.description?.nilIfBlank {
                Text(text).textSelection(.enabled)
            } else {
                Text("Sem observações").foregroundStyle(.secondary)
            }
        } header: {
            Text("Observações")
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

    // MARK: - Documentos

    @ViewBuilder private func attachmentsSection(_ d: ActivityDetail, canEdit: Bool) -> some View {
        Section {
            if d.attachments.isEmpty {
                Text("Nenhum documento").foregroundStyle(.secondary)
            }
            ForEach(d.attachments) { att in
                Button {
                    Task { await previewer.open({ try await ActivitiesService(client: session.client).downloadAttachment(activityId: d.id, attachment: att) }, toasts: toasts) }
                } label: {
                    HStack {
                        Image(systemName: att.mimeType == "application/pdf" ? "doc.richtext" : "doc")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(att.fileName).foregroundStyle(.primary).lineLimit(2)
                            Text([att.sizeBytes.map(BR.fileSize), att.createdAt.map { BR.dateTime($0, timeZone: session.activityTimeZone) }].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .swipeActions {
                    if canEdit {
                        // Sem `role: .destructive`, para a linha não sumir antes da confirmação.
                        Button { removingAttachment = att } label: { Label("Excluir", systemImage: "trash") }
                            .tint(Color.statusDanger)
                    }
                }
            }
            if canEdit {
                if uploading {
                    HStack { ProgressView(); Text("Enviando…").foregroundStyle(.secondary) }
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
                Text("Nenhuma atividade vinculada").foregroundStyle(.secondary)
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

    // MARK: - Barra de ações

    @ToolbarContentBuilder private func toolbar(_ d: ActivityDetail, p: ActivityPermissions) -> some ToolbarContent {
        let a = d.activity
        let tz = session.activityTimeZone
        // Concluir (ou Reabrir) no topo, à direita, em azul; as demais ações ficam no menu ao lado.
        if !a.isRecord {
            ToolbarItem(placement: .topBarTrailing) {
                // Botão de texto da barra (como "OK" do sistema): azul e em semibold, sem cápsula.
                Button(a.isOpen ? "Concluir" : "Reabrir") {
                    center.toggleCompletion(a)
                }
                .fontWeight(.semibold)
                .disabled(!p.canComplete || center.busyIds.contains(a.id))
                .accessibilityIdentifier(a.isOpen ? "activities.concluir" : "activities.reabrir")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if p.canEdit {
                    Button { center.edit(a) } label: { Label("Editar", systemImage: "pencil") }
                        .accessibilityIdentifier("activities.editar")
                }
                if !a.isRecord {
                    if p.canComplete, !a.isCanceled {
                        Button(role: .destructive) { center.cancel(a) } label: { DestructiveLabel("Cancelar \(a.type.noun)", systemImage: "xmark") }
                            .accessibilityIdentifier("activities.cancelar")
                    }
                    if let url = ActivityReminder.whatsappURL(d, tz) {
                        Button { openURL(url) } label: { Label("Lembrete por WhatsApp", systemImage: "message") }
                    }
                    ShareLink(item: ActivityReminder.message(d, tz)) { Label("Compartilhar lembrete", systemImage: "square.and.arrow.up") }
                }
                Button {
                    UIPasteboard.general.string = a.title
                    toasts.success("Título copiado.")
                } label: { Label("Copiar título", systemImage: "doc.on.doc") }
                if p.canDelete {
                    Divider()
                    Button(role: .destructive) { center.delete(a) } label: { DestructiveLabel("Excluir", systemImage: "trash") }
                        .accessibilityIdentifier("activities.excluir")
                }
            } label: {
                Label("Mais ações", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("activities.mais")
        }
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
            Section("Checklists") { Text("Nenhum checklist").foregroundStyle(.secondary); addButton }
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
                                .foregroundStyle(item.done ? Color.statusSuccess : .secondary)
                                .accessibilityHidden(true)
                            Text(item.text).strikethrough(item.done).foregroundStyle(item.done ? .secondary : .primary)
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
                            Button(role: .destructive) { Task { await remove(c) } } label: { DestructiveLabel("Excluir checklist", systemImage: "trash") }
                        } label: {
                            Image(systemName: "ellipsis")
                                .padding(.leading, 12)
                                .contentShape(Rectangle())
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

struct ActivityCommentsSection: View {
    let activityId: String
    let onPosted: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var directory = ActivityDirectory.shared
    @State private var comments: [ActivityComment] = []
    @State private var error: Error?
    @State private var loading = true
    @State private var text = ""
    @State private var mentions: [String] = []
    @State private var sending = false

    var body: some View {
        let tz = session.activityTimeZone
        Section("Comentários") {
            if let error {
                InlineRetryRow(error: error) { await load() }
            } else if loading && comments.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            } else if comments.isEmpty {
                Text("Nenhum comentário").foregroundStyle(.secondary)
            }
            ForEach(comments) { c in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(c.authorName ?? "Usuário removido").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(BR.relative(c.createdAt)).font(.caption).foregroundStyle(.secondary)
                            .accessibilityLabel(BR.dateTime(c.createdAt, timeZone: tz))
                    }
                    Text(c.text).font(.body).textSelection(.enabled)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                TextField("Escreva um comentário", text: $text, axis: .vertical)
                    .lineLimit(1...6)
                    .accessibilityIdentifier("activities.comentario.texto")
                HStack {
                    Menu {
                        ForEach(directory.activeMembers) { m in
                            Button(m.name) { mention(m) }
                        }
                    } label: {
                        Label("Mencionar", systemImage: "at")
                    }
                    Spacer()
                    if sending { ProgressView() } else {
                        Button("Enviar") { Task { await send() } }
                            .disabled(text.nilIfBlank == nil)
                            .accessibilityIdentifier("activities.comentario.enviar")
                    }
                }
                .buttonStyle(.borderless)
            }
        }
        .task(id: activityId) { await load() }
    }

    private func mention(_ m: MemberLookup) {
        if !text.isEmpty, !text.hasSuffix(" "), !text.hasSuffix("\n") { text += " " }
        text += "@\(m.name) "
        if !mentions.contains(m.userId) { mentions.append(m.userId) }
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
            await load()
            onPosted()
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Histórico

struct ActivityHistorySection: View {
    let activityId: String

    @Environment(SessionStore.self) private var session
    @State private var rows: [ActivityComment] = []
    @State private var error: Error?
    @State private var loading = true

    var body: some View {
        let tz = session.activityTimeZone
        Section {
            if let error {
                InlineRetryRow(error: error) { await load() }
            } else if loading && rows.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            } else if rows.isEmpty {
                Text("Nenhuma alteração registrada").foregroundStyle(.secondary)
            }
            ForEach(rows) { h in
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.text)
                    Text(BR.dateTime(h.createdAt, timeZone: tz)).font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            HStack {
                Text("Histórico")
                Spacer()
                Button("Atualizar") { Task { await load() } }
                    .font(.caption)
                    .buttonStyle(.borderless)
                    .disabled(loading)
            }
        }
        .task(id: activityId) { await load() }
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
