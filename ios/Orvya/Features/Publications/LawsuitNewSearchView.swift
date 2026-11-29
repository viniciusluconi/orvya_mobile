import OrvyaKit
import SwiftUI

/// Busca de processos automática: um formulário por tipo (número CNJ, OAB, tribunal ou fonte do catálogo) e as vagas de
/// monitoramento. Os três formulários guardam o que foi digitado ao trocar de tipo; a busca continua no servidor.
struct LawsuitNewSearchView: View {
    let onCreated: ((LawsuitSearchGroup) -> Void)?

    init(initialKind: LawsuitSearchKind = .cnj, onCreated: ((LawsuitSearchGroup) -> Void)? = nil) {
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
    // CNJ
    @State private var cnjText = ""
    // OAB
    @State private var oab = ""
    @State private var oabUf = ""
    @State private var courts: [SuggestOption] = []
    @State private var pickingCourt = false
    // Fonte
    @State private var group = ""
    @State private var modalityId = ""
    @State private var parameters: [String: String] = [:]
    @State private var savedParameters: [String: [String: String]] = [:]

    private var service: LawsuitSearchService { LawsuitSearchService(client: session.client) }
    private var allowed: Bool { session.me?.feature("lawsuitSearch") != false }
    private var canCreate: Bool { session.me?.isReadOnly != true && session.member?.can(.recordsCreate) == true }
    private var cnjList: [String] { LawsuitSearchCNJ.split(cnjText) }
    private var invalidCnj: Int { cnjList.filter { !LawsuitSearchCNJ.isValid($0) }.count }
    private var groups: [SearchCatalog.Group] { catalog?.sourceGroups ?? [] }
    private var options: [SearchModality] { groups.first { $0.value == group }?.items ?? [] }
    private var selected: SearchModality? { options.first { $0.id == modalityId } }
    private var oabModality: SearchModality? { catalog?.oabModality }

    var body: some View {
        Group {
            if !allowed {
                PubLockedView(title: "Busca automática indisponível", message: "A busca automática de processos está desativada para o seu escritório.")
            } else if !canCreate {
                PubLockedView(title: "Sem permissão para iniciar buscas",
                              message: session.me?.isReadOnly == true ? "O escritório está em modo somente leitura." : "Você ainda pode acompanhar os resultados.")
            } else {
                form
            }
        }
        .navigationTitle("Buscar processos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if allowed, canCreate {
                ToolbarItem(placement: .confirmationAction) {
                    if runner.isRunning {
                        ProgressView()
                    } else {
                        Button("Buscar") { Task { await submit() } }
                            .disabled(submitDisabled)
                            .accessibilityIdentifier("lawsuit.nova.buscar")
                    }
                }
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

    private var form: some View {
        Form {
            Section {
                Picker("Tipo de busca", selection: $kind) {
                    ForEach(LawsuitSearchKind.allCases, id: \.self) { k in Text(shortLabel(k)).tag(k) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("lawsuit.nova.tipo")
                Text(kind.description).font(.orvya(.footnote)).foregroundStyle(.secondary)
            }
            switch kind {
            case .cnj: cnjSections
            case .oab: oabSections
            case .source: sourceSections
            }
            quotaSection
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .disabled(runner.isRunning)
        .accessibilityIdentifier("lawsuit.nova.formulario")
        .sheet(isPresented: $pickingCourt) {
            NavigationStack {
                SuggestSearchList(type: .court, title: "Tribunal") { option in
                    if !courts.contains(where: { $0.id == option.id }) { courts.append(option) }
                    localErrors["courtIds"] = nil
                    pickingCourt = false
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { SheetCloseButton("Cancelar") { pickingCourt = false } } }
            }
        }
    }

    private func shortLabel(_ k: LawsuitSearchKind) -> String {
        switch k {
        case .cnj: "Número CNJ"
        case .oab: "OAB"
        case .source: "Tribunal"
        }
    }

    private func error(_ field: String) -> String? { localErrors[field] ?? runner.message(for: field) }

    // MARK: CNJ

    @ViewBuilder private var cnjSections: some View {
        Section {
            TextField("0000000-00.0000.0.00.0000, 0000000-00.0000.0.00.0000", text: $cnjText, axis: .vertical)
                .lineLimit(3...8)
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .onChange(of: cnjText) { _, _ in localErrors["cnjNumbers"] = nil }
                .accessibilityIdentifier("lawsuit.nova.cnj")
            if !cnjList.isEmpty {
                Text("\(cnjList.count) de \(LawsuitSearchLimits.maxCnjPerSearch) número(s)" + (invalidCnj > 0 ? " · \(invalidCnj) inválido(s)" : ""))
                    .font(.orvya(.footnote)).foregroundStyle(invalidCnj > 0 ? Color.statusDanger : Color.secondary)
            }
            FieldErrorText(message: error("cnjNumbers"))
        } header: { Group {
            Text("Número do processo CNJ")
        }.orvyaSectionHeader() } footer: { Group {
            Text("Até \(LawsuitSearchLimits.maxCnjPerSearch) números, um por linha ou separados por vírgula.")
        }.orvyaSectionFooter() }
    }

    // MARK: OAB

    @ViewBuilder private var oabSections: some View {
        if let m = oabModality, m.isDisabled {
            Section { LawsuitNotice(text: m.availability?.message ?? "Esta forma de busca está desativada no momento.", tone: .warning) }
        }
        Section {
            TextField("123456 ou 123456A", text: $oab)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .onChange(of: oab) { _, v in
                    let up = v.uppercased()
                    if up != v { oab = up }
                    localErrors["oabNumber"] = nil
                }
                .accessibilityIdentifier("lawsuit.nova.oab")
            FieldErrorText(message: error("oabNumber"))
            Picker("Seccional (UF)", selection: $oabUf) {
                Text("Selecione").tag("")
                ForEach(PublicationUF.all, id: \.self) { Text($0).tag($0) }
            }
            .onChange(of: oabUf) { _, _ in localErrors["oabUf"] = nil }
            .accessibilityIdentifier("lawsuit.nova.uf")
            FieldErrorText(message: error("oabUf"))
        } header: { Group {
            Text("Inscrição OAB")
        }.orvyaSectionHeader() }
        Section {
            if courts.isEmpty {
                Text("Todos os tribunais").foregroundStyle(.secondary)
            }
            ForEach(courts) { c in
                VStack(alignment: .leading) {
                    Text(c.label)
                    if let sub = c.sublabel { Text(sub).font(.orvya(.caption)).foregroundStyle(.secondary) }
                }
            }
            .onDelete { offsets in courts.remove(atOffsets: offsets) }
            Button {
                pickingCourt = true
            } label: {
                Label("Adicionar tribunal", systemImage: "plus")
            }
            .disabled(courts.count >= LawsuitSearchLimits.maxCourtsPerOabSearch)
            FieldErrorText(message: error("courtIds"))
        } header: { Group {
            Text("Tribunais")
        }.orvyaSectionHeader() } footer: { Group {
            if courts.count > 1 { Text("Uma busca por tribunal (até \(LawsuitSearchLimits.maxCourtsPerOabSearch)).") }
        }.orvyaSectionFooter() }
    }

    // MARK: Fonte

    @ViewBuilder private var sourceSections: some View {
        if let catalogError, catalog == nil {
            Section {
                Text("Não foi possível carregar as fontes de busca.").font(.orvya(.subheadline))
                Text((catalogError as? LocalizedError)?.errorDescription ?? APIError.genericMessage).font(.orvya(.footnote)).foregroundStyle(.secondary)
                Button("Tentar novamente") { Task { await loadCatalog() } }
            }
        } else if catalog == nil {
            Section { HStack { ProgressView(); Text("Carregando as fontes…").foregroundStyle(.secondary) } }
        } else {
            Section {
                Picker("Tribunal ou fonte", selection: Binding(get: { group }, set: { chooseGroup($0) })) {
                    Text("Selecione").tag("")
                    ForEach(groups) { g in Text(g.label).tag(g.value) }
                }
                .accessibilityIdentifier("lawsuit.nova.fonte")
                FieldErrorText(message: error("group"))
                Picker("Instância e sistema", selection: Binding(get: { modalityId }, set: { chooseModality($0) })) {
                    Text(group.isEmpty ? "Escolha antes o tribunal ou a fonte" : "Selecione").tag("")
                    ForEach(options) { m in Text(m.available ? m.label : "\(m.label) (desativada)").tag(m.id) }
                }
                .disabled(group.isEmpty)
                .accessibilityIdentifier("lawsuit.nova.modalidade")
                FieldErrorText(message: error("modalityId"))
            }
            if let m = selected {
                if m.isDisabled {
                    Section { LawsuitNotice(text: m.availability?.message ?? "Esta forma de busca está desativada no momento.", tone: .warning) }
                }
                let warnings = m.notices.filter { $0.tone == "warning" }
                let infos = m.notices.filter { $0.tone != "warning" }
                if !warnings.isEmpty || !infos.isEmpty {
                    Section {
                        ForEach(warnings, id: \.code) { n in LawsuitNotice(text: n.text, tone: .warning) }
                        if !infos.isEmpty {
                            DisclosureGroup("Como esta fonte funciona") {
                                ForEach(infos, id: \.code) { n in Text(n.text).font(.orvya(.footnote)).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                Section {
                    ForEach(m.fields) { field in
                        fieldView(field)
                    }
                } header: { Group {
                    Text("Dados da busca")
                }.orvyaSectionHeader() }
            }
        }
    }

    @ViewBuilder private func fieldView(_ field: SearchModalityField) -> some View {
        let binding = Binding<String>(
            get: { parameters[field.name] ?? "" },
            set: { value in
                parameters[field.name] = field.uppercase == true ? value.uppercased() : value
                localErrors["parameters.\(field.name)"] = nil
            })
        VStack(alignment: .leading, spacing: 4) {
            if field.type == "select" {
                Picker(field.label + (field.required ? " *" : ""), selection: binding) {
                    if field.defaultValue == nil { Text("Selecione").tag("") }
                    ForEach(field.options ?? [], id: \.value) { o in Text(o.label).tag(o.value) }
                }
            } else {
                Text(field.label + (field.required ? " *" : "")).font(.orvya(.footnote)).foregroundStyle(.secondary)
                TextField(field.type == "cnj" ? "0000000-00.0000.0.00.0000" : (field.placeholder ?? field.label), text: binding)
                    .keyboardType(field.type == "cnj" || field.inputMode == "numeric" ? UIKeyboardType.numbersAndPunctuation : UIKeyboardType.default)
                    .textInputAutocapitalization(field.uppercase == true ? TextInputAutocapitalization.characters : TextInputAutocapitalization.never)
                    .autocorrectionDisabled()
            }
            if let hint = field.hint { Text(hint).font(.orvya(.caption)).foregroundStyle(.secondary) }
            if field.type == "cnj", let accepts = field.acceptsMessage { Text(accepts).font(.orvya(.caption)).foregroundStyle(.secondary) }
            FieldErrorText(message: error("parameters.\(field.name)"))
        }
    }

    // MARK: Vagas

    @ViewBuilder private var quotaSection: some View {
        Section {
            if let quota {
                Text(quota.remainingCount == 1 ? "1 vaga livre" : "\(BR.integer(quota.remainingCount)) vagas livres")
                    .font(.orvya(.headline))
                    .foregroundStyle(Color.brandPrimary)
                ProgressView(value: quota.usage)
                    .tint(quota.remainingCount == 0 ? Color.statusWarning : Color.brandPrimary)
                    .accessibilityLabel("Vagas de monitoramento em uso")
                Text("\(BR.integer(quota.activeCount)) de \(BR.integer(quota.limitCount)) processos monitorados" + (quota.suspendedCount > 0 ? "; \(BR.integer(quota.suspendedCount)) suspensos" : "") + ". Pesquisar não consome vagas.")
                    .font(.orvya(.footnote)).foregroundStyle(.secondary)
                if quota.isDemo {
                    Text("Ambiente de demonstração: os resultados são fictícios.").font(.orvya(.footnote)).foregroundStyle(.secondary)
                }
            } else if let quotaError {
                Text((quotaError as? LocalizedError)?.errorDescription ?? APIError.genericMessage).font(.orvya(.footnote)).foregroundStyle(Color.statusDanger)
                Button("Tentar novamente") { Task { await loadQuota() } }
            } else {
                ProgressView()
            }
        } header: { Group {
            Text("Vagas de monitoramento")
        }.orvyaSectionHeader() }
        .accessibilityIdentifier("lawsuit.vagas")
    }

    // MARK: Ações

    private var submitDisabled: Bool {
        switch kind {
        case .cnj: false
        case .oab: oabModality.map { !$0.available } ?? false
        case .source: selected.map { !$0.available } ?? false
        }
    }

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
        let input: LawsuitSearchCreateInput?
        switch kind {
        case .cnj:
            let list = cnjList
            if list.isEmpty { e["cnjNumbers"] = "Informe ao menos um número CNJ" }
            else if list.count > LawsuitSearchLimits.maxCnjPerSearch { e["cnjNumbers"] = "Máximo de \(LawsuitSearchLimits.maxCnjPerSearch) números por busca" }
            else {
                let bad = list.filter { !LawsuitSearchCNJ.isValid($0) }
                if !bad.isEmpty { e["cnjNumbers"] = "Número CNJ inválido: " + bad.prefix(3).map { BR.cnj($0) }.joined(separator: ", ") + (bad.count > 3 ? "…" : "") }
            }
            input = .cnj(list)
        case .oab:
            if !LawsuitSearchCNJ.isValidOab(oab) { e["oabNumber"] = "Informe o número da OAB (ex.: 123456 ou 123456A)." }
            if oabUf.isEmpty { e["oabUf"] = "Selecione a UF" }
            input = .oab(number: oab, uf: oabUf, courtIds: courts.map(\.id))
        case .source:
            if group.isEmpty { e["group"] = "Selecione o tribunal ou a fonte" }
            else if let m = selected {
                for f in m.fields { if let msg = f.validationMessage(for: parameters[f.name]) { e["parameters.\(f.name)"] = msg } }
            } else { e["modalityId"] = "Selecione a instância e o sistema" }
            var values: [String: String] = [:]
            for (k, v) in parameters { values[k] = v.trimmingCharacters(in: .whitespacesAndNewlines) }
            input = .modality(id: modalityId, parameters: values)
        }
        localErrors = e
        return e.isEmpty ? input : nil
    }

    private func submit() async {
        guard let input = buildInput() else {
            toasts.error(APIError.validationMessage)
            return
        }
        let svc = service
        var created: LawsuitSearchCreateResult?
        let ok = await runner.run { key in created = try await svc.create(input, idempotencyKey: key) }
        guard ok, let created else {
            if let e = runner.error { toasts.error(e) }
            return
        }
        toasts.success("\(created.items.count) busca(s) iniciada(s). Acompanhe no Monitor de buscas.")
        if let q = created.credits { quota = q }
        switch kind {
        case .cnj: cnjText = ""
        case .oab: oab = ""; courts = []
        case .source: parameters = selected?.initialParameters ?? [:]
        }
        onCreated?(created.resultsGroup)
        dismiss()
    }

    private func loadQuota() async {
        do {
            quota = try await service.quota()
            quotaError = nil
        } catch APIError.cancelled {
        } catch {
            if quota == nil { quotaError = error }
        }
    }

    private func loadCatalog() async {
        do {
            catalog = try await service.catalog()
            catalogError = nil
        } catch APIError.cancelled {
        } catch {
            catalogError = error
        }
    }
}
