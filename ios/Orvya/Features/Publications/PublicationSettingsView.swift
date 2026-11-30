import OrvyaKit
import SwiftUI

/// Configurar publicações: nomes pesquisados nos diários oficiais, uso do limite do plano, provedor e falhas de captura.
struct PublicationSettingsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var data: PublicationSearchList?
    @State private var error: Error?
    @State private var members: [MemberLookup] = []
    @State private var form: PubSearchFormItem?
    @State private var toDelete: PublicationSearch?
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive
    @State private var confirmBulkDelete = false
    @State private var busy = false

    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var service: PublicationsService { PublicationsService(client: session.client) }
    private var tz: TimeZone { session.me?.timeZone ?? .saoPaulo }

    var body: some View {
        Group {
            if let data {
                content(data)
            } else if let error {
                ErrorStateView(error: error) { await load() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle("Configurar publicações")
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            if let data, !data.items.isEmpty {
                ToolbarItemGroup(placement: .topBarTrailing) { Group {
                    if !readOnly {
                        Button(editMode.isEditing ? "OK" : "Selecionar") {
                            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                            if !editMode.isEditing { selection = [] }
                        }
                    }
                    Button { form = PubSearchFormItem(search: nil) } label: { Label("Cadastrar nome", systemImage: "plus") }
                        .disabled(readOnly || data.isFull)
                        .accessibilityIdentifier("publications.pesquisas.novo")
                }.orvyaHeaderTint() }
            }
            if editMode.isEditing {
                ToolbarItem(placement: .bottomBar) {
                    Button("Excluir pesquisas (\(selection.count))", role: .destructive) { confirmBulkDelete = true }
                        .disabled(selection.isEmpty || busy)
                }
            }
        }
        .sheet(item: $form) { item in
            PublicationSearchFormSheet(initial: item.search, members: members) {
                Task {
                    await load()
                    await session.refresh()
                }
            }
        }
        .confirmDelete("Excluir pesquisa?", message: "Você deixará de receber publicações para este nome.", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } })) {
            if let s = toDelete { Task { await delete([s.id]) } }
        }
        .confirmationDialog("Excluir \(PubText.count(selection.count, "pesquisa", "pesquisas"))?", isPresented: $confirmBulkDelete, titleVisibility: .visible) {
            Button("Excluir mesmo assim", role: .destructive) { Task { await delete(Array(selection)) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Você deixará de receber publicações para estes nomes.")
        }
        .task(id: session.contextVersion) { await load() }
    }

    @ViewBuilder private func content(_ data: PublicationSearchList) -> some View {
        List(selection: readOnly ? nil : $selection) {
            Group {
                Section {
                    LabeledContent("Nomes do plano em uso") {
                        Text("\(data.used) de \(data.limitCount)").monospacedDigit()
                    }
                    if data.limitCount == 0 {
                        Label("Seu plano não inclui nomes para pesquisa de publicações.", systemImage: "exclamationmark.triangle")
                            .font(.orvya(.footnote))
                            .foregroundStyle(StatusTone.warning.color)
                    }
                    if !data.provider.automatic {
                        Label("A captura automática ainda não está disponível. Use Importar em Publicações (CSV ou JSON).", systemImage: "info.circle")
                            .font(.orvya(.footnote))
                            .foregroundStyle(Color.graphite)
                    }
                    if data.captureFailures > 0 {
                        Label((data.captureFailures == 1 ? "A última captura falhou para 1 nome. " : "A última captura falhou para \(data.captureFailures) nomes. ")
                              + "O diário oficial não respondeu; a próxima captura relê o período, sem perder publicações.", systemImage: "exclamationmark.triangle")
                            .font(.orvya(.footnote))
                            .foregroundStyle(StatusTone.warning.color)
                    }
                }
                if data.items.isEmpty {
                    Section {
                        OrvyaUnavailableView {
                            Label("Nenhum nome cadastrado", systemImage: "newspaper")
                        } description: {
                            Text("Cadastre o nome e a OAB a acompanhar nos diários oficiais.")
                        } actions: {
                            Button("Cadastrar nome") { form = PubSearchFormItem(search: nil) }
                                .buttonStyle(.orvyaPrimary)
                                .frame(maxWidth: 260)
                                .disabled(readOnly || data.isFull)
                                .accessibilityIdentifier("publications.pesquisas.novo")
                        }
                    }
                } else {
                    Section("Nomes pesquisados") {
                        ForEach(data.items) { s in
                            Button {
                                if !readOnly, !editMode.isEditing { form = PubSearchFormItem(search: s) }
                            } label: {
                                searchRow(s)
                            }
                            .foregroundStyle(Color.orvyaInk)
                            .swipeActions(edge: .trailing) {
                                if !readOnly {
                                    // Sem `role: .destructive`: com ele a lista tira a linha antes da confirmação.
                                    Button { toDelete = s } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                        .tint(Color.statusDanger)
                                }
                            }
                            .contextMenu {
                                if !readOnly {
                                    Button { form = PubSearchFormItem(search: s) } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                                    Button(role: .destructive) { toDelete = s } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                                }
                            }
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .environment(\.editMode, $editMode)
        .refreshable { await load() }
        .accessibilityIdentifier("publications.pesquisas.lista")
    }

    private func searchRow(_ s: PublicationSearch) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(s.name).font(.orvya(.headline))
                Spacer(minLength: 8)
                situationBadge(s)
            }
            Text((s.isPerson ? "Pessoa física" : "Pessoa jurídica") + (s.homonymRisk ? " · possui homônimos" : ""))
                .font(.orvya(.footnote)).foregroundStyle(Color.graphite)
            if let oab = s.oabNumber {
                Text("OAB \(oab)/\(s.oabUf ?? "")").font(.orvya(.footnote))
            }
            Text((s.scopeValue?.label ?? s.scope) + (s.states.isEmpty ? "" : ": \(s.states.joined(separator: ", "))"))
                .font(.orvya(.footnote))
            let names = s.recipientIds.map { id in members.first { $0.userId == id }?.name ?? "Usuário removido" }
            if !names.isEmpty {
                Text("Quem recebe: \(names.joined(separator: ", "))").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
            }
            if let last = s.lastSyncAt {
                Text("Última captura: \(BR.dateTime(last, timeZone: tz))").font(.orvya(.caption)).foregroundStyle(Color.graphite)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func situationBadge(_ s: PublicationSearch) -> some View {
        switch s.situation() {
        case .inactive: StatusBadge(text: "Inativa", tone: .neutral)
        case let .scheduled(from): StatusBadge(text: "Ativa a partir de \(BR.dateTime(from, timeZone: tz))", tone: .warning)
        case .failed: StatusBadge(text: "Falha na captura", tone: .danger)
        case .active: StatusBadge(text: "Ativa", tone: .success)
        }
    }

    private func load() async {
        do {
            let list = try await service.searches()
            let people = try? await LookupService(client: session.client).members()
            data = list
            members = people ?? members
            error = nil
        } catch APIError.cancelled {
        } catch {
            if data == nil { self.error = error } else { toasts.error(error) }
        }
    }

    private func delete(_ ids: [String]) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        var failed: [String] = []
        var message: String?
        for id in ids {
            do {
                try await service.deleteSearch(id: id)
            } catch {
                failed.append(id)
                message = message ?? (error as? LocalizedError)?.errorDescription
            }
        }
        if failed.isEmpty {
            toasts.success(ids.count == 1 ? "Pesquisa excluída." : "\(ids.count) pesquisas excluídas.")
            editMode = .inactive
        } else {
            toasts.error(message ?? APIError.genericMessage)
        }
        selection = Set(failed)
        toDelete = nil
        await load()
        await session.refresh()
    }
}

struct PubSearchFormItem: Identifiable {
    let id = UUID()
    let search: PublicationSearch?
}

/// Adicionar/editar pesquisa em diários oficiais.
struct PublicationSearchFormSheet: View {
    let initial: PublicationSearch?
    let members: [MemberLookup]
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var personKind = "PF"
    @State private var name = ""
    /// -1 = não respondido; 1 = sim; 0 = não.
    @State private var homonym = -1
    @State private var oabNumber = ""
    @State private var oabUf = ""
    @State private var cpf = ""
    @State private var scope: PublicationSearchScope = .all
    @State private var states: [String] = []
    @State private var recipients = Set<String>()
    @State private var runner = ActionRunner()
    @State private var localErrors: [String: String] = [:]
    @State private var loadedMembers: [MemberLookup] = []

    init(initial: PublicationSearch?, members: [MemberLookup], onSaved: @escaping () -> Void) {
        self.initial = initial
        self.members = members
        self.onSaved = onSaved
        if let s = initial {
            _personKind = State(initialValue: s.personKind)
            _name = State(initialValue: s.name)
            _homonym = State(initialValue: s.homonymRisk ? 1 : 0)
            _oabNumber = State(initialValue: s.oabNumber ?? "")
            _oabUf = State(initialValue: s.oabUf ?? "")
            _cpf = State(initialValue: BR.document(s.cpf))
            _scope = State(initialValue: s.scopeValue ?? .all)
            _states = State(initialValue: s.states)
            _recipients = State(initialValue: Set(s.recipientIds))
        }
    }

    private var active: [MemberLookup] {
        (members.isEmpty ? loadedMembers : members).filter { $0.status == nil || $0.status == "ACTIVE" }
    }

    private func error(_ field: String) -> String? { localErrors[field] ?? runner.message(for: field) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Picker("Tipo de pessoa", selection: $personKind) {
                            Text("Pessoa física").tag("PF")
                            Text("Pessoa jurídica").tag("PJ")
                        }
                        .pickerStyle(.segmented)
                        TextField("Nome completo", text: $name)
                            .textContentType(personKind == "PF" ? UITextContentType.name : UITextContentType.organizationName)
                            .textInputAutocapitalization(.words)
                            .accessibilityIdentifier("publications.pesquisa.nome")
                        FieldErrorText(message: error("name"))
                        Picker("O nome tem homônimos?", selection: $homonym) {
                            Text("Selecione").tag(-1)
                            Text("Sim").tag(1)
                            Text("Não").tag(0)
                        }
                        .accessibilityIdentifier("publications.pesquisa.homonimos")
                        FieldErrorText(message: error("homonymRisk"))
                    } header: {
                        Text("Nome para pesquisar")
                    }
                    Section {
                        TextField(personKind == "PF" ? "OAB (número)" : "OAB (número, opcional)", text: $oabNumber)
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("publications.pesquisa.oab")
                        FieldErrorText(message: error("oabNumber"))
                        Picker("UF da OAB", selection: $oabUf) {
                            Text("Selecione").tag("")
                            ForEach(PublicationUF.all, id: \.self) { Text($0).tag($0) }
                        }
                        FieldErrorText(message: error("oabUf"))
                        if personKind == "PF" {
                            TextField("CPF (opcional)", text: $cpf)
                                .keyboardType(.numberPad)
                            FieldErrorText(message: error("cpf"))
                        }
                    } header: {
                        Text("Dados que separam o nome dos homônimos")
                    }
                    Section {
                        Picker("Abrangência da busca", selection: $scope) {
                            ForEach(PublicationSearchScope.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                        .onChange(of: scope) { _, newValue in
                            if newValue == .oneState, states.count > 1 { states = Array(states.prefix(1)) }
                            if newValue == .all { states = [] }
                        }
                    } header: {
                        Text("Abrangência da busca")
                    } footer: {
                        Text("Inclui sempre os tribunais superiores.")
                    }
                    if scope != .all {
                        Section {
                            ForEach(PublicationUF.all, id: \.self) { uf in
                                Button {
                                    toggleState(uf)
                                } label: {
                                    HStack {
                                        Text(uf).foregroundStyle(Color.orvyaInk)
                                        Spacer()
                                        if states.contains(uf) { Image(systemName: "checkmark").foregroundStyle(Color.brandPrimary) }
                                    }
                                }
                                .accessibilityAddTraits(states.contains(uf) ? .isSelected : [])
                            }
                        } header: {
                            Text(scope == .oneState ? "Estado" : "Estados")
                        } footer: {
                            FieldErrorText(message: error("states"))
                        }
                    }
                    Section {
                        ForEach(active) { m in
                            Button {
                                if recipients.contains(m.userId) { recipients.remove(m.userId) } else { recipients.insert(m.userId) }
                            } label: {
                                HStack {
                                    AvatarView(name: m.name, size: 28)
                                    Text(m.name).foregroundStyle(Color.orvyaInk)
                                    Spacer()
                                    if recipients.contains(m.userId) { Image(systemName: "checkmark").foregroundStyle(Color.brandPrimary) }
                                }
                            }
                            .accessibilityAddTraits(recipients.contains(m.userId) ? .isSelected : [])
                        }
                    } header: {
                        Text("Quem recebe")
                    } footer: {
                        FieldErrorText(message: error("recipientIds"))
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(initial == nil ? "Adicionar pesquisa" : "Editar pesquisa")
            .navigationBarTitleDisplayMode(.inline)
            .orvyaBottomAction(initial == nil ? "Adicionar pesquisa" : "Salvar", isLoading: runner.isRunning,
                               identifier: "publications.pesquisa.salvar") {
                Task { await save() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(runner.isRunning) }.orvyaHeaderTint() }
            }
            .interactiveDismissDisabled(runner.isRunning)
            .task {
                if members.isEmpty { loadedMembers = (try? await LookupService(client: session.client).members()) ?? [] }
            }
        }
    }

    private func toggleState(_ uf: String) {
        if scope == .oneState {
            states = states.contains(uf) ? [] : [uf]
        } else if states.contains(uf) {
            states.removeAll { $0 == uf }
        } else {
            states.append(uf)
        }
    }

    /// As regras do formulário do web (`publicationSearchSchema`) antes de enviar; o servidor confere de novo.
    private func validate() -> Bool {
        var e: [String: String] = [:]
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 3 { e["name"] = "Informe o nome completo" } else if trimmed.count > 200 { e["name"] = "Máximo de 200 caracteres" }
        if homonym < 0 { e["homonymRisk"] = "Obrigatório" }
        if personKind == "PF" {
            if oabNumber.filter(\.isNumber).isEmpty { e["oabNumber"] = "Obrigatório" }
            if oabUf.isEmpty { e["oabUf"] = "Obrigatório" }
        }
        if scope == .oneState, states.count != 1 { e["states"] = "Selecione um estado" }
        if scope == .manyStates, states.count < 2 { e["states"] = "Selecione ao menos dois estados" }
        if recipients.isEmpty { e["recipientIds"] = "Informe quem recebe as publicações" }
        localErrors = e
        return e.isEmpty
    }

    private func save() async {
        guard validate() else {
            toasts.error(APIError.validationMessage)
            return
        }
        // Quem saiu do escritório não aparece entre as opções e seria recusado: deixa de receber ao salvar.
        let activeIds = Set(active.map(\.userId))
        let recipientIds = active.isEmpty ? Array(recipients) : recipients.filter { activeIds.contains($0) }.sorted()
        let digitsCpf = cpf.filter(\.isNumber)
        let input = PublicationSearchInput(personKind: personKind, name: name.trimmingCharacters(in: .whitespacesAndNewlines), homonymRisk: homonym == 1,
                                           oabNumber: oabNumber.filter(\.isNumber).nilIfBlank, oabUf: oabUf.nilIfBlank,
                                           cpf: personKind == "PF" ? digitsCpf.nilIfBlank : nil,
                                           scope: scope, states: scope == .all ? [] : states, recipientIds: recipientIds,
                                           isActive: initial?.isActive ?? true)
        let svc = PublicationsService(client: session.client)
        let editing = initial
        let ok = await runner.run { _ in
            if let editing { _ = try await svc.updateSearch(id: editing.id, input) } else { _ = try await svc.createSearch(input) }
        }
        if ok {
            toasts.success(editing == nil ? "Pesquisa cadastrada. Você começará a receber publicações em até 48h." : "Pesquisa atualizada.")
            onSaved()
            dismiss()
        } else if let e = runner.error {
            toasts.error(e)
        }
    }
}
