import OrvyaKit
import SwiftUI

// Cálculo de débitos salvo (rota /app/calculos/{id}): resultado, memória de cálculo (planilha em cartões), parâmetros
// e parcelas, vínculos com processo e pessoa, e as ações (editar, calcular, PDF, salvar em Documentos, duplicar,
// excluir).

struct CalculationDetailScreen: View {
    let id: String
    @Environment(SessionStore.self) private var session
    @State private var model: CalcsDetailModel?

    init(id: String) {
        self.id = id
    }

    var body: some View {
        Group {
            if session.me?.feature("calculations") == false {
                CalcsPlanUnavailable(message: "Seu plano não inclui Cálculos.")
            } else if let model {
                CalcsDetailContent(model: model)
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .navigationTitle("Cálculo de débitos")
        .navigationBarTitleDisplayMode(.inline)
        .task { if model == nil { model = CalcsDetailModel(id: id, client: session.client) } }
    }
}

@MainActor
@Observable
final class CalcsDetailModel {
    let id: String
    let service: CalculationsService
    let loader: Loader<CalcDetail>
    let runner = ActionRunner()

    init(id: String, client: APIClient) {
        self.id = id
        let service = CalculationsService(client: client)
        self.service = service
        loader = Loader { try await service.get(id) }
    }
}

private enum CalcsDetailTab: Hashable { case result, memory, data }

private struct CalcsDetailContent: View {
    let model: CalcsDetailModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var tab: CalcsDetailTab = .result
    @State private var editing: CalcDetail?
    @State private var confirmDelete = false
    @State private var previewer = FilePreviewer()

    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        OAsyncContent(model.loader) { detail in
            content(detail)
        }
        .toolbar { toolbar }
        .filePreview(previewer)
        .sheet(item: $editing) { detail in
            CalcsDebtEditorSheet(existing: detail) { _ in Task { await model.loader.load() } }
        }
        .confirmationDialog("Excluir cálculo?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { Task { await delete() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("As parcelas e os resultados salvos serão excluídos.")
        }
        .overlay {
            if model.runner.isRunning {
                ProgressView().padding(OSpace.xl).background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface))
            }
        }
        .onChange(of: ChangeFeed.shared.version(for: .calculations)) { _, _ in Task { await model.loader.load() } }
    }

    private func content(_ detail: CalcDetail) -> some View {
        let sheet = detail.lastResult.map { CalcSheetBuilder.build(input: $0.input, result: $0.result, computedAt: $0.computedAt) }
        return ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                CalcsDetailHeader(detail: detail, sheet: sheet, editable: canEdit(detail),
                                  onEdit: { editing = detail }, onRun: { Task { await run() } }, onPdf: { Task { await openPdf() } })
                notices(detail)
                CalcsDetailLinks(detail: detail)
                OTabs(selection: $tab, tabs: [(CalcsDetailTab.result, "Resultado"), (.memory, "Memória de cálculo"), (.data, "Parâmetros")])
                    .padding(.horizontal, -OSpace.page)
                tabContent(detail, sheet: sheet)
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await model.loader.load() }
        .oScreenBackground(.oCanvas)
        .accessibilityIdentifier("calculations.detalhe")
    }

    @ViewBuilder
    private func notices(_ detail: CalcDetail) -> some View {
        if detail.status == "STALE" {
            OBanner("Os índices foram revisados. Recalcule para usar as séries atuais.", tone: .warning)
        }
        if !detail.canManage {
            OBanner("Só quem criou o cálculo ou um coordenador pode alterá-lo.", tone: .neutral, icon: .lock)
        }
        if let warnings = detail.lastResult?.result.warnings, !warnings.isEmpty {
            OBanner(warnings.map(\.message).joined(separator: "\n"), title: "Atenção", tone: .warning)
        }
    }

    @ViewBuilder
    private func tabContent(_ detail: CalcDetail, sheet: CalcSheet?) -> some View {
        switch tab {
        case .result:
            if let sheet { CalcsResultView(sheet: sheet) } else { notComputed(detail) }
        case .memory:
            if let sheet { CalcsMemoryView(sheet: sheet) } else { notComputed(detail) }
        case .data:
            CalcsParamsView(input: detail.lastResult?.input ?? detail.input, sheet: sheet, current: detail.input)
        }
    }

    private func notComputed(_ detail: CalcDetail) -> some View {
        VStack(spacing: OSpace.md) {
            IconView(.calculator, size: 32).foregroundStyle(Color.oTextMuted)
            Text("Este cálculo ainda não foi calculado").font(.oHeadline).foregroundStyle(Color.oText)
            Text("Use “Calcular” para gerar o resultado e a memória de cálculo.")
                .font(.oSubheadline).foregroundStyle(Color.oTextMuted).multilineTextAlignment(.center)
            if canEdit(detail) {
                OButton("Calcular", icon: .calculator) { Task { await run() } }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, OSpace.xxl)
        .oCard()
    }

    private func canEdit(_ detail: CalcDetail) -> Bool { !readOnly && detail.canManage }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if let detail = model.loader.value {
                Menu {
                    if canEdit(detail) {
                        Button { editing = detail } label: { Label("Editar", icon: .edit) }
                        Button { Task { await run() } } label: { Label(detail.lastResult == nil ? "Calcular" : "Recalcular", icon: .syncAlt) }
                    }
                    if detail.lastResult != nil {
                        Button { Task { await openPdf() } } label: { Label("Baixar PDF", icon: .filePdf) }
                        if !readOnly && session.me?.feature("documents") != false {
                            Button { Task { await saveToDocuments() } } label: { Label("Salvar em Documentos", icon: .folderOpen) }
                        }
                    }
                    if !readOnly {
                        Button { Task { await duplicate() } } label: { Label("Duplicar", icon: .copy) }
                    }
                    if canEdit(detail) {
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Excluir", icon: .trashAlt) }
                    }
                } label: {
                    IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Ações do cálculo")
                .accessibilityIdentifier("calculations.acoes")
            }
        }
    }

    // MARK: Ações

    private func run() async {
        let svc = model.service
        let id = model.id
        let ok = await model.runner.run { _ in _ = try await svc.run(id) }
        if ok {
            toasts.success("Cálculo atualizado.")
            ChangeFeed.shared.bump(.calculations)
            await model.loader.load()
            tab = .result
        } else if let e = model.runner.error {
            toasts.error(e.status == 422 ? "Confira os dados do cálculo: \(e.fieldMessages.values.first ?? e.userMessage)" : e.userMessage)
        }
    }

    private func openPdf() async {
        let svc = model.service
        let id = model.id
        await previewer.open({ try await svc.pdf(id) }, toasts: toasts)
    }

    private func saveToDocuments() async {
        let svc = model.service
        let id = model.id
        var documentId: String?
        let ok = await model.runner.run { _ in documentId = try await svc.savePdf(id) }
        if ok, let documentId {
            toasts.success("PDF salvo em Documentos.")
            ChangeFeed.shared.bump(.documents)
            router.push(.document(id: documentId))
        } else if let e = model.runner.error {
            toasts.error(e)
        }
    }

    private func duplicate() async {
        let svc = model.service
        let id = model.id
        var newId: String?
        let ok = await model.runner.run { _ in newId = try await svc.duplicate(id) }
        if ok, let newId {
            toasts.success("Cálculo duplicado.")
            ChangeFeed.shared.bump(.calculations)
            router.push(.calculation(id: newId))
        } else if let e = model.runner.error {
            toasts.error(e)
        }
    }

    private func delete() async {
        let svc = model.service
        let id = model.id
        let ok = await model.runner.run { _ in try await svc.delete(id) }
        if ok {
            toasts.success("Cálculo excluído.")
            ChangeFeed.shared.bump(.calculations)
            dismiss()
        } else if let e = model.runner.error {
            toasts.error(e)
        }
    }
}

// MARK: - Cabeçalho e vínculos

private struct CalcsDetailHeader: View {
    let detail: CalcDetail
    let sheet: CalcSheet?
    let editable: Bool
    let onEdit: () -> Void
    let onRun: () -> Void
    let onPdf: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            HStack(spacing: 6) {
                OBadge("Atualização judicial", tone: .neutral, style: .outline)
                CalcsStatusBadge(status: detail.status)
            }
            Text(detail.input.description.isEmpty ? "Cálculo sem descrição" : detail.input.description)
                .font(.oTitle)
                .foregroundStyle(Color.oText)
                .fixedSize(horizontal: false, vertical: true)
            Text("Atualizado até \(BR.date(detail.input.updateDate)) · \(CalcCatalog.indexLabel(detail.input.index))")
                .font(.oSubheadline)
                .foregroundStyle(Color.oTextMuted)
            if let summary = detail.lastResult?.result.summary {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total geral").oOverlineText()
                    Text(CalcDecimal.formatBRL(summary.grandTotalDisplay))
                        .font(.inter(24, .semibold, relativeTo: .title))
                        .monospacedDigit()
                        .foregroundStyle(Color.oText)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    if let at = detail.lastResult?.computedAt {
                        Text("Calculado em \(CalcFormat.dateTimeBR(at))").font(.oCaption).foregroundStyle(Color.oTextSubtle)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            buttons
        }
        .oCard()
    }

    /// Ações rápidas em círculos com o rótulo embaixo.
    private var buttons: some View {
        HStack(alignment: .top, spacing: OSpace.sm) {
            if editable {
                CalcsQuickAction(title: "Editar", icon: .edit, action: onEdit)
                    .accessibilityIdentifier("calculations.editar")
                CalcsQuickAction(title: detail.lastResult == nil ? "Calcular" : "Recalcular", icon: .syncAlt, action: onRun)
            }
            if detail.lastResult != nil {
                CalcsQuickAction(title: "PDF", icon: .download, action: onPdf)
                    .accessibilityIdentifier("calculations.pdf")
            }
            Spacer(minLength: 0)
        }
    }
}

private struct CalcsDetailLinks: View {
    let detail: CalcDetail

    var body: some View {
        if detail.matter != nil || detail.contact != nil {
            ORowGroup {
                if let matter = detail.matter {
                    NavigationLink(value: AppRoute.matter(id: matter.id)) {
                        linkRow(icon: .folder, label: "Processo", value: matter.title)
                    }
                    .buttonStyle(.plain)
                }
                if detail.matter != nil && detail.contact != nil { ODivider() }
                if let contact = detail.contact {
                    NavigationLink(value: AppRoute.contact(id: contact.id)) {
                        linkRow(icon: .user, label: "Pessoa", value: contact.name)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func linkRow(icon: OIcon, label: String, value: String) -> some View {
        HStack(spacing: OSpace.md) {
            IconView(icon, size: 16).foregroundStyle(Color.oTextMuted)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                Text(value).font(.oCallout).foregroundStyle(Color.oPrimaryText).lineLimit(2)
            }
            Spacer(minLength: 0)
            OChevron()
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}
