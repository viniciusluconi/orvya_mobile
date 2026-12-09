import OrvyaKit
import SwiftUI

/// Registro do processo (`ActivityRecordModal`): processo, texto, responsável, data e hora opcional.
/// No iPhone o texto é simples (parágrafos); registros com formatação rica avisam antes de converter.
struct ActivityRecordFormView: View {
    let request: RecordFormRequest

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var directory = ActivityDirectory.shared
    @State private var existing: ActivityDetail?
    @State private var loadError: Error?
    @State private var matter: SuggestOption?
    @State private var text = ""
    @State private var responsibleId = ""
    @State private var day = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var pendingFiles: [PickedFile] = []
    @State private var runner = ActionRunner()
    /// Envio dos anexos depois de criar: a folha segue bloqueada, para um segundo toque não criar outro registro.
    @State private var uploading = false
    @State private var errors: [String: String] = [:]
    @State private var ready = false
    @State private var seedSnapshot: String?
    @State var confirmDiscard = false

    /// O que foi preenchido desde a abertura (texto, processo, responsável, data, hora e anexos).
    private var snapshot: String {
        let clock = hasTime ? ActivityClock.hourMinute(time, session.activityTimeZone) : (hour: -1, minute: -1)
        return [matter?.id ?? "", text, responsibleId, "\(LocalDate(day, timeZone: session.activityTimeZone))",
                "\(clock.hour):\(clock.minute)", "\(pendingFiles.count)"].joined(separator: "|")
    }

    private var isDirty: Bool { seedSnapshot != nil && snapshot != seedSnapshot }

    var body: some View {
        let tz = session.activityTimeZone
        NavigationStack {
            Group {
                if request.editId != nil && existing == nil {
                    if let loadError { ErrorStateView(error: loadError) { await load() } } else { LoadingStateView() }
                } else {
                    Form {
                        Group {
                            if existing?.activity.matterId == nil && request.matter == nil {
                                Section {
                                    EntityPicker(title: "Processo", type: .matter, selection: $matter)
                                    FieldErrorText(message: errors["matterId"] ?? runner.message(for: "matterId"))
                                }
                            }
                            Section {
                                TextField("Texto do registro", text: $text, axis: .vertical)
                                    .lineLimit(5...20)
                                    .accessibilityIdentifier("activities.registro.texto")
                                FieldErrorText(message: errors["contentHtml"] ?? runner.message(for: "contentHtml"))
                            } header: {
                                Text("Registro")
                            } footer: {
                                if ActivityText.hasRichFormatting(existing?.activity.description) {
                                    Text("Este registro tem formatação feita no computador; ao salvar no iPhone, ela vira texto simples.")
                                }
                            }
                            Section {
                                Picker("Responsável", selection: $responsibleId) {
                                    ForEach(directory.members.filter { $0.status == nil || $0.status == "ACTIVE" || $0.userId == responsibleId }) { m in
                                        Text(m.name).tag(m.userId)
                                    }
                                }
                                DatePicker("Data", selection: $day, displayedComponents: [.date])
                                Toggle("Informar hora", isOn: $hasTime)
                                if hasTime { DatePicker("Hora", selection: $time, displayedComponents: [.hourAndMinute]) }
                                FieldErrorText(message: errors["date"] ?? runner.message(for: "date") ?? runner.message(for: "time"))
                            }
                            if existing == nil {
                                Section("Anexos") {
                                    PickedFilesList(files: $pendingFiles)
                                    AttachmentPicker(files: $pendingFiles)
                                }
                            }
                        }
                        .orvyaRowDividers()
                    }
                    .orvyaCanvas()
                    .environment(\.timeZone, tz)
                    .scrollDismissesKeyboard(.interactively)
                    .disabled(runner.isRunning || uploading)
                    // A ação principal fixa embaixo, só com o formulário na tela (carregando ou com erro, fica só o fechar).
                    .orvyaBottomAction(request.editId == nil ? "Adicionar registro" : "Salvar",
                                       isEnabled: !(request.editId != nil && existing == nil), isLoading: runner.isRunning || uploading,
                                       identifier: "activities.salvar") {
                        Task { await save() }
                    }
                }
            }
            .navigationTitle(request.editId == nil ? "Adicionar registro" : "Editar registro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if isDirty { confirmDiscard = true } else { dismiss() } }
                        .disabled(runner.isRunning || uploading)
                }.orvyaHeaderTint() }
            }
            // Como no formulário da atividade: o texto do registro não se perde num toque no X nem ao arrastar a folha.
            .interactiveDismissDisabled(runner.isRunning || uploading || isDirty)
            .confirmationDialog("Descartar as alterações?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            }
        }
        .task {
            // O registro novo se preenche antes de esperar a lista de pessoas (que só dá os nomes do seletor).
            if request.editId == nil, !ready { seedNew() }
            await directory.ensure(session)
            if request.editId != nil, existing == nil { await load() }
        }
    }

    private func seedNew() {
        matter = request.matter
        responsibleId = session.me?.user.id ?? ""
        day = ActivityClock.noon(LocalDate(Date(), timeZone: session.activityTimeZone), session.activityTimeZone)
        ready = true
        seedSnapshot = snapshot
    }

    private func load() async {
        guard let id = request.editId else { return }
        do {
            let d = try await ActivitiesService(client: session.client).detail(id: id)
            let tz = session.activityTimeZone
            existing = d
            let a = d.activity
            if let m = a.matter { matter = SuggestOption(id: m.id, label: m.title, kind: "MATTER") }
            text = ActivityText.plainText(fromHTML: a.description)
            responsibleId = a.responsibleId ?? session.me?.user.id ?? ""
            let start = a.startAt ?? Date()
            day = ActivityClock.noon(LocalDate(start, timeZone: tz), tz)
            hasTime = !a.allDay
            time = start
            loadError = nil
            ready = true
            seedSnapshot = snapshot
        } catch {
            loadError = error
        }
    }

    private func save() async {
        let tz = session.activityTimeZone
        var e: [String: String] = [:]
        let matterId = existing?.activity.matterId ?? matter?.id
        if matterId == nil { e["matterId"] = "Obrigatório" }
        if text.nilIfBlank == nil { e["contentHtml"] = "Obrigatório" }
        errors = e
        guard e.isEmpty, let matterId else {
            toasts.error(APIError.validationMessage)
            return
        }
        let hm = ActivityClock.hourMinute(time, tz)
        let input = ActivityRecordInput(contentHtml: ActivityText.html(fromPlain: text), matterId: matterId, responsibleId: responsibleId.nilIfBlank,
                                        date: LocalDate(day, timeZone: tz), time: hasTime ? String(format: "%02d:%02d", hm.hour, hm.minute) : nil)
        var saved: ActivityDetail?
        let ok = await runner.run { _ in
            let svc = ActivitiesService(client: session.client)
            if let d = existing { saved = try await svc.updateRecord(id: d.id, input) } else { saved = try await svc.createRecord(input) }
        }
        guard ok, let saved else {
            toasts.error(runner.error?.userMessage ?? APIError.genericMessage)
            return
        }
        toasts.success(existing == nil ? "O registro foi adicionado." : "O registro foi atualizado.")
        if existing == nil, !pendingFiles.isEmpty {
            uploading = true
            defer { uploading = false }
            do {
                _ = try await ActivitiesService(client: session.client).uploadAttachments(id: saved.id, files: pendingFiles.map { ActivityUploadFile(name: $0.name, data: $0.data, mimeType: $0.mimeType) })
                toasts.success(pendingFiles.count > 1 ? "Anexos enviados." : "Anexo enviado.")
            } catch {
                toasts.error("O registro foi adicionado, mas os anexos não foram enviados: \((error as? APIError)?.userMessage ?? APIError.genericMessage)")
            }
        }
        ActivityEvents.shared.changed()
        request.onSaved?(saved)
        dismiss()
    }
}
