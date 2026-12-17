import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

extension ContactsUI {
    /// Mesclar contatos (web: `ContactMergePage`): o contato mantido e o valor de cada campo; telefones, e-mails, sites
    /// e endereços se somam e os vínculos passam ao contato mantido.
    struct MergeSheet: View {
        let ids: [String]
        let onMerged: (String) -> Void

        init(ids: [String], onMerged: @escaping (String) -> Void) {
            self.ids = ids
            self.onMerged = onMerged
        }

        @Environment(SessionStore.self) private var session
        @Environment(ToastCenter.self) private var toasts
        @Environment(\.dismiss) private var dismiss

        @State private var contacts: LoadState<[Contact]> = .idle
        @State private var keepId = ""
        @State private var choices: [String: String] = [:]
        @State private var confirm = false
        @State private var runner = ActionRunner()

        var body: some View {
            NavigationStack {
                Group {
                    switch contacts {
                    case .idle, .loading:
                        OLoadingView()
                    case let .failed(error):
                        OErrorState(error: error) { await load() }
                    case let .loaded(list):
                        if list.count < 2 {
                            OEmptyState(icon: .users, title: "Contatos não encontrados",
                                        message: "Algum dos contatos selecionados foi excluído.")
                        } else {
                            form(list)
                        }
                    }
                }
                .oScreenBackground(.oCanvas)
                .navigationTitle("Mesclar contatos")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar") { dismiss() }.foregroundStyle(Color.oTextMuted).disabled(runner.isRunning)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if runner.isRunning {
                            ProgressView()
                        } else {
                            Button("Mesclar") { confirm = true }
                                .font(.inter(16, .semibold))
                                .disabled((contacts.value?.count ?? 0) < 2 || keepId.isEmpty || (session.me?.isReadOnly ?? true))
                                .accessibilityIdentifier("contacts.merge.confirm")
                        }
                    }
                }
                .confirmationDialog("Mesclar contatos", isPresented: $confirm, titleVisibility: .visible) {
                    Button("Mesclar", role: .destructive) { Task { await merge() } }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("Os \(contacts.value?.count ?? 0) contatos serão mesclados em \"\(keepName)\". Esta ação não pode ser desfeita.")
                }
                .task { await load() }
            }
            .interactiveDismissDisabled(runner.isRunning)
        }

        private var keepName: String { contacts.value?.first { $0.id == keepId }?.name ?? "" }

        private func form(_ list: [Contact]) -> some View {
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    OBanner("Processos, atendimentos, documentos, honorários e despesas passam para o contato mantido; os demais são excluídos.")
                    OSectionCard("Contato mantido", icon: .userCheck) {
                        choiceGroup(list.map { (id: $0.id, title: $0.name, subtitle: $0.kindLabel) }, selected: keepId) { keepId = $0 }
                    }
                    ForEach(Array(fields(list).enumerated()), id: \.offset) { _, field in
                        OSectionCard(field.1) {
                            let options = list.map { c -> (id: String, title: String, subtitle: String) in
                                let value = c.mergeDisplay(field.0)
                                return (id: c.id, title: value.isEmpty ? "—" : value, subtitle: c.name)
                            }
                            choiceGroup(options, selected: choices[field.0] ?? keepId) { choices[field.0] = $0 }
                        }
                    }
                    OSectionCard("Telefones e e-mails", icon: .phone) {
                        VStack(alignment: .leading, spacing: OSpace.sm) {
                            ForEach(list) { c in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.name).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                                    Text(c.phones.map(\.number).joined(separator: ", ").nilIfBlank ?? "—").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                                    Text(c.emails.map(\.address).joined(separator: ", ").nilIfBlank ?? "—").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                                }
                                .accessibilityElement(children: .combine)
                            }
                            Text("Telefones, e-mails, sites e endereços de todos se somam no contato mantido.")
                                .font(.oCaption).foregroundStyle(Color.oTextSubtle)
                        }
                    }
                }
                .padding(OSpace.page)
                .oReadableWidth()
            }
            .disabled(runner.isRunning)
        }

        private func fields(_ list: [Contact]) -> [(String, String)] {
            ContactLabels.mergeFields.filter { f in list.contains { !$0.mergeDisplay(f.0).isEmpty } }
        }

        private func choiceGroup(_ options: [(id: String, title: String, subtitle: String)], selected: String,
                                 onSelect: @escaping (String) -> Void) -> some View {
            VStack(spacing: 0) {
                ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                    if index > 0 { ODivider() }
                    Button { onSelect(option.id) } label: {
                        HStack(spacing: OSpace.md) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title).font(.oCallout).foregroundStyle(Color.oText).multilineTextAlignment(.leading)
                                Text(option.subtitle).font(.oCaption).foregroundStyle(Color.oTextMuted)
                            }
                            Spacer(minLength: 0)
                            radio(selected == option.id)
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected == option.id ? .isSelected : [])
                }
            }
        }

        private func radio(_ on: Bool) -> some View {
            ZStack {
                Circle().strokeBorder(on ? Color.oPrimary : Color.oBorder, lineWidth: 1.5)
                if on { Circle().fill(Color.oPrimary).padding(5) }
            }
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
        }

        private func load() async {
            guard ids.count >= 2 else {
                contacts = .loaded([])
                return
            }
            if contacts.value == nil { contacts = .loading }
            let service = ContactsService(client: session.client)
            var loaded: [Contact] = []
            do {
                for id in ids {
                    do {
                        loaded.append(try await service.get(id))
                    } catch let error as APIError where error.isNotFound {
                        continue
                    }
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
            let service = ContactsService(client: session.client)
            var keptId: String?
            let ok = await runner.run { _ in
                keptId = try await service.merge(keepId: keep, mergeIds: others, fieldChoices: fieldChoices).contact.id
            }
            if ok, let keptId {
                toasts.success("Os contatos foram mesclados.")
                ChangeFeed.shared.bump(.contacts)
                dismiss()
                onMerged(keptId)
            } else if let error = runner.error {
                toasts.error(error)
            }
        }
    }

    /// Importar planilha de contatos (CSV, até 5.000 linhas): modelo, envio, linhas rejeitadas e reimportação.
    struct ImportSheet: View {
        init() {}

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

        private static func imported(_ n: Int) -> String { "\(n) \(n == 1 ? "contato importado" : "contatos importados")" }
        private static func lines(_ n: Int) -> String { "\(n) \(n == 1 ? "linha não importada" : "linhas não importadas")" }

        var body: some View {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: OSpace.lg) {
                        if let result {
                            resultView(result)
                        } else {
                            pickView
                        }
                    }
                    .padding(OSpace.page)
                    .oReadableWidth(640)
                }
                .scrollDismissesKeyboard(.interactively)
                .disabled(runner.isRunning)
                .oScreenBackground()
                .navigationTitle("Importar contatos")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { picked in
                    handlePicked(picked)
                }
                .onChange(of: rejected) { _, text in
                    rejectedURL = ContactsUI.writeLocalFile(Data(text.utf8), name: "contatos-rejeitados.csv")
                }
                .task {
                    if templateURL == nil {
                        templateURL = ContactsUI.writeLocalFile(Data(("\u{FEFF}" + ContactImportResult.templateCSV).utf8), name: "modelo-contatos.csv")
                    }
                }
            }
            .interactiveDismissDisabled(runner.isRunning)
        }

        @ToolbarContentBuilder
        private var toolbar: some ToolbarContent {
            ToolbarItem(placement: .cancellationAction) {
                Button(result == nil ? "Cancelar" : "Concluir") { dismiss() }
                    .foregroundStyle(Color.oTextMuted)
                    .disabled(runner.isRunning)
            }
            ToolbarItem(placement: .confirmationAction) {
                if runner.isRunning {
                    ProgressView()
                } else if let result {
                    if !result.errors.isEmpty {
                        Button("Reimportar") { Task { await send(Data(rejected.utf8), name: "contatos-rejeitados.csv") } }
                            .font(.inter(16, .semibold))
                            .disabled(rejected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("contacts.import.resend")
                    }
                } else {
                    Button("Importar") {
                        if let file { Task { await send(file.data, name: file.name) } }
                    }
                    .font(.inter(16, .semibold))
                    .disabled(file == nil || (session.me?.isReadOnly ?? true))
                    .accessibilityIdentifier("contacts.import.send")
                }
            }
        }

        @ViewBuilder
        private var pickView: some View {
            OBanner("Arquivo .csv no formato da planilha modelo, com até 5.000 contatos (nome, tipo, cliente, cpf_cnpj, email, telefone).")
            if let templateURL {
                ShareLink(item: templateURL) {
                    HStack(spacing: 6) {
                        IconView(.download, size: 16)
                        Text("Baixar planilha modelo")
                    }
                }
                .buttonStyle(.o(.outline))
                .accessibilityIdentifier("contacts.import.template")
            }
            OFormSection("Planilha") {
                if let file {
                    HStack(spacing: OSpace.md) {
                        IconTile(icon: .fileCsv, tone: .success)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.name).font(.oCallout).foregroundStyle(Color.oText).lineLimit(1).truncationMode(.middle)
                            Text(BR.fileSize(file.size)).font(.oCaption).foregroundStyle(Color.oTextMuted)
                        }
                        Spacer(minLength: 0)
                    }
                    .oCard(padding: OSpace.md)
                }
                OButton(file == nil ? "Escolher planilha" : "Trocar planilha", icon: .folderOpen, variant: .secondary, fullWidth: true) {
                    showImporter = true
                }
                .accessibilityIdentifier("contacts.import.pick")
            }
        }

        @ViewBuilder
        private func resultView(_ result: ContactImportResult) -> some View {
            OBanner("\(Self.imported(createdTotal)).", tone: result.errors.isEmpty ? .success : .warning)
                .accessibilityIdentifier("contacts.import.created")
            if !result.errors.isEmpty {
                OSectionCard(Self.lines(result.errors.count), icon: .exclamationTriangle) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(result.errors.enumerated()), id: \.offset) { _, e in
                            Text("Linha \(e.line): \(e.message)").font(.oFootnote).foregroundStyle(Color.oDangerText)
                        }
                    }
                }
                OFormSection("Corrigir linhas rejeitadas (CSV)") {
                    OTextArea(nil, text: $rejected, minHeight: 160)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Só estas linhas são reenviadas ao tocar em Reimportar.").font(.oCaption).foregroundStyle(Color.oTextMuted)
                    if let rejectedURL {
                        ShareLink(item: rejectedURL) {
                            HStack(spacing: 6) {
                                IconView(.download, size: 16)
                                Text("Baixar linhas rejeitadas")
                            }
                        }
                        .buttonStyle(.o(.ghost, size: .small))
                    }
                }
            }
        }

        private func handlePicked(_ picked: Result<URL, Error>) {
            switch picked {
            case let .success(url):
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else {
                    toasts.error("Não foi possível ler o arquivo.")
                    return
                }
                guard data.count <= 5 * 1024 * 1024 else {
                    toasts.error("A planilha passa de 5 MB.")
                    return
                }
                file = PickedFile(name: url.lastPathComponent, data: data, mimeType: "text/csv")
            case let .failure(error):
                toasts.error(error)
            }
        }

        private func send(_ data: Data, name: String) async {
            let service = ContactsService(client: session.client)
            var received: ContactImportResult?
            let ok = await runner.run { _ in received = try await service.importCSV(data, fileName: name) }
            guard ok, let r = received else {
                if let error = runner.error { toasts.error(error.fieldMessages["file"] ?? error.userMessage) }
                return
            }
            createdTotal += r.created
            result = r
            rejected = r.rejectedCsv
            if r.created > 0 { ChangeFeed.shared.bump(.contacts) }
            if r.errors.isEmpty {
                if r.created > 0 {
                    toasts.success("\(Self.imported(r.created)).")
                } else {
                    toasts.info("Nenhum contato foi encontrado na planilha.")
                }
            } else if r.created > 0 {
                toasts.info("\(Self.imported(r.created)). \(Self.lines(r.errors.count)). Corrija as linhas rejeitadas e reimporte.")
            } else {
                toasts.error("Nenhum contato foi importado. \(Self.lines(r.errors.count)). Corrija as linhas rejeitadas e reimporte.")
            }
        }
    }
}
