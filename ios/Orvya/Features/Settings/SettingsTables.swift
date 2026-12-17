import OrvyaKit
import SwiftUI

/// Configurações › Tabelas: títulos tabelados de tarefas, eventos, prazos e audiências, com a observação padrão.
struct CfgTablesScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var type: TitleItemType = .event
    @State private var items: LoadState<[OfficeTitleItem]> = .idle
    @State private var query = ""
    @State private var form: CfgTitleTarget?
    @State private var confirmDelete: OfficeTitleItem?
    @State private var runner = ActionRunner()

    enum CfgTitleTarget: Identifiable {
        case new
        case edit(OfficeTitleItem)
        var id: String {
            switch self {
            case .new: "new"
            case let .edit(i): i.id
            }
        }
    }

    private var readOnly: Bool { session.me?.isReadOnly == true }

    private var filtered: [OfficeTitleItem] {
        let q = query.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: BR.locale)
        let list = items.value ?? []
        guard !q.isEmpty else { return list }
        return list.filter { $0.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: BR.locale).contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            OTabs(selection: $type, tabs: [(TitleItemType.task, "Tarefas"), (.event, "Eventos"), (.deadline, "Prazos"), (.hearing, "Audiências")])
                .background(Color.oBackground)
            List {
                OSearchField(text: $query, placeholder: "Buscar título")
                    .padding(.horizontal, OSpace.page)
                    .padding(.vertical, OSpace.md)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.oBackground)
                rows
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { await load() }
        }
        .background(Color.oBackground)
        .navigationTitle("Tabelas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { form = .new } label: { IconView(.plus, size: 20) }
                    .disabled(readOnly)
                    .accessibilityLabel("Cadastrar título")
                    .accessibilityIdentifier("settings.tables.add")
            }
        }
        .task(id: type) {
            items = .idle
            await load()
        }
        .sheet(item: $form) { target in
            switch target {
            case .new: CfgTitleItemSheet(type: type, item: nil) { Task { await load() } }
            case let .edit(i): CfgTitleItemSheet(type: type, item: i) { Task { await load() } }
            }
        }
        .confirmationDialog("Excluir item", isPresented: isPresent($confirmDelete), titleVisibility: .visible, presenting: confirmDelete) { i in
            Button("Excluir", role: .destructive) { Task { await remove(i) } }
            Button("Cancelar", role: .cancel) {}
        } message: { i in
            Text("Excluir “\(i.name)” da tabela de \(type.tableLabel.lowercased())? Os títulos das atividades já salvas serão preservados.")
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch items {
        case .idle, .loading:
            OSkeletonList(rows: 5).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await load() }.frame(minHeight: 300).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case .loaded:
            if filtered.isEmpty {
                OEmptyState(icon: .table, title: query.isEmpty ? "Nenhum título cadastrado" : "Nenhum título encontrado",
                            message: query.isEmpty ? "Cadastre os títulos mais usados para agilizar o preenchimento das atividades." : nil)
                    .frame(minHeight: 280).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            }
            ForEach(filtered) { i in
                Button { if !readOnly { form = .edit(i) } } label: {
                    OListRow(i.name, subtitle: i.defaultDescription)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                .listRowBackground(Color.oBackground)
                .listRowSeparatorTint(Color.oBorderSubtle)
                .swipeActions(edge: .trailing) {
                    if !readOnly {
                        Button(role: .destructive) { confirmDelete = i } label: { Label("Excluir", icon: .trashAlt) }
                    }
                }
            }
        }
    }

    private func load() async {
        let t = type
        do {
            let list = try await OfficeAdminService(client: session.client).titleItems(t)
            if t == type { items = .loaded(list) }
        } catch APIError.cancelled {
        } catch {
            if case .loaded = items, (error as? APIError)?.isNetwork == true { return }
            items = .failed(error)
        }
    }

    private func remove(_ i: OfficeTitleItem) async {
        let svc = OfficeAdminService(client: session.client)
        let t = type
        let ok = await runner.acctPerform(toasts, success: "Item excluído.") { _ in try await svc.deleteTitleItem(t, id: i.id) }
        if ok { await load() }
    }
}

/// Cadastrar ou editar um título da tabela.
private struct CfgTitleItemSheet: View {
    let type: TitleItemType
    let item: OfficeTitleItem?
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var note = ""
    @State private var runner = ActionRunner()
    @State private var filled = false

    var body: some View {
        OFormSheet(item == nil ? "Cadastrar \(type.singular.lowercased())" : "Editar item", isSaving: runner.isRunning,
                   canConfirm: !name.trimmingCharacters(in: .whitespaces).isEmpty, error: generalError, onConfirm: { Task { await save() } }) {
            OTextField("Título", text: $name, required: true, help: item == nil ? nil : "As atividades já salvas mantêm o título atual.",
                       error: runner.message(for: "name"), identifier: "settings.title.name")
            OTextArea("Observação padrão", text: $note, placeholder: "Preenchida nas novas atividades deste título", error: runner.message(for: "defaultDescription"))
        }
        .onAppear {
            guard !filled else { return }
            filled = true
            name = item?.name ?? ""
            note = item?.defaultDescription ?? ""
        }
    }

    private var generalError: String? {
        guard let e = runner.error, e.fieldMessages.isEmpty else { return nil }
        return e.userMessage
    }

    private func save() async {
        let svc = OfficeAdminService(client: session.client)
        let t = type
        let n = name
        let d = note
        let id = item?.id
        let ok = await runner.run { _ in
            if let id {
                _ = try await svc.updateTitleItem(t, id: id, name: n, defaultDescription: d)
            } else {
                _ = try await svc.createTitleItem(t, name: n, defaultDescription: d)
            }
        }
        if ok {
            toasts.success(id == nil ? "Item cadastrado." : "Item atualizado.")
            onSaved()
            dismiss()
        }
    }
}

// MARK: - Feriados

/// Configurações › Feriados: os nacionais (calculados) e os forenses, municipais e estaduais do escritório, usados na
/// contagem de prazos.
struct CfgHolidaysScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var holidays: LoadState<[OfficeHoliday]> = .idle
    @State private var adding = false
    @State private var confirmDelete: OfficeHoliday?
    @State private var runner = ActionRunner()

    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        List {
            header
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.oBackground)
            rows
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.oBackground)
        .refreshable { await load() }
        .navigationTitle("Feriados")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { adding = true } label: { IconView(.plus, size: 20) }
                    .disabled(readOnly)
                    .accessibilityLabel("Adicionar feriado")
                    .accessibilityIdentifier("settings.holidays.add")
            }
        }
        .task(id: year) { await load() }
        .sheet(isPresented: $adding) { CfgHolidaySheet(year: year) { Task { await load() } } }
        .confirmationDialog("Excluir feriado", isPresented: isPresent($confirmDelete), titleVisibility: .visible, presenting: confirmDelete) { h in
            Button("Excluir", role: .destructive) { Task { await remove(h) } }
            Button("Cancelar", role: .cancel) {}
        } message: { h in
            Text("\(h.name) (\(BR.date(h.date))) deixa de ser pulado nas novas contagens de prazo.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: OSpace.md) {
                OIconButton(.angleLeft, label: "Ano anterior") { year -= 1 }
                Text(String(year)).font(.oTitle3).foregroundStyle(Color.oText).monospacedDigit()
                OIconButton(.angleRight, label: "Próximo ano") { year += 1 }
                Spacer()
            }
            AcctFootnote("Sem os feriados forenses, municipais e estaduais, a sugestão de prazo só conhece os feriados nacionais.")
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.sm)
    }

    @ViewBuilder
    private var rows: some View {
        switch holidays {
        case .idle, .loading:
            OSkeletonList(rows: 6).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await load() }.frame(minHeight: 300).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .loaded(list):
            if list.isEmpty {
                OEmptyState(icon: .calendar, title: "Nenhum feriado neste ano")
                    .frame(minHeight: 260).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            }
            ForEach(list) { h in
                CfgHolidayRow(holiday: h)
                    .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                    .listRowBackground(Color.oBackground)
                    .listRowSeparatorTint(Color.oBorderSubtle)
                    .swipeActions(edge: .trailing) {
                        if !readOnly, !h.national {
                            Button(role: .destructive) { confirmDelete = h } label: { Label("Excluir", icon: .trashAlt) }
                        }
                    }
            }
        }
    }

    private func load() async {
        let y = year
        do {
            let list = try await OfficeAdminService(client: session.client).holidays(year: y)
            if y == year { holidays = .loaded(list.sorted { $0.date < $1.date }) }
        } catch APIError.cancelled {
        } catch {
            if case .loaded = holidays, (error as? APIError)?.isNetwork == true { return }
            holidays = .failed(error)
        }
    }

    private func remove(_ h: OfficeHoliday) async {
        let svc = OfficeAdminService(client: session.client)
        let ok = await runner.acctPerform(toasts, success: "Feriado excluído.") { _ in try await svc.deleteHoliday(id: h.id) }
        if ok { await load() }
    }
}

private struct CfgHolidayRow: View {
    let holiday: OfficeHoliday

    var body: some View {
        let h = holiday
        HStack(spacing: OSpace.md) {
            VStack(spacing: 0) {
                Text(String(format: "%02d", h.date.day)).font(.inter(18, .bold)).foregroundStyle(Color.oText)
                Text(cfgMonthShort(h.date)).font(.oMicro).textCase(.uppercase).foregroundStyle(Color.oTextMuted)
            }
            .frame(width: 44, height: 44)
            .background(Color.oSubtle, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(h.name).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                Text([BR.weekdayShort(h.date), h.place.nilIfBlank].compactMap { $0 }.joined(separator: " · "))
                    .font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            }
            Spacer(minLength: 0)
            OBadge(h.scopeLabel, tone: h.national ? .neutral : .primary)
        }
        .padding(.vertical, OSpace.md)
        .accessibilityElement(children: .combine)
    }
}

/// "jan", "fev"... do mês da data.
private func cfgMonthShort(_ d: LocalDate) -> String {
    let names = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]
    return (1...12).contains(d.month) ? names[d.month - 1] : ""
}

/// Adicionar feriado forense, municipal ou estadual.
private struct CfgHolidaySheet: View {
    let year: Int
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var name = ""
    @State private var scope = "FORENSE"
    @State private var uf = ""
    @State private var city = ""
    @State private var runner = ActionRunner()

    var body: some View {
        OFormSheet("Adicionar feriado", isSaving: runner.isRunning, canConfirm: !name.trimmingCharacters(in: .whitespaces).isEmpty,
                   error: generalError, onConfirm: { Task { await save() } }) {
            ODateField("Data", date: $date, required: true, error: runner.message(for: "date"))
            OTextField("Nome", text: $name, placeholder: "Ex.: Aniversário da cidade", required: true, error: runner.message(for: "name"))
            OSelectField("Abrangência", selection: $scope, options: OfficeHoliday.scopes.map { ($0.value, $0.label) }, required: true,
                         error: runner.message(for: "scope"))
            HStack(alignment: .top, spacing: OSpace.md) {
                OSelectField("Estado", selection: $uf, options: AcctUF.options, error: runner.message(for: "uf"), placeholder: "UF")
                    .frame(width: 110)
                if scope != "ESTADUAL" {
                    OTextField("Cidade", text: $city, error: runner.message(for: "city"))
                }
            }
        }
        .onAppear {
            let now = Calendar.current.component(.year, from: Date())
            if year != now, let d = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)) { date = d }
        }
    }

    private var generalError: String? {
        guard let e = runner.error, e.fieldMessages.isEmpty else { return nil }
        return e.userMessage
    }

    private func save() async {
        let input = HolidayInput(date: LocalDate(date), name: name, scope: scope, uf: uf, city: scope == "ESTADUAL" ? nil : city)
        let svc = OfficeAdminService(client: session.client)
        let ok = await runner.run { _ in try await svc.createHoliday(input) }
        if ok {
            toasts.success("Feriado adicionado.")
            onSaved()
            dismiss()
        }
    }
}
