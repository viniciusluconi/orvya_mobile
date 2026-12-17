import OrvyaKit
import SwiftUI

/// Cadastro e edição do processo manual (`/app/matters/new` e a edição do web): tipo, número CNJ (com a busca dos dados
/// no tribunal), instância, tribunal, juízo, classe, distribuição, valores, partes com qualificação e polo, assunto e
/// observações, responsável, acesso e segredo de justiça. A edição relê o processo e grava com `If-Match`.
struct MatterFormScreen: View {
    let matterId: String?
    let clientId: String?
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var current: MatterDetail? = nil
    @State private var loadError: Error? = nil

    init(matterId: String?, clientId: String? = nil) {
        self.matterId = matterId
        self.clientId = clientId
    }

    var body: some View {
        if matterId == nil {
            MatterFormContent(current: nil, clientId: clientId)
        } else if let current {
            MatterFormContent(current: current, clientId: nil)
        } else {
            NavigationStack {
                Group {
                    if let loadError {
                        OErrorState(error: loadError) { await load() }
                    } else {
                        OLoadingView(message: "Carregando processo…")
                    }
                }
                .oScreenBackground()
                .navigationTitle("Editar processo")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard let matterId else { return }
        do {
            current = try await MattersService(client: session.client).get(matterId)
            loadError = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            loadError = error
        }
    }
}

private struct MatterFormContent: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var current: MatterDetail? = nil
    private let clientId: String?
    @State private var input: MatterInput
    @State private var cnjText: String
    @State private var claim: String
    @State private var conviction: String
    @State private var url: String
    @State private var division: String
    @State private var court: PickedEntity? = nil
    @State private var actionType: MattersPickOption? = nil
    @State private var responsible: MattersPickOption? = nil
    @State private var team: PickedEntity? = nil
    @State private var localErrors: [String: String] = [:]
    @State private var runner = ActionRunner()
    @State private var lookingUp = false
    @State private var askCase = false
    @State private var prefilled = false

    init(current: MatterDetail?, clientId: String?) {
        _current = State(initialValue: current)
        self.clientId = clientId
        if let m = current {
            var base = MatterInput(m)
            base.parties = MatterPoles.withEmptyPoles(base.parties)
            _input = State(initialValue: base)
            _cnjText = State(initialValue: m.cnjNumber.map { MatterCNJ.mask($0) } ?? "")
            _claim = State(initialValue: m.claimValue ?? "")
            _conviction = State(initialValue: m.convictionValue ?? "")
            _url = State(initialValue: m.tribunalUrl ?? "")
            _division = State(initialValue: m.courtText)
            _court = State(initialValue: m.court.map { PickedEntity(id: $0.id, label: $0.code, sublabel: $0.name) })
            _actionType = State(initialValue: m.actionType.map { MattersPickOption(id: nil, label: $0) })
            _team = State(initialValue: m.team.map { PickedEntity(id: $0.id, label: $0.name) })
            if let t = m.responsibleTeam {
                _responsible = State(initialValue: MattersPickOption(id: t.id, label: t.name, sublabel: "Equipe", kind: "TEAM"))
            } else if let r = m.responsibleId {
                _responsible = State(initialValue: MattersPickOption(id: r, label: m.responsibleName ?? "Responsável", kind: "USER"))
            } else {
                _responsible = State(initialValue: nil)
            }
        } else {
            _input = State(initialValue: MatterInput(type: "LAWSUIT", parties: MatterPoles.withEmptyPoles([])))
            _cnjText = State(initialValue: "")
            _claim = State(initialValue: "")
            _conviction = State(initialValue: "")
            _url = State(initialValue: "")
            _division = State(initialValue: "")
            _court = State(initialValue: nil)
            _actionType = State(initialValue: nil)
            _team = State(initialValue: nil)
            _responsible = State(initialValue: nil)
        }
    }

    private var isEditing: Bool { current != nil }
    private var isCase: Bool { input.type == "CASE" }

    var body: some View {
        OFormSheet(isEditing ? "Editar processo" : "Adicionar processo", confirmTitle: isEditing ? "Salvar" : "Adicionar",
                   isSaving: runner.isRunning, canConfirm: !lookingUp, error: generalError) {
            Task { await save() }
        } content: {
            processSection
            partiesSection
            notesSection
            accessSection
        }
        .task { await prefill() }
        .confirmationDialog("Alterar para extrajudicial?", isPresented: $askCase, titleVisibility: .visible) {
            Button("Alterar tipo") { input.type = "CASE" }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Ao salvar, o número CNJ, o link no tribunal, a distribuição e os valores judiciais serão removidos. As partes, atividades e documentos serão mantidos.")
        }
    }

    private var generalError: String? {
        if !localErrors.isEmpty { return APIError.validationMessage }
        return runner.error?.userMessage
    }

    private func err(_ path: String) -> String? { localErrors[path] ?? runner.message(for: path) }

    // MARK: Seções

    private var typeBinding: Binding<String> {
        Binding(get: { input.type }, set: { value in
            if isEditing, value == "CASE", input.type != "CASE" { askCase = true } else { input.type = value }
        })
    }

    @ViewBuilder
    private var processSection: some View {
        OFormSection("Dados do processo") {
            Picker("Tipo de processo", selection: typeBinding) {
                ForEach(Array(MatterLabels.types.enumerated()), id: \.offset) { _, t in
                    Text(t.label).tag(t.value)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("matter.form.type")
            if !isCase {
                lawsuitFields
            }
        }
    }

    @ViewBuilder
    private var lawsuitFields: some View {
        OTextField("Número do processo (CNJ)", text: Binding(get: { cnjText }, set: { cnjText = MatterCNJ.mask($0) }),
                   placeholder: "0000000-00.0000.0.00.0000", error: err("cnjNumber"), keyboard: .numberPad, identifier: "matter.form.cnj")
        if !isEditing, session.me?.feature("lawsuitSearch") == true {
            OButton(lookingUp ? "Buscando…" : "Buscar dados no tribunal", icon: .search, variant: .secondary, size: .small, isLoading: lookingUp) {
                Task { await lookup() }
            }
            .disabled(cnjText.isEmpty)
            .accessibilityIdentifier("matter.form.lookup")
        }
        OSelectField("Instância", selection: Binding(get: { input.instance ?? "FIRST" }, set: { input.instance = $0 }),
                     options: MatterLabels.instances.map { ($0.value, $0.label) })
        OEntityField("Tribunal", type: .court, selection: $court, placeholder: "Selecione o tribunal", error: err("courtId"),
                     identifier: "matter.form.court")
        OTextField("Juízo", text: $division, placeholder: "Ex.: 5ª Vara Cível de Cascavel/PR", identifier: "matter.form.division")
        MattersPickField(label: "Classe", type: .actionType, selection: $actionType, placeholder: "Classe processual", allowsCreate: true)
        OOptionalDateField("Distribuído em", date: distributedBinding)
        OTextField("Link no tribunal", text: $url, placeholder: "https://", error: err("tribunalUrl"), keyboard: .URL,
                   autocapitalization: .never)
        OMoneyField("Valor da causa", value: $claim, error: err("claimValue"))
        OMoneyField("Valor da condenação", value: $conviction, error: err("convictionValue"))
    }

    private var distributedBinding: Binding<Date?> {
        Binding(get: { input.distributedAt?.localDate }, set: { input.distributedAt = $0.map { LocalDate($0) } })
    }

    private var partiesSection: some View {
        OFormSection("Partes e envolvidos") {
            if let message = err("parties") {
                OBanner(message, tone: .danger)
            }
            ForEach(Array(MatterLabels.poles.enumerated()), id: \.offset) { _, pole in
                poleBlock(pole.value, label: pole.label)
            }
            HStack(alignment: .top, spacing: 6) {
                IconView(.infoCircle, size: 14).foregroundStyle(Color.oTextMuted)
                Text("O título do processo é formado pelas partes: \(input.generatedTitle).")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func poleBlock(_ pole: String, label: String) -> some View {
        let rows = input.parties.filter { $0.pole == pole }
        if pole != "THIRD" || !rows.isEmpty {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                Text(label).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                ForEach(rows) { party in
                    MatterPartyEditorCard(
                        contact: contactBinding(party.id),
                        role: roleBinding(party.id),
                        isClient: clientBinding(party.id),
                        isMainClient: mainClientBinding(party.id),
                        pole: pole,
                        contactError: err("parties[\(serverIndex(party.id) ?? -1)].contactId"),
                        roleError: err("parties[\(serverIndex(party.id) ?? -1)].roleId"),
                        canRemove: pole == "THIRD" || rows.count > 1,
                        onMove: { target in update(party.id) { $0.pole = target } },
                        onRemove: { input.parties.removeAll { $0.id == party.id } }
                    )
                }
                Button { addParty(pole) } label: {
                    HStack(spacing: 6) {
                        IconView(.plus, size: 15)
                        Text(pole == "ACTIVE" ? "Adicionar ao polo ativo" : pole == "PASSIVE" ? "Adicionar ao polo passivo" : "Adicionar terceiro")
                            .font(.oCalloutMedium)
                    }
                    .foregroundStyle(Color.oPrimaryText)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("matter.form.party.add.\(pole.lowercased())")
            }
        }
    }

    private var notesSection: some View {
        OFormSection(isCase ? "Descrição e observações" : "Assunto e observações") {
            OTextArea(isCase ? "Descrição" : "Assunto", text: optionalText(\.subject),
                      placeholder: isCase ? "Descreva o processo extrajudicial" : "Assunto do processo", minHeight: 80,
                      identifier: "matter.form.subject")
            OTextArea("Observações", text: optionalText(\.notes), placeholder: "Observações internas", minHeight: 80,
                      identifier: "matter.form.notes")
        }
    }

    private var accessSection: some View {
        OFormSection("Responsável e acesso") {
            MattersResponsibleField(label: "Responsável", selection: $responsible, required: true, error: err("responsibleId"))
            OSelectField("Acesso", selection: $input.visibility, options: MatterLabels.visibilities.map { ($0.value, $0.label) })
            if input.visibility == "TEAM" {
                OEntityField("Equipe", type: .team, selection: $team, placeholder: "Selecione a equipe", required: true, error: err("teamId"))
            }
            OToggleRow("Processo em segredo de justiça", subtitle: "O Assistente não lê processos em segredo de justiça.",
                       isOn: $input.judicialSecrecy)
        }
    }

    private func optionalText(_ key: WritableKeyPath<MatterInput, String?>) -> Binding<String> {
        Binding(get: { input[keyPath: key] ?? "" }, set: { input[keyPath: key] = $0 })
    }

    // MARK: Partes

    private func party(_ id: UUID) -> MatterPartyInput? { input.parties.first { $0.id == id } }

    private func update(_ id: UUID, _ change: (inout MatterPartyInput) -> Void) {
        guard let i = input.parties.firstIndex(where: { $0.id == id }) else { return }
        change(&input.parties[i])
    }

    /// Índice da linha no corpo enviado (linhas vazias ficam fora), para casar os erros do servidor.
    private func serverIndex(_ id: UUID) -> Int? {
        input.parties.filter { !$0.isBlank }.firstIndex { $0.id == id }
    }

    private func addParty(_ pole: String) {
        let model = input.parties.first { $0.pole == pole && $0.hasRole }
        input.parties.append(MatterPartyInput(roleId: model?.roleId, roleName: model?.roleName, roleLabel: model?.roleLabel,
                                              roleOppositeId: model?.roleOppositeId, pole: pole))
    }

    private func contactBinding(_ id: UUID) -> Binding<MattersPickOption?> {
        Binding(get: {
            guard let p = party(id), p.hasContact else { return nil }
            return MattersPickOption(id: p.contactId, label: p.displayName)
        }, set: { option in
            update(id) { p in
                p.contactId = option?.id
                p.contactName = option?.id == nil ? option?.label : nil
                p.contactLabel = option?.label
            }
        })
    }

    private func roleBinding(_ id: UUID) -> Binding<MattersPickOption?> {
        Binding(get: {
            guard let p = party(id), p.hasRole else { return nil }
            return MattersPickOption(id: p.roleId, label: p.displayRole)
        }, set: { option in
            update(id) { p in
                p.roleId = option?.id
                p.roleName = option?.id == nil ? option?.label : nil
                p.roleLabel = option?.label
                p.roleOppositeId = option?.oppositeId
                if let label = option?.label, p.pole != "THIRD", let pole = MatterPoles.pole(forRole: label) { p.pole = pole }
            }
            if let option, option.id != nil {
                Task { await fillOpposite(from: id, role: option) }
            }
        })
    }

    private func clientBinding(_ id: UUID) -> Binding<Bool> {
        Binding(get: { party(id)?.isClient ?? false }, set: { on in
            update(id) { p in
                p.isClient = on
                if !on { p.isMainClient = false }
            }
            if on, !input.parties.contains(where: \.isMainClient) { update(id) { $0.isMainClient = true } }
        })
    }

    private func mainClientBinding(_ id: UUID) -> Binding<Bool> {
        Binding(get: { party(id)?.isMainClient ?? false }, set: { on in
            for i in input.parties.indices { input.parties[i].isMainClient = false }
            if on { update(id) { $0.isMainClient = true } }
        })
    }

    /// As linhas do polo oposto ainda sem qualificação recebem a oposta (Autor → Réu).
    private func fillOpposite(from id: UUID, role: MattersPickOption) async {
        guard let pole = party(id)?.pole, pole != "THIRD" else { return }
        let target = MatterPoles.oppositeRole(of: role.label)
        guard target != nil || role.oppositeId != nil else { return }
        let pool = (try? await LookupService(client: session.client).suggest(.stakeholderRole, query: target ?? "", limit: 50)) ?? []
        let opposite = role.oppositeId.flatMap { oid in pool.first { $0.id == oid } } ?? target.flatMap { t in pool.first { $0.label == t } }
        guard let opposite else { return }
        for p in input.parties where p.pole != pole && p.pole != "THIRD" && !p.hasRole {
            update(p.id) { row in
                row.roleId = opposite.id
                row.roleName = nil
                row.roleLabel = opposite.label
                row.roleOppositeId = opposite.oppositeId
            }
        }
    }

    // MARK: Pré-preenchimento e busca no tribunal

    private func prefill() async {
        guard !prefilled else { return }
        prefilled = true
        guard current == nil, let me = session.me else { return }
        if responsible == nil { responsible = MattersPickOption(id: me.user.id, label: me.user.name, kind: "USER") }
        if let clientId, let contact = try? await MattersLinkedService(client: session.client).contact(clientId) {
            input.parties = MatterPoles.withEmptyPoles([
                MatterPartyInput(contactId: contact.id, contactLabel: contact.name, pole: "ACTIVE", isClient: true, isMainClient: true),
            ])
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
            if let v = r.courtDivision, division.isEmpty { division = v }
            if let v = r.actionType, actionType == nil { actionType = MattersPickOption(id: nil, label: v) }
            if let v = r.subject, input.subject?.nilIfBlank == nil { input.subject = v }
            if let v = r.claimValue, MattersTexts.moneyOrNil(claim) == nil { claim = v }
            if let v = r.distributedAt, input.distributedAt == nil { input.distributedAt = v }
            if let c = r.court, court == nil { court = PickedEntity(id: c.id, label: c.code, sublabel: c.name) }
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

    // MARK: Salvar

    private func edited() -> MatterInput {
        var e = input
        e.cnjNumber = MatterCNJ.digits(cnjText).nilIfBlank
        e.courtId = court?.id
        e.courtDivision = division.nilIfBlank
        e.courtBranch = nil
        e.courtForum = nil
        e.actionType = actionType?.label.nilIfBlank
        e.tribunalUrl = url.nilIfBlank
        e.claimValue = MattersTexts.moneyOrNil(claim)
        e.convictionValue = MattersTexts.moneyOrNil(conviction)
        if responsible?.kind == "TEAM" {
            e.responsibleId = nil
            e.responsibleTeamId = responsible?.id
        } else {
            e.responsibleId = responsible?.id
            e.responsibleTeamId = nil
        }
        e.teamId = team?.id
        if let m = current, e.courtDivision == m.courtText.nilIfBlank {
            // Juízo sem mudança: mantém as partes gravadas pela captura (vara, foro).
            e.courtDivision = m.courtDivision
            e.courtBranch = m.courtBranch
            e.courtForum = m.courtForum
        }
        return e
    }

    private func validate(_ b: MatterInput) -> [String: String] {
        var errs: [String: String] = [:]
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
        if clients == 0 { errs["parties"] = "Informe ao menos um cliente (marque “Cliente” na parte)." }
        if b.responsibleId == nil, b.responsibleTeamId == nil { errs["responsibleId"] = "Selecione o responsável" }
        if b.visibility == "TEAM", b.teamId == nil { errs["teamId"] = "Selecione a equipe" }
        if b.type == "LAWSUIT" {
            if let cnj = b.cnjNumber, !MatterCNJ.isValid(cnj) { errs["cnjNumber"] = "Número CNJ inválido" }
            if let link = b.tribunalUrl {
                let lower = link.lowercased()
                if !(lower.hasPrefix("http://") || lower.hasPrefix("https://")) || link.contains(" ") { errs["tribunalUrl"] = "Link inválido" }
            }
        }
        return errs
    }

    private func save() async {
        let e = edited()
        localErrors = validate(e)
        guard localErrors.isEmpty else { return }
        let service = MattersService(client: session.client)
        let base = current
        var saved: MatterDetail?
        var conflict = false
        let ok = await runner.run { _ in
            if let base {
                do {
                    saved = try await service.update(base.id, e.normalized(), version: base.version)
                } catch let error as APIError where error.code == "VERSION_CONFLICT" {
                    conflict = true
                    throw error
                }
            } else {
                saved = try await service.create(e)
            }
        }
        if conflict, let base {
            if let fresh = try? await service.get(base.id) { current = fresh }
            runner.error = nil
            toasts.error(MattersTexts.versionConflict)
            return
        }
        guard ok, let saved else { return }
        toasts.success(base == nil ? "O processo foi adicionado." : "As alterações foram salvas.")
        ChangeFeed.shared.bump(.matters)
        dismiss()
        if base == nil {
            let id = saved.id
            let router = router
            Task {
                try? await Task.sleep(nanoseconds: 400_000_000)
                router.push(.matter(id: id))
            }
        }
    }
}

// MARK: - Parte

/// Parte no formulário: contato (ou nome novo), qualificação (ou nova), cliente, cliente principal, mover de polo e remover.
private struct MatterPartyEditorCard: View {
    @Binding var contact: MattersPickOption?
    @Binding var role: MattersPickOption?
    @Binding var isClient: Bool
    @Binding var isMainClient: Bool
    let pole: String
    let contactError: String?
    let roleError: String?
    let canRemove: Bool
    let onMove: (String) -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(alignment: .top, spacing: OSpace.sm) {
                MattersPickField(label: "Parte", type: .contact, selection: $contact, placeholder: "Nome da parte", allowsCreate: true,
                                  error: contactError, identifier: "matter.form.party.name")
                Menu {
                    ForEach(Array(MatterLabels.poles.filter { $0.value != pole }.enumerated()), id: \.offset) { _, target in
                        Button { onMove(target.value) } label: { Label("Mover para \(target.label.lowercased())", icon: .exchange) }
                    }
                    if canRemove {
                        Button(role: .destructive, action: onRemove) { Label("Remover parte", icon: .trashAlt) }
                    }
                } label: {
                    IconView(.ellipsisV, size: 18)
                        .foregroundStyle(Color.oTextMuted)
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
                }
                .padding(.top, 24)
                .accessibilityLabel("Mais ações da parte")
            }
            MattersPickField(label: "Qualificação", type: .stakeholderRole, selection: $role, placeholder: "Ex.: Autor, Réu", allowsCreate: true,
                              error: roleError, identifier: "matter.form.party.role")
            HStack(spacing: OSpace.lg) {
                OCheckbox(title: "Cliente", isOn: $isClient)
                    .fixedSize()
                    .accessibilityIdentifier("matter.form.party.client")
                if isClient {
                    OCheckbox(title: "Cliente principal", isOn: $isMainClient).fixedSize()
                }
                Spacer(minLength: 0)
            }
        }
        .padding(OSpace.md)
        .background(Color.oSidebar, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
    }
}
