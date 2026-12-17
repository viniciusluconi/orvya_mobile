import OrvyaKit
import SwiftUI

/// Aba Atividades do processo: situação, tipo, pesquisa, lista paginada e "Adicionar" (prazo, audiência, tarefa, evento
/// e registro), já vinculados ao processo.
struct MatterActivitiesTab: View {
    let matter: MatterDetail
    let model: MatterDetailModel
    let open: (MatterDetailSheet) -> Void
    @Environment(SessionStore.self) private var session
    @State private var list: MatterActivitiesModel? = nil

    var body: some View {
        Group {
            if let list {
                MatterActivitiesList(list: list, matter: matter, open: open)
            } else {
                OLoadingView()
            }
        }
        .task {
            if list == nil {
                list = MatterActivitiesModel(client: session.client, matterId: matter.id, status: model.activityStatus)
                model.activityStatus = nil
            } else if let status = model.activityStatus {
                list?.query.status = status
                model.activityStatus = nil
            }
        }
        .onChange(of: model.refreshToken) { _, _ in
            Task { await list?.loader.reload() }
        }
    }
}

@MainActor
@Observable
final class MatterActivitiesModel {
    let linked: MattersLinkedService
    let matterId: String
    var query = MatterActivityQuery()
    @ObservationIgnored private(set) var loader: PagedLoader<MatterActivityRow>!

    init(client: APIClient, matterId: String, status: String?) {
        linked = MattersLinkedService(client: client)
        self.matterId = matterId
        if let status { query.status = status }
        loader = PagedLoader { [weak self] cursor in
            guard let self else { return Page(items: [], nextCursor: nil, total: 0) }
            return try await self.linked.activities(matterId: self.matterId, query: self.query, cursor: cursor)
        }
    }
}

private struct MatterActivitiesList: View {
    @Bindable var list: MatterActivitiesModel
    let matter: MatterDetail
    let open: (MatterDetailSheet) -> Void
    @Environment(SessionStore.self) private var session
    @State private var search = ""

    private var readOnly: Bool { session.me?.isReadOnly ?? false }
    private var tz: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        OPagedList(list.loader, emptyIcon: .checkSquare, emptyTitle: list.query.isFiltering ? "Nenhuma atividade encontrada" : "Nenhuma atividade",
                   emptyMessage: list.query.isFiltering ? "Revise a pesquisa ou os filtros." : "Prazos, audiências, tarefas e eventos do processo aparecem aqui.") {
            header
        } row: { a in
            NavigationLink(value: AppRoute.activity(id: a.id)) {
                MatterActivityRowView(activity: a, timeZone: tz)
            }
        }
        .task(id: search) {
            guard search != list.query.q else { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            list.query.q = search
        }
        .onChange(of: list.query) { _, _ in Task { await list.loader.reload() } }
        .accessibilityIdentifier("matter.activities")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: OSpace.sm) {
                OSearchField(text: $search, placeholder: "Pesquisar atividades", identifier: "matter.activities.search")
                typeMenu
                if !readOnly { addMenu }
            }
            .padding(.horizontal, OSpace.page)
            OChips(selection: $list.query.status, options: MatterActivityLabels.statuses.map { ($0.value, $0.label) })
            if let total = list.loader.total, list.loader.loadedOnce, total > 0 {
                Text(total == 1 ? "1 atividade" : "\(BR.integer(total)) atividades")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
                    .padding(.horizontal, OSpace.page)
            }
        }
        .padding(.vertical, OSpace.sm)
    }

    private var typeMenu: some View {
        Menu {
            Picker("Tipo", selection: $list.query.type) {
                Text("Todos os tipos").tag(String?.none)
                ForEach(ActivityType.allCases, id: \.self) { t in
                    Text(t.label).tag(Optional(t.rawValue))
                }
            }
            Picker("Ordenar", selection: $list.query.sort) {
                ForEach(Array(MatterActivityLabels.sorts.enumerated()), id: \.offset) { _, s in
                    Text(s.label).tag(s.value)
                }
            }
        } label: {
            IconView(.filter, size: 18)
                .foregroundStyle(list.query.type == nil ? Color.oTextMuted : Color.oPrimary)
                .frame(width: 40, height: 40)
                .background(Circle().fill(list.query.type == nil ? Color.oSubtle : Color.oPrimarySoft))
                .contentShape(Circle())
        }
        .accessibilityLabel("Tipo e ordenação")
    }

    private var addMenu: some View {
        Menu {
            ForEach([ActivityType.deadline, .hearing, .task, .event].filter { session.member?.canCreateActivity($0) ?? false }, id: \.self) { type in
                Button { open(.activity(type, nil)) } label: { Label(type.label, icon: MattersActivityStyle.icon(type)) }
            }
            Button { open(.record) } label: { Label("Registro", icon: .fileEdit) }
        } label: {
            IconView(.plus, size: 18)
                .foregroundStyle(Color.oPrimaryText)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.oPrimarySoft))
                .contentShape(Circle())
        }
        .accessibilityLabel("Adicionar atividade")
        .accessibilityIdentifier("matter.activities.add")
    }
}

/// Linha da atividade do processo: tipo, título, data, responsável e situação.
private struct MatterActivityRowView: View {
    let activity: MatterActivityRow
    let timeZone: TimeZone

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            IconTile(icon: MattersActivityStyle.icon(raw: activity.type), tone: MattersActivityStyle.tone(raw: activity.type), size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(activity.title)
                    .font(.oCalloutMedium)
                    .foregroundStyle(Color.oText)
                    .strikethrough(activity.status == "CANCELED")
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(MatterActivityLabels.type(activity.type)).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    if let when {
                        Text("· \(when)")
                            .font(.oFootnote)
                            .foregroundStyle(activity.overdue == true ? Color.oDanger : Color.oTextMuted)
                            .monospacedDigit()
                    }
                }
                if let responsible {
                    Text(responsible).font(.oCaption).foregroundStyle(Color.oTextSubtle).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            badge
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var badge: some View {
        if activity.overdue == true && activity.status == "OPEN" {
            OBadge("Vencida", tone: .danger)
        } else if activity.status == "DONE" {
            OBadge("Concluída", tone: .success)
        } else if activity.status == "CANCELED" {
            OBadge("Cancelada", tone: .neutral)
        } else if activity.priority == 3 {
            OBadge("Alta", tone: .warning)
        }
    }

    private var when: String? {
        if let start = activity.startAt {
            return activity.allDay == true ? BR.date(start, timeZone: .utc) : BR.dateTime(start, timeZone: timeZone)
        }
        if let due = activity.dueDate { return BR.date(due) }
        return nil
    }

    private var responsible: String? {
        if let team = activity.responsibleTeam { return "Equipe \(team.name)" }
        return MembersCache.shared.name(for: activity.responsibleId)
    }
}

// MARK: - Registro

/// Registro do processo (`RECORD`): o que aconteceu, data, horário opcional e responsável.
struct MatterRecordFormSheet: View {
    let matter: MatterDetail
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var date = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var responsible: String? = nil
    @State private var runner = ActionRunner()
    @State private var localError: String? = nil

    init(matter: MatterDetail, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.onSaved = onSaved
    }

    var body: some View {
        OFormSheet("Adicionar registro", isSaving: runner.isRunning, error: localError ?? runner.error?.userMessage) {
            Task { await save() }
        } content: {
            Text(matter.title).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            OTextArea("Registro", text: $text, placeholder: "Descreva o que aconteceu", minHeight: 140,
                      error: runner.message(for: "contentHtml"), identifier: "matter.record.text")
            ODateField("Data", date: $date, required: true)
            OToggleRow("Informar horário", isOn: $hasTime)
            if hasTime {
                ODateField("Horário", date: $time, components: [.hourAndMinute])
            }
            OMemberField("Responsável", selection: $responsible)
        }
        .task { if responsible == nil { responsible = session.me?.user.id } }
    }

    private func save() async {
        guard let body = text.nilIfBlank else {
            localError = "Descreva o registro."
            return
        }
        localError = nil
        let input = MatterRecordInput(contentHtml: MatterHTML.fromPlainText(body), matterId: matter.id, responsibleId: responsible,
                                      date: LocalDate(date), time: hasTime ? BR.time(time) : nil)
        let linked = MattersLinkedService(client: session.client)
        let ok = await runner.run { _ in _ = try await linked.createRecord(input) }
        guard ok else { return }
        toasts.success("Registro adicionado.")
        onSaved()
        dismiss()
    }
}
