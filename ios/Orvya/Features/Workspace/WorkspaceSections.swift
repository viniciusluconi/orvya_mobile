import OrvyaKit
import SwiftUI

// Cards do Início abaixo do resumo: atividades de hoje, atividades por período, lembretes, processos recentes e
// estatísticas do escritório.

// MARK: - Estilo das atividades

/// Ícone, tom e horário das atividades nas listas do Início.
enum WorkspaceActivityStyle {
    static func icon(_ type: ActivityType) -> OIcon {
        switch type {
        case .task: .checkSquare
        case .event: .calendarAlt
        case .deadline: .stopwatch
        case .hearing: .gavel
        case .record: .fileAlt
        }
    }

    static func tone(_ type: ActivityType) -> OTone {
        switch type {
        case .task: .primary
        case .event: .success
        case .deadline: .danger
        case .hearing: .warning
        case .record: .neutral
        }
    }

    /// "14:30" hoje, "18/12/2026 às 09:00" em outro dia, "Hoje"/data para as de dia todo e os prazos.
    static func when(startAt: Date?, allDay: Bool, dueDate: LocalDate?, timeZone: TimeZone, today: LocalDate) -> String? {
        if let start = startAt, !allDay {
            let day = LocalDate(start, timeZone: timeZone)
            let time = BR.time(start, timeZone: timeZone)
            return day == today ? time : "\(BR.date(day)) às \(time)"
        }
        if let due = dueDate {
            return due == today ? "Hoje" : BR.date(due)
        }
        if let start = startAt {
            let day = LocalDate(start, timeZone: timeZone)
            return day == today ? "Hoje, dia todo" : "\(BR.date(day)), dia todo"
        }
        return nil
    }
}

/// Linha de atividade: ícone do tipo, título, quando e o processo, com "Atrasada" e a seta.
struct WorkspaceActivityLine: View {
    let type: ActivityType
    let title: String
    let when: String?
    let detail: String?
    var overdue = false
    var finished = false

    var body: some View {
        HStack(alignment: .center, spacing: OSpace.md) {
            IconTile(icon: WorkspaceActivityStyle.icon(type), tone: finished ? .neutral : WorkspaceActivityStyle.tone(type), size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.oCalloutMedium)
                    .foregroundStyle(finished ? Color.oTextMuted : Color.oText)
                    .strikethrough(finished, color: Color.oTextMuted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let subtitle {
                    Text(subtitle)
                        .font(.oFootnote)
                        .foregroundStyle(Color.oTextMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: OSpace.xs)
            if overdue {
                OBadge("Atrasada", tone: .danger)
            }
            OChevron()
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var subtitle: String? {
        let parts = [type.label, when, detail].compactMap { $0?.nilIfBlank }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        var parts = [title]
        if let subtitle { parts.append(subtitle) }
        if overdue { parts.append("Atrasada") }
        if finished { parts.append("Encerrada") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Atividades de hoje

/// A lista do Início do web: as atividades de hoje e as abertas atrasadas, com Todos/Meus, e as concluídas e
/// canceladas recolhidas.
struct WorkspaceTodayActivitiesCard: View {
    let model: WorkspaceHomeModel
    @Environment(AppRouter.self) private var router
    @State private var showDone = false
    @State private var showCanceled = false

    var body: some View {
        OSectionCard("Atividades de hoje", icon: .checkSquare, trailing: {
            OTextLink("Ver todas") { router.select(.activities) }
                .font(.oFootnoteMedium)
        }, content: {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                HStack(spacing: OSpace.sm) {
                    OChip(title: "Todos", isSelected: !model.todayMineOnly) {
                        Task { await model.setTodayMineOnly(false) }
                    }
                    OChip(title: "Meus", isSelected: model.todayMineOnly) {
                        Task { await model.setTodayMineOnly(true) }
                    }
                }
                WorkspaceLoadable(model.todayActivities, placeholderRows: 4) { page in
                    list(page)
                }
            }
        })
        .accessibilityIdentifier("workspace.today")
    }

    @ViewBuilder
    private func list(_ page: Page<Activity>) -> some View {
        let open = page.items.filter { $0.status == "OPEN" }
        let done = page.items.filter { $0.status == "DONE" }
        let canceled = page.items.filter { $0.status == "CANCELED" }
        VStack(alignment: .leading, spacing: 0) {
            if page.items.isEmpty {
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    Text("Nenhuma atividade para hoje nem atrasada.")
                        .font(.oCallout)
                        .foregroundStyle(Color.oTextMuted)
                    OTextLink("Ver a agenda da semana", icon: .calendarAlt) { router.select(.agenda) }
                        .font(.oSubheadlineMedium)
                }
                .padding(.vertical, OSpace.sm)
            }
            WorkspaceActivityRows(items: open, timeZone: model.timeZone, today: model.today)
            if !done.isEmpty {
                WorkspaceCollapseHeader(title: "Concluídas (\(done.count))", isOpen: $showDone)
                if showDone {
                    WorkspaceActivityRows(items: done, timeZone: model.timeZone, today: model.today)
                }
            }
            if !canceled.isEmpty {
                WorkspaceCollapseHeader(title: "Canceladas (\(canceled.count))", isOpen: $showCanceled)
                if showCanceled {
                    WorkspaceActivityRows(items: canceled, timeZone: model.timeZone, today: model.today)
                }
            }
            if page.nextCursor != nil {
                OTextLink("Mais atividades em Atividades", icon: .arrowRight) { router.select(.activities) }
                    .font(.oSubheadlineMedium)
                    .padding(.top, OSpace.sm)
            }
        }
    }
}

private struct WorkspaceActivityRows: View {
    let items: [Activity]
    let timeZone: TimeZone
    let today: LocalDate

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, activity in
            if index > 0 { ODivider(inset: 44) }
            NavigationLink(value: AppRoute.activity(id: activity.id)) {
                WorkspaceActivityLine(
                    type: activity.type,
                    title: activity.title,
                    when: WorkspaceActivityStyle.when(startAt: activity.startAt, allDay: activity.allDay, dueDate: activity.dueDate,
                                                      timeZone: timeZone, today: today),
                    detail: activity.matter?.title ?? activity.consultation?.subject,
                    overdue: activity.overdue && activity.status == "OPEN",
                    finished: activity.status != "OPEN"
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("workspace.activity.\(activity.id)")
        }
    }
}

/// Cabeçalho recolhível ("Concluídas (3)").
private struct WorkspaceCollapseHeader: View {
    let title: String
    @Binding var isOpen: Bool

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { isOpen.toggle() }
        } label: {
            HStack(spacing: 6) {
                IconView(isOpen ? .angleDown : .angleRight, size: 14).foregroundStyle(Color.oTextMuted)
                Text(title).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, OSpace.xs)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Atividades por período

/// Resumo por período (`/dashboards/my-activities`): em aberto, atrasadas e concluídas, por tipo, com o escopo
/// Minhas ou Todas.
struct WorkspaceMyActivitiesCard: View {
    let model: WorkspaceHomeModel

    var body: some View {
        OSectionCard("Atividades por período", icon: .chartColumn, trailing: {
            periodMenu
        }, content: {
            VStack(alignment: .leading, spacing: OSpace.md) {
                HStack(spacing: OSpace.sm) {
                    OChip(title: "Minhas", isSelected: !model.allPeople) {
                        Task { await model.setAllPeople(false) }
                    }
                    OChip(title: "Todas", isSelected: model.allPeople) {
                        Task { await model.setAllPeople(true) }
                    }
                }
                WorkspaceLoadable(model.myActivities, placeholderRows: 3) { data in
                    WorkspaceMyActivitiesBody(data: data)
                }
            }
        })
        .accessibilityIdentifier("workspace.myActivities")
    }

    private var periodMenu: some View {
        Menu {
            ForEach(WorkspacePeriod.allCases, id: \.self) { period in
                Button {
                    Task { await model.setPeriod(period) }
                } label: {
                    if period == model.period {
                        Label(period.label, systemImage: "checkmark")
                    } else {
                        Text(period.label)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.period.label).font(.oFootnoteMedium)
                IconView(.angleDown, size: 12)
            }
            .foregroundStyle(Color.oPrimaryText)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Período: \(model.period.label)")
        .accessibilityIdentifier("workspace.myActivities.period")
    }
}

private struct WorkspaceMyActivitiesBody: View {
    let data: WorkspaceMyActivities
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            HStack(spacing: OSpace.sm) {
                WorkspaceCountTile(label: "Em aberto", value: data.open, tone: .primary)
                WorkspaceCountTile(label: "Atrasadas", value: data.overdue, tone: data.overdue > 0 ? .danger : .neutral)
                WorkspaceCountTile(label: "Concluídas", value: data.concluded, tone: .success)
            }
            if !data.byType.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(data.byType.enumerated()), id: \.offset) { index, row in
                        if index > 0 { ODivider() }
                        WorkspaceByTypeRow(row: row)
                    }
                }
            }
            if let caption {
                Text(caption).font(.oCaption).foregroundStyle(Color.oTextSubtle)
            }
        }
    }

    private var caption: String? {
        var parts: [String] = []
        if let from = data.from, let to = data.to {
            parts.append(from == to ? BR.date(from) : "\(BR.date(from)) a \(BR.date(to))")
        }
        if let updated = data.updatedAt {
            parts.append("Atualizado \(BR.relative(updated))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private struct WorkspaceCountTile: View {
    let label: String
    let value: Int
    let tone: OTone

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(BR.integer(value))
                .font(.inter(22, .bold, relativeTo: .title2))
                .monospacedDigit()
                .foregroundStyle(tone == .neutral ? Color.oText : tone.text)
            Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(OSpace.md)
        .background(tone.soft.opacity(tone == .neutral ? 0.6 : 1), in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct WorkspaceByTypeRow: View {
    let row: WorkspaceMyActivities.ByType

    var body: some View {
        HStack(spacing: OSpace.md) {
            IconView(WorkspaceActivityStyle.icon(row.type), size: 16)
                .foregroundStyle(WorkspaceActivityStyle.tone(row.type).text)
            Text(row.type.label).font(.oCallout).foregroundStyle(Color.oText)
            Spacer(minLength: OSpace.sm)
            Text("\(row.open) em aberto")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
            if row.overdue > 0 {
                Text("\(row.overdue) atrasadas").font(.oFootnoteMedium).foregroundStyle(Color.oDanger)
            }
            Text("\(row.concluded) concluídas").font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Lembretes

/// Lembretes das atividades em aberto da pessoa: hoje, amanhã e os próximos.
struct WorkspaceRemindersCard: View {
    let model: WorkspaceHomeModel

    var body: some View {
        OSectionCard("Lembretes", icon: .bell) {
            WorkspaceLoadable(model.reminders, placeholderRows: 3) { data in
                WorkspaceRemindersBody(data: data, timeZone: model.timeZone, today: model.today)
            }
        }
        .accessibilityIdentifier("workspace.reminders")
    }
}

private struct WorkspaceRemindersBody: View {
    let data: WorkspaceReminders
    let timeZone: TimeZone
    let today: LocalDate

    private static let limit = 8

    var body: some View {
        if data.today.isEmpty && data.tomorrow.isEmpty && data.future.isEmpty {
            Text("Nenhum lembrete por enquanto.")
                .font(.oCallout)
                .foregroundStyle(Color.oTextMuted)
                .padding(.vertical, OSpace.xs)
        } else {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                group("Hoje", data.today)
                group("Amanhã", data.tomorrow)
                group("Próximos", data.future)
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ items: [WorkspaceReminders.Item]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(title).oOverlineText()
                    Spacer()
                    Text(BR.integer(items.count)).font(.oCaption).foregroundStyle(Color.oTextSubtle)
                }
                .padding(.top, OSpace.xs)
                ForEach(Array(items.prefix(Self.limit).enumerated()), id: \.element.id) { index, item in
                    if index > 0 { ODivider(inset: 44) }
                    NavigationLink(value: AppRoute.activity(id: item.id)) {
                        WorkspaceActivityLine(
                            type: item.type,
                            title: item.title,
                            when: WorkspaceActivityStyle.when(startAt: item.startAt, allDay: item.allDay ?? false, dueDate: item.dueDate,
                                                              timeZone: timeZone, today: today),
                            detail: item.matter?.title
                        )
                    }
                    .buttonStyle(.plain)
                }
                if items.count > Self.limit {
                    Text("e mais \(items.count - Self.limit)")
                        .font(.oFootnote)
                        .foregroundStyle(Color.oTextMuted)
                        .padding(.top, OSpace.xs)
                }
            }
        }
    }
}

// MARK: - Processos

/// Processos recentes ou importantes (`/workspace/matters`).
struct WorkspaceMattersCard: View {
    let model: WorkspaceHomeModel
    @Environment(AppRouter.self) private var router

    var body: some View {
        OSectionCard("Processos recentes", icon: .folder, trailing: {
            OTextLink("Ver todos") { router.select(.matters) }
                .font(.oFootnoteMedium)
        }, content: {
            WorkspaceLoadable(model.matters, placeholderRows: 3) { matters in
                if matters.isEmpty {
                    Text("Nenhum processo recente.")
                        .font(.oCallout)
                        .foregroundStyle(Color.oTextMuted)
                        .padding(.vertical, OSpace.xs)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(matters.prefix(8).enumerated()), id: \.element.id) { index, matter in
                            if index > 0 { ODivider() }
                            NavigationLink(value: AppRoute.matter(id: matter.id)) {
                                WorkspaceMatterLine(matter: matter)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("workspace.matter.\(matter.id)")
                        }
                    }
                }
            }
        })
        .accessibilityIdentifier("workspace.matters")
    }
}

private struct WorkspaceMatterLine: View {
    let matter: WorkspaceMatter

    var body: some View {
        HStack(spacing: OSpace.md) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if matter.isImportant == true {
                        IconView(.star, size: 14).foregroundStyle(Color.oGold).accessibilityLabel("Importante")
                    }
                    Text(matter.title)
                        .font(.oCalloutMedium)
                        .foregroundStyle(Color.oPrimaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                if let subtitle {
                    Text(subtitle).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
                }
            }
            Spacer(minLength: OSpace.xs)
            OChevron()
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String? {
        var parts: [String] = []
        if let cnj = matter.cnjNumber?.nilIfBlank { parts.append(BR.cnj(cnj)) }
        if let last = matter.lastMovementAt {
            parts.append("Último andamento \(BR.relative(last))")
        } else if let updated = matter.updatedAt {
            parts.append("Atualizado \(BR.relative(updated))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Estatísticas

/// Números do escritório (`/workspace/statistics`); os valores em reais só chegam com permissão.
struct WorkspaceStatisticsCard: View {
    let model: WorkspaceHomeModel

    var body: some View {
        OSectionCard("Estatísticas", icon: .chartBar) {
            WorkspaceLoadable(model.statistics, placeholderRows: 2) { stats in
                WorkspaceStatisticsBody(stats: stats)
            }
        }
        .accessibilityIdentifier("workspace.statistics")
    }
}

private struct WorkspaceStatisticsBody: View {
    let stats: WorkspaceStatistics
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: OSpace.sm)], spacing: OSpace.sm) {
                tile("Atendimentos ativos", BR.integer(stats.activeConsultations), .userSound, .consultations)
                tile("Documentos (30 dias)", BR.integer(stats.documents30d), .fileAlt, .documents)
                tile("Andamentos (30 dias)", BR.integer(stats.movements30d), .chartLine, .matters)
                if let honoraries = stats.honorariesToBill {
                    tile("Honorários a faturar", BR.money(honoraries), .dollarSign, .financial)
                }
                if let expenses = stats.expensesToBill {
                    tile("Despesas a faturar", BR.money(expenses), .receipt, .financial)
                }
            }
            if let updated = stats.updatedAt {
                Text("Atualizado \(BR.relative(updated))").font(.oCaption).foregroundStyle(Color.oTextSubtle)
            }
        }
    }

    private func tile(_ title: String, _ value: String, _ icon: OIcon, _ target: AppSection) -> some View {
        Button {
            router.select(target)
        } label: {
            OKPICard(title: title, value: value, icon: icon)
        }
        .buttonStyle(.plain)
    }
}
