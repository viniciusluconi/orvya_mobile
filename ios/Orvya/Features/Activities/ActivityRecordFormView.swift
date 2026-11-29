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
    @State private var errors: [String: String] = [:]
    @State private var ready = false

    var body: some View {
        let tz = session.activityTimeZone
        NavigationStack {
            Group {
                if request.editId != nil && existing == nil {
                    if let loadError { ErrorStateView(error: loadError) { await load() } } else { LoadingStateView() }
                } else {
                    Form {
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
                        } header: { Group {
                            Text("Registro")
                        }.orvyaSectionHeader() } footer: { Group {
                            if ActivityText.hasRichFormatting(existing?.activity.description) {
                                Text("Este registro tem formatação feita no computador; ao salvar no iPhone, ela vira texto simples.")
                            }
                        }.orvyaSectionFooter() }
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
                    .orvyaCanvas()
                    .environment(\.timeZone, tz)
                    .scrollDismissesKeyboard(.interactively)
                    .disabled(runner.isRunning)
                }
            }
            .navigationTitle(request.editId == nil ? "Adicionar registro" : "Editar registro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton("Cancelar") { dismiss() }.disabled(runner.isRunning) }
                ToolbarItem(placement: .confirmationAction) {
                    if runner.isRunning { ProgressView() } else {
                        Button("Salvar") { Task { await save() } }
                            .disabled(request.editId != nil && existing == nil)
                            .accessibilityIdentifier("activities.salvar")
                    }
                }
            }
            .interactiveDismissDisabled(runner.isRunning)
        }
        .task {
            await directory.ensure(session)
            if request.editId != nil { await load() } else if !ready { seedNew() }
        }
    }

    private func seedNew() {
        matter = request.matter
        responsibleId = session.me?.user.id ?? ""
        day = ActivityClock.noon(LocalDate(Date(), timeZone: session.activityTimeZone), session.activityTimeZone)
        ready = true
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
