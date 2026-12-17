import OrvyaKit
import SwiftUI

// MARK: - Equipes

/// Configurações › Equipe: equipes restringem o acesso aos processos (visibilidade "Equipe").
struct AdminTeamsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var state: LoadState<[OfficeTeam]> = .idle
    @State private var form: TeamTarget?
    @State private var confirmDelete: OfficeTeam?
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive
    @State private var confirmBulk = false
    @State private var runner = ActionRunner()

    enum TeamTarget: Identifiable {
        case new
        case edit(OfficeTeam)
        var id: String {
            switch self {
            case .new: "new"
            case let .edit(t): t.id
            }
        }
    }

    private var service: OfficeAdminService { OfficeAdminService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        AccountLoadView(state: state, retry: load) { teams in
            if teams.isEmpty {
                OrvyaUnavailableView {
                    Label("Nenhuma equipe cadastrada", systemImage: "person.3")
                } description: {
                    Text("Use equipes para restringir o acesso aos processos.")
                } actions: {
                    Button("Adicionar equipe") { form = .new }
                        .buttonStyle(.borderedProminent)
                        .disabled(readOnly)
                }
            } else {
                List(selection: $selection) {
                    Group {
                        ForEach(teams) { t in
                            let row = VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(t.name).font(.orvya(.body, weight: .semibold)).lineLimit(1)
                                    Spacer()
                                    Text(t.members.count == 1 ? "1 pessoa" : "\(t.members.count) pessoas").font(.orvya(.caption)).foregroundStyle(.secondary)
                                }
                                Text(t.members.map(\.name).joined(separator: ", ")).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(2)
                            }
                            // Botão em vez de onTapGesture: o gesto de toque bloqueava a seleção da linha no modo de edição.
                            Group {
                                if editMode.isEditing || readOnly {
                                    row
                                } else {
                                    Button { form = .edit(t) } label: { row }.foregroundStyle(Color.orvyaInk)
                                }
                            }
                            .tag(t.id)
                            .swipeActions {
                                if !readOnly { Button(role: .destructive) { confirmDelete = t } label: { Label("Excluir", systemImage: OrvyaIcon.delete) } }
                            }
                            .contextMenu {
                                if !readOnly {
                                    Button { form = .edit(t) } label: { Label("Editar equipe", systemImage: OrvyaIcon.edit) }
                                    Button(role: .destructive) { confirmDelete = t } label: { DestructiveLabel("Excluir equipe", systemImage: OrvyaIcon.delete) }
                                }
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("admin.team.\(t.name)")
                        }
                    }
                    .orvyaRowDividers()
                }
                .orvyaCanvas()
                .environment(\.editMode, $editMode)
                .refreshable { await load() }
                .accessibilityIdentifier("account.lista")
            }
        }
        .navigationTitle("Equipe")
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Group {
                Button { form = .new } label: { Label("Adicionar equipe", systemImage: "plus") }
                    .disabled(readOnly)
                    .accessibilityIdentifier("account.novo")
            }.orvyaHeaderTint() }
            ToolbarItem(placement: .topBarLeading) { Group {
                if !readOnly, !(state.value ?? []).isEmpty {
                    Button(editMode == .active ? "OK" : "Selecionar") {
                        editMode = editMode == .active ? .inactive : .active
                        selection = []
                    }
                }
            }.orvyaHeaderTint() }
            ToolbarItemGroup(placement: .bottomBar) {
                if editMode == .active {
                    Button("Excluir equipes (\(selection.count))", role: .destructive) { confirmBulk = true }
                        .disabled(selection.isEmpty || runner.isRunning)
                }
            }
        }
        .task { if state.value == nil { state = .loading; await load() } }
        .sheet(item: $form) { target in
            switch target {
            case .new: AdminTeamFormSheet(team: nil) { Task { await load() } }
            case let .edit(t): AdminTeamFormSheet(team: t) { Task { await load() } }
            }
        }
        .confirmationDialog("Excluir equipe", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible, presenting: confirmDelete) { t in
            Button("Excluir", role: .destructive) { Task { await delete([t.id]) } }
            Button("Cancelar", role: .cancel) {}
        } message: { t in
            Text("Os processos com acesso \"Equipe\" deixarão de estar vinculados a \(t.name).")
        }
        .confirmationDialog("Excluir equipes", isPresented: $confirmBulk, titleVisibility: .visible) {
            Button("Excluir equipes", role: .destructive) { Task { await delete(Array(selection)) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Processos com acesso por equipe deixarão de estar vinculados às equipes excluídas.")
        }
    }

    private func load() async {
        state = await accountFetch(state) { try await service.teams() }
    }

    private func delete(_ ids: [String]) async {
        var failures: [String] = []
        for id in ids {
            let ok = await runner.run { _ in try await service.deleteTeam(id: id) }
            if !ok { failures.append(runner.error?.userMessage ?? APIError.genericMessage) }
        }
        if ids.count == 1, failures.isEmpty { toasts.success("A equipe foi excluída.") } else { accountBulkToast(toasts, done: ids.count - failures.count, total: ids.count, failure: failures.first) }
        selection = []
        editMode = .inactive
        await load()
    }
}

/// Nome* (até 80) e Envolvidos* (ao menos uma pessoa).
struct AdminTeamFormSheet: View {
    let team: OfficeTeam?
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var memberIds = Set<String>()
    @State private var names: [String: String] = [:]
    @State private var runner = ActionRunner()
    @State private var filled = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let name: String
        let memberIds: Set<String>
    }

    private var snapshot: Snapshot { Snapshot(name: name, memberIds: memberIds) }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Ex.: Equipe Trabalhista", text: $name)
                            .accessibilityIdentifier("admin.team.name")
                        FieldErrorText(message: runner.message(for: "name"))
                    } header: {
                        Text("Nome")
                    }
                    Section {
                        NavigationLink {
                            MemberPicker(title: "Envolvidos", selection: $memberIds)
                        } label: {
                            LabeledContent("Envolvidos") {
                                Text(memberIds.isEmpty ? "Adicionar pessoa" : memberIds.compactMap { names[$0] }.sorted().joined(separator: ", "))
                                    .lineLimit(2)
                            }
                        }
                        .accessibilityIdentifier("admin.team.members")
                        FieldErrorText(message: runner.message(for: "memberIds"))
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(team == nil ? "Adicionar equipe" : "Editar equipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(team == nil ? "Adicionar equipe" : "Salvar",
                               isEnabled: !name.trimmingCharacters(in: .whitespaces).isEmpty && !memberIds.isEmpty,
                               isLoading: runner.isRunning, identifier: "account.salvar") {
                Task { await save() }
            }
            .task {
                if !filled, let team {
                    filled = true
                    name = team.name
                    memberIds = Set(team.members.map(\.userId))
                    for m in team.members { names[m.userId] = m.name }
                }
                baseline.capture(snapshot)
                if let all = try? await LookupService(client: session.client).members() {
                    for m in all { names[m.userId] = m.name }
                }
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        let svc = OfficeAdminService(client: session.client)
        let ids = Array(memberIds)
        let ok = await runner.perform(toasts, success: team == nil ? "Equipe adicionada." : "Equipe atualizada.") { _ in
            if let team { _ = try await svc.updateTeam(id: team.id, name: name, memberIds: ids) } else { _ = try await svc.createTeam(name: name, memberIds: ids) }
        }
        if ok {
            onSaved()
            dismiss()
        }
    }
}

// MARK: - Tabelas de títulos

/// Configurações › Tabelas: títulos que podem ser escolhidos nas tarefas, eventos, prazos e audiências.
struct AdminTablesView: View {
    @State private var type: TitleItemType = .event

    var body: some View {
        VStack(spacing: 0) {
            Picker("Tabela", selection: $type) {
                ForEach(TitleItemType.allCases) { Text($0.tableLabel).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.bottom, 8)
            .accessibilityIdentifier("admin.tables.type")
            AdminTitleItemsList(type: type).id(type)
        }
        // Mesmo fundo da lista, para o seletor não ficar numa faixa de outra cor.
        .background(Color.orvyaCanvas)
        .navigationTitle("Tabelas")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AdminTitleItemsList: View {
    let type: TitleItemType

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var state: LoadState<[OfficeTitleItem]> = .idle
    @State private var form: TitleTarget?
    @State private var confirmDelete: OfficeTitleItem?
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive
    @State private var confirmBulk = false
    @State private var runner = ActionRunner()

    enum TitleTarget: Identifiable {
        case new
        case edit(OfficeTitleItem)
        var id: String {
            switch self {
            case .new: "new"
            case let .edit(i): i.id
            }
        }
    }

    private var service: OfficeAdminService { OfficeAdminService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var lower: String { type.tableLabel.lowercased() }

    var body: some View {
        AccountLoadView(state: state, retry: load) { items in
            List(selection: $selection) {
                Group {
                    if items.isEmpty {
                        EmptyStateView(title: "Nenhum item cadastrado", message: "Cadastre os títulos que poderão ser selecionados em \(lower).", systemImage: "list.bullet.rectangle")
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    ForEach(items) { item in
                        let row = VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.orvya(.body, weight: .semibold)).lineLimit(2)
                            if let d = item.defaultDescription?.nilIfBlank {
                                Text(d).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        // Botão em vez de onTapGesture: o gesto de toque bloqueava a seleção da linha no modo de edição.
                        Group {
                            if editMode.isEditing || readOnly {
                                row
                            } else {
                                Button { form = .edit(item) } label: { row }.foregroundStyle(Color.orvyaInk)
                            }
                        }
                        .tag(item.id)
                        .swipeActions {
                            if !readOnly { Button(role: .destructive) { confirmDelete = item } label: { Label("Excluir", systemImage: OrvyaIcon.delete) } }
                        }
                        .contextMenu {
                            if !readOnly {
                                Button { form = .edit(item) } label: { Label("Editar item", systemImage: OrvyaIcon.edit) }
                                Button(role: .destructive) { confirmDelete = item } label: { DestructiveLabel("Excluir item", systemImage: OrvyaIcon.delete) }
                            }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .environment(\.editMode, $editMode)
            .refreshable { await load() }
        }
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Group {
                Button { form = .new } label: { Label("Cadastrar item", systemImage: "plus") }
                    .disabled(readOnly)
                    .accessibilityIdentifier("account.novo")
            }.orvyaHeaderTint() }
            ToolbarItem(placement: .topBarLeading) { Group {
                if !readOnly, !(state.value ?? []).isEmpty {
                    Button(editMode == .active ? "OK" : "Selecionar") {
                        editMode = editMode == .active ? .inactive : .active
                        selection = []
                    }
                }
            }.orvyaHeaderTint() }
            ToolbarItemGroup(placement: .bottomBar) {
                if editMode == .active {
                    Button("Excluir itens (\(selection.count))", role: .destructive) { confirmBulk = true }
                        .disabled(selection.isEmpty || runner.isRunning)
                }
            }
        }
        .task { if state.value == nil { state = .loading; await load() } }
        .sheet(item: $form) { target in
            switch target {
            case .new: AdminTitleItemSheet(type: type, item: nil) { Task { await load() } }
            case let .edit(i): AdminTitleItemSheet(type: type, item: i) { Task { await load() } }
            }
        }
        .confirmationDialog("Excluir item", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible, presenting: confirmDelete) { item in
            Button("Excluir", role: .destructive) { Task { await delete([item.id]) } }
            Button("Cancelar", role: .cancel) {}
        } message: { item in
            Text("Excluir “\(item.name)” da tabela de \(lower)? Os títulos das atividades já salvas serão preservados.")
        }
        .confirmationDialog("Excluir itens", isPresented: $confirmBulk, titleVisibility: .visible) {
            Button("Excluir itens", role: .destructive) { Task { await delete(Array(selection)) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os títulos das atividades já salvas serão preservados.")
        }
    }

    private func load() async {
        state = await accountFetch(state) { try await service.titleItems(type) }
    }

    private func delete(_ ids: [String]) async {
        var failures: [String] = []
        for id in ids {
            let ok = await runner.run { _ in try await service.deleteTitleItem(type, id: id) }
            if !ok { failures.append(runner.error?.userMessage ?? APIError.genericMessage) }
        }
        if ids.count == 1, failures.isEmpty { toasts.success("Item excluído.") } else { accountBulkToast(toasts, done: ids.count - failures.count, total: ids.count, failure: failures.first) }
        selection = []
        editMode = .inactive
        await load()
    }
}

struct AdminTitleItemSheet: View {
    let type: TitleItemType
    let item: OfficeTitleItem?
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var runner = ActionRunner()
    @State private var filled = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let name: String
        let description: String
    }

    private var snapshot: Snapshot { Snapshot(name: name, description: description) }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Título", text: $name)
                            .accessibilityIdentifier("admin.titleItem.name")
                        FieldErrorText(message: runner.message(for: "name"))
                    } header: {
                        Text("Título")
                    } footer: {
                        if item != nil { Text("As atividades já salvas mantêm o título atual.") }
                    }
                    Section {
                        TextField("Observação padrão", text: $description, axis: .vertical)
                            .lineLimit(3...10)
                        FieldErrorText(message: runner.message(for: "defaultDescription"))
                    } header: {
                        Text("Observação padrão")
                    } footer: {
                        Text("Preenchida nas novas atividades deste título.")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(item == nil ? "Cadastrar item" : "Editar item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(item == nil ? "Cadastrar item" : "Salvar",
                               isEnabled: !name.trimmingCharacters(in: .whitespaces).isEmpty && name.count <= 500 && description.count <= 10000,
                               isLoading: runner.isRunning, identifier: "account.salvar") {
                Task { await save() }
            }
            .onAppear {
                guard !filled else { return }
                filled = true
                name = item?.name ?? ""
                description = item?.defaultDescription ?? ""
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        let svc = OfficeAdminService(client: session.client)
        let ok = await runner.perform(toasts, success: item == nil ? "Item cadastrado." : "Item atualizado.") { _ in
            if let item {
                _ = try await svc.updateTitleItem(type, id: item.id, name: name, defaultDescription: description)
            } else {
                _ = try await svc.createTitleItem(type, name: name, defaultDescription: description)
            }
        }
        if ok {
            onSaved()
            dismiss()
        }
    }
}

// MARK: - Feriados

/// Configurações › Feriados: os nacionais (calculados) e os do escritório, pulados na contagem dos prazos sugeridos.
struct AdminHolidaysView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var year = Calendar(identifier: .gregorian).component(.year, from: Date())
    @State private var state: LoadState<[OfficeHoliday]> = .idle
    @State private var adding = false
    @State private var confirmDelete: OfficeHoliday?
    @State private var place = (scope: "FORENSE", uf: "", city: "")
    @State private var runner = ActionRunner()

    private var service: OfficeAdminService { OfficeAdminService(client: session.client) }
    private var thisYear: Int { Calendar(identifier: .gregorian).component(.year, from: Date()) }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        List {
            Group {
                Section {
                    Picker("Ano", selection: $year) {
                        ForEach([thisYear - 1, thisYear, thisYear + 1, thisYear + 2], id: \.self) { Text(String($0)).tag($0) }
                    }
                    .accessibilityIdentifier("admin.holidays.year")
                }
                Section {
                    switch state {
                    case .idle, .loading:
                        ProgressView()
                    case let .failed(error):
                        ErrorStateView(error: error) { await load() }
                    case let .loaded(list):
                        if list.isEmpty { Text("Nenhum feriado neste ano.").foregroundStyle(.secondary) }
                        ForEach(list) { h in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(h.name).font(.orvya(.body, weight: .semibold)).lineLimit(2)
                                    Text([BR.date(h.date), h.place.nilIfBlank].compactMap { $0 }.joined(separator: " · ")).font(.orvya(.caption)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                StatusBadge(text: h.scopeLabel, tone: h.national ? .neutral : .info)
                            }
                            .accessibilityElement(children: .combine)
                            .swipeActions {
                                if !h.national, !readOnly { Button(role: .destructive) { confirmDelete = h } label: { Label("Remover", systemImage: OrvyaIcon.delete) } }
                            }
                            .contextMenu {
                                if !h.national, !readOnly {
                                    Button(role: .destructive) { confirmDelete = h } label: { DestructiveLabel("Remover \(h.name)", systemImage: OrvyaIcon.delete) }
                                }
                            }
                        }
                    }
                } footer: {
                    Text("Sem os feriados forenses, municipais e estaduais, a sugestão de prazo só conhece os feriados nacionais.")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .navigationTitle("Feriados")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: year) { state = .loading; await load() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Group {
                Button { adding = true } label: { Label("Adicionar feriado", systemImage: "plus") }
                    .disabled(readOnly)
                    .accessibilityIdentifier("account.novo")
            }.orvyaHeaderTint() }
        }
        .sheet(isPresented: $adding) {
            AdminHolidaySheet(scope: place.scope, uf: place.uf, city: place.city, year: year) { scope, uf, city in
                place = (scope, uf, city)
                Task { await load() }
            }
        }
        .confirmationDialog("Remover feriado", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible, presenting: confirmDelete) { h in
            Button("Remover", role: .destructive) {
                Task {
                    let ok = await runner.perform(toasts, success: "Feriado removido.") { _ in try await service.deleteHoliday(id: h.id) }
                    if ok { await load() }
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { h in
            Text("\(h.name) (\(BR.date(h.date))) deixa de ser pulado nas novas contagens de prazo.")
        }
    }

    private func load() async {
        let y = year
        state = await accountFetch(state) { try await service.holidays(year: y) }
    }
}

struct AdminHolidaySheet: View {
    @State var scope: String
    @State var uf: String
    @State var city: String
    let year: Int
    let onSaved: (String, String, String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var date = Date()
    @State private var runner = ActionRunner()
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let date: Date
        let texts: [String]
    }

    private var snapshot: Snapshot { Snapshot(date: date, texts: [name, scope, uf, city]) }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Ex.: Aniversário da cidade", text: $name)
                            .accessibilityIdentifier("admin.holiday.name")
                        FieldErrorText(message: runner.message(for: "name"))
                        DatePicker("Data", selection: $date, displayedComponents: .date)
                        FieldErrorText(message: runner.message(for: "date"))
                    }
                    Section {
                        Picker("Abrangência", selection: $scope) {
                            ForEach(OfficeHoliday.scopes, id: \.value) { Text($0.label).tag($0.value) }
                        }
                        Picker("Estado", selection: $uf) {
                            Text("UF").tag("")
                            ForEach(AccountUF.all, id: \.self) { Text($0).tag($0) }
                        }
                        TextField("Cidade", text: $city)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Adicionar feriado")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Adicionar feriado", isEnabled: !name.trimmingCharacters(in: .whitespaces).isEmpty,
                               isLoading: runner.isRunning, identifier: "account.salvar") {
                Task { await save() }
            }
            .onAppear {
                if year != Calendar(identifier: .gregorian).component(.year, from: Date()),
                   let d = Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: 1, day: 1)) { date = d }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        let input = HolidayInput(date: LocalDate(date), name: name, scope: scope, uf: uf, city: city)
        let ok = await runner.perform(toasts, success: "Feriado cadastrado.") { _ in
            try await OfficeAdminService(client: session.client).createHoliday(input)
        }
        if ok {
            onSaved(scope, uf, city)
            dismiss()
        }
    }
}
