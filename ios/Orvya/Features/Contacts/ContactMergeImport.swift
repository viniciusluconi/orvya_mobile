import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

/// Mesclar contatos (`ContactMergePage`): contato mantido e o valor de cada campo; telefones, e-mails, sites e
/// endereços se somam e os vínculos passam ao contato mantido.
struct ContactMergeView: View {
    let ids: [String]
    let onMerged: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var contacts: LoadState<[Contact]> = .idle
    @State private var keepId = ""
    @State private var choices: [String: String] = [:]
    @State private var confirm = false
    @State private var runner = ActionRunner()

    private var service: ContactsService { ContactsService(client: session.client) }

    var body: some View {
        Group {
            if ids.count < 2 {
                EmptyStateView(title: "Selecione ao menos 2 contatos", message: "Marque os duplicados na lista e use Mesclar contatos.", systemImage: "person.2")
            } else if ids.count > 10 {
                EmptyStateView(title: "Selecione no máximo 10 contatos", message: "Volte à lista e revise a seleção.", systemImage: "person.2")
            } else {
                switch contacts {
                case .idle, .loading: LoadingStateView()
                case let .failed(error): ErrorStateView(error: error) { await load() }
                case let .loaded(list):
                    if list.count < 2 {
                        EmptyStateView(title: "Contatos não encontrados", message: "Algum dos contatos selecionados foi excluído.", systemImage: "questionmark.folder")
                    } else {
                        form(list)
                    }
                }
            }
        }
        .navigationTitle("Mesclar contatos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(runner.isRunning) }.orvyaHeaderTint() }
        }
        .confirmationDialog("Mesclar contatos", isPresented: $confirm, titleVisibility: .visible) {
            Button("Mesclar", role: .destructive) { Task { await merge() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            let keep = contacts.value?.first { $0.id == keepId }?.name ?? ""
            Text("Os \(contacts.value?.count ?? 0) contatos serão mesclados em \"\(keep)\". Esta ação não pode ser desfeita.")
        }
        .task { await load() }
    }

    private func form(_ list: [Contact]) -> some View {
        Form {
            Group {
                Section {
                    ForEach(list) { c in
                        choiceRow(selected: keepId == c.id, title: c.name, subtitle: c.kindLabel) { keepId = c.id }
                    }
                } header: {
                    Text("Contato mantido")
                } footer: {
                    Text("Processos, atendimentos, documentos, honorários e despesas passam para o contato mantido; os demais são excluídos.")
                }
                ForEach(ContactsOption.list(ContactLabels.mergeFields).filter { f in list.contains { !$0.mergeDisplay(f.value).isEmpty } }) { field in
                    Section(field.label) {
                        ForEach(list) { c in
                            let value = c.mergeDisplay(field.value)
                            choiceRow(selected: (choices[field.value] ?? keepId) == c.id, title: value.isEmpty ? "—" : value, subtitle: c.name) {
                                choices[field.value] = c.id
                            }
                        }
                    }
                }
                Section {
                    ForEach(list) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).font(.orvya(.subheadline, weight: .semibold))
                            Text(c.phones.map(\.number).joined(separator: ", ").nilIfBlank ?? "—").font(.orvya(.caption))
                            Text(c.emails.map(\.address).joined(separator: ", ")).font(.orvya(.caption)).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    Text("Telefones e e-mails")
                } footer: {
                    Text("Telefones, e-mails, sites e endereços de todos se somam no contato mantido.")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .disabled(runner.isRunning)
        // Fixo embaixo, só com a comparação na tela; a confirmação vem antes de mesclar.
        .orvyaBottomAction("Mesclar contatos", isEnabled: !((contacts.value?.count ?? 0) < 2 || keepId.isEmpty || session.contactsReadOnly),
                           isLoading: runner.isRunning, identifier: "contacts.mesclar.confirmar") {
            confirm = true
        }
    }

    private func choiceRow(selected: Bool, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.orvyaInk)
                    Text(subtitle).font(.orvya(.caption)).foregroundStyle(.secondary)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.brandPrimary)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func load() async {
        guard ids.count >= 2, ids.count <= 10 else { return }
        if contacts.value == nil { contacts = .loading }
        let svc = service
        do {
            var loaded: [Contact] = []
            try await withThrowingTaskGroup(of: (Int, Contact?).self) { group in
                for (i, id) in ids.enumerated() {
                    group.addTask {
                        do { return (i, try await svc.get(id)) } catch let e as APIError where e.isNotFound { return (i, nil) }
                    }
                }
                var byIndex: [Int: Contact] = [:]
                for try await (i, c) in group { if let c { byIndex[i] = c } }
                loaded = byIndex.keys.sorted().compactMap { byIndex[$0] }
            }
            contacts = .loaded(loaded)
            if keepId.isEmpty || !loaded.contains(where: { $0.id == keepId }) { keepId = loaded.first?.id ?? "" }
        } catch APIError.cancelled {
        } catch {
            contacts = .failed(error)
        }
    }

    private func merge() async {
        guard let list = contacts.value else { return }
        var fieldChoices: [String: String] = [:]
        for (key, _) in ContactLabels.mergeFields { fieldChoices[key] = choices[key] ?? keepId }
        let keep = keepId
        let others = list.map(\.id).filter { $0 != keep }
        let svc = service
        var keptId: String?
        let ok = await runner.run { _ in keptId = try await svc.merge(keepId: keep, mergeIds: others, fieldChoices: fieldChoices).contact.id }
        if ok, let keptId {
            toasts.success("Os contatos foram mesclados.")
            onMerged(keptId)
        } else if let error = runner.error {
            toasts.error(error)
        }
    }
}

/// Importar planilha de contatos (CSV, até 5.000 linhas): modelo, envio, linhas rejeitadas e reimportação.
struct ContactImportView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var file: PickedFile?
    @State private var showImporter = false
    @State private var result: ContactImportResult?
    @State private var createdTotal = 0
    @State private var rejected = ""
    @State private var runner = ActionRunner()
    @State private var templateURL: URL?
    @State private var rejectedURL: URL?

    private static func contacts(_ n: Int) -> String { "\(n) \(n == 1 ? "contato importado" : "contatos importados")" }
    private static func lines(_ n: Int) -> String { "\(n) \(n == 1 ? "linha não importada" : "linhas não importadas")" }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let result {
                        Section {
                            Text("\(Self.contacts(createdTotal)).").accessibilityIdentifier("contacts.import.created")
                        }
                        if !result.errors.isEmpty {
                            Section("\(Self.lines(result.errors.count))") {
                                ForEach(result.errors, id: \.line) { e in
                                    Text("Linha \(e.line): \(e.message)").font(.orvya(.footnote)).foregroundStyle(Color.statusDanger)
                                }
                            }
                            Section {
                                TextField("Linhas rejeitadas", text: $rejected, axis: .vertical)
                                    .font(.orvya(.footnote).monospaced())
                                    .lineLimit(4...14)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                if let rejectedURL {
                                    ShareLink(item: rejectedURL) { Label("Baixar linhas rejeitadas", systemImage: "square.and.arrow.down") }
                                }
                            } header: {
                                Text("Corrigir linhas rejeitadas (CSV)")
                            } footer: {
                                Text("Só estas linhas são reenviadas.")
                            }
                        }
                    } else {
                        Section {
                            Text("Arquivo .csv no formato da planilha modelo, com até 5.000 contatos (nome, tipo, cliente, cpf_cnpj, email, telefone).")
                                .font(.orvya(.footnote))
                            if let templateURL {
                                ShareLink(item: templateURL) { Label("Baixar planilha modelo", systemImage: "tablecells") }
                                    .accessibilityIdentifier("contacts.import.modelo")
                            }
                        }
                        Section("Planilha") {
                            if let file {
                                HStack {
                                    Label(file.name, systemImage: "doc.text")
                                    Spacer()
                                    Text(BR.fileSize(file.size)).font(.orvya(.caption)).foregroundStyle(.secondary)
                                }
                            }
                            // Campo cinza de adicionar, como o "Escolher arquivos" dos documentos.
                            Button { showImporter = true } label: {
                                Label(file == nil ? "Escolher planilha" : "Trocar planilha", systemImage: "folder")
                            }
                            .orvyaAddField()
                            .accessibilityIdentifier("contacts.import.escolher")
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .navigationTitle("Importar contatos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    Button(result == nil ? "Cancelar" : "Concluir") { dismiss() }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { importBar }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { picked in
                switch picked {
                case let .success(url):
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else { toasts.error("Não foi possível ler o arquivo."); return }
                    guard data.count <= 5 * 1024 * 1024 else { toasts.error("A planilha passa de 5 MB."); return }
                    file = PickedFile(name: url.lastPathComponent, data: data, mimeType: "text/csv")
                case let .failure(error):
                    toasts.error(error)
                }
            }
            .onChange(of: rejected) { _, text in rejectedURL = ContactsLocalFile.write(Data(text.utf8), name: "contatos-rejeitados.csv") }
            .task {
                if templateURL == nil {
                    templateURL = ContactsLocalFile.write(Data(("\u{FEFF}" + ContactImportResult.templateCSV).utf8), name: "modelo-contatos.csv")
                }
            }
        }
    }

    /// Ação principal fixa embaixo: "Importar contatos" antes do envio e "Reimportar linhas rejeitadas" enquanto houver
    /// linhas a corrigir. Importado sem rejeitadas, a folha fica só com o "Concluir" do topo.
    @ViewBuilder
    private var importBar: some View {
        if let result {
            if !result.errors.isEmpty {
                BottomActionBar {
                    mainButton("Reimportar linhas rejeitadas", enabled: !rejected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                               identifier: "contacts.import.reenviar") {
                        Task { await send(Data(rejected.utf8), name: "contatos-rejeitados.csv") }
                    }
                }
            }
        } else {
            BottomActionBar {
                mainButton("Importar contatos", enabled: file != nil && !session.contactsReadOnly, identifier: "contacts.import.enviar") {
                    if let file { Task { await send(file.data, name: file.name) } }
                }
            }
        }
    }

    /// Botão azul da barra de baixo (o mesmo do `.orvyaBottomAction`): o indicador e o bloqueio enquanto envia.
    private func mainButton(_ title: String, enabled: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if runner.isRunning {
                ProgressView()
                    .accessibilityLabel(title)
            } else {
                Text(title)
            }
        }
        .buttonStyle(.orvyaPrimary)
        .disabled(!enabled || runner.isRunning)
        .accessibilityIdentifier(identifier)
    }

    private func send(_ data: Data, name: String) async {
        let svc = ContactsService(client: session.client)
        var received: ContactImportResult?
        let ok = await runner.run { _ in received = try await svc.importCSV(data, fileName: name) }
        guard ok, let r = received else {
            if let error = runner.error { toasts.error(error.fieldMessages["file"] ?? error.userMessage) }
            return
        }
        createdTotal += r.created
        result = r
        rejected = r.rejectedCsv
        if r.errors.isEmpty {
            if r.created > 0 { toasts.success("\(Self.contacts(r.created)).") } else { toasts.info("Nenhum contato foi encontrado na planilha.") }
        } else if r.created > 0 {
            toasts.info("\(Self.contacts(r.created)). \(Self.lines(r.errors.count)). Corrija as linhas rejeitadas e reimporte.")
        } else {
            toasts.error("Nenhum contato foi importado. \(Self.lines(r.errors.count)). Corrija as linhas rejeitadas e reimporte.")
        }
    }
}
