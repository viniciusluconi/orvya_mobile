import OrvyaKit
import SwiftUI

/// Configurar publicações (web: PublicationSettingsPage): nomes pesquisados nos diários oficiais, uso do limite do plano,
/// provedor de captura e falhas, com cadastrar, editar, ativar/desativar e excluir.
struct PubSettingsScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var data: PublicationSearchList?
    @State private var error: Error?
    @State private var members: [MemberLookup] = []
    @State private var form: PubSearchFormItem?
    @State private var toDelete: PublicationSearch?
    @State private var busy = false

    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var service: PublicationsService { PublicationsService(client: session.client) }

    var body: some View {
        Group {
            if let data {
                content(data)
            } else if let error {
                OErrorState(error: error) { await load() }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle("Configurar publicações")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let data, !readOnly {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { form = PubSearchFormItem(search: nil) } label: { IconView(.plus, size: 20) }
                        .disabled(data.isFull)
                        .accessibilityLabel("Cadastrar nome")
                        .accessibilityIdentifier("publications.searches.new")
                }
            }
        }
        .sheet(item: $form) { item in
            PubSearchFormSheet(initial: item.search) {
                Task {
                    await load()
                    await session.refresh()
                }
            }
        }
        .confirmationDialog("Excluir pesquisa?", isPresented: isPresent($toDelete), titleVisibility: .visible, presenting: toDelete) { s in
            Button("Excluir", role: .destructive) { Task { await delete(s) } }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Você deixará de receber publicações para este nome.")
        }
        .task { await load() }
    }

    private func content(_ data: PublicationSearchList) -> some View {
        List {
            Section {
                usage(data)
                    .listRowInsets(EdgeInsets(top: OSpace.sm, leading: OSpace.page, bottom: OSpace.sm, trailing: OSpace.page))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if data.items.isEmpty {
                Section {
                    emptyState(data)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(data.items) { s in
                        Button {
                            if !readOnly { form = PubSearchFormItem(search: s) }
                        } label: {
                            PubSearchRow(search: s, members: members, tz: tz)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.oSurface)
                        .swipeActions(edge: .trailing) {
                            if !readOnly {
                                Button { toDelete = s } label: { pubLabel("Excluir", .trashAlt) }
                                    .tint(Color.oDanger)
                            }
                        }
                        .contextMenu {
                            if !readOnly {
                                Button { form = PubSearchFormItem(search: s) } label: { pubLabel("Editar", .edit) }
                                Button { Task { await toggleActive(s) } } label: {
                                    pubLabel(s.isActive ? "Desativar" : "Ativar", s.isActive ? .pause : .play)
                                }
                                Button(role: .destructive) { toDelete = s } label: { pubLabel("Excluir", .trashAlt) }
                            }
                        }
                    }
                } header: {
                    Text("Nomes pesquisados").oOverlineText()
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .listRowSeparatorTint(Color.oBorderSubtle)
        .refreshable { await load() }
        .overlay {
            if busy {
                ProgressView()
                    .padding(OSpace.xl)
                    .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            }
        }
        .accessibilityIdentifier("publications.searches")
    }

    private func usage(_ data: PublicationSearchList) -> some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            HStack {
                Text("Nomes do plano em uso").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                Spacer()
                Text("\(data.used) de \(data.limitCount == Int.max ? "ilimitados" : String(data.limitCount))")
                    .font(.oSubheadlineMedium).monospacedDigit().foregroundStyle(Color.oText)
            }
            if data.limitCount > 0, data.limitCount != Int.max {
                OProgressBar(value: Double(data.used) / Double(data.limitCount), tone: data.isFull ? .warning : .primary)
            }
            if data.limitCount == 0 {
                OBanner("Seu plano não inclui nomes para pesquisa de publicações.", tone: .warning)
            }
            if !data.provider.automatic {
                OBanner("A captura automática ainda não está disponível. Use Importar em Publicações (CSV ou JSON).", tone: .primary)
            }
            if data.captureFailures > 0 {
                let head = data.captureFailures == 1 ? "A última captura falhou para 1 nome. " : "A última captura falhou para \(data.captureFailures) nomes. "
                OBanner(head + "O diário oficial não respondeu; a próxima captura relê o período, sem perder publicações.", tone: .warning)
            }
        }
        .oCard()
    }

    private func emptyState(_ data: PublicationSearchList) -> some View {
        VStack(spacing: OSpace.md) {
            IconView(.newspaper, size: 32)
                .foregroundStyle(Color.oPrimary)
                .frame(width: 60, height: 60)
                .background(Circle().fill(Color.oPrimarySoft))
            Text("Nenhum nome cadastrado").font(.oHeadline)
            Text("Cadastre o nome e a OAB a acompanhar nos diários oficiais.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                .multilineTextAlignment(.center)
            if !readOnly {
                OButton("Cadastrar nome", icon: .plus) { form = PubSearchFormItem(search: nil) }
                    .disabled(data.isFull)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(OSpace.xl)
    }

    private func load() async {
        do {
            let list = try await service.searches()
            let people = try? await LookupService(client: session.client).members()
            data = list
            members = people ?? members
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if data == nil { self.error = error } else { toasts.error(error) }
        }
    }

    private func delete(_ s: PublicationSearch) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await service.deleteSearch(id: s.id)
            toasts.success("Pesquisa excluída.")
        } catch {
            toasts.error(error)
        }
        toDelete = nil
        await load()
        await session.refresh()
    }

    private func toggleActive(_ s: PublicationSearch) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        var input = PublicationSearchInput(s)
        input.isActive.toggle()
        do {
            _ = try await service.updateSearch(id: s.id, input)
            toasts.success(input.isActive ? "Pesquisa ativada." : "Pesquisa desativada.")
        } catch {
            toasts.error(error)
        }
        await load()
        await session.refresh()
    }
}

struct PubSearchFormItem: Identifiable {
    let id = UUID()
    let search: PublicationSearch?
}

/// Linha de um nome pesquisado.
private struct PubSearchRow: View {
    let search: PublicationSearch
    let members: [MemberLookup]
    let tz: TimeZone

    var body: some View {
        let s = search
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(s.name).font(.oHeadline).foregroundStyle(Color.oText)
                Spacer(minLength: OSpace.sm)
                situation
            }
            Text((s.isPerson ? "Pessoa física" : "Pessoa jurídica") + (s.homonymRisk ? " · possui homônimos" : ""))
                .font(.oFootnote).foregroundStyle(Color.oTextMuted)
            if let oab = s.oabNumber {
                Text("OAB \(oab)/\(s.oabUf ?? "")").font(.oFootnote).foregroundStyle(Color.oText)
            }
            Text((s.scopeValue?.label ?? s.scope) + (s.states.isEmpty ? "" : ": \(s.states.joined(separator: ", "))"))
                .font(.oFootnote).foregroundStyle(Color.oText)
            if !recipients.isEmpty {
                Text("Quem recebe: \(recipients)").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            if let last = s.lastSyncAt {
                Text("Última captura: \(BR.dateTime(last, timeZone: tz))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        }
        .padding(.vertical, OSpace.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var recipients: String {
        search.recipientIds.map { id in members.first { $0.userId == id }?.name ?? "Usuário removido" }.joined(separator: ", ")
    }

    @ViewBuilder private var situation: some View {
        switch search.situation() {
        case .inactive: OBadge("Inativa", tone: .neutral)
        case let .scheduled(from): OBadge("Ativa a partir de \(BR.date(from, timeZone: tz))", tone: .warning)
        case .failed: OBadge("Falha na captura", tone: .danger)
        case .active: OBadge("Ativa", tone: .success)
        }
    }
}

// MARK: - Formulário da pesquisa

/// Cadastrar/editar o nome pesquisado nos diários oficiais (SearchFormModal do web).
struct PubSearchFormSheet: View {
    let initial: PublicationSearch?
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
    @State private var recipients: [String] = []
    @State private var isActive = true
    @State private var runner = ActionRunner()
    @State private var localErrors: [String: String] = [:]
    @State private var members: [MemberLookup] = []

    init(initial: PublicationSearch?, onSaved: @escaping () -> Void) {
        self.initial = initial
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
            _recipients = State(initialValue: s.recipientIds)
            _isActive = State(initialValue: s.isActive)
        }
    }

    private func error(_ field: String) -> String? { localErrors[field] ?? runner.message(for: field) }

    var body: some View {
        OFormSheet(initial == nil ? "Cadastrar nome" : "Editar pesquisa", confirmTitle: initial == nil ? "Cadastrar" : "Salvar",
                   isSaving: runner.isRunning, error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            OFormSection("Nome para pesquisar") {
                OSelectField("Tipo de pessoa", selection: $personKind, options: [("PF", "Pessoa física"), ("PJ", "Pessoa jurídica")])
                OTextField("Nome completo", text: $name, required: true, error: error("name"),
                           contentType: personKind == "PF" ? UITextContentType.name : UITextContentType.organizationName, autocapitalization: .words,
                           identifier: "publications.search.name")
                OSelectField("O nome tem homônimos?", selection: $homonym, options: [(-1, "Selecione"), (1, "Sim"), (0, "Não")],
                             required: true, error: error("homonymRisk"))
            }
            OFormSection("Dados que separam o nome dos homônimos") {
                OTextField(personKind == "PF" ? "OAB (número)" : "OAB (número, opcional)", text: $oabNumber, required: personKind == "PF",
                           error: error("oabNumber"), keyboard: .numberPad, identifier: "publications.search.oab")
                OSelectField("UF da OAB", selection: $oabUf, options: ufOptions, required: personKind == "PF", error: error("oabUf"))
                if personKind == "PF" {
                    OTextField("CPF (opcional)", text: $cpf, error: error("cpf"), keyboard: .numberPad)
                }
            }
            OFormSection("Abrangência da busca") {
                OSelectField("Abrangência", selection: $scope, options: PublicationSearchScope.allCases.map { ($0, $0.label) })
                Text("Inclui sempre os tribunais superiores.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                if scope != .all { statesPicker }
            }
            OFormSection("Quem recebe") {
                OMembersMultiField(nil, selection: $recipients)
                if let e = error("recipientIds") { Text(e).font(.oFootnote).foregroundStyle(Color.oDanger) }
            }
            if initial != nil {
                OToggleRow("Pesquisa ativa", subtitle: "Desativada, o nome deixa de ser pesquisado e não conta no limite do plano.", isOn: $isActive)
            }
        }
        .onChange(of: scope) { _, newValue in
            if newValue == .oneState, states.count > 1 { states = Array(states.prefix(1)) }
            if newValue == .all { states = [] }
        }
        .task { members = (try? await LookupService(client: session.client).members()) ?? [] }
    }

    private var ufOptions: [(String, String)] {
        [("", "Selecione")] + PublicationUF.all.map { ($0, $0) }
    }

    private var statesPicker: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text(scope == .oneState ? "Estado" : "Estados").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: OSpace.sm)], spacing: OSpace.sm) {
                ForEach(PublicationUF.all, id: \.self) { uf in
                    OChip(title: uf, isSelected: states.contains(uf)) { toggleState(uf) }
                }
            }
            if let e = error("states") { Text(e).font(.oFootnote).foregroundStyle(Color.oDanger) }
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

    /// As regras do formulário do web (`publicationSearchSchema`); o servidor confere de novo.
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
        let active = Set(members.filter { $0.status == nil || $0.status == "ACTIVE" }.map(\.userId))
        let recipientIds = active.isEmpty ? recipients : recipients.filter { active.contains($0) }
        let digitsCpf = cpf.filter(\.isNumber)
        let input = PublicationSearchInput(personKind: personKind, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                           homonymRisk: homonym == 1, oabNumber: oabNumber.filter(\.isNumber).nilIfBlank,
                                           oabUf: oabUf.nilIfBlank, cpf: personKind == "PF" ? digitsCpf.nilIfBlank : nil,
                                           scope: scope, states: scope == .all ? [] : states, recipientIds: recipientIds,
                                           isActive: isActive)
        let svc = PublicationsService(client: session.client)
        let editing = initial
        let ok = await runner.run { _ in
            if let editing { _ = try await svc.updateSearch(id: editing.id, input) } else { _ = try await svc.createSearch(input) }
        }
        if ok {
            toasts.success(editing == nil ? "Pesquisa cadastrada. Você começará a receber publicações em até 48h." : "Pesquisa atualizada.")
            ChangeFeed.shared.bump(.publications)
            onSaved()
            dismiss()
        }
    }
}
