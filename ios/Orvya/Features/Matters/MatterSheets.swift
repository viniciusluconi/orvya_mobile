import OrvyaKit
import SwiftUI

// Folhas menores do processo: resumo do Assistente, apensos, instância atual e recurso/desdobramento.

// MARK: - Resumo do Assistente

/// "Resumir processo" do Assistente (resposta única, usa os créditos do mês): resumo, situação atual, linha do tempo,
/// próximos passos e pontos de atenção.
struct MatterAssistantSummarySheet: View {
    let matterId: String
    let title: String
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var result: CaptainMatterSummary? = nil
    @State private var error: Error? = nil
    @State private var loading = false

    init(matterId: String, title: String) {
        self.matterId = matterId
        self.title = title
    }

    var body: some View {
        NavigationStack {
            Group {
                if let result {
                    content(result)
                } else if let error {
                    OErrorState(error: error) { await run() }
                } else {
                    VStack(spacing: OSpace.md) {
                        IconView(.sparkles, size: 32).foregroundStyle(Color.oCaptain)
                        ProgressView().tint(Color.oCaptain)
                        Text("O Assistente está lendo o processo…").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .oScreenBackground()
            .navigationTitle("Resumo do processo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { OCloseButton { dismiss() } }
                if let result {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            UIPasteboard.general.string = plainText(result)
                            toasts.success("Resumo copiado.")
                        } label: { IconView(.copy, size: 20).foregroundStyle(Color.oText) }
                        .accessibilityLabel("Copiar resumo")
                    }
                }
            }
        }
        .task { if result == nil && !loading { await run() } }
    }

    private func content(_ s: CaptainMatterSummary) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                Text(title).font(.oHeadline).foregroundStyle(Color.oText)
                if !s.result.summary.isEmpty {
                    OSectionCard("Resumo", icon: .alignLeft) { paragraph(s.result.summary) }
                }
                if !s.result.current.isEmpty {
                    OSectionCard("Situação atual", icon: .flag) { paragraph(s.result.current) }
                }
                if !s.result.timeline.isEmpty {
                    OSectionCard("Linha do tempo", icon: .history) {
                        VStack(alignment: .leading, spacing: OSpace.sm) {
                            ForEach(Array(s.result.timeline.enumerated()), id: \.offset) { _, e in
                                HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
                                    Text(e.date.map { BR.date($0) } ?? "—").font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted).monospacedDigit()
                                        .frame(width: 86, alignment: .leading)
                                    Text(e.event).font(.oSubheadline).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                list("Próximos passos", icon: .listOl, items: s.result.nextSteps)
                list("Pontos de atenção", icon: .exclamationTriangle, items: s.result.attention)
                ForEach(Array(s.notes.enumerated()), id: \.offset) { _, note in
                    OBanner(note, tone: .neutral)
                }
                Text("Gerado pelo Assistente. Confira as informações antes de usá-las.")
                    .font(.oCaption)
                    .foregroundStyle(Color.oTextMuted)
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(text).font(.oSubheadline).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }

    @ViewBuilder
    private func list(_ title: String, icon: OIcon, items: [String]) -> some View {
        if !items.isEmpty {
            OSectionCard(title, icon: icon) {
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
                            ODot(color: .oCaptain, size: 6)
                            Text(item).font(.oSubheadline).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func plainText(_ s: CaptainMatterSummary) -> String {
        var parts = [title, s.result.summary, s.result.current]
        if !s.result.nextSteps.isEmpty { parts.append("Próximos passos:\n" + s.result.nextSteps.map { "• \($0)" }.joined(separator: "\n")) }
        if !s.result.attention.isEmpty { parts.append("Pontos de atenção:\n" + s.result.attention.map { "• \($0)" }.joined(separator: "\n")) }
        return parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private func run() async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            result = try await CaptainService(client: session.client).summarizeMatter(id: matterId)
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
}

// MARK: - Apensos

/// "Apensar outro processo a este" (`attachChild`) ou "Apensar este processo a outro".
struct MatterAttachSheet: View {
    let matter: MatterDetail
    let attachChild: Bool
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var target: PickedEntity? = nil
    @State private var runner = ActionRunner()
    @State private var localError: String? = nil

    init(matter: MatterDetail, attachChild: Bool, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.attachChild = attachChild
        self.onSaved = onSaved
    }

    var body: some View {
        OFormSheet(attachChild ? "Apensar processo" : "Apensar a outro processo", confirmTitle: "Apensar", isSaving: runner.isRunning,
                   canConfirm: target != nil, error: localError ?? runner.error?.userMessage) {
            Task { await save() }
        } content: {
            Text(attachChild ? "Escolha o processo que ficará apensado a “\(matter.title)”." : "Escolha o processo principal ao qual “\(matter.title)” ficará apensado.")
                .font(.oSubheadline)
                .foregroundStyle(Color.oTextMuted)
            OEntityField(attachChild ? "Processo a ser apensado" : "Processo principal", type: .matter, selection: $target,
                         placeholder: "Título ou número do processo", required: true, identifier: "matter.attach.target")
        }
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        guard let target else { return }
        guard target.id != matter.id else {
            localError = "Escolha outro processo."
            return
        }
        localError = nil
        let service = MattersService(client: session.client)
        let id = matter.id
        let other = target.id
        let child = attachChild
        let ok = await runner.run { _ in
            if child {
                _ = try await service.attach(id, childId: other)
            } else {
                _ = try await service.attachTo(id, parentId: other)
            }
        }
        guard ok else { return }
        toasts.success("Apenso registrado.")
        onSaved()
        dismiss()
    }
}

// MARK: - Instância atual

struct MatterCurrentInstanceSheet: View {
    let matter: MatterDetail
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var instance: String
    @State private var runner = ActionRunner()

    init(matter: MatterDetail, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.onSaved = onSaved
        _instance = State(initialValue: matter.instance ?? "FIRST")
    }

    var body: some View {
        OFormSheet("Alterar instância atual", isSaving: runner.isRunning, error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            OSelectField("Instância", selection: $instance, options: MatterLabels.instances.map { ($0.value, $0.label) }, required: true)
        }
        .presentationDetents([.medium])
    }

    private func save() async {
        let service = MattersService(client: session.client)
        let id = matter.id
        let value = instance
        let ok = await runner.run { _ in _ = try await service.setCurrentInstance(id, value) }
        guard ok else { return }
        toasts.success("Instância atual alterada.")
        onSaved()
        dismiss()
    }
}

// MARK: - Recurso e desdobramento

/// Recurso ou desdobramento: "Buscar no tribunal" ou "Adicionar manualmente", com a opção de monitorar.
struct MatterInstanceFormSheet: View {
    let matter: MatterDetail
    let kind: String
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var mode = "AUTO"
    @State private var parentId = "ROOT"
    @State private var instance: String
    @State private var court: PickedEntity? = nil
    @State private var searchType = ""
    @State private var cnj = ""
    @State private var monitor = false
    @State private var origins: [MatterInstanceRow] = []
    @State private var rootInstance: String? = nil
    @State private var runner = ActionRunner()
    @State private var localErrors: [String: String] = [:]

    init(matter: MatterDetail, kind: String, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.kind = kind
        self.onSaved = onSaved
        _instance = State(initialValue: kind == "APPEAL" ? "SECOND" : "FIRST")
    }

    private var title: String { kind == "APPEAL" ? "Adicionar recurso" : "Adicionar desdobramento" }

    private var instanceOptions: [(String, String)] {
        MatterLabels.instances
            .filter { kind == "APPEAL" ? ($0.value != "FIRST" && $0.value != "OTHER") : $0.value != "OTHER" }
            .map { ($0.value, $0.label) }
    }

    private var originOptions: [(String, String)] {
        var out: [(String, String)] = [("ROOT", MatterLabels.instance(rootInstance).nilIfBlank ?? "Processo principal")]
        for o in origins {
            out.append((o.id, "\(MatterLabels.instanceKind(o.kind)) · \(MatterLabels.instance(o.instance))\(o.court.map { " (\($0.code))" } ?? "")"))
        }
        return out
    }

    private var noSlots: Bool {
        guard let plan = session.me?.plan, let limit = plan.limits.monitoredLawsuits else { return false }
        return Int(limit) - plan.usage.monitoredLawsuits < 1
    }

    var body: some View {
        OFormSheet(title, confirmTitle: "Adicionar", isSaving: runner.isRunning,
                   error: localErrors.isEmpty ? runner.error?.userMessage : APIError.validationMessage) {
            Task { await save() }
        } content: {
            Picker("Modo", selection: $mode) {
                Text("Buscar no tribunal").tag("AUTO")
                Text("Adicionar manualmente").tag("MANUAL")
            }
            .pickerStyle(.segmented)
            Text("Fica vinculado ao processo principal.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            if kind == "INCIDENT" {
                OSelectField("Desdobramento de", selection: $parentId, options: originOptions)
            }
            OSelectField("Instância", selection: $instance, options: instanceOptions, required: true, error: runner.message(for: "instance"))
            OEntityField("Tribunal", type: .court, selection: $court, placeholder: "Selecione o tribunal", required: true,
                         error: localErrors["courtId"] ?? runner.message(for: "courtId"), identifier: "matter.instance.court")
            if mode == "AUTO" {
                OSelectField("Tipo de pesquisa", selection: $searchType,
                             options: [("", "Selecione")] + MatterLabels.courtSearchTypes.map { ($0.value, $0.label) }, required: true,
                             error: localErrors["searchType"] ?? runner.message(for: "searchType"))
            }
            if mode == "MANUAL" || searchType == "CNJ" {
                OTextField("Número do processo (CNJ)", text: Binding(get: { cnj }, set: { cnj = MatterCNJ.mask($0) }),
                           placeholder: "0000000-00.0000.0.00.0000", error: localErrors["cnjNumber"] ?? runner.message(for: "cnjNumber"),
                           keyboard: .numberPad)
            }
            OToggleRow("Monitorar após cadastrar", subtitle: monitorHelp, isOn: $monitor)
        }
        .task {
            if let r = try? await MattersService(client: session.client).instances(matter.id) {
                origins = r.items
                rootInstance = r.root.instance
            }
        }
    }

    private var monitorHelp: String {
        if noSlots { return "Não há vagas para novos monitoramentos. Você ainda pode consultar e cadastrar." }
        return "A consulta não consome vagas. Monitorar um CNJ ainda não monitorado usa uma vaga."
    }

    private func save() async {
        var errs: [String: String] = [:]
        if court == nil { errs["courtId"] = "Selecione o tribunal" }
        if mode == "AUTO", searchType.isEmpty { errs["searchType"] = "Selecione o tipo de pesquisa" }
        if mode == "AUTO", searchType == "CNJ", MatterCNJ.digits(cnj).count != 20 { errs["cnjNumber"] = "Número CNJ inválido" }
        localErrors = errs
        guard errs.isEmpty, let court else { return }
        let input = MatterInstanceInput(kind: kind, mode: mode, parentId: kind == "INCIDENT" && parentId != "ROOT" ? parentId : nil, instance: instance,
                                        courtId: court.id, searchType: searchType.isEmpty ? nil : searchType, cnjNumber: cnj.nilIfBlank, monitor: monitor)
        let service = MattersService(client: session.client)
        let id = matter.id
        var row: MatterInstanceRow?
        let ok = await runner.run { _ in row = try await service.addInstance(id, input) }
        guard ok, let row else { return }
        if monitor && !row.isMonitored {
            toasts.info("Cadastro concluído. O monitoramento ficou desligado porque não há vagas disponíveis.")
        } else if mode == "AUTO" && row.found == false {
            toasts.info("Processo não localizado no tribunal. O vínculo foi registrado com falha de conexão.")
        } else {
            toasts.success(kind == "APPEAL" ? "Recurso adicionado." : "Desdobramento adicionado.")
        }
        if monitor { await session.refresh() }
        onSaved()
        dismiss()
    }
}
