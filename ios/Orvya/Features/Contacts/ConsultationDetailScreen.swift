import OrvyaKit
import SwiftUI

/// Detalhe do atendimento (web: `ConsultationDetailPage`): assunto e situação, clientes, processo e responsável; novo
/// registro e os registros (editar, copiar, excluir); atividades e documentos vinculados; editar, encerrar/reabrir,
/// transformar em processo, relatório em PDF e excluir.
struct ConsultationDetailScreen: View {
    let id: String

    init(id: String) {
        self.id = id
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var loader: Loader<Consultation>?
    @State private var sheet: ConsultationDetailSheet?
    @State private var editingNote: ConsultationNote?
    @State private var deletingNote: ConsultationNote?
    @State private var confirmDelete = false
    @State private var confirmConvert = false
    @State private var newNote = ""
    @State private var noteError: String?
    @State private var addingNote = false
    @State private var reloadKey = 0
    @State private var previewer = FilePreviewer()

    private var readOnly: Bool { session.me?.isReadOnly ?? true }
    private var timeZone: TimeZone { session.me?.timeZone ?? .current }
    private var consultationsVersion: Int { ChangeFeed.shared.version(for: .consultations) }
    private var relatedVersion: Int {
        ChangeFeed.shared.version(for: .activities) + ChangeFeed.shared.version(for: .documents)
    }

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { c in
                    content(c)
                }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .navigationTitle("Atendimento")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let c = loader?.value { actionsMenu(c) }
            }
        }
        .task {
            if loader == nil {
                let service = ConsultationsService(client: session.client)
                let consultationId = id
                loader = Loader { try await service.get(consultationId) }
            }
        }
        .onChange(of: consultationsVersion) { _, _ in Task { await loader?.load() } }
        .onChange(of: relatedVersion) { _, _ in reloadKey += 1 }
        .sheet(item: $sheet) { item in sheetView(item) }
        .sheet(item: $editingNote) { note in
            ConsultationNoteEditor(consultationId: id, note: note) { updated in loader?.set(updated) }
        }
        .confirmationDialog("Excluir atendimento?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { Task { await deleteConsultation() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O atendimento \"\(loader?.value?.subject ?? "")\" e seus registros serão excluídos.")
        }
        .confirmationDialog("Excluir registro?", isPresented: isPresent($deletingNote), titleVisibility: .visible, presenting: deletingNote) { n in
            Button("Excluir", role: .destructive) { Task { await deleteNote(n) } }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Esta ação não poderá ser desfeita.")
        }
        .confirmationDialog("Criar processo a partir do atendimento", isPresented: $confirmConvert, titleVisibility: .visible) {
            Button("Revisar novo processo") { sheet = .convert }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os clientes e o vínculo com “\(loader?.value?.subject ?? "")” vão para o cadastro do processo; os registros ficam neste atendimento.")
        }
        .filePreview(previewer)
    }

    // MARK: Conteúdo

    private func content(_ c: Consultation) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                headerCard(c)
                infoCard(c)
                if !readOnly { composer }
                notesCard(c)
                ConsultationActivitiesCard(consultationId: c.id, reloadKey: reloadKey)
                ConsultationDocumentsCard(consultationId: c.id, reloadKey: reloadKey)
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            await loader?.load()
            reloadKey += 1
        }
        .accessibilityIdentifier("consultation.detail")
    }

    private func headerCard(_ c: Consultation) -> some View {
        VStack(alignment: .leading, spacing: OSpace.lg) {
            VStack(alignment: .leading, spacing: 4) {
                Text(c.subject)
                    .font(.oTitle)
                    .foregroundStyle(Color.oText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let line = ContactsUI.join(c.createdAt.map { "Criado em \(BR.date($0, timeZone: timeZone))" }, c.createdByName.map { "por \($0)" }) {
                    Text(line).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                if !c.isActive, let closed = c.closedAt {
                    Text("Encerrado em \(BR.date(closed, timeZone: timeZone))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                OBadge(c.statusLabel, tone: c.isActive ? .success : .neutral)
                    .padding(.top, 2)
            }
            headerActions(c)
        }
        .oCard()
        .accessibilityIdentifier("consultation.header")
    }

    /// Ações rápidas em círculos com o rótulo embaixo (as mesmas do menu ⋮).
    private func headerActions(_ c: Consultation) -> some View {
        HStack(alignment: .top, spacing: OSpace.sm) {
            if !readOnly, c.permissions.canEdit {
                ContactsUI.CircleAction("Editar", icon: .edit) { sheet = .edit }
                    .accessibilityIdentifier("consultation.header.edit")
                ContactsUI.CircleAction(c.isActive ? "Encerrar" : "Reabrir", icon: c.isActive ? .checkCircle : .undo) {
                    Task { await toggleStatus(c) }
                }
                .accessibilityIdentifier("consultation.header.status")
            }
            ContactsUI.CircleAction("PDF", icon: .filePdf) { report(c) }
                .accessibilityLabel("Relatório em PDF")
            if Badges.shared.assistantVisible, let first = c.clients.first {
                ContactsUI.CircleAction("Assistente", icon: .captain) {
                    router.push(.assistantChat(id: nil, draft: .contact(id: first.id, name: first.name)))
                }
                .accessibilityIdentifier("consultation.header.assistant")
            }
            Spacer(minLength: 0)
        }
    }

    private func infoCard(_ c: Consultation) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(c.clients.enumerated()), id: \.element.id) { index, client in
                if index > 0 { ODivider() }
                NavigationLink(value: AppRoute.contact(id: client.id)) {
                    linkRow(label: "Cliente", value: client.name) { OAvatar(name: client.name, size: 32) }
                }
                .buttonStyle(.plain)
            }
            if let m = c.matter {
                ODivider()
                NavigationLink(value: AppRoute.matter(id: m.id)) {
                    linkRow(label: "Processo", value: m.title) { IconTile(icon: .folder, tone: .primary, size: 32) }
                }
                .buttonStyle(.plain)
            }
            ODivider()
            OInfoRow("Responsável", c.responsibleName, icon: .user)
                .padding(.vertical, OSpace.md)
        }
        .padding(.horizontal, OSpace.lg)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
    }

    private func linkRow<Leading: View>(label: String, value: String, @ViewBuilder leading: () -> Leading) -> some View {
        HStack(spacing: OSpace.md) {
            leading()
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                Text(value).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2)
            }
            Spacer(minLength: 0)
            OChevron()
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            OTextArea("Novo registro", text: $newNote, placeholder: "Registre a conversa ou reunião com o cliente",
                      minHeight: 96, error: noteError, identifier: "consultation.note.text")
                .onChange(of: newNote) { _, _ in noteError = nil }
            HStack {
                Spacer()
                OButton("Adicionar registro", icon: .plus, size: .small, isLoading: addingNote) { Task { await addNote() } }
                    .accessibilityIdentifier("consultation.note.add")
            }
        }
        .oCard()
    }

    private func notesCard(_ c: Consultation) -> some View {
        OSectionCard("Registros do atendimento", icon: .commentLines) {
            OCounter(value: c.notes.count, tone: .neutral)
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if c.notes.isEmpty {
                    ContactsUI.EmptyLine(text: "Nenhum registro.")
                }
                ForEach(Array(c.notes.enumerated()), id: \.element.id) { index, note in
                    if index > 0 { ODivider().padding(.vertical, OSpace.sm) }
                    noteView(note, canDelete: c.notes.count > 1)
                }
                if c.notes.count == 1 {
                    Text("O atendimento precisa manter ao menos um registro.")
                        .font(.oCaption).foregroundStyle(Color.oTextSubtle).padding(.top, OSpace.sm)
                }
            }
        }
    }

    private func noteView(_ n: ConsultationNote, canDelete: Bool) -> some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(alignment: .center, spacing: OSpace.sm) {
                OAvatar(name: n.authorName ?? "?", size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(n.authorName ?? "—").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                    Text(BR.dateTime(n.occurredAt, timeZone: timeZone)).font(.oCaption).foregroundStyle(Color.oTextMuted)
                }
                Spacer(minLength: 0)
                Menu {
                    if !readOnly, n.permissions.canEdit {
                        Button { editingNote = n } label: { Label("Editar registro", icon: .edit) }
                    }
                    Button { UIPasteboard.general.string = n.plainText } label: { Label("Copiar texto", icon: .copy) }
                    if !readOnly, n.permissions.canDelete, canDelete {
                        Button(role: .destructive) { deletingNote = n } label: { Label("Excluir registro", icon: .trashAlt) }
                    }
                } label: {
                    IconView(.ellipsisH, size: 20).foregroundStyle(Color.oText).frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .accessibilityLabel("Ações do registro")
            }
            ContactsUI.HTMLText(html: n.contentHtml)
        }
        .accessibilityIdentifier("consultation.note.\(n.id)")
    }

    // MARK: Menu e folhas

    private func actionsMenu(_ c: Consultation) -> some View {
        Menu {
            if !readOnly {
                Section("Adicionar ao atendimento") {
                    ForEach(ActivityType.scheduled, id: \.self) { type in
                        if session.member?.canCreateActivity(type) != false {
                            Button { sheet = .activity(type) } label: { Label(type.label, icon: ContactDetailScreen.icon(for: type)) }
                        }
                    }
                }
            }
            if !readOnly, c.permissions.canEdit {
                Button { sheet = .edit } label: { Label("Editar", icon: .edit) }
                    .accessibilityIdentifier("consultation.edit")
                Button { Task { await toggleStatus(c) } } label: {
                    Label(c.isActive ? "Encerrar" : "Reabrir", icon: c.isActive ? .checkCircle : .undo)
                }
                .accessibilityIdentifier("consultation.status")
            }
            if !readOnly, c.matter == nil {
                Button { confirmConvert = true } label: { Label("Transformar em processo", icon: .folder) }
                    .accessibilityIdentifier("consultation.convert")
            }
            Button { report(c) } label: { Label("Relatório em PDF", icon: .filePdf) }
            if !readOnly, c.permissions.canDelete {
                Divider()
                Button(role: .destructive) { confirmDelete = true } label: { Label("Excluir", icon: .trashAlt) }
                    .accessibilityIdentifier("consultation.delete")
            }
        } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel("Ações do atendimento")
        .accessibilityIdentifier("consultation.menu")
    }

    @ViewBuilder
    private func sheetView(_ item: ConsultationDetailSheet) -> some View {
        let c = loader?.value
        switch item {
        case .edit:
            ConsultationFormScreen(consultationId: id, contactId: nil, matterId: nil)
        case .convert:
            ContactsUI.ConvertToMatterSheet(consultationId: id) { matterId in
                Task { await loader?.load() }
                router.push(.matter(id: matterId))
            }
        case let .activity(type):
            ActivityFormScreen(activityId: nil, type: type, context: ActivityFormContext(
                matterId: c?.matter?.id, matterTitle: c?.matter?.title,
                contactId: c?.clients.first?.id, contactName: c?.clients.first?.name,
                consultationId: id, consultationTitle: c?.subject))
        }
    }

    // MARK: Ações

    private func report(_ c: Consultation) {
        let service = ConsultationsService(client: session.client)
        let cid = c.id
        Task { await previewer.open({ try await service.report(cid) }, toasts: toasts) }
    }

    private func addNote() async {
        guard !newNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            noteError = "Obrigatório"
            return
        }
        addingNote = true
        defer { addingNote = false }
        do {
            let updated = try await ConsultationsService(client: session.client).addNote(id, html: ConsultationHTML.html(fromPlainText: newNote))
            loader?.set(updated)
            newNote = ""
            toasts.success("Registro adicionado.")
            ChangeFeed.shared.bump(.consultations)
        } catch {
            noteError = (error as? APIError)?.fieldMessages["contentHtml"]
            toasts.error(error)
        }
    }

    private func deleteNote(_ n: ConsultationNote) async {
        deletingNote = nil
        do {
            loader?.set(try await ConsultationsService(client: session.client).deleteNote(id, noteId: n.id))
            toasts.success("Registro excluído.")
        } catch {
            toasts.error(error)
        }
    }

    private func toggleStatus(_ c: Consultation) async {
        do {
            let service = ConsultationsService(client: session.client)
            let updated = c.isActive ? try await service.close(id) : try await service.reopen(id)
            loader?.set(updated)
            toasts.success(updated.isActive ? "O atendimento foi reaberto." : "O atendimento foi encerrado.")
            ChangeFeed.shared.bump(.consultations)
        } catch {
            toasts.error(error)
        }
    }

    private func deleteConsultation() async {
        do {
            try await ConsultationsService(client: session.client).delete(id)
            toasts.success("O atendimento foi excluído.")
            ChangeFeed.shared.bump(.consultations)
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}

private enum ConsultationDetailSheet: Identifiable {
    case edit, convert
    case activity(ActivityType)

    var id: String {
        switch self {
        case .edit: "edit"
        case .convert: "convert"
        case let .activity(type): "activity.\(type.rawValue)"
        }
    }
}

// MARK: - Atividades e documentos vinculados

/// Atividades do atendimento (`GET /activities?consultationId=`).
private struct ConsultationActivitiesCard: View {
    let consultationId: String
    let reloadKey: Int
    @Environment(SessionStore.self) private var session

    var body: some View {
        let service = ActivitiesService(client: session.client)
        var query = ActivityListQuery()
        query.consultationId = consultationId
        query.limit = 50
        let request = query
        let tz = session.me?.timeZone ?? .current
        return OSectionCard("Atividades", icon: .checkSquare) {
            ContactsUI.AsyncBlock(reloadKey: reloadKey, load: { try await service.list(request).items }) { items in
                if items.isEmpty {
                    ContactsUI.EmptyLine(text: "Nenhuma atividade vinculada.")
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, activity in
                            if index > 0 { ODivider() }
                            NavigationLink(value: AppRoute.activity(id: activity.id)) {
                                ConsultationActivityLine(activity: activity, timeZone: tz)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

private struct ConsultationActivityLine: View {
    let activity: Activity
    let timeZone: TimeZone

    var body: some View {
        HStack(spacing: OSpace.md) {
            IconTile(icon: ContactDetailScreen.icon(for: activity.type), tone: activity.overdue ? .danger : .primary, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.title).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2)
                Text(ContactsUI.join(activity.type.label, when) ?? activity.type.label)
                    .font(.oFootnote).foregroundStyle(activity.overdue ? Color.oDanger : Color.oTextMuted)
            }
            Spacer(minLength: 0)
            OBadge(statusLabel, tone: statusTone)
            OChevron()
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
    }

    private var when: String? {
        if let start = activity.startAt {
            return activity.allDay ? BR.date(start, timeZone: timeZone) : BR.dateTime(start, timeZone: timeZone)
        }
        return activity.dueDate.map { BR.date($0) }
    }

    private var statusLabel: String {
        switch activity.status {
        case "DONE": "Concluída"
        case "CANCELED": "Cancelada"
        default: activity.overdue ? "Atrasada" : "Pendente"
        }
    }

    private var statusTone: OTone {
        switch activity.status {
        case "DONE": .success
        case "CANCELED": .neutral
        default: activity.overdue ? .danger : .warning
        }
    }
}

/// Documentos do atendimento (`GET /documents?consultationId=`).
private struct ConsultationDocumentsCard: View {
    let consultationId: String
    let reloadKey: Int
    @Environment(SessionStore.self) private var session

    var body: some View {
        let service = DocumentsService(client: session.client)
        var filters = DocumentFilters()
        filters.consultationId = consultationId
        let request = filters
        let tz = session.me?.timeZone ?? .current
        return OSectionCard("Documentos", icon: .fileAlt) {
            ContactsUI.AsyncBlock(reloadKey: reloadKey, load: { try await service.list(request, limit: 50).items }) { items in
                if items.isEmpty {
                    ContactsUI.EmptyLine(text: "Nenhum documento vinculado.")
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, doc in
                            if index > 0 { ODivider() }
                            NavigationLink(value: AppRoute.document(id: doc.id)) {
                                OListRow(doc.description.nilIfBlank ?? (doc.fileName ?? "Documento"),
                                         subtitle: ContactsUI.join(doc.fileName ?? doc.url, doc.createdAt.map { BR.date($0, timeZone: tz) })) {
                                    IconTile(icon: doc.url != nil ? .link : .fileAlt, tone: .neutral, size: 32)
                                } trailing: {
                                    OChevron()
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Edição de registro

/// Edição de um registro como texto (a formatação rica, se houver, é avisada antes de ser substituída).
private struct ConsultationNoteEditor: View {
    let consultationId: String
    let note: ConsultationNote
    let onSaved: (Consultation) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var runner = ActionRunner()

    var body: some View {
        OFormSheet("Editar registro", confirmTitle: "Salvar", isSaving: runner.isRunning,
                   canConfirm: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   error: runner.error.flatMap { $0.fieldMessages.isEmpty ? $0.userMessage : nil },
                   onConfirm: { Task { await save() } }) {
            if ConsultationHTML.hasRichFormatting(note.contentHtml) {
                OBanner("A formatação deste registro (negrito, listas, links) será substituída por texto simples ao salvar.", tone: .warning)
            }
            OTextArea("Registro", text: $text, minHeight: 200, error: runner.message(for: "contentHtml"), identifier: "consultation.note.edit")
        }
        .onAppear { if text.isEmpty { text = note.plainText } }
    }

    private func save() async {
        let service = ConsultationsService(client: session.client)
        let html = ConsultationHTML.html(fromPlainText: text)
        let cid = consultationId
        let nid = note.id
        let occurred = note.occurredAt
        var updated: Consultation?
        let ok = await runner.run { _ in updated = try await service.updateNote(cid, noteId: nid, html: html, occurredAt: occurred) }
        if ok, let updated {
            toasts.success("Registro atualizado.")
            onSaved(updated)
            dismiss()
        }
    }
}
