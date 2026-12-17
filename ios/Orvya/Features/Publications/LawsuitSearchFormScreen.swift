import OrvyaKit
import SwiftUI

/// "Processo busca automática" (web: NewSearchPage/SearchForms): nova busca pelo número CNJ, pela OAB (com os
/// tribunais) ou por tribunal/fonte do catálogo, com as vagas de monitoramento. A busca continua no servidor.
struct LawsuitSearchFormScreen: View {
    private let onCreated: ((LawsuitSearchGroup) -> Void)?

    init() {
        onCreated = nil
        _kind = State(initialValue: .cnj)
    }

    init(initialKind: LawsuitSearchKind, onCreated: ((LawsuitSearchGroup) -> Void)? = nil) {
        self.onCreated = onCreated
        _kind = State(initialValue: initialKind)
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var kind: LawsuitSearchKind
    @State private var quota: LawsuitMonitorQuota?
    @State private var quotaError: Error?
    @State private var catalog: SearchCatalog?
    @State private var catalogError: Error?
    @State private var runner = ActionRunner()
    @State private var localErrors: [String: String] = [:]
    @State private var formError: String?
    // CNJ
    @State private var cnjText = ""
    // OAB
    @State private var oab = ""
    @State private var oabUf = ""
    @State private var courts: [PickedEntity] = []
    @State private var pickingCourt = false
    // Fonte
    @State private var group = ""
    @State private var modalityId = ""
    @State private var parameters: [String: String] = [:]
    @State private var savedParameters: [String: [String: String]] = [:]

    private var allowed: Bool { session.me?.feature("lawsuitSearch") != false }
    private var canCreate: Bool { session.me?.isReadOnly != true && session.member?.can(.recordsCreate) == true }
    private var service: LawsuitSearchService { LawsuitSearchService(client: session.client) }
    private var cnjList: [String] { LawsuitSearchCNJ.split(cnjText) }
    private var invalidCnj: Int { cnjList.filter { !LawsuitSearchCNJ.isValid($0) }.count }
    private var groups: [SearchCatalog.Group] { catalog?.sourceGroups ?? [] }
    private var options: [SearchModality] { groups.first { $0.value == group }?.items ?? [] }
    private var selected: SearchModality? { options.first { $0.id == modalityId } }
    private var oabModality: SearchModality? { catalog?.oabModality }

    private var submitEnabled: Bool {
        guard allowed, canCreate else { return false }
        switch kind {
        case .cnj: return true
        case .oab: return oabModality?.available ?? true
        case .source: return selected?.available ?? true
        }
    }

    var body: some View {
        OFormSheet("Processo busca automática", confirmTitle: "Buscar", isSaving: runner.isRunning, canConfirm: submitEnabled,
                   error: formError) {
            Task { await submit() }
        } content: {
            if !allowed {
                OBanner("A busca automática de processos está desativada para o seu escritório.", tone: .warning, icon: .lock)
            } else if !canCreate {
                OBanner(session.me?.isReadOnly == true ? "O escritório está em modo somente leitura." : "Você não tem permissão para iniciar buscas. Ainda pode acompanhar os resultados no Monitor de buscas.",
                        tone: .warning, icon: .lock)
            } else {
                formContent
            }
        }
        .sheet(isPresented: $pickingCourt) {
            SuggestPickerSheet(title: "Tribunal", type: .court) { option in
                if !courts.contains(where: { $0.id == option.id }) { courts.append(option) }
                localErrors["courtIds"] = nil
            }
        }
        .task {
            guard allowed, canCreate else { return }
            await loadQuota()
            await loadCatalog()
            // Vagas atualizadas a cada 30 s enquanto a tela está aberta.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled else { break }
                await loadQuota()
            }
        }
    }

    @ViewBuilder private var formContent: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text("Tipo de busca").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
            OChips(selection: $kind, options: kindOptions)
                .padding(.horizontal, -OSpace.page)
                .accessibilityIdentifier("lawsuitSearch.form.kind")
            Text(kind.description).font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        switch kind {
        case .cnj: cnjFields
        case .oab: oabFields
        case .source: sourceFields
        }
        quotaCard
    }

    private var kindOptions: [(LawsuitSearchKind, String)] {
        [(.cnj, "Número CNJ"), (.oab, "OAB"), (.source, "Tribunal ou fonte")]
    }

    private func error(_ field: String) -> String? { localErrors[field] ?? runner.message(for: field) }

    // MARK: CNJ

    @ViewBuilder private var cnjFields: some View {
        OTextArea("Número do processo CNJ", text: $cnjText, placeholder: "0000000-00.0000.0.00.0000, 0000000-00.0000.0.00.0000",
                  minHeight: 100, error: error("cnjNumbers"), identifier: "lawsuitSearch.form.cnj")
            .keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled()
            .onChange(of: cnjText) { _, _ in localErrors["cnjNumbers"] = nil }
        if !cnjList.isEmpty {
            Text("\(cnjList.count) de \(LawsuitSearchLimits.maxCnjPerSearch) números" + (invalidCnj > 0 ? " · \(PubText.count(invalidCnj, "inválido", "inválidos"))" : ""))
                .font(.oFootnote)
                .foregroundStyle(invalidCnj > 0 ? Color.oDanger : Color.oTextMuted)
        }
        Text("Até \(LawsuitSearchLimits.maxCnjPerSearch) números, um por linha ou separados por vírgula.")
            .font(.oFootnote).foregroundStyle(Color.oTextMuted)
    }

    // MARK: OAB

    @ViewBuilder private var oabFields: some View {
        if let m = oabModality, m.isDisabled {
            OBanner(m.availability?.message ?? "Esta forma de busca está desativada no momento.", tone: .warning)
        }
        OTextField("Inscrição OAB", text: $oab, placeholder: "123456 ou 123456A", required: true, error: error("oabNumber"),
                   autocapitalization: .characters, identifier: "lawsuitSearch.form.oab")
            .onChange(of: oab) { _, v in
                let up = v.uppercased()
                if up != v { oab = up }
                localErrors["oabNumber"] = nil
            }
        OSelectField("Seccional (UF)", selection: $oabUf, options: ufOptions, required: true, error: error("oabUf"))
            .onChange(of: oabUf) { _, _ in localErrors["oabUf"] = nil }
        courtsField
    }

    private var ufOptions: [(String, String)] {
        [("", "Selecione")] + PublicationUF.all.map { ($0, $0) }
    }

    private var courtsField: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text("Tribunais").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
            if courts.isEmpty {
                Text("Todos os tribunais").font(.oCallout).foregroundStyle(Color.oTextMuted)
            }
            ForEach(courts) { c in
                HStack(spacing: OSpace.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.label).font(.oCallout).foregroundStyle(Color.oText)
                        if let sub = c.sublabel { Text(sub).font(.oFootnote).foregroundStyle(Color.oTextMuted) }
                    }
                    Spacer(minLength: 0)
                    OIconButton(.times, label: "Remover \(c.label)", size: 20, tint: .oTextMuted) {
                        courts.removeAll { $0.id == c.id }
                    }
                }
                .padding(.horizontal, OSpace.md)
                .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: ORadius.control, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            }
            OButton("Adicionar tribunal", icon: .plus, variant: .outline, size: .small) { pickingCourt = true }
                .disabled(courts.count >= LawsuitSearchLimits.maxCourtsPerOabSearch)
            if let e = error("courtIds") {
                Text(e).font(.oFootnote).foregroundStyle(Color.oDanger)
            } else if courts.count > 1 {
                Text("Uma busca por tribunal (até \(LawsuitSearchLimits.maxCourtsPerOabSearch)).").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        }
    }

    // MARK: Fonte

    @ViewBuilder private var sourceFields: some View {
        if let catalogError, catalog == nil {
            OBanner(pubErrorText(catalogError), title: "Não foi possível carregar as fontes de busca.", tone: .danger)
            OButton("Tentar novamente", icon: .syncAlt, variant: .outline, size: .small) { Task { await loadCatalog() } }
        } else if catalog == nil {
            HStack(spacing: OSpace.sm) {
                ProgressView()
                Text("Carregando as fontes…").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        } else {
            OSelectField("Tribunal ou fonte", selection: Binding(get: { group }, set: { chooseGroup($0) }), options: groupOptions,
                         required: true, error: error("group"))
                .accessibilityIdentifier("lawsuitSearch.form.source")
            OSelectField("Instância e sistema", selection: Binding(get: { modalityId }, set: { chooseModality($0) }),
                         options: modalityOptions, required: true, error: error("modalityId"),
                         placeholder: group.isEmpty ? "Escolha antes o tribunal ou a fonte" : "Selecione")
                .disabled(group.isEmpty)
            if let m = selected { modalityDetails(m) }
        }
    }

    private var groupOptions: [(String, String)] {
        [("", "Selecione")] + groups.map { ($0.value, $0.label) }
    }

    private var modalityOptions: [(String, String)] {
        [("", group.isEmpty ? "Escolha antes o tribunal ou a fonte" : "Selecione")]
            + options.map { ($0.id, $0.available ? $0.label : "\($0.label) (desativada)") }
    }

    @ViewBuilder private func modalityDetails(_ m: SearchModality) -> some View {
        if m.isDisabled {
            OBanner(m.availability?.message ?? "Esta forma de busca está desativada no momento.", tone: .warning)
        }
        ForEach(m.notices.filter { $0.tone == "warning" }, id: \.code) { n in
            OBanner(n.text, tone: .warning)
        }
        let infos = m.notices.filter { $0.tone != "warning" }
        if !infos.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    ForEach(infos, id: \.code) { n in
                        Text(n.text).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    }
                }
                .padding(.top, OSpace.sm)
            } label: {
                Text("Como esta fonte funciona").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
            }
            .tint(Color.oTextMuted)
            .oCard(padding: OSpace.md)
        }
        OFormSection("Dados da busca") {
            ForEach(m.fields) { field in
                LsModalityFieldView(field: field, value: binding(for: field), error: error("parameters.\(field.name)"))
            }
        }
    }

    private func binding(for field: SearchModalityField) -> Binding<String> {
        Binding(
            get: { parameters[field.name] ?? "" },
            set: { value in
                parameters[field.name] = field.uppercase == true ? value.uppercased() : value
                localErrors["parameters.\(field.name)"] = nil
            })
    }

    // MARK: Vagas

    private var quotaCard: some View {
        OSectionCard("Vagas de monitoramento", icon: .monitorCloud) {
            if let quota {
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    Text(quota.remainingCount == 1 ? "1 vaga livre" : "\(BR.integer(quota.remainingCount)) vagas livres")
                        .font(.oHeadline)
                        .foregroundStyle(Color.oPrimaryText)
                    OProgressBar(value: quota.usage, tone: quota.remainingCount == 0 ? .warning : .primary)
                        .accessibilityLabel("Vagas de monitoramento em uso")
                    Text(quotaLine(quota)).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    if quota.isDemo {
                        Text("Ambiente de demonstração: os resultados são fictícios.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    }
                }
            } else if let quotaError {
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    Text(pubErrorText(quotaError)).font(.oFootnote).foregroundStyle(Color.oDanger)
                    OButton("Tentar novamente", variant: .ghost, size: .small) { Task { await loadQuota() } }
                }
            } else {
                ProgressView()
            }
        }
        .accessibilityIdentifier("lawsuitSearch.quota")
    }

    private func quotaLine(_ q: LawsuitMonitorQuota) -> String {
        let suspended = q.suspendedCount > 0 ? "; \(BR.integer(q.suspendedCount)) suspensos" : ""
        return "\(BR.integer(q.activeCount)) de \(BR.integer(q.limitCount)) processos monitorados\(suspended). Pesquisar não consome vagas."
    }

    // MARK: Ações

    private func chooseGroup(_ value: String) {
        group = value
        localErrors["group"] = nil
        let available = (groups.first { $0.value == value }?.items ?? []).filter(\.available)
        chooseModality(available.count == 1 ? available[0].id : "")
    }

    private func chooseModality(_ id: String) {
        if !modalityId.isEmpty { savedParameters[modalityId] = parameters }
        modalityId = id
        localErrors = [:]
        parameters = savedParameters[id] ?? (options.first { $0.id == id }?.initialParameters ?? [:])
    }

    /// Conferência local (como o esquema do web); o resto vem da API.
    private func buildInput() -> LawsuitSearchCreateInput? {
        var e: [String: String] = [:]
        let input: LawsuitSearchCreateInput
        switch kind {
        case .cnj:
            let list = cnjList
            if list.isEmpty {
                e["cnjNumbers"] = "Informe ao menos um número CNJ"
            } else if list.count > LawsuitSearchLimits.maxCnjPerSearch {
                e["cnjNumbers"] = "Máximo de \(LawsuitSearchLimits.maxCnjPerSearch) números por busca"
            } else {
                let bad = list.filter { !LawsuitSearchCNJ.isValid($0) }
                if !bad.isEmpty {
                    e["cnjNumbers"] = "Número CNJ inválido: " + bad.prefix(3).map { BR.cnj($0) }.joined(separator: ", ") + (bad.count > 3 ? "…" : "")
                }
            }
            input = .cnj(list)
        case .oab:
            if !LawsuitSearchCNJ.isValidOab(oab) { e["oabNumber"] = "Informe o número da OAB (ex.: 123456 ou 123456A)." }
            if oabUf.isEmpty { e["oabUf"] = "Selecione a UF" }
            input = .oab(number: oab, uf: oabUf, courtIds: courts.map(\.id))
        case .source:
            if group.isEmpty {
                e["group"] = "Selecione o tribunal ou a fonte"
            } else if let m = selected {
                for f in m.fields {
                    if let msg = f.validationMessage(for: parameters[f.name]) { e["parameters.\(f.name)"] = msg }
                }
            } else {
                e["modalityId"] = "Selecione a instância e o sistema"
            }
            var values: [String: String] = [:]
            for (k, v) in parameters { values[k] = v.trimmingCharacters(in: .whitespacesAndNewlines) }
            input = .modality(id: modalityId, parameters: values)
        }
        localErrors = e
        return e.isEmpty ? input : nil
    }

    private func submit() async {
        guard let input = buildInput() else {
            formError = APIError.validationMessage
            return
        }
        formError = nil
        let svc = service
        var created: LawsuitSearchCreateResult?
        let ok = await runner.run { key in created = try await svc.create(input, idempotencyKey: key) }
        guard ok, let created else {
            if let e = runner.error { formError = e.userMessage }
            return
        }
        toasts.success("\(PubText.count(created.items.count, "busca iniciada", "buscas iniciadas")). Acompanhe no Monitor de buscas.")
        ChangeFeed.shared.bump(.lawsuitSearches)
        onCreated?(created.resultsGroup)
        dismiss()
    }

    private func loadQuota() async {
        do {
            quota = try await service.quota()
            quotaError = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if quota == nil { quotaError = error }
        }
    }

    private func loadCatalog() async {
        do {
            catalog = try await service.catalog()
            catalogError = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            catalogError = error
        }
    }
}

/// Campo dinâmico da fonte do catálogo (`cnj`, `text` ou `select`).
private struct LsModalityFieldView: View {
    let field: SearchModalityField
    @Binding var value: String
    let error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if field.type == "select" {
                OSelectField(field.label, selection: $value, options: selectOptions, required: field.required, error: error)
            } else {
                OTextField(field.label, text: $value, placeholder: placeholder, required: field.required, error: error,
                           keyboard: numeric ? UIKeyboardType.numbersAndPunctuation : UIKeyboardType.default,
                           autocapitalization: field.uppercase == true ? TextInputAutocapitalization.characters : TextInputAutocapitalization.never)
                    .autocorrectionDisabled()
            }
            if let hint = field.hint {
                Text(hint).font(.oCaption).foregroundStyle(Color.oTextMuted)
            }
            if field.type == "cnj", let accepts = field.acceptsMessage {
                Text(accepts).font(.oCaption).foregroundStyle(Color.oTextMuted)
            }
        }
    }

    private var numeric: Bool { field.type == "cnj" || field.inputMode == "numeric" }

    private var placeholder: String {
        field.type == "cnj" ? "0000000-00.0000.0.00.0000" : (field.placeholder ?? field.label)
    }

    private var selectOptions: [(String, String)] {
        var out: [(String, String)] = field.defaultValue == nil ? [("", "Selecione")] : []
        for o in field.options ?? [] { out.append((o.value, o.label)) }
        return out
    }
}
