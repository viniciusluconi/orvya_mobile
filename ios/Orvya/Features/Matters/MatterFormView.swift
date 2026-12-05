import OrvyaKit
import SwiftUI

/// Contexto do cadastro: tipo, cliente do contato, atendimento a transformar ou número CNJ já conhecido.
struct MatterFormPrefill: Equatable {
    var type = "LAWSUIT"
    var clientId: String?
    var fromConsultationId: String?
    var cnj: String?
}

/// Cadastro completo (`/app/matters/new`) e edição por grupo (gaveta do detalhe), com o PUT sempre completo e `If-Match`.
struct MatterFormView: View {
    enum Mode {
        case create(MatterFormPrefill)
        case edit(MatterDetail, MatterEditGroup)
    }

    let mode: Mode
    let onSaved: (MatterDetail) -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss

    @State var input: MatterInput
    @State var current: MatterDetail? = nil
    @State var court: SuggestOption? = nil
    @State var team: SuggestOption? = nil
    @State var responsible: SuggestOption? = nil
    @State var actionType: SuggestOption? = nil
    @State var cnjText: String
    @State var claimText: String
    @State var convictionText: String
    @State var urlText: String
    @State var divisionText: String
    @State var localErrors: [String: String] = [:]
    @State var runner = ActionRunner()
    @State var lookingUp = false
    @State var askCase = false
    @State var prefilled = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let input: MatterInput
        let options: [String?]
        let texts: [String]
    }

    private var snapshot: Snapshot {
        Snapshot(input: input, options: [court?.id, team?.id, responsible?.id, actionType?.id],
                 texts: [cnjText, claimText, convictionText, urlText, divisionText])
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    init(mode: Mode, onSaved: @escaping (MatterDetail) -> Void) {
        self.mode = mode
        self.onSaved = onSaved
        switch mode {
        case let .create(prefill):
            var base = MatterInput(type: prefill.type, parties: MatterPoles.withEmptyPoles([]))
            base.fromConsultationId = prefill.fromConsultationId
            _input = State(initialValue: base)
            _current = State(initialValue: nil)
            _cnjText = State(initialValue: prefill.cnj.map { MatterCNJ.isValid($0) ? MatterCNJ.mask($0) : "" } ?? "")
            _claimText = State(initialValue: "")
            _convictionText = State(initialValue: "")
            _urlText = State(initialValue: "")
            _divisionText = State(initialValue: "")
        case let .edit(m, _):
            var base = MatterInput(m)
            base.parties = MatterPoles.withEmptyPoles(base.parties)
            _input = State(initialValue: base)
            _current = State(initialValue: m)
            _court = State(initialValue: m.court.map { SuggestOption(id: $0.id, label: $0.code, sublabel: $0.name) })
            _team = State(initialValue: m.team.map { SuggestOption(id: $0.id, label: $0.name) })
            if let t = m.responsibleTeam {
                _responsible = State(initialValue: SuggestOption(id: t.id, label: t.name, sublabel: "Equipe", kind: "TEAM"))
            } else if let r = m.responsibleId {
                _responsible = State(initialValue: SuggestOption(id: r, label: m.responsibleName ?? "Responsável", kind: "USER"))
            }
            _actionType = State(initialValue: m.actionType.map { SuggestOption(id: $0, label: $0) })
            _cnjText = State(initialValue: m.cnjNumber.map { MatterCNJ.mask($0) } ?? "")
            _claimText = State(initialValue: MatterMoneyField.text(m.claimValue))
            _convictionText = State(initialValue: MatterMoneyField.text(m.convictionValue))
            _urlText = State(initialValue: m.tribunalUrl ?? "")
            _divisionText = State(initialValue: m.courtText)
        }
    }

    private var group: MatterEditGroup? {
        if case let .edit(_, g) = mode { return g }
        return nil
    }

    private var isEditing: Bool { group != nil }
    private var isCase: Bool { input.type == "CASE" }

    private func shows(_ g: MatterEditGroup) -> Bool { group == nil || group == g }

    private var title: String {
        if let group { return "Editar \(group.title(isCase: isCase).lowercased())" }
        return "Adicionar processo"
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    if !localErrors.isEmpty || !(runner.error?.fieldMessages.isEmpty ?? true) {
                        Section { Text(APIError.validationMessage).font(.orvya(.footnote)).foregroundStyle(Color.statusDanger) }
                    }
                    if shows(.process) { processSection }
                    if group == .values && !isCase { valuesSection }
                    if shows(.parties) { partiesSections }
                    if shows(.notes) { notesSection }
                    if shows(.access) { accessSection }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .environment(\.locale, BR.locale)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            // Fixo embaixo, sempre à mão (sobe com o teclado); bloqueado enquanto a busca no tribunal preenche os campos.
            .orvyaBottomAction(isEditing ? "Salvar" : "Adicionar processo", isEnabled: !lookingUp, isLoading: runner.isRunning,
                               identifier: "matters.salvar") {
                Task { await save() }
            }
            .confirmationDialog("Alterar para extrajudicial?", isPresented: $askCase, titleVisibility: .visible) {
                Button("Alterar tipo") { input.type = "CASE" }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Ao salvar, o número CNJ, o link no tribunal, a distribuição e os valores judiciais serão removidos. As partes, atividades e documentos serão mantidos.")
            }
            .task {
                await prefill()
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    // MARK: - Seções

    private var processSection: some View {
        // Sem cabeçalho vazio na edição por grupo (Section("") reserva o espaço do título).
        Section {
            Picker("Tipo de processo", selection: Binding(get: { input.type }, set: { value in
                if isEditing, value == "CASE", input.type != "CASE" { askCase = true } else { input.type = value }
            })) {
                ForEach(MatterLabels.types, id: \.value) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("matters.form.tipo")
            if !isCase {
                TextField("Número do processo (CNJ)", text: Binding(get: { cnjText }, set: { cnjText = MatterCNJ.mask($0) }))
                    .keyboardType(.numberPad)
                    .monospacedDigit()
                    .accessibilityIdentifier("matters.form.cnj")
                FieldErrorText(message: err("cnjNumber"))
                if !isEditing, session.me?.feature("lawsuitSearch") == true, !session.matterReadOnly {
                    Button {
                        Task { await lookup() }
                    } label: {
                        if lookingUp {
                            HStack { ProgressView(); Text("Buscando…") }
                        } else {
                            Label("Buscar dados no tribunal", systemImage: "magnifyingglass")
                        }
                    }
                    .disabled(lookingUp || cnjText.isEmpty)
                    .accessibilityIdentifier("matters.form.buscar")
                }
                Picker("Instância", selection: Binding(get: { input.instance ?? "FIRST" }, set: { input.instance = $0 })) {
                    ForEach(MatterLabels.instances, id: \.value) { Text($0.label).tag($0.value) }
                }
                MatterOptionalDateField(title: "Distribuído em", date: $input.distributedAt)
                MatterSuggestField(title: "Tribunal", type: .court, selection: $court, placeholder: "Selecione o tribunal")
                FieldErrorText(message: err("courtId"))
                TextField("Juízo (ex.: 5ª Vara Cível de Cascavel/PR)", text: $divisionText, axis: .vertical)
                    .accessibilityIdentifier("matters.form.juizo")
                MatterSuggestField(title: "Classe", type: .actionType, selection: $actionType, creatable: true, placeholder: "Classe processual")
                TextField("Link no tribunal (https://)", text: $urlText)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldErrorText(message: err("tribunalUrl"))
                if group == nil {
                    MatterMoneyField(title: "Valor da causa", text: $claimText, identifier: "matters.form.valorCausa")
                    FieldErrorText(message: err("claimValue"))
                    MatterMoneyField(title: "Valor da condenação", text: $convictionText)
                    FieldErrorText(message: err("convictionValue"))
                }
            }
        } header: {
            if !isEditing { Text("Dados do processo") }
        }
    }

    private var valuesSection: some View {
        Section {
            MatterMoneyField(title: "Valor da causa", text: $claimText, identifier: "matters.form.valorCausa")
            FieldErrorText(message: err("claimValue"))
            MatterMoneyField(title: "Valor da condenação", text: $convictionText)
            FieldErrorText(message: err("convictionValue"))
        }
    }

    @ViewBuilder
    private var partiesSections: some View {
        if let message = err("parties") {
            Section { FieldErrorText(message: message) }
        }
        ForEach(["ACTIVE", "PASSIVE", "THIRD"], id: \.self) { pole in
            let rows = input.parties.filter { $0.pole == pole }
            if pole != "THIRD" || !rows.isEmpty {
                Section {
                    ForEach(rows) { party in
                        MatterPartyEditor(
                            contact: contactBinding(party.id),
                            role: roleBinding(party.id),
                            isClient: Binding(get: { self.party(party.id)?.isClient ?? false }, set: { on in
                                update(party.id) { p in
                                    p.isClient = on
                                    if !on { p.isMainClient = false }
                                }
                            }),
                            pole: pole,
                            contactError: err("parties[\(serverIndex(party.id) ?? -1)].contactId"),
                            roleError: err("parties[\(serverIndex(party.id) ?? -1)].roleId"),
                            canRemove: pole == "THIRD" || rows.count > 1,
                            onMove: { update(party.id) { p in p.pole = pole == "ACTIVE" ? "PASSIVE" : "ACTIVE" } },
                            onRemove: { input.parties.removeAll { $0.id == party.id } }
                        )
                    }
                    if pole != "THIRD" {
                        // Campo cinza de adicionar, sem o texto azul de link.
                        Button {
                            addParty(pole)
                        } label: {
                            Label(pole == "ACTIVE" ? "Adicionar ao polo ativo" : "Adicionar ao polo passivo", systemImage: "plus")
                        }
                        .orvyaAddField()
                        .accessibilityIdentifier("matters.form.parte.\(pole.lowercased())")
                    }
                } header: {
                    Text(MatterLabels.poles.first { $0.value == pole }?.label ?? pole)
                } footer: {
                    if pole == "PASSIVE", group == nil || group == .parties {
                        Text("O título do processo é formado pelas partes: \(previewTitle).")
                    }
                }
            }
        }
    }

    private var notesSection: some View {
        Section {
            TextField(isCase ? "Descreva o processo extrajudicial" : "Assunto do processo", text: optionalText(\.subject), axis: .vertical)
                .lineLimit(2...6)
                .accessibilityIdentifier("matters.form.assunto")
            TextField("Observações", text: optionalText(\.notes), axis: .vertical)
                .lineLimit(2...8)
                .accessibilityIdentifier("matters.form.observacoes")
        } header: {
            if group == nil { Text(isCase ? "Descrição e observações" : "Assunto e observações") }
        }
    }

    private var accessSection: some View {
        Section {
            MatterSuggestField(title: "Responsável", type: .responsible, selection: $responsible, placeholder: "Usuário ou equipe", identifier: "matters.form.responsavel")
            FieldErrorText(message: err("responsibleId"))
            Picker("Acesso", selection: $input.visibility) {
                ForEach(MatterLabels.visibilities, id: \.value) { Text($0.label).tag($0.value) }
            }
            if input.visibility == "TEAM" {
                MatterSuggestField(title: "Equipe", type: .team, selection: $team, placeholder: "Selecione a equipe")
                FieldErrorText(message: err("teamId"))
            }
            Toggle("Processo em segredo de justiça", isOn: $input.judicialSecrecy)
        } header: {
            if group == nil { Text("Responsável e acesso") }
        }
    }

    // MARK: - Partes

    private func party(_ id: UUID) -> MatterPartyInput? { input.parties.first { $0.id == id } }

    private func update(_ id: UUID, _ change: (inout MatterPartyInput) -> Void) {
        guard let i = input.parties.firstIndex(where: { $0.id == id }) else { return }
        change(&input.parties[i])
    }

    /// Índice da linha no corpo enviado (linhas vazias ficam fora), para casar os erros do servidor.
    private func serverIndex(_ id: UUID) -> Int? {
        input.parties.filter { !$0.isBlank }.firstIndex { $0.id == id }
    }

    private var previewTitle: String { input.generatedTitle }

    private func addParty(_ pole: String) {
        // Nova linha com a qualificação já usada no polo (vários autores, vários réus).
        let model = input.parties.first { $0.pole == pole && $0.hasRole }
        input.parties.append(MatterPartyInput(roleId: model?.roleId, roleName: model?.roleName, roleLabel: model?.roleLabel, roleOppositeId: model?.roleOppositeId, pole: pole))
    }

    private func contactBinding(_ id: UUID) -> Binding<SuggestOption?> {
        Binding(get: {
            guard let p = party(id) else { return nil }
            if let cid = p.contactId { return SuggestOption(id: cid, label: p.displayName) }
            if let name = p.contactName?.nilIfBlank { return SuggestOption(id: "new:\(name)", label: name) }
            return nil
        }, set: { option in
            update(id) { p in
                if let option {
                    if option.id.hasPrefix("new:") {
                        p.contactId = nil
                        p.contactName = option.label
                        p.contactLabel = option.label
                    } else {
                        p.contactId = option.id
                        p.contactName = nil
                        p.contactLabel = option.label
                    }
                } else {
                    p.contactId = nil
                    p.contactName = nil
                    p.contactLabel = nil
                }
            }
        })
    }

    private func roleBinding(_ id: UUID) -> Binding<SuggestOption?> {
        Binding(get: {
            guard let p = party(id) else { return nil }
            if let rid = p.roleId { return SuggestOption(id: rid, label: p.displayRole) }
            if let name = p.roleName?.nilIfBlank { return SuggestOption(id: "new:\(name)", label: name) }
            return nil
        }, set: { option in
            update(id) { p in
                if let option {
                    if option.id.hasPrefix("new:") {
                        p.roleId = nil
                        p.roleName = option.label
                        p.roleLabel = option.label
                        p.roleOppositeId = nil
                    } else {
                        p.roleId = option.id
                        p.roleName = nil
                        p.roleLabel = option.label
                        p.roleOppositeId = option.oppositeId
                    }
                } else {
                    p.roleId = nil
                    p.roleName = nil
                    p.roleLabel = nil
                    p.roleOppositeId = nil
                }
            }
            if let option, !option.id.hasPrefix("new:") {
                Task { await fillOpposite(from: id, role: option) }
            }
        })
    }

    /// As linhas do polo oposto ainda sem qualificação recebem a oposta (Autor → Réu).
    private func fillOpposite(from id: UUID, role: SuggestOption) async {
        guard let pole = party(id)?.pole, pole != "THIRD" else { return }
        let target = MatterPoles.oppositeRole(of: role.label)
        guard target != nil || role.oppositeId != nil else { return }
        let pool = (try? await LookupService(client: session.client).suggest(.stakeholderRole, query: target ?? "", limit: 50)) ?? []
        let opposite = role.oppositeId.flatMap { oid in pool.first { $0.id == oid } } ?? target.flatMap { t in pool.first { $0.label == t } }
        guard let opposite else { return }
        for p in input.parties where p.pole != pole && p.pole != "THIRD" && !p.hasRole {
            update(p.id) { row in
                row.roleId = opposite.id
                row.roleLabel = opposite.label
                row.roleOppositeId = opposite.oppositeId
            }
        }
    }

    private func optionalText(_ key: WritableKeyPath<MatterInput, String?>) -> Binding<String> {
        Binding(get: { input[keyPath: key] ?? "" }, set: { input[keyPath: key] = $0 })
    }

    private func err(_ path: String) -> String? { localErrors[path] ?? runner.message(for: path) }

    // MARK: - Pré-preenchimento e busca no tribunal

    private func prefill() async {
        guard !prefilled else { return }
        prefilled = true
        guard case let .create(p) = mode, let me = session.me else { return }
        if responsible == nil { responsible = SuggestOption(id: me.user.id, label: me.user.name, kind: "USER") }
        let linked = MattersLinkedService(client: session.client)
        if let consultation = p.fromConsultationId {
            do {
                let pre = try await linked.convertConsultation(consultation, type: input.type)
                if let r = pre.responsibleId {
                    responsible = SuggestOption(id: r, label: r == me.user.id ? me.user.name : "Responsável", kind: "USER")
                }
                input.notes = pre.notes
                input.fromConsultationId = consultation
                input.parties = MatterPoles.withEmptyPoles(pre.clients.enumerated().map { i, c in
                    MatterPartyInput(contactId: c.id, contactLabel: c.name, pole: "ACTIVE", isClient: true, isMainClient: i == 0)
                })
            } catch {
                toasts.error(error)
            }
        } else if let clientId = p.clientId, let contact = try? await linked.contact(clientId) {
            input.parties = MatterPoles.withEmptyPoles([MatterPartyInput(contactId: contact.id, contactLabel: contact.name, pole: "ACTIVE", isClient: true, isMainClient: true)])
        }
    }

    private func lookup() async {
        let digits = MatterCNJ.digits(cnjText)
        guard MatterCNJ.isValid(digits) else {
            localErrors["cnjNumber"] = "Informe um número CNJ válido para buscar os dados."
            return
        }
        localErrors["cnjNumber"] = nil
        lookingUp = true
        defer { lookingUp = false }
        do {
            let r = try await MattersService(client: session.client).lookup(cnjNumber: digits, courtId: court?.id)
            if let v = r.instance { input.instance = v }
            if let v = r.courtDivision, divisionText.isEmpty { divisionText = v }
            if let v = r.actionType, actionType == nil { actionType = SuggestOption(id: v, label: v) }
            if let v = r.subject, input.subject?.nilIfBlank == nil { input.subject = v }
            if let v = r.claimValue, claimText.isEmpty { claimText = MatterMoneyField.text(v) }
            if let v = r.distributedAt, input.distributedAt == nil { input.distributedAt = v }
            if let c = r.court, court == nil { court = SuggestOption(id: c.id, label: c.code, sublabel: c.name) }
            if !r.parties.isEmpty { input.parties = r.mergedParties(into: input.parties) }
            toasts.success("Os dados encontrados foram preenchidos. Revise os campos antes de salvar.")
        } catch let e as APIError {
            if let message = e.fieldMessages["cnjNumber"] ?? e.fieldMessages["courtId"] {
                localErrors["cnjNumber"] = message
            } else {
                toasts.error(e.userMessage)
            }
        } catch {
            toasts.error(error)
        }
    }

    // MARK: - Salvar

    /// Campos do formulário no corpo do processo.
    private func edited() -> MatterInput {
        var e = input
        e.cnjNumber = MatterCNJ.digits(cnjText).nilIfBlank
        e.courtId = court?.id
        e.courtDivision = divisionText.nilIfBlank
        e.actionType = actionType?.label
        e.tribunalUrl = urlText.nilIfBlank
        e.claimValue = MatterMoneyField.api(claimText)
        e.convictionValue = MatterMoneyField.api(convictionText)
        if responsible?.kind == "TEAM" {
            e.responsibleId = nil
            e.responsibleTeamId = responsible?.id
        } else {
            e.responsibleId = responsible?.id
            e.responsibleTeamId = nil
        }
        e.teamId = team?.id
        return e
    }

    private func validate(_ b: MatterInput) -> [String: String] {
        var errs: [String: String] = [:]
        if shows(.parties) {
            let rows = b.parties.filter { !$0.isBlank }
            var clients = 0
            for (i, p) in rows.enumerated() {
                if p.isClient {
                    clients += 1
                    if !p.hasContact { errs["parties[\(i)].contactId"] = "Informe o cliente" }
                    if !p.hasRole { errs["parties[\(i)].roleId"] = "Informe a qualificação" }
                } else if !p.hasContact, p.hasRole {
                    errs["parties[\(i)].contactId"] = "Informe o nome do envolvido"
                }
            }
            if clients == 0 { errs["parties"] = "Informe ao menos um cliente" }
        }
        if shows(.access) {
            if b.responsibleId == nil, b.responsibleTeamId == nil { errs["responsibleId"] = "Selecione o responsável" }
            if b.visibility == "TEAM", b.teamId == nil { errs["teamId"] = "Selecione a equipe" }
        }
        if shows(.process), b.type == "LAWSUIT" {
            if let cnj = b.cnjNumber, !MatterCNJ.isValid(cnj) { errs["cnjNumber"] = "Número CNJ inválido" }
            if let url = b.tribunalUrl, !(url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://")) || url.contains(" ") {
                errs["tribunalUrl"] = "Link inválido"
            }
        }
        return errs
    }

    private func save() async {
        let e = edited()
        localErrors = validate(e)
        guard localErrors.isEmpty else { return }
        let svc = MattersService(client: session.client)
        var saved: MatterDetail?
        var conflict = false
        let ok = await runner.run { _ in
            switch mode {
            case .create:
                saved = try await svc.create(e)
            case let .edit(_, group):
                guard let base = current else { return }
                do {
                    saved = try await svc.update(base.id, group.merge(current: base, edited: e), version: base.version)
                } catch let error as APIError where error.code == "VERSION_CONFLICT" {
                    conflict = true
                    throw error
                }
            }
        }
        if conflict, let base = current {
            // Relê o processo: a próxima gravação mescla sobre a versão atual, sem perder o que foi digitado.
            if let fresh = try? await svc.get(base.id) { current = fresh }
            runner.error = nil
            toasts.error(matterVersionConflictMessage)
            return
        }
        guard ok, let saved else { return }
        toasts.success(isEditing ? "As alterações foram salvas." : "O processo foi adicionado.")
        onSaved(saved)
        dismiss()
    }
}

/// Linha de parte: contato (ou nome novo), qualificação (ou nova), cliente, mover de polo e remover.
private struct MatterPartyEditor: View {
    @Binding var contact: SuggestOption?
    @Binding var role: SuggestOption?
    @Binding var isClient: Bool
    let pole: String
    let contactError: String?
    let roleError: String?
    let canRemove: Bool
    let onMove: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MatterSuggestField(title: "Parte", type: .contact, selection: $contact, creatable: true, placeholder: "Nome da parte", identifier: "matters.form.parte.nome")
            FieldErrorText(message: contactError)
            MatterSuggestField(title: "Qualificação", type: .stakeholderRole, selection: $role, creatable: true, placeholder: "Qualificação", identifier: "matters.form.parte.qualificacao")
            FieldErrorText(message: roleError)
            HStack {
                Toggle("Cliente", isOn: $isClient)
                    .accessibilityIdentifier("matters.form.parte.cliente")
                Menu {
                    if pole != "THIRD" {
                        Button(action: onMove) {
                            Label(pole == "ACTIVE" ? "Mover para o polo passivo" : "Mover para o polo ativo", systemImage: "arrow.left.arrow.right")
                        }
                    } else {
                        Button(action: onMove) { Label("Mover para o polo ativo", systemImage: "arrow.left.arrow.right") }
                    }
                    if canRemove {
                        Button(role: .destructive, action: onRemove) { DestructiveLabel("Remover parte", systemImage: OrvyaIcon.delete) }
                    }
                } label: {
                    Image(systemName: OrvyaIcon.more).orvyaActionIcon()
                        .foregroundStyle(Color.brandPrimary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Mais ações da parte")
            }
        }
        // Vários botões na mesma linha do formulário: com o estilo padrão, um toque na linha acionaria todos (abrindo a
        // busca de parte e a de qualificação juntas). Com .plain, cada campo responde só ao próprio toque.
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }
}
