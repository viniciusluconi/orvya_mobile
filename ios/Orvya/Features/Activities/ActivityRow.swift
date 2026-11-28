import OrvyaKit
import SwiftUI

/// Linha de atividade das listas (Área de trabalho, agenda, listas de tarefas): concluir, título, vínculo, data e responsável.
struct ActivityRow: View {
    let activity: Activity
    let center: ActivityActionCenter
    var showsDate = true

    @Environment(SessionStore.self) private var session
    @State private var directory = ActivityDirectory.shared

    var body: some View {
        let a = activity
        let tz = session.activityTimeZone
        let p = session.activityPermissions(a)
        HStack(alignment: .top, spacing: 12) {
            if a.isRecord {
                Image(systemName: "doc.text")
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
            } else {
                Button { center.toggleCompletion(a) } label: {
                    Image(systemName: a.isDone ? "checkmark.circle.fill" : a.isCanceled ? "xmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(a.isDone ? Color.statusSuccess : a.isCanceled ? Color.statusDanger : a.type.tint)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(!p.canComplete || center.busyIds.contains(a.id))
                .accessibilityLabel(ActivityText.completionLabel(a))
                .accessibilityIdentifier("activities.concluirLinha")
            }
            NavigationLink(value: AppRoute.activity(id: a.id)) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        PriorityMark(value: a.priority)
                        Text(a.title)
                            .font(.body)
                            .strikethrough(!a.isOpen)
                            .foregroundStyle(a.isOpen ? .primary : .secondary)
                            .lineLimit(2)
                    }
                    HStack(spacing: 6) {
                        Label(a.type.label, systemImage: a.type.systemImage)
                            .labelStyle(.titleAndIcon)
                            .font(.caption)
                            .foregroundStyle(a.type.tint)
                        if a.isDone { StatusBadge(text: "Concluída", tone: .success, filled: true) }
                        if a.isCanceled { StatusBadge(text: "Cancelada", tone: .danger, filled: true) }
                        if a.isLate { StatusBadge(text: "Atrasada", tone: .danger) }
                        if a.isRecurring { Image(systemName: "repeat").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Recorrente") }
                    }
                    if let m = a.matter {
                        Text(m.title).font(.footnote).foregroundStyle(a.isLate ? Color.statusDanger : .secondary).lineLimit(1)
                    } else if let c = a.consultation {
                        Text(c.subject).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if a.isRecord {
                        Text("Registrado por \(directory.name(a.createdById)) em \(BR.dateTime(a.createdAt, timeZone: tz))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        if showsDate {
                            Text(ActivityText.when(a, tz).nilIfBlank ?? "Sem data")
                                .foregroundStyle(a.isLate ? Color.statusDanger : .secondary)
                        } else if let t = ActivityText.timeOnly(a, tz) {
                            Text(t).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Text(directory.responsibleName(a)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .font(.footnote)
                    if !a.isOpen, let result = a.completionResult?.nilIfBlank {
                        Text("\(a.isCanceled ? "Motivo do cancelamento" : "Resultado"): \(result) \(ActivityText.signature(a, directory, tz))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityIdentifier("activities.linha")
        .task { await directory.ensure(session) }
    }
}

/// Itens agrupados por dia ("Sem data" por último), como a lista da agenda.
struct ActivityDayGroup: Identifiable {
    let day: LocalDate?
    let items: [Activity]
    var id: String { day?.iso ?? "sem-data" }

    static func group(_ items: [Activity], tz: TimeZone) -> [ActivityDayGroup] {
        var map: [String: [Activity]] = [:]
        var days: [String: LocalDate] = [:]
        for a in items {
            let d = a.scheduleDay(timeZone: tz)
            let key = d?.iso ?? "~"
            map[key, default: []].append(a)
            if let d { days[key] = d }
        }
        return map.keys.sorted().map { ActivityDayGroup(day: days[$0], items: map[$0] ?? []) }
    }

    func title(today: LocalDate) -> String {
        guard let day else { return "Sem data" }
        let base = BR.weekdayShort(day).capitalizedFirst
        if day == today { return "Hoje, \(base)" }
        if day == today.adding(days: 1) { return "Amanhã, \(base)" }
        if day == today.adding(days: -1) { return "Ontem, \(base)" }
        return base + (day.year != today.year ? " de \(day.year)" : "")
    }
}

/// Menu "Adicionar atividade" com os tipos permitidos ao perfil.
struct AddActivityMenu: View {
    let center: ActivityActionCenter
    var context: () -> ActivityFormContext = { ActivityFormContext() }
    var label = "Adicionar atividade"

    @Environment(SessionStore.self) private var session

    var body: some View {
        let types = session.creatableActivityTypes
        if !types.isEmpty {
            Menu {
                ForEach(types, id: \.self) { type in
                    Button { center.create(type, context: context()) } label: { Label(type.label, systemImage: type.systemImage) }
                        .accessibilityIdentifier("activities.novo.\(type.rawValue)")
                }
            } label: {
                Label(label, systemImage: "plus")
            }
            .accessibilityIdentifier("activities.novo")
        }
    }
}
