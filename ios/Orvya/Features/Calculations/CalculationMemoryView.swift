import OrvyaKit
import SwiftUI

/// Memória do último cálculo salvo (planilha em cartões no iPhone), com Baixar PDF e Salvar em Documentos.
struct CalculationMemoryView: View {
    let id: String

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: Loader<CalcDetail>?
    @State private var previewer = FilePreviewer()
    @State private var runner = ActionRunner()
    @State private var savedDocumentId: String?
    @State private var showEditor = false
    @State private var expanded: Set<Int> = []

    init(id: String) { self.id = id }

    private var service: CalculationsService { CalculationsService(client: session.client) }

    var body: some View {
        Group {
            switch loader?.state ?? .idle {
            case .idle, .loading:
                LoadingStateView()
            case let .failed(error):
                ErrorStateView(error: error) { await loader?.load() }
            case let .loaded(detail):
                content(detail)
            }
        }
        .navigationTitle("Memória de cálculo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task {
            if loader == nil {
                let svc = service
                let calcId = id
                loader = Loader { try await svc.get(calcId) }
            }
            await loader?.load()
        }
        .refreshable { await loader?.load() }
        .filePreview(previewer)
        .navigationDestination(isPresented: $showEditor) { DebtCalculationEditorView(id: id) }
        .navigationDestination(item: $savedDocumentId) { docId in RouteDestination(route: .document(id: docId)) }
    }

    @ViewBuilder
    private func content(_ detail: CalcDetail) -> some View {
        if let last = detail.lastResult {
            let sheet = CalcSheetBuilder.build(input: last.input, result: last.result, computedAt: last.computedAt)
            List {
                Group {
                    if detail.status == "STALE" {
                        Section {
                            BannerView(text: "Os índices foram revisados. Para usar as séries atuais, edite o cálculo e use “Salvar e calcular”.", tone: .warning)
                        }
                    }
                    Section {
                        if !sheet.description.isEmpty { Text(sheet.description).font(.orvya(.headline)) }
                        ForEach(sheet.headerLines, id: \.self) { line in Text(line).font(.orvya(.subheadline)) }
                    } header: {
                        Text(sheet.title)
                    }
                    if !last.result.warnings.isEmpty {
                        Section("Atenção") {
                            ForEach(Array(last.result.warnings.enumerated()), id: \.offset) { _, w in
                                Label(w.message, systemImage: "exclamationmark.triangle").font(.orvya(.footnote)).foregroundStyle(Color.statusWarning)
                            }
                        }
                    }
                    Section("Parcelas") {
                        ForEach(Array(sheet.vertical.enumerated()), id: \.offset) { index, block in
                            let row = index < sheet.rows.count ? sheet.rows[index] : nil
                            DisclosureGroup(isExpanded: Binding(get: { expanded.contains(index) }, set: { if $0 { expanded.insert(index) } else { expanded.remove(index) } })) {
                                ForEach(block.lines, id: \.self) { line in
                                    LabeledContent(line.label) {
                                        Text("\(line.sign.isEmpty ? "" : line.sign + " ")\(line.value)").monospacedDigit()
                                    }
                                    .font(.orvya(.subheadline))
                                }
                                ForEach(row?.memo ?? [], id: \.self) { memo in
                                    Text(memo).font(.orvya(.caption)).foregroundStyle(.secondary)
                                }
                            } label: {
                                HStack {
                                    Text(block.title).lineLimit(2)
                                    Spacer()
                                    Text(block.lines.last?.value ?? "").monospacedDigit().foregroundStyle(row?.isPayment == true ? Color.statusSuccess : Color.orvyaInk)
                                }
                            }
                        }
                    }
                    Section("Totais") {
                        ForEach(sheet.columns.filter { $0.numeric }, id: \.key) { column in
                            LabeledContent(column.label) { Text(sheet.totals[column.key] ?? "—").monospacedDigit() }
                        }
                    }
                    Section("Resumo") {
                        ForEach(Array(sheet.summary.enumerated()), id: \.offset) { _, line in
                            LabeledContent {
                                Text("\(line.sign.isEmpty ? "" : line.sign + " ")\(line.value)")
                                    .monospacedDigit()
                                    .fontWeight(line.emphasis == "normal" ? .regular : .semibold)
                            } label: {
                                Text(line.label).fontWeight(line.emphasis == "total" ? .bold : .regular)
                            }
                        }
                    }
                    Section {
                        ForEach(sheet.notes, id: \.self) { n in Text(n).font(.orvya(.footnote)).foregroundStyle(.secondary) }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .accessibilityIdentifier("calculations.memoria.lista")
        } else {
            OrvyaUnavailableView {
                Label("Este cálculo ainda não foi calculado", systemImage: "function")
            } description: {
                Text("Use “Salvar e calcular” no cálculo para gerar a memória.")
            } actions: {
                Button("Editar cálculo") { showEditor = true }.buttonStyle(.borderedProminent)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { Group {
            Menu {
                Button { showEditor = true } label: { Label("Editar cálculo", systemImage: OrvyaIcon.edit) }
                if loader?.value?.lastResult != nil {
                    Button { Task { await previewer.open({ try await service.pdf(id) }, toasts: toasts) } } label: {
                        Label("Baixar PDF", systemImage: "arrow.down.doc")
                    }
                    if session.me?.isReadOnly != true {
                        Button { Task { await saveToDocuments() } } label: { Label("Salvar em Documentos", systemImage: "folder.badge.plus") }
                    }
                }
            } label: {
                Label("Ações", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("calculations.memoria.acoes")
        }.orvyaHeaderTint() }
    }

    private func saveToDocuments() async {
        var docId: String?
        let ok = await runner.run { _ in docId = try await service.savePdf(id) }
        if ok, let docId {
            toasts.success("PDF salvo em Documentos.")
            savedDocumentId = docId
        } else if let e = runner.error {
            toasts.error(e)
        }
    }
}
