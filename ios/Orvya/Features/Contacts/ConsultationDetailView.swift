import OrvyaKit
import SwiftUI

/// Detalhe do atendimento (`/app/consultations/:id`): cabeçalho, registros em texto rico, novo registro, edição e
/// exclusão de registros, encerrar/reabrir, transformar em processo, relatório em PDF e excluir.
struct ConsultationDetailView: View {
    let id: String

    init(id: String) { self.id = id }

    private enum SheetKind: String, Identifiable {
        case edit, matter, document, deleteNotes
        var id: String { rawValue }
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var state: LoadState<Consultation> = .idle
    @State private var newNote = ""
    @State private var noteError: String?
    @State private var busy = false
    @State private var sheet: SheetKind?
    @State private var editingNote: ConsultationNote?
    @State private var deletingNote: ConsultationNote?
    @State private var confirmDelete = false
    @State private var confirmConvert = false
    @State private var previewer = FilePreviewer()

    private var service: ConsultationsService { ConsultationsService(client: session.client) }
    private var readOnly: Bool { session.contactsReadOnly }
    private var timeZone: TimeZone { session.me?.timeZone ?? .saoPaulo }

    var body: some View {
        Group {
            switch state {
            case .idle, .loading: LoadingStateView()
            case let .failed(error): ErrorStateView(error: error) { await load() }
            case let .loaded(c): content(c)
            }
        }
        .navigationTitle("Atendimento")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let c = state.value { toolbar(c) }
        }
        .task { await load() }
        .sheet(item: $sheet) { kind in
            if let c = state.value { sheetView(kind, c) }
        }
        .sheet(item: $editingNote) { note in
            ConsultationNoteEditor(consultationId: id, note: note) { updated in state = .loaded(updated) }
        }
        .confirmDelete("Excluir atendimento?", message: state.value.map { "O atendimento \"\($0.subject)\" e seus registros serão excluídos." },
                       isPresented: $confirmDelete) { Task { await deleteConsultation() } }
        .confirmDelete("Excluir registro?", message: "Esta ação não poderá ser desfeita.",
                       isPresented: Binding(get: { deletingNote != nil }, set: { if !$0 { deletingNote = nil } })) {
            if let n = deletingNote { Task { await deleteNote(n) } }
        }
        .confirmationDialog("Criar processo a partir do atendimento", isPresented: $confirmConvert, titleVisibility: .visible) {
            Button("Revisar novo processo") { sheet = .matter }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os clientes e o vínculo com “\(state.value?.subject ?? "")” vão para o cadastro do processo; os registros ficam neste atendimento.")
        }
        .filePreview(previewer)
    }

    // MARK: Conteúdo

    private func content(_ c: Consultation) -> some View {
        List {
            Group {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        Text(c.subject).font(.orvya(.title3, weight: .semibold))
                        Spacer(minLength: 8)
                        StatusBadge(text: c.statusLabel, tone: c.isActive ? .success : .neutral)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("consultations.detail.header")
                    ForEach(c.clients) { client in
                        RouteLink(AppRoute.contact(id: client.id)) {
                            LabeledContent("Cliente", value: client.name)
                        }
                    }
                    if let m = c.matter {
                        RouteLink(AppRoute.matter(id: m.id)) {
                            LabeledContent("Processo", value: m.title)
                        }
                    }
                    InfoRow(label: "Responsável", value: c.responsibleName ?? "—")
                    InfoRow(label: "Criado por", value: c.createdByName)
                    InfoRow(label: "Criado em", value: c.createdAt.map { BR.date($0, timeZone: timeZone) })
                    if !c.isActive { InfoRow(label: "Encerrado em", value: c.closedAt.map { BR.date($0, timeZone: timeZone) }) }
                }
                if !readOnly {
                    Section {
                        TextField("Novo registro", text: $newNote, prompt: Text("Registre a conversa ou reunião com o cliente"), axis: .vertical)
                            .lineLimit(3...10)
                            .accessibilityIdentifier("consultations.note.text")
                            .onChange(of: newNote) { _, _ in noteError = nil }
                        FieldErrorText(message: noteError)
                        // Campo cinza de adicionar (sem o texto azul de link), com o indicador à direita enquanto envia.
                        Button {
                            Task { await addNote() }
                        } label: {
                            Label {
                                HStack {
                                    Text("Adicionar registro")
                                    if busy { Spacer(); ProgressView() }
                                }
                            } icon: {
                                Image(systemName: "plus")
                            }
                        }
                        .orvyaAddField()
                        .disabled(busy)
                        .accessibilityIdentifier("consultations.note.add")
                    } header: {
                        Text("Novo registro")
                    }
                }
                Section {
                    ForEach(c.notes) { n in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(n.occurredAt.map { BR.dateTime($0, timeZone: timeZone) } ?? "").font(.orvya(.subheadline, weight: .semibold))
                                Spacer()
                                if let author = n.authorName { Text("Por \(author)").font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                            }
                            ContactsHTMLText(html: n.contentHtml)
                        }
                        .accessibilityIdentifier("consultations.note.\(n.id)")
                        .swipeActions(edge: .trailing) {
                            if !readOnly, n.permissions.canDelete, c.notes.count > 1 {
                                Button(role: .destructive) { deletingNote = n } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                            }
                            if !readOnly, n.permissions.canEdit {
                                Button { editingNote = n } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                                    .tint(Color.brandPrimary)
                            }
                        }
                        .contextMenu {
                            if !readOnly, n.permissions.canEdit {
                                Button { editingNote = n } label: { Label("Editar registro", systemImage: OrvyaIcon.edit) }
                            }
                            Button { UIPasteboard.general.string = n.plainText } label: { Label("Copiar texto", systemImage: OrvyaIcon.copy) }
                            if !readOnly, n.permissions.canDelete, c.notes.count > 1 {
                                Button(role: .destructive) { deletingNote = n } label: { DestructiveLabel("Excluir registro", systemImage: OrvyaIcon.delete) }
                            }
                        }
                    }
                } header: {
                    Text("Registros do atendimento")
                } footer: {
                    if c.notes.count <= 1 { Text("O atendimento precisa manter ao menos um registro.") }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await load() }
        .accessibilityIdentifier("consultations.detail")
    }

    @ToolbarContentBuilder
    private func toolbar(_ c: Consultation) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) { Group {
            if !readOnly {
                // Só há o documento para adicionar: o "+" abre direto o envio, sem um menu de uma opção.
                Button { sheet = .document } label: {
                    Label("Adicionar documento ao atendimento", systemImage: "plus")
                }
                .accessibilityIdentifier("consultations.detail.adicionar")
            }
            Menu {
                if !readOnly, c.permissions.canEdit {
                    Button { sheet = .edit } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                        .accessibilityIdentifier("consultations.detail.editar")
                    Button { Task { await toggleStatus(c) } } label: {
                        Label(c.isActive ? "Encerrar" : "Reabrir", systemImage: c.isActive ? OrvyaIcon.complete : OrvyaIcon.reopen)
                    }
                    .accessibilityIdentifier("consultations.detail.status")
                }
                if !readOnly, c.matter == nil {
                    Button { confirmConvert = true } label: { Label("Transformar em processo", systemImage: "briefcase") }
                }
                Button {
                    let svc = service
                    let cid = c.id
                    Task { await previewer.open({ try await svc.report(cid) }, toasts: toasts) }
                } label: { Label("Relatório em PDF", systemImage: "doc.richtext") }
                if !readOnly, c.notes.contains(where: { $0.permissions.canDelete }), c.notes.count > 1 {
                    Button(role: .destructive) { sheet = .deleteNotes } label: { DestructiveLabel("Excluir registros…", systemImage: OrvyaIcon.delete) }
                }
                if !readOnly, c.permissions.canDelete {
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                        .accessibilityIdentifier("consultations.detail.excluir")
                }
            } label: {
                Label("Mais ações", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("consultations.detail.mais")
        }.orvyaHeaderTint() }
    }

    @ViewBuilder
    private func sheetView(_ kind: SheetKind, _ c: Consultation) -> some View {
        switch kind {
        case .edit:
            ConsultationFormSheet(editId: c.id) { updated in state = .loaded(updated) }
        case .matter:
            ContactsMatterSheet(clients: c.clients.map { .init(id: $0.id, name: $0.name) }, fromConsultationId: c.id) { matterId in
                Task { await load() }
                router.push(.matter(id: matterId))
            }
        case .document:
            DocumentFormSheet(mode: .upload, context: DocumentsContext(
                link: DocumentsContext.consultation(id: c.id, subject: c.subject),
                person: c.clients.first.map { SuggestOption(id: $0.id, label: $0.name) })) {}
        case .deleteNotes:
            ConsultationNotesBatchDelete(consultation: c) { updated in state = .loaded(updated) }
        }
    }

    // MARK: Ações

    private func load() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await service.get(id))
        } catch APIError.cancelled {
        } catch {
            if state.value == nil || (error as? APIError)?.isNotFound == true { state = .failed(error) } else { toasts.error(error) }
        }
    }

    private func addNote() async {
        guard !newNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            noteError = "Obrigatório"
            toasts.error(APIError.validationMessage)
            return
        }
        busy = true
        defer { busy = false }
        do {
            state = .loaded(try await service.addNote(id, html: ConsultationHTML.html(fromPlainText: newNote)))
            newNote = ""
            toasts.success("Registro adicionado.")
        } catch {
            noteError = (error as? APIError)?.fieldMessages["contentHtml"]
            toasts.error(error)
        }
    }

    private func deleteNote(_ n: ConsultationNote) async {
        deletingNote = nil
        do {
            state = .loaded(try await service.deleteNote(id, noteId: n.id))
            toasts.success("Registro excluído.")
        } catch {
            toasts.error(error)
        }
    }

    private func toggleStatus(_ c: Consultation) async {
        do {
            let updated = c.isActive ? try await service.close(id) : try await service.reopen(id)
            state = .loaded(updated)
            toasts.success(updated.isActive ? "O atendimento foi reaberto." : "O atendimento foi encerrado.")
        } catch {
            toasts.error(error)
        }
    }

    private func deleteConsultation() async {
        do {
            try await service.delete(id)
            toasts.success("O atendimento foi excluído.")
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}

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

    private var rich: Bool { ConsultationHTML.hasRichFormatting(note.contentHtml) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Registro", text: $text, axis: .vertical)
                            .lineLimit(6...20)
                            .accessibilityIdentifier("consultations.note.edit")
                        FieldErrorText(message: runner.message(for: "contentHtml"))
                    } footer: {
                        if rich { Text("A formatação deste registro (negrito, listas, links) será substituída por texto simples ao salvar.") }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Editar registro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(runner.isRunning) }.orvyaHeaderTint() }
            }
            // "Salvar" fixo embaixo, sempre à mão (sobe com o teclado).
            .orvyaBottomAction("Salvar", isEnabled: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                               isLoading: runner.isRunning, identifier: "consultations.note.salvar") {
                Task { await save() }
            }
            .onAppear { if text.isEmpty { text = note.plainText } }
        }
    }

    private func save() async {
        let svc = ConsultationsService(client: session.client)
        let html = ConsultationHTML.html(fromPlainText: text)
        let cid = consultationId
        let nid = note.id
        var updated: Consultation?
        if await runner.run({ _ in updated = try await svc.updateNote(cid, noteId: nid, html: html) }), let updated {
            toasts.success("Registro atualizado.")
            onSaved(updated)
            dismiss()
        } else if let error = runner.error {
            toasts.error(error)
        }
    }
}

/// "Excluir registros" em lote: um pedido por registro, preservando o último (o servidor recusa apagar o único).
private struct ConsultationNotesBatchDelete: View {
    let consultation: Consultation
    let onDone: (Consultation) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<String>()
    @State private var running = false
    @State private var confirm = false

    private var deletable: [ConsultationNote] { consultation.notes.filter(\.permissions.canDelete) }

    var body: some View {
        NavigationStack {
            List(deletable, selection: $selected) { n in
                Group {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(n.occurredAt.map { BR.dateTime($0, timeZone: session.me?.timeZone ?? .saoPaulo) } ?? "").font(.orvya(.subheadline, weight: .semibold))
                        Text(n.plainText).font(.orvya(.footnote)).lineLimit(3)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Excluir registros")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(running) }.orvyaHeaderTint() }
            }
            // Fixo embaixo; a confirmação vem antes de excluir.
            .orvyaBottomAction("Excluir registros", role: .destructive, isEnabled: !selected.isEmpty, isLoading: running,
                               identifier: "consultations.registros.excluir") {
                confirm = true
            }
            .confirmationDialog("Excluir registros?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) { Task { await run() } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Os registros selecionados serão excluídos. O atendimento precisa manter ao menos um registro; o último será preservado.")
            }
        }
    }

    private func run() async {
        running = true
        defer { running = false }
        let svc = ConsultationsService(client: session.client)
        // Mantém ao menos um registro: se todos foram escolhidos, o mais recente fica.
        var ids = consultation.notes.map(\.id).filter { selected.contains($0) }
        if ids.count >= consultation.notes.count { ids.removeFirst() }
        var latest: Consultation?
        var ok = 0
        var failed = 0
        for nid in ids {
            do {
                latest = try await svc.deleteNote(consultation.id, noteId: nid)
                ok += 1
            } catch {
                failed += 1
            }
        }
        if let latest { onDone(latest) }
        if failed == 0 {
            toasts.success(ok == 1 ? "Registro excluído." : "\(ok) registros excluídos.")
        } else {
            toasts.error("\(ok) de \(ids.count) registros excluídos. \(failed) não \(failed == 1 ? "pôde ser excluído" : "puderam ser excluídos").")
        }
        dismiss()
    }
}
