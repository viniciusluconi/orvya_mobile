import Observation
import OrvyaKit
import SwiftUI

/// Processo escolhido para um formulário (id e título).
struct MatterChoice: Hashable, Identifiable {
    let id: String
    let title: String
}

/// "Adicionar andamento" / "Editar andamento": texto, responsável, data e hora, e o compartilhamento no portal do cliente.
struct MatterMovementFormView: View {
    let matter: MatterChoice?
    let movement: MatterMovement?
    let instances: [MatterInstanceRow]
    let onSaved: (MatterMovement) -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss

    @State var picked: SuggestOption? = nil
    @State var text: String
    @State var responsibleId: String? = nil
    @State var day: Date
    @State var hasTime: Bool
    @State var time: Date
    @State var instanceId: String
    @State var share: Bool
    @State var runner = ActionRunner()
    @State var localErrors: [String: String] = [:]
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let pickedId: String?
        let texts: [String]
        let responsibleId: String?
        let dates: [Date]
        let flags: [Bool]
    }

    private var snapshot: Snapshot {
        Snapshot(pickedId: picked?.id, texts: [text, instanceId], responsibleId: responsibleId, dates: [day, time], flags: [hasTime, share])
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    init(matter: MatterChoice?, movement: MatterMovement?, instances: [MatterInstanceRow], onSaved: @escaping (MatterMovement) -> Void) {
        self.matter = matter
        self.movement = movement
        self.instances = instances
        self.onSaved = onSaved
        _text = State(initialValue: movement.map { MatterHTML.toEditableText($0.contentHtml) } ?? "")
        _responsibleId = State(initialValue: movement?.responsibleId)
        let tz = TimeZone.saoPaulo
        if let mv = movement {
            // Data e hora civis do andamento (o servidor grava em America/Sao_Paulo).
            let local = LocalDate(mv.occurredAt, timeZone: tz)
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            let c = cal.dateComponents([.hour, .minute], from: mv.occurredAt)
            _day = State(initialValue: local.localDate)
            let midnight = (c.hour ?? 0) == 0 && (c.minute ?? 0) == 0
            _hasTime = State(initialValue: !midnight)
            _time = State(initialValue: Calendar.current.date(bySettingHour: c.hour ?? 9, minute: c.minute ?? 0, second: 0, of: Date()) ?? Date())
        } else {
            _day = State(initialValue: Date())
            _hasTime = State(initialValue: false)
            _time = State(initialValue: Date())
        }
        _instanceId = State(initialValue: movement?.instanceId ?? "")
        _share = State(initialValue: movement?.shareWithClient ?? false)
    }

    private var matterId: String? { matter?.id ?? picked?.id }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    if matter == nil {
                        Section {
                            MatterSuggestField(title: "Processo", type: .matter, selection: $picked, placeholder: "Selecionar")
                            FieldErrorText(message: localErrors["matter"])
                        }
                    } else if let matter {
                        Section { LabeledContent("Processo", value: matter.title) }
                    }
                    Section("Andamento") {
                        TextField("Texto do andamento", text: $text, axis: .vertical)
                            .lineLimit(4...14)
                            .accessibilityIdentifier("matters.andamento.texto")
                        FieldErrorText(message: localErrors["contentHtml"] ?? runner.message(for: "contentHtml"))
                        if movement != nil, movement.map({ $0.contentHtml.contains("<strong") || $0.contentHtml.contains("<em") || $0.contentHtml.contains("<ul") }) == true {
                            Text("A formatação (negrito, listas) é substituída por texto simples ao salvar pelo app.")
                                .font(.orvya(.footnote))
                                .foregroundStyle(Color.graphite)
                        }
                    }
                    Section {
                        MatterMemberField(title: "Responsável", userId: $responsibleId, identifier: "matters.andamento.responsavel")
                        FieldErrorText(message: runner.message(for: "responsibleId"))
                        DatePicker("Data", selection: $day, displayedComponents: .date)
                        Toggle("Informar hora", isOn: $hasTime)
                        if hasTime {
                            DatePicker("Hora", selection: $time, displayedComponents: .hourAndMinute)
                        }
                        FieldErrorText(message: runner.message(for: "date") ?? runner.message(for: "time"))
                        if !instances.isEmpty {
                            Picker("Instância", selection: $instanceId) {
                                Text("Processo principal").tag("")
                                ForEach(instances) { i in Text(i.label).tag(i.id) }
                            }
                        }
                    }
                    Section {
                        Toggle("Compartilhar com o cliente no portal", isOn: $share)
                            .accessibilityIdentifier("matters.andamento.compartilhar")
                        FieldErrorText(message: runner.message(for: "shareWithClient"))
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(movement == nil ? "Adicionar andamento" : "Editar andamento")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .environment(\.locale, BR.locale)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            // Fixo embaixo, sempre à mão (sobe com o teclado).
            .orvyaBottomAction(movement == nil ? "Adicionar andamento" : "Salvar", isLoading: runner.isRunning,
                               identifier: "matters.andamento.salvar") {
                Task { await save() }
            }
            .task {
                if responsibleId == nil { responsibleId = session.me?.user.id }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        var errs: [String: String] = [:]
        if matterId == nil { errs["matter"] = "Obrigatório" }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errs["contentHtml"] = "Obrigatório" }
        localErrors = errs
        guard errs.isEmpty, let matterId else { return }
        let input = MatterMovementInput(contentHtml: MatterHTML.fromPlainText(text), responsibleId: responsibleId, date: matterLocalDate(day),
                                        time: hasTime ? matterTimeString(time) : nil, instanceId: instanceId.isEmpty ? nil : instanceId, shareWithClient: share)
        let svc = MattersService(client: session.client)
        var saved: MatterMovement?
        let editing = movement
        let ok = await runner.run { _ in
            if let editing {
                saved = try await svc.updateMovement(matterId, movementId: editing.id, input)
            } else {
                saved = try await svc.createMovement(matterId, input)
            }
        }
        guard ok, let saved else { return }
        toasts.success(editing == nil ? "O andamento foi adicionado." : "O andamento foi atualizado.")
        onSaved(saved)
        dismiss()
    }
}

/// Pedido de atividade a partir de um andamento da lista global.
struct MatterActivityRequest: Identifiable {
    let matter: MatterChoice
    let type: String
    let movementId: String?
    var id: String { "\(matter.id)-\(type)-\(movementId ?? "")" }
}

/// Andamentos globais (`/app/matters/history`): todos os processos visíveis, por origem e texto.
struct MattersHistoryView: View {
    @Environment(SessionStore.self) var session

    var body: some View {
        MattersHistoryContent(client: session.client)
    }
}

@MainActor
@Observable
final class MattersHistoryModel {
    let service: MattersService
    var source = "ALL"
    var q: String? = nil
    @ObservationIgnored private(set) var loader: PagedLoader<MatterMovement>! = nil

    init(client: APIClient) {
        service = MattersService(client: client)
        loader = PagedLoader { [weak self] cursor in
            guard let self else { return Page(items: [], nextCursor: nil, total: 0) }
            return try await self.service.allMovements(limit: 30, cursor: cursor, q: self.q, source: self.source)
        }
    }
}

private struct MattersHistoryContent: View {
    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @State var model: MattersHistoryModel
    @State var term = ""
    @State var adding = false
    @State var editing: MatterMovement? = nil
    @State var activity: MatterActivityRequest? = nil
    @State var editMode: EditMode = .inactive
    @State var selection = Set<String>()
    @State var askDelete = false
    @State var deleting = false
    @State var events = MatterEvents.shared

    init(client: APIClient) {
        _model = State(initialValue: MattersHistoryModel(client: client))
    }

    private var loader: PagedLoader<MatterMovement> { model.loader }

    var body: some View {
        List(selection: $selection) {
            Group {
                Section {
                    Picker("Fonte", selection: Binding(get: { model.source }, set: { value in
                        model.source = value
                        Task { await loader.reload() }
                    })) {
                        Text("Todos").tag("ALL")
                        Text("Manuais").tag("MANUAL")
                        Text("Automáticos").tag("AUTOMATIC")
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                    .selectionDisabled()
                    .accessibilityIdentifier("matters.historico.fonte")
                    if let q = model.q {
                        Button {
                            model.q = nil
                            Task { await loader.reload() }
                        } label: {
                            Label("Busca: \(q)", systemImage: "xmark")
                        }
                        .selectionDisabled()
                        .accessibilityLabel("Remover busca \(q)")
                    }
                }
                if !loader.loadedOnce && loader.isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if let error = loader.error, loader.items.isEmpty {
                    ErrorStateView(error: error) { await loader.reload() }
                        .listRowBackground(Color.clear)
                } else if loader.items.isEmpty {
                    Group {
                        if model.q != nil || model.source != "ALL" {
                            EmptyStateView(title: "Nenhum andamento encontrado", systemImage: "magnifyingglass")
                        } else {
                            EmptyStateView(title: "Nenhum andamento", message: "Os andamentos manuais e os dos tribunais aparecem aqui.", systemImage: "clock.arrow.circlepath")
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                ForEach(loader.items) { mv in
                    MatterMovementRow(movement: mv, matter: nil, showMatter: true, query: model.q ?? "", showActions: true, open: nil,
                                      onChanged: { await movementsChanged() },
                                      onEdit: { editing = $0 },
                                      onCreateActivity: { movement, kind in
                                          activity = MatterActivityRequest(matter: MatterChoice(id: movement.matterId, title: movement.matter?.title ?? "Processo"), type: kind, movementId: movement.id)
                                      })
                        .task { await loader.loadMoreIfNeeded(current: mv) }
                }
                if loader.isLoadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await loader.reload() }
        .orvyaSearch(text: $term, prompt: "Pesquisar andamentos") {
            let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }
            model.q = t
            term = ""
            Task { await loader.reload() }
        }
        .navigationTitle("Andamentos")
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.editMode, $editMode)
        // Na seleção, a barra de excluir fica no lugar da barra de abas, como nas demais listas.
        .hidesTabBar(editMode == .active)
        .navigationBarBackButtonHidden(editMode == .active)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) { Group {
                if !session.matterReadOnly {
                    if editMode == .active {
                        Button("OK") {
                            editMode = .inactive
                            selection = []
                        }
                        .accessibilityIdentifier("matters.historico.selecionar")
                    } else {
                        // Só ícones no topo, como na lista de processos (no iOS 26, a cápsula de vidro).
                        if !loader.items.isEmpty {
                            Button {
                                editMode = .active
                                selection = []
                            } label: {
                                Label("Selecionar", systemImage: OrvyaIcon.select)
                            }
                            .accessibilityIdentifier("matters.historico.selecionar")
                        }
                        Button { adding = true } label: { Label("Adicionar andamento", systemImage: "plus") }
                            .accessibilityIdentifier("matters.historico.adicionar")
                    }
                }
            }.orvyaHeaderTint() }
        }
        .orvyaBottomInset {
            // Barra da seleção (cápsula de vidro no iOS 26), como a da lista de processos.
            if editMode == .active {
                SelectionBottomBar {
                    Text(matterSelectionText(selection.count)).font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    Spacer()
                    Button("Excluir", role: .destructive) { askDelete = true }
                        .font(.orvya(.body, weight: .medium))
                        .disabled(selection.isEmpty || deleting)
                }
            }
        }
        .confirmDelete("Excluir andamentos?", message: "Somente os andamentos manuais que você pode excluir serão excluídos. Esta ação não poderá ser desfeita.", isPresented: $askDelete) {
            Task { await deleteSelected() }
        }
        .task { if !loader.loadedOnce { await loader.reload() } }
        // Andamento alterado aqui ou processo alterado/excluído na folha aberta daqui: a lista se recarrega.
        .onChange(of: events.revision) { Task { await loader.reload() } }
        .sheet(isPresented: $adding) {
            MatterMovementFormView(matter: nil, movement: nil, instances: []) { _ in Task { await movementsChanged() } }
        }
        .sheet(item: $editing) { mv in
            MatterMovementFormView(matter: MatterChoice(id: mv.matterId, title: mv.matter?.title ?? "Processo"), movement: mv, instances: []) { _ in
                Task { await movementsChanged() }
            }
        }
        .sheet(item: $activity) { req in
            MatterActivityFormView(matter: req.matter, type: req.type, movementId: req.movementId, suggestion: nil) { Task { await loader.reload() } }
        }
        .accessibilityIdentifier("matters.historico")
    }

    /// Andamento incluído, editado ou excluído: o aviso recarrega esta lista e a de processos (ordenada pelo último
    /// andamento).
    private func movementsChanged() async {
        MatterEvents.shared.changed()
    }

    /// Exclusão em lote: uma chamada por andamento manual com permissão (como o web).
    private func deleteSelected() async {
        deleting = true
        defer { deleting = false }
        let targets = loader.items.filter { selection.contains($0.id) && $0.permissions?.canDelete == true }
        // Só automáticos (ou sem permissão) na seleção: avisa em vez de "0 andamentos excluídos".
        guard !targets.isEmpty else {
            toasts.info("Você não pode excluir os andamentos selecionados.")
            return
        }
        var failed = Set<String>()
        for mv in targets {
            do { try await model.service.deleteMovement(mv.matterId, movementId: mv.id) } catch { failed.insert(mv.id) }
        }
        let done = targets.count - failed.count
        if failed.isEmpty {
            toasts.success(done == 1 ? "O andamento foi excluído." : "\(done) andamentos excluídos.")
            editMode = .inactive
        } else {
            toasts.error("\(done) de \(targets.count) andamentos excluídos. Os que falharam permanecem selecionados.")
        }
        selection = failed
        if done > 0 {
            MatterEvents.shared.changed()
        } else {
            await loader.reload()
        }
    }
}
