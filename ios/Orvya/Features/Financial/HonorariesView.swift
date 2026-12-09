import OrvyaKit
import SwiftUI

/// Honorários e despesas para quem tem `honoraries.access` (com ou sem o financeiro), no plano `billing`.
struct HonorariesView: View {
    @Environment(SessionStore.self) private var session

    init() {}

    var body: some View {
        let access = session.finAccess
        Group {
            if !access.honoraries {
                FinLockedView(title: "Acesso restrito", message: "Você não tem permissão para acessar honorários e despesas. Solicite ao administrador do escritório.")
            } else if !access.planBilling {
                FinLockedView(title: "Função fora do plano", message: "Esta função não está incluída no plano do escritório.")
            } else {
                FinHonorariesContent(embedded: false)
            }
        }
        .navigationTitle("Honorários")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Conteúdo de Honorários | Despesas (aba Honorários do Financeiro ou tela própria).
struct FinHonorariesContent: View {
    let embedded: Bool

    @Environment(SessionStore.self) private var session
    @State private var tab = "honoraries"
    @State private var summary = FinState<FinBillingSummary>()
    @State private var adding: FinAddKind?
    @State private var reloadToken = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("Honorários", selection: $tab) {
                Text("Honorários").tag("honoraries")
                Text("Despesas").tag("expenses")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .accessibilityIdentifier("financial.honorarios.aba")
            if let s = summary.value, s.isEmpty, reloadToken == 0 {
                OrvyaUnavailableView {
                    Label("Aprimore sua gestão de honorários", systemImage: "briefcase")
                } description: {
                    Text("Lance honorários e despesas, acompanhe o que falta faturar e gere faturas para os clientes.")
                } actions: {
                    if session.finAccess.canWrite { Button("Adicionar honorário") { adding = .honorary }.buttonStyle(.borderedProminent) }
                }
            } else if tab == "honoraries" {
                FinHonorariesList(summary: summary.value, reloadToken: reloadToken) { changed() }
            } else {
                FinExpensesList(summary: summary.value, reloadToken: reloadToken) { changed() }
            }
        }
        .background(Color.orvyaCanvas)
        .toolbar {
            if session.finAccess.canWrite {
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Menu {
                        Button("Honorário") { adding = .honorary }
                        Button("Honorário com % no êxito") { adding = .honorarySuccess }
                        Button("Despesa") { adding = .billingExpense }
                    } label: { Label("Adicionar", systemImage: "plus") }
                        .accessibilityIdentifier("financial.honorarios.novo")
                }.orvyaHeaderTint() }
            }
        }
        .task { await loadSummary() }
        .sheet(item: $adding) { kind in
            switch kind {
            case .honorarySuccess: FinHonoraryFormView(kind: "SUCCESS_PERCENTAGE", editing: nil) { changed() }
            case .billingExpense: FinExpenseFormView(editing: nil) { changed() }
            default: FinHonoraryFormView(kind: "FIXED", editing: nil) { changed() }
            }
        }
    }

    private func changed() {
        reloadToken += 1
        Task { await loadSummary() }
    }

    private func loadSummary() async { await summary.load { try await session.finBilling.summary() } }
}

// MARK: - Honorários

struct FinHonorariesList: View {
    let summary: FinBillingSummary?
    let reloadToken: Int
    var onChange: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var list = FinCursorList<FinHonorary, Int>()
    @State private var q = ""
    @State private var status = ""
    @State private var members: [MemberLookup] = []
    @State private var editing: FinHonorary?
    @State private var deleting: FinHonorary?
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var bulkDelete = false

    private var key: String { "\(q)|\(status)|\(reloadToken)" }

    var body: some View {
        List(selection: $selection) {
            Group {
                Section {
                    FinKpiGrid {
                        FinKpi(label: "Total lançado (bruto)", value: BR.money(summary?.honoraries.gross))
                        FinKpi(label: "Faturado / recebido (líquido)", value: BR.money(summary?.honoraries.billedReceivedNet), tone: .success)
                        FinKpi(label: "A faturar (líquido)", value: BR.money(summary?.honoraries.toBillNet))
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: OrvyaLayout.margin, bottom: 8, trailing: OrvyaLayout.margin))
                }
                .selectionDisabled()
                if !list.loadedOnce && list.loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                } else if let error = list.error, list.items.isEmpty {
                    ErrorStateView(error: error) { await list.reload() }
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                } else if list.items.isEmpty {
                    EmptyStateView(title: "Nenhum honorário encontrado", systemImage: "briefcase")
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                } else {
                    Section("\(list.total ?? list.items.count) \((list.total ?? list.items.count) == 1 ? "honorário" : "honorários")") {
                        ForEach(list.items) { h in
                            // Na seleção em lote, a linha sem o botão (como em Configurações › Acesso): o toque marca a
                            // linha em vez de abrir a edição.
                            Group {
                                if editMode.isEditing {
                                    FinHonoraryRow(honorary: h, responsible: name(h.responsibleId))
                                } else {
                                    Button { editing = h } label: { FinHonoraryRow(honorary: h, responsible: name(h.responsibleId)) }
                                        .foregroundStyle(Color.orvyaInk)
                                }
                            }
                                .tag(h.id)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    if session.finAccess.canWrite && h.isEditable {
                                        Button(role: .destructive) { deleting = h } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                    }
                                }
                                .contextMenu {
                                    Button { editing = h } label: { Label(h.isEditable ? "Editar" : "Ver", systemImage: h.isEditable ? OrvyaIcon.edit : "eye") }
                                    if session.finAccess.canWrite && h.isEditable {
                                        Button(role: .destructive) { deleting = h } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                                    }
                                }
                                .task { await list.loadMore(after: h) }
                        }
                        if list.loadingMore { ProgressView() }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("financial.honorarios.lista")
        .environment(\.editMode, $editMode)
        .orvyaSearch(text: $q, prompt: "Buscar honorários")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) { Group {
                if editMode.isEditing {
                    // A seleção termina pelo topo (antes, só reabrindo o menu de filtros).
                    Button("OK") {
                        editMode = .inactive
                        selection = []
                    }
                    .accessibilityIdentifier("financial.honorarios.selecaoFim")
                } else {
                    // Sem os filtros de status (saíram do Financeiro em 30/11/2026, decisão do dono do produto).
                    if session.finAccess.canWrite && !list.items.isEmpty {
                        Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                    }
                }
            }.orvyaHeaderTint() }
        }
        .orvyaBottomInset {
            if editMode.isEditing {
                let allSelected = !list.items.isEmpty && selection.count >= list.items.count
                SelectionBottomBar {
                    Button(allSelected ? "Limpar seleção" : "Selecionar todos") {
                        selection = allSelected ? [] : Set(list.items.map(\.id))
                    }
                    .disabled(list.items.isEmpty)
                    Spacer()
                    Button("Excluir honorários (\(selection.count))", role: .destructive) { bulkDelete = true }.disabled(selection.isEmpty)
                }
            }
        }
        .task(id: key) {
            if !q.isEmpty { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard !Task.isCancelled else { return }
            await reload()
        }
        .task { if members.isEmpty { members = (try? await LookupService(client: session.client).members()) ?? [] } }
        .refreshable { await reload(); onChange() }
        .sheet(item: $editing) { h in
            FinHonoraryFormView(kind: h.kind, editing: h) { onChange() }
        }
        .confirmDelete("Deseja excluir este honorário?", message: deleting?.description, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let h = deleting { Task { await remove([h]) } }
        }
        .confirmDelete("Excluir os honorários selecionados?", message: "Somente honorários a faturar ou aguardando êxito são excluídos.", isPresented: $bulkDelete) {
            Task { await remove(list.items.filter { selection.contains($0.id) }) }
        }
    }

    private func name(_ id: String) -> String { members.first { $0.userId == id }?.name ?? "" }

    private func reload() async {
        let svc = session.finBilling
        let f = FinBillingFilters(q: q, status: status.isEmpty ? [] : [status])
        list.fetch = { cursor in
            let page = try await svc.honoraries(f, cursor: cursor)
            return (page, nil)
        }
        selection = []
        await list.reload()
    }

    private func remove(_ rows: [FinHonorary]) async {
        let targets = rows.filter(\.isEditable)
        guard !targets.isEmpty else {
            toasts.error("Honorário faturado não pode ser excluído. Cancele a fatura antes.")
            return
        }
        var ok = 0
        var firstError: Error?
        for h in targets {
            do {
                try await session.finBilling.deleteHonorary(h.id)
                list.remove(h.id)
                ok += 1
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError, ok == 0 {
            toasts.error(firstError)
        } else if ok < targets.count {
            toasts.error("\(ok) de \(targets.count) honorários excluídos. \((firstError as? APIError)?.userMessage ?? "")")
        } else {
            toasts.success(ok == 1 ? "O honorário foi excluído." : "\(ok) honorários excluídos.")
        }
        editMode = .inactive
        selection = []
        onChange()
    }
}

struct FinHonoraryRow: View {
    let honorary: FinHonorary
    let responsible: String

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(honorary.description).font(.orvya(.body, weight: .medium)).lineLimit(2)
                if honorary.isSuccess, let pct = honorary.successPct {
                    Text("\(FinFormat.numberInput(Decimal(finAPI: pct).finDouble))% no êxito").font(.orvya(.caption)).foregroundStyle(.secondary)
                }
                Text([honorary.matter?.label ?? honorary.consultation?.label, honorary.client?.label, responsible.isEmpty ? nil : responsible]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(2)
                StatusBadge(text: honorary.statusLabel, tone: .finBilling(honorary.status))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(honorary.value.map { BR.money($0) } ?? "—").font(.orvya(.body).monospacedDigit())
                if let d = honorary.dueDate { Text(BR.date(d)).font(.orvya(.caption)).foregroundStyle(.secondary) }
                if let r = honorary.receivedValue { Text("Recebido \(BR.money(r))").font(.orvya(.caption2)).foregroundStyle(Color.statusSuccess) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Despesas e adiantamentos

struct FinExpensesList: View {
    let summary: FinBillingSummary?
    let reloadToken: Int
    var onChange: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var list = FinCursorList<FinExpense, Int>()
    @State private var kind = "CLIENT_EXPENSE"
    @State private var q = ""
    @State private var status = ""
    @State private var members: [MemberLookup] = []
    @State private var editing: FinExpense?
    @State private var deleting: FinExpense?

    private var key: String { "\(kind)|\(q)|\(status)|\(reloadToken)" }
    private var advance: Bool { kind == "ADVANCE" }

    var body: some View {
        List {
            Group {
                Section {
                    Picker("Despesas ou adiantamentos", selection: $kind) {
                        Text("Despesas").tag("CLIENT_EXPENSE")
                        Text("Adiantamentos").tag("ADVANCE")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { _, _ in status = "" }
                }
                // Indicadores em seção própria, como em Lançamentos e Cobranças: a cápsula do seletor fecha embaixo.
                Section {
                    FinKpiGrid {
                        if advance {
                            FinKpi(label: "Total adiantado", value: BR.money(summary?.advances.advanced))
                            FinKpi(label: "Total utilizado", value: BR.money(summary?.advances.used))
                            FinKpi(label: "Saldo", value: BR.money(summary?.advances.balance), tone: FinFormat.isNegative(summary?.advances.balance) ? .danger : .success)
                        } else {
                            FinKpi(label: "Total reembolsado", value: BR.money(summary?.expenses.reimbursed), tone: .success)
                            FinKpi(label: "Total a reembolsar", value: BR.money(summary?.expenses.toReimburse))
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                }
                if !list.loadedOnce && list.loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                } else if let error = list.error, list.items.isEmpty {
                    ErrorStateView(error: error) { await list.reload() }
                        .listRowBackground(Color.clear)
                } else if list.items.isEmpty {
                    EmptyStateView(title: advance ? "Nenhum adiantamento encontrado" : "Nenhuma despesa encontrada", systemImage: "creditcard")
                        .listRowBackground(Color.clear)
                } else {
                    Section("\(list.total ?? list.items.count) \(advance ? ((list.total ?? list.items.count) == 1 ? "adiantamento" : "adiantamentos") : ((list.total ?? list.items.count) == 1 ? "despesa" : "despesas"))") {
                        ForEach(list.items) { e in
                            Button { editing = e } label: { FinExpenseRow(expense: e, responsible: members.first { $0.userId == e.responsibleId }?.name ?? "") }
                                .foregroundStyle(Color.orvyaInk)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    if session.finAccess.canWrite && e.isEditable {
                                        Button(role: .destructive) { deleting = e } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                    }
                                }
                                .contextMenu {
                                    Button { editing = e } label: { Label(e.isEditable ? "Editar" : "Ver", systemImage: e.isEditable ? OrvyaIcon.edit : "eye") }
                                    if session.finAccess.canWrite && e.isEditable {
                                        Button(role: .destructive) { deleting = e } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                                    }
                                }
                                .task { await list.loadMore(after: e) }
                        }
                        if list.loadingMore { ProgressView() }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("financial.despesas.lista")
        .orvyaSearch(text: $q, prompt: advance ? "Buscar adiantamentos" : "Buscar despesas")
        .task(id: key) {
            if !q.isEmpty { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard !Task.isCancelled else { return }
            await reload()
        }
        .task { if members.isEmpty { members = (try? await LookupService(client: session.client).members()) ?? [] } }
        .refreshable { await reload(); onChange() }
        .sheet(item: $editing) { e in FinExpenseFormView(editing: e) { onChange() } }
        .confirmDelete(advance ? "Deseja excluir este adiantamento?" : "Deseja excluir esta despesa?", message: deleting?.description,
                       isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let e = deleting { Task { await remove(e) } }
        }
    }

    private func reload() async {
        let svc = session.finBilling
        let f = FinBillingFilters(q: q, status: status.isEmpty ? [] : [status], kind: kind)
        list.fetch = { cursor in
            let page = try await svc.expenses(f, cursor: cursor)
            return (page, nil)
        }
        await list.reload()
    }

    private func remove(_ e: FinExpense) async {
        do {
            try await session.finBilling.deleteExpense(e.id)
            list.remove(e.id)
            toasts.success(e.isAdvance ? "O adiantamento foi excluído." : "A despesa foi excluída.")
            onChange()
        } catch {
            toasts.error(error)
        }
    }
}

struct FinExpenseRow: View {
    let expense: FinExpense
    let responsible: String

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(expense.description).font(.orvya(.body, weight: .medium)).lineLimit(2)
                    if !(expense.attachments ?? []).isEmpty {
                        Image(systemName: "paperclip").font(.orvya(.caption)).accessibilityLabel("\(expense.attachments?.count ?? 0) anexo(s)")
                    }
                }
                Text([expense.matter?.label ?? expense.consultation?.label, expense.client?.label, responsible.isEmpty ? nil : responsible]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(2)
                StatusBadge(text: expense.statusLabel, tone: .finBilling(expense.status))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(BR.money(expense.value)).font(.orvya(.body).monospacedDigit())
                Text(BR.date(expense.date)).font(.orvya(.caption)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Formulários

/// Vínculos comuns: processo ou atendimento, cliente e responsável (`LinkFields` do web).
struct FinBillingLinkFields: View {
    @Binding var link: SuggestOption?
    @Binding var client: SuggestOption?
    @Binding var responsibleId: String
    let members: [MemberLookup]
    let runner: ActionRunner
    var linkRequired: Bool

    @Environment(SessionStore.self) private var session

    var body: some View {
        Section {
            EntityPicker(title: linkRequired ? "Processo ou atendimento*" : "Processo ou atendimento", type: .matterOrConsultation, selection: $link,
                         placeholder: "Encontre processo ou atendimento")
            FieldErrorText(message: runner.message(for: "matterId") ?? runner.message(for: "consultationId"))
            EntityPicker(title: "Cliente*", type: .contact, selection: $client, placeholder: "Digite o nome do cliente")
            FieldErrorText(message: runner.message(for: "clientId"))
            FinMemberPicker(title: "Responsável", members: members, selection: $responsibleId, fallbackName: session.finAccess.userName)
            FieldErrorText(message: runner.message(for: "responsibleId"))
        }
    }

    static func ids(_ link: SuggestOption?) -> (matterId: String?, consultationId: String?) {
        guard let link else { return (nil, nil) }
        return link.kind == "CONSULTATION" ? (nil, link.id) : (link.id, nil)
    }

    static func option(matter: FinRef?, consultation: FinRef?, matterId: String?, consultationId: String?) -> SuggestOption? {
        if let id = matterId { return SuggestOption(id: id, label: matter?.label ?? "Processo", kind: "MATTER") }
        if let id = consultationId { return SuggestOption(id: id, label: consultation?.label ?? "Atendimento", kind: "CONSULTATION") }
        return nil
    }
}

/// Honorário (linhas com vencimento, valor e "Repetir mensalmente") ou honorário com % no êxito.
struct FinHonoraryFormView: View {
    let kind: String
    let editing: FinHonorary?
    var onSaved: () -> Void

    struct Row: Identifiable {
        let id = UUID()
        var dueDate: LocalDate
        var value = ""
        var description = ""
        var recurring = false
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var link: SuggestOption?
    @State private var client: SuggestOption?
    @State private var responsibleId = ""
    @State private var members: [MemberLookup] = []
    @State private var rows: [Row] = [Row(dueDate: .today)]
    @State private var addCount = 1
    @State private var pct = ""
    @State private var alertOnClose = false
    @State private var successDescription = ""
    @State private var hydrated = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário (vínculos, êxito e o conteúdo das linhas), para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let options: [String?]
        let texts: [String]
        let alertOnClose: Bool
        let rowDates: [LocalDate]
        let rowTexts: [[String]]
        let rowFlags: [Bool]
    }

    private var snapshot: Snapshot {
        Snapshot(options: [link?.id, client?.id], texts: [responsibleId, pct, successDescription], alertOnClose: alertOnClose,
                 rowDates: rows.map(\.dueDate), rowTexts: rows.map { [$0.value, $0.description] }, rowFlags: rows.map(\.recurring))
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    private var success: Bool { kind == "SUCCESS_PERCENTAGE" }
    private var locked: Bool { editing.map { !$0.isEditable } ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if locked {
                        Section { BannerView(text: "Honorário já faturado não pode ser alterado. Cancele a fatura antes.", tone: .warning, systemImage: "lock") }
                    }
                    FinFormError(runner: runner)
                    FinBillingLinkFields(link: $link, client: $client, responsibleId: $responsibleId, members: members, runner: runner, linkRequired: true)
                    if success {
                        Section {
                            FinPercentField(title: "% de honorário", text: $pct, error: runner.message(for: "successPct"))
                            Toggle("Alertar ao encerrar o processo", isOn: $alertOnClose)
                            TextField("Descrição", text: $successDescription, prompt: Text("Ex.: 20% do proveito econômico obtido"), axis: .vertical)
                                .lineLimit(2...5)
                                .accessibilityIdentifier("financial.descricao")
                            FieldErrorText(message: runner.message(for: "description"))
                        }
                    } else {
                        ForEach($rows) { $row in
                            let i = rows.firstIndex { $0.id == row.id } ?? 0
                            Section {
                                DatePicker("Vencimento", selection: $row.dueDate.finDate, displayedComponents: .date)
                                FieldErrorText(message: err(i, "dueDate"))
                                FinMoneyField(title: "Valor", text: $row.value, error: err(i, "value"))
                                TextField("Descrição", text: $row.description, prompt: Text("Ex.: Honorários iniciais"))
                                    .accessibilityIdentifier("financial.descricao")
                                FieldErrorText(message: err(i, "description"))
                                if editing == nil { Toggle("Repetir mensalmente", isOn: $row.recurring) }
                                if rows.count > 1 {
                                    Button("Remover linha", role: .destructive) { rows.removeAll { $0.id == row.id } }
                                }
                            } header: {
                                if rows.count > 1 { Text("Linha \(i + 1)") }
                            }
                        }
                        if editing == nil {
                            Section {
                                Stepper("\(addCount) \(addCount == 1 ? "linha" : "linhas")", value: $addCount, in: 1...20)
                                Button { addRows() } label: { Label("Adicionar linhas", systemImage: "plus") }
                                    .orvyaAddField()
                                    .disabled(rows.count >= 60)
                                FieldErrorText(message: runner.message(for: "items"))
                            } footer: {
                                if rows.contains(where: \.recurring) { Text("Linhas com \"Repetir mensalmente\" geram 12 parcelas mensais.") }
                            }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(saveTitle, isEnabled: !locked && !session.finAccess.readOnly, isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await save() }
            }
            .task {
                hydrate()
                baseline.capture(snapshot)
                if members.isEmpty { members = (try? await LookupService(client: session.client).members()) ?? [] }
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private var title: String {
        if success { return editing == nil ? "Honorário de êxito" : "Editar honorário de êxito" }
        return editing == nil ? "Adicionar honorário" : "Editar honorário"
    }

    /// Botão de baixo: "Adicionar honorário" (ou "honorários", com várias linhas) na criação e "Salvar" na edição.
    private var saveTitle: String {
        if editing != nil { return "Salvar" }
        return !success && rows.count > 1 ? "Adicionar honorários" : "Adicionar honorário"
    }

    private func err(_ i: Int, _ field: String) -> String? {
        runner.message(for: "items.\(i).\(field)") ?? (editing != nil ? runner.message(for: field) : nil)
    }

    private func addRows() {
        let today = session.finAccess.today
        let n = min(addCount, 60 - rows.count)
        guard n > 0 else { return }
        rows += (0..<n).map { _ in Row(dueDate: today) }
    }

    private func hydrate() {
        guard !hydrated else { return }
        hydrated = true
        let today = session.finAccess.today
        responsibleId = session.finAccess.userId
        rows = [Row(dueDate: today)]
        guard let h = editing else { return }
        link = FinBillingLinkFields.option(matter: h.matter, consultation: h.consultation, matterId: h.matterId, consultationId: h.consultationId)
        client = h.client.map { SuggestOption(id: $0.id, label: $0.label) } ?? SuggestOption(id: h.clientId, label: "Cliente")
        responsibleId = h.responsibleId
        if success {
            pct = h.successPct.map { FinFormat.numberInput(Decimal(finAPI: $0).finDouble) } ?? ""
            alertOnClose = h.alertOnClose ?? false
            successDescription = h.description
        } else {
            rows = [Row(dueDate: h.dueDate ?? today, value: FinFormat.input(h.value), description: h.description, recurring: h.recurringMonthly ?? false)]
        }
    }

    private func save() async {
        let ids = FinBillingLinkFields.ids(link)
        let links = FinBillingLinks(matterId: ids.matterId, consultationId: ids.consultationId, clientId: client?.id ?? "", responsibleId: responsibleId)
        let svc = session.finBilling
        let pctValue = pct.isEmpty ? nil : FinFormat.number(pct)
        let ok = await runner.run { _ in
            if let h = editing {
                if success {
                    _ = try await svc.updateHonorary(h.id, FinHonoraryUpdateInput(description: successDescription, successPct: pctValue, alertOnClose: alertOnClose, links: links))
                } else {
                    let r = rows[0]
                    _ = try await svc.updateHonorary(h.id, FinHonoraryUpdateInput(dueDate: r.dueDate, value: FinFormat.api(r.value) ?? "", description: r.description, links: links))
                }
            } else if success {
                _ = try await svc.createHonoraries(FinHonoraryCreateInput(kind: "SUCCESS_PERCENTAGE", successPct: pctValue, alertOnClose: alertOnClose,
                                                                          description: successDescription.nilIfBlank, links: links))
            } else {
                let items = rows.map { FinHonoraryRowInput(dueDate: $0.dueDate, value: FinFormat.api($0.value) ?? "", description: $0.description, recurringMonthly: $0.recurring) }
                _ = try await svc.createHonoraries(FinHonoraryCreateInput(kind: "FIXED", items: items, links: links))
            }
        }
        guard ok else { return }
        toasts.success("O honorário foi salvo.")
        onSaved()
        dismiss()
    }
}

/// Despesa ou adiantamento: linhas com data, valor, descrição e anexos (comprovantes) por linha.
struct FinExpenseFormView: View {
    let editing: FinExpense?
    var onSaved: () -> Void

    struct Row: Identifiable {
        let id = UUID()
        var date: LocalDate
        var value = ""
        var description = ""
        var files: [PickedFile] = []
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var kind = "CLIENT_EXPENSE"
    @State private var link: SuggestOption?
    @State private var client: SuggestOption?
    @State private var responsibleId = ""
    @State private var members: [MemberLookup] = []
    @State private var rows: [Row] = [Row(date: .today)]
    @State private var addCount = 1
    @State private var existing: [FinAttachment] = []
    @State private var savedData = false
    @State private var attachmentPending = false
    @State private var removing: FinAttachment?
    @State private var previewer = FilePreviewer()
    @State private var hydrated = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário (tipo, vínculos, linhas e anexos escolhidos), para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let options: [String?]
        let texts: [String]
        let rowDates: [LocalDate]
        let rowTexts: [[String]]
        let rowFiles: [[UUID]]
    }

    private var snapshot: Snapshot {
        Snapshot(options: [link?.id, client?.id], texts: [kind, responsibleId], rowDates: rows.map(\.date),
                 rowTexts: rows.map { [$0.value, $0.description] }, rowFiles: rows.map { $0.files.map(\.id) })
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    private var locked: Bool { editing.map { !$0.isEditable } ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if locked {
                        Section { BannerView(text: "Despesa já faturada não pode ser alterada. Cancele a fatura antes.", tone: .warning, systemImage: "lock") }
                    }
                    if attachmentPending {
                        Section { BannerView(text: "Os dados da despesa foram salvos, mas o envio dos anexos falhou. Salvar tenta enviar os anexos de novo.") }
                    }
                    FinFormError(runner: runner)
                    Section {
                        Picker("Tipo de despesa", selection: $kind) {
                            Text("Despesa").tag("CLIENT_EXPENSE")
                            Text("Adiantamento").tag("ADVANCE")
                        }
                        .pickerStyle(.segmented)
                    }
                    FinBillingLinkFields(link: $link, client: $client, responsibleId: $responsibleId, members: members, runner: runner, linkRequired: false)
                    ForEach($rows) { $row in
                        let i = rows.firstIndex { $0.id == row.id } ?? 0
                        Section {
                            DatePicker("Data", selection: $row.date.finDate, displayedComponents: .date)
                            FieldErrorText(message: err(i, "date"))
                            FinMoneyField(title: "Valor", text: $row.value, error: err(i, "value"))
                            TextField("Descrição", text: $row.description, prompt: Text(kind == "ADVANCE" ? "Ex.: Adiantamento para custas" : "Ex.: Custas iniciais"))
                                .accessibilityIdentifier("financial.descricao")
                            FieldErrorText(message: err(i, "description"))
                            if i == 0 && !existing.isEmpty {
                                ForEach(existing, id: \.index) { a in
                                    Button {
                                        if let id = editing?.id {
                                            Task { await previewer.open({ try await session.finBilling.downloadExpenseAttachment(id, index: a.index, name: a.name) }, toasts: toasts) }
                                        }
                                    } label: { Label(a.name, systemImage: "paperclip") }
                                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                            if !locked { Button(role: .destructive) { removing = a } label: { Label("Remover", systemImage: OrvyaIcon.delete) } }
                                        }
                                }
                            }
                            PickedFilesList(files: $row.files)
                            if !locked { AttachmentPicker(files: $row.files, label: "Carregar documento (comprovante)") }
                            if rows.count > 1 {
                                Button("Remover linha", role: .destructive) { rows.removeAll { $0.id == row.id } }
                            }
                        } header: {
                            if rows.count > 1 { Text("Linha \(i + 1)") }
                        }
                    }
                    if editing == nil {
                        Section {
                            Stepper("\(addCount) \(addCount == 1 ? "linha" : "linhas")", value: $addCount, in: 1...20)
                            Button { addRows() } label: { Label("Adicionar linhas", systemImage: "plus") }
                                .orvyaAddField()
                                .disabled(rows.count >= 60)
                            FieldErrorText(message: runner.message(for: "items"))
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editing == nil ? "Adicionar despesa" : "Editar despesa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction(editing != nil ? "Salvar" : (kind == "ADVANCE" ? "Adicionar adiantamento" : "Adicionar despesa"),
                               isEnabled: !locked && !session.finAccess.readOnly, isLoading: runner.isRunning, identifier: "financial.salvar") {
                Task { await save() }
            }
            .filePreview(previewer)
            .confirmationDialog("Remover anexo?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { a in
                Button("Remover", role: .destructive) { Task { await removeAttachment(a) } }
                Button("Cancelar", role: .cancel) {}
            } message: { a in Text(a.name) }
            .task {
                hydrate()
                baseline.capture(snapshot)
                if members.isEmpty { members = (try? await LookupService(client: session.client).members()) ?? [] }
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func err(_ i: Int, _ field: String) -> String? {
        runner.message(for: "items.\(i).\(field)") ?? (editing != nil ? runner.message(for: field) : nil)
    }

    private func addRows() {
        let today = session.finAccess.today
        let n = min(addCount, 60 - rows.count)
        guard n > 0 else { return }
        rows += (0..<n).map { _ in Row(date: today) }
    }

    private func hydrate() {
        guard !hydrated else { return }
        hydrated = true
        let today = session.finAccess.today
        responsibleId = session.finAccess.userId
        rows = [Row(date: today)]
        guard let e = editing else { return }
        kind = e.kind
        link = FinBillingLinkFields.option(matter: e.matter, consultation: e.consultation, matterId: e.matterId, consultationId: e.consultationId)
        client = e.client.map { SuggestOption(id: $0.id, label: $0.label) } ?? SuggestOption(id: e.clientId, label: "Cliente")
        responsibleId = e.responsibleId
        rows = [Row(date: e.date, value: FinFormat.input(e.value), description: e.description)]
        existing = e.attachments ?? []
    }

    private func save() async {
        let ids = FinBillingLinkFields.ids(link)
        let links = FinBillingLinks(matterId: ids.matterId, consultationId: ids.consultationId, clientId: client?.id ?? "", responsibleId: responsibleId)
        let svc = session.finBilling
        let currentRows = rows
        let alreadySaved = savedData
        var uploadFailed = false
        let ok = await runner.run { _ in
            if let e = editing {
                let r = currentRows[0]
                if !alreadySaved {
                    _ = try await svc.updateExpense(e.id, FinExpenseUpdateInput(kind: kind, date: r.date, value: FinFormat.api(r.value) ?? "", description: r.description, links: links))
                }
                if !r.files.isEmpty {
                    do {
                        _ = try await svc.addExpenseAttachments(e.id, files: r.files.map(\.finUpload))
                    } catch {
                        uploadFailed = true
                        throw error
                    }
                }
            } else {
                let items = currentRows.map { FinExpenseRowInput(date: $0.date, value: FinFormat.api($0.value) ?? "", description: $0.description) }
                var byRow: [Int: [FinUpload]] = [:]
                for (i, r) in currentRows.enumerated() where !r.files.isEmpty { byRow[i] = r.files.map(\.finUpload) }
                _ = try await svc.createExpenses(FinExpenseCreateInput(kind: kind, items: items, links: links), filesByRow: byRow)
            }
        }
        if uploadFailed {
            savedData = true
            attachmentPending = true
            toasts.error("Os dados da despesa foram salvos, mas o envio dos anexos falhou.")
            onSaved()
            return
        }
        guard ok else { return }
        toasts.success(kind == "ADVANCE" ? "O adiantamento foi salvo." : "A despesa foi salva.")
        onSaved()
        dismiss()
    }

    private func removeAttachment(_ a: FinAttachment) async {
        guard let id = editing?.id else { return }
        do {
            let updated = try await session.finBilling.deleteExpenseAttachment(id, index: a.index, attachmentId: a.id)
            existing = updated.attachments ?? []
            toasts.success("Anexo removido.")
        } catch {
            toasts.error(error)
        }
    }
}
