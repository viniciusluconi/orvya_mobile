import OrvyaKit
import SwiftUI

/// Atividade avulsa ligada à publicação, sem concluí-la (o "+" do cartão Atividades): prazo, audiência, tarefa ou evento.
struct PublicationActivitySheet: View {
    let publication: Publication
    let type: ActivityType
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var titleItem: ActivityTitleCatalogItem?
    @State private var date = Date()
    @State private var hasDueDate = true
    @State private var endDate = Date()
    @State private var responsibleId = ""
    @State private var matter: SuggestOption?
    @State private var descriptionText = ""
    @State private var members: [MemberLookup] = []
    @State private var taskListId: String?
    @State private var runner = ActionRunner()
    @State private var prepared = false

    init(publication: Publication, type: ActivityType, onSaved: @escaping () -> Void) {
        self.publication = publication
        self.type = type
        self.onSaved = onSaved
        _matter = State(initialValue: publication.matter.map { SuggestOption(id: $0.id, label: $0.label, sublabel: $0.sublabel) })
    }

    private var tz: TimeZone { session.me?.timeZone ?? .saoPaulo }
    private var timed: Bool { type == .hearing || type == .event }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        // O escritório usa títulos tabelados por tipo (como o formulário do web): escolha ou cadastre um item.
                        NavigationLink {
                            ActivityTitlePicker(type: type, selection: $titleItem, legacyTitle: nil) { _ in }
                        } label: {
                            LabeledContent("Título") {
                                Text(titleItem?.name ?? "Selecione um título")
                                    .foregroundStyle(titleItem == nil ? Color.graphite : Color.orvyaInk)
                                    .lineLimit(2)
                            }
                        }
                        .accessibilityIdentifier("publications.atividade.titulo")
                        FieldErrorText(message: runner.message(for: "titleItemId") ?? runner.message(for: "title"))
                        if type == .task {
                            Toggle("Com vencimento", isOn: $hasDueDate)
                        }
                        if timed {
                            DatePicker("Início", selection: $date, displayedComponents: [.date, .hourAndMinute])
                                .environment(\.timeZone, tz)
                            FieldErrorText(message: runner.message(for: "startAt"))
                            if type == .event {
                                DatePicker("Término", selection: $endDate, in: date..., displayedComponents: [.date, .hourAndMinute])
                                    .environment(\.timeZone, tz)
                                FieldErrorText(message: runner.message(for: "endAt"))
                            }
                        } else if type != .task || hasDueDate {
                            DatePicker(type == .deadline ? "Data fatal" : "Vencimento", selection: $date, displayedComponents: [.date])
                                .environment(\.timeZone, tz)
                            FieldErrorText(message: runner.message(for: "dueDate"))
                        }
                        Picker("Responsável", selection: $responsibleId) {
                            ForEach(members.filter { $0.status == nil || $0.status == "ACTIVE" }) { m in Text(m.name).tag(m.userId) }
                        }
                        FieldErrorText(message: runner.message(for: "responsibleId"))
                    }
                    Section {
                        EntityPicker(title: "Processo", type: .matter, selection: $matter, placeholder: type == .hearing ? "Obrigatório" : "Opcional")
                        FieldErrorText(message: runner.message(for: "matterId"))
                    } footer: {
                        if type == .hearing { Text("A audiência precisa de um processo.") }
                    }
                    Section {
                        TextField("Descrição", text: $descriptionText, axis: .vertical)
                            .lineLimit(2...6)
                    } header: {
                        Text("Descrição")
                    } footer: {
                        Text("A atividade fica ligada à publicação, que continua em Recebidas até ser concluída.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Adicionar \(type.label.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            // "Adicionar prazo" (o título da folha) fixo embaixo.
            .orvyaBottomAction("Adicionar \(type.label.lowercased())",
                               isEnabled: !(!prepared || titleItem == nil || responsibleId.isEmpty || (type == .hearing && matter == nil)),
                               isLoading: runner.isRunning, identifier: "publications.atividade.salvar") {
                Task { await save() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(runner.isRunning) }.orvyaHeaderTint() }
            }
            .task { await prepare() }
            .onChange(of: date) { _, newValue in
                if endDate < newValue { endDate = newValue.addingTimeInterval(3600) }
            }
        }
    }

    private func prepare() async {
        guard !prepared else { return }
        descriptionText = "Criada a partir da publicação de \(BR.date(publication.publishedAt, timeZone: tz))\(publication.journal.map { " (\($0))" } ?? "")."
        let today = LocalDate(Date(), timeZone: tz)
        date = timed ? PubDates.nineAM(today, in: tz) : PubDates.date(from: today, in: tz)
        endDate = date.addingTimeInterval(3600)
        responsibleId = session.me?.user.id ?? ""
        members = (try? await LookupService(client: session.client).members()) ?? []
        if type == .task {
            let lists = (try? await PublicationsService(client: session.client).taskLists()) ?? []
            taskListId = (lists.first { $0.isDefault == true } ?? lists.first)?.id
        }
        prepared = true
    }

    private func save() async {
        guard let titleItem else {
            toasts.error("Selecione um título cadastrado.")
            return
        }
        let svc = PublicationsService(client: session.client)
        let base = "Criada a partir da publicação de \(BR.date(publication.publishedAt, timeZone: tz))\(publication.journal.map { " (\($0))" } ?? "")."
        // A observação padrão do título entra junto com a origem, quando o texto ainda é o gerado.
        let description = descriptionText == base
            ? [titleItem.defaultDescription?.nilIfBlank, base].compactMap { $0 }.joined(separator: "\n\n")
            : descriptionText
        let input = PublicationStandaloneActivityInput(
            type: type,
            title: titleItem.name,
            titleItemId: titleItem.id,
            description: description.nilIfBlank,
            dueDate: timed || (type == .task && !hasDueDate) ? nil : PubDates.local(from: date, in: tz),
            startAt: timed ? date : nil,
            endAt: type == .event ? endDate : (type == .hearing ? date.addingTimeInterval(3600) : nil),
            responsibleId: responsibleId,
            taskListId: type == .task ? taskListId : nil,
            matterId: matter?.id,
            sourcePublicationId: publication.id)
        let ok = await runner.run { _ in _ = try await svc.createActivity(input) }
        if ok {
            toasts.success("Atividade criada.")
            onSaved()
            dismiss()
        } else if let e = runner.error {
            toasts.error(e)
        }
    }
}
