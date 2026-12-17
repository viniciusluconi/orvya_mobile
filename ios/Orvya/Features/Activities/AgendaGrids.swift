import OrvyaKit
import SwiftUI

// Visões Dia, Semana e Mês da agenda: faixa da semana com os dias marcados, grade de horas com as atividades na cor do
// tipo (sobrepostas lado a lado, como o `layoutDay` do web) e o mês com os pontos por tipo.

// MARK: - Dia

struct ActsAgendaDayView: View {
    let model: ActsAgendaModel
    let canCreate: Bool
    let onCreate: (Date) -> Void

    var body: some View {
        let day = model.anchor
        let allDay = model.dayItems(day).filter { !$0.hasScheduledTime }
        VStack(spacing: 0) {
            ActsAgendaWeekStrip(days: model.weekDays, selected: day, today: model.today, byDay: model.byDay) { model.anchor = $0 }
            if let holiday = model.holidayNames(day) {
                HStack(spacing: 6) {
                    IconView(.flag, size: 12)
                    Text(holiday).lineLimit(1)
                }
                .font(.oCaption)
                .foregroundStyle(Color.oDanger)
                .padding(.horizontal, OSpace.page)
                .padding(.bottom, OSpace.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !allDay.isEmpty {
                ActsAgendaAllDayList(items: allDay)
            }
            ActsAgendaTimeGrid(days: [day], byDay: model.byDay, tz: model.tz, today: model.today, canCreate: canCreate, onCreate: onCreate)
                .actsGridCard()
        }
        .accessibilityIdentifier("agenda.day")
    }
}

/// Atividades sem horário (tarefas, prazos e eventos de dia inteiro) acima da grade.
private struct ActsAgendaAllDayList: View {
    let items: [Activity]

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(items) { a in
                    NavigationLink(value: AppRoute.activity(id: a.id)) {
                        ActsAgendaChip(activity: a)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
        .frame(maxHeight: min(CGFloat(items.count) * 34 + 16, 136))
    }
}

/// Faixa da semana do iPhone: a letra do dia, o número (círculo azul no escolhido) e os pontos dos tipos marcados.
struct ActsAgendaWeekStrip: View {
    let days: [LocalDate]
    let selected: LocalDate
    let today: LocalDate
    let byDay: [LocalDate: [Activity]]
    let onSelect: (LocalDate) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { d in
                Button { onSelect(d) } label: { cell(d) }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(ActsAgendaAccessibility.day(d, count: byDay[d]?.count ?? 0, isToday: d == today))
                    .accessibilityAddTraits(d == selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(.horizontal, OSpace.sm)
        .padding(.vertical, OSpace.sm)
    }

    private func cell(_ d: LocalDate) -> some View {
        let isSelected = d == selected
        let isToday = d == today
        return VStack(spacing: 4) {
            Text(ActsClock.weekdayLetters[ActsClock.weekday(d) - 1])
                .font(.oCaptionMedium)
                .foregroundStyle(Color.oTextMuted)
            Text("\(d.day)")
                .font(isSelected || isToday ? Font.oCalloutMedium : Font.oCallout)
                .foregroundStyle(isSelected ? Color.oOnPrimary : (isToday ? Color.oPrimaryText : Color.oText))
                .frame(width: 34, height: 34)
                .background(Circle().fill(isSelected ? Color.oPrimary : (isToday ? Color.oPrimarySoft : Color.clear)))
            ActsAgendaDots(items: byDay[d] ?? [])
        }
        .contentShape(Rectangle())
    }
}

/// Até quatro pontos, um por tipo presente no dia, nas cores do web.
struct ActsAgendaDots: View {
    let items: [Activity]
    var size: CGFloat = 5

    var body: some View {
        let types = ActivityType.scheduled.filter { t in items.contains { $0.type == t } }
        HStack(spacing: 3) {
            ForEach(types, id: \.self) { t in ODot(color: ActsStyle.color(t), size: size) }
        }
        .frame(height: size)
    }
}

// MARK: - Semana

struct ActsAgendaWeekView: View {
    let model: ActsAgendaModel
    let canCreate: Bool
    let onCreate: (Date) -> Void

    var body: some View {
        let days = model.weekDays
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: ActsAgendaTimeGrid.gutter)
                ForEach(days, id: \.self) { d in
                    Button {
                        model.anchor = d
                        model.mode = .day
                    } label: {
                        weekHeaderCell(d)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(ActsAgendaAccessibility.day(d, count: model.dayItems(d).count, isToday: d == model.today))
                    .accessibilityHint("Abrir o dia")
                }
            }
            .padding(.vertical, OSpace.xs)
            ActsAgendaWeekAllDayRow(days: days, byDay: model.byDay)
            ODivider()
            ActsAgendaTimeGrid(days: days, byDay: model.byDay, tz: model.tz, today: model.today, canCreate: canCreate, onCreate: onCreate)
        }
        .actsGridCard()
        .accessibilityIdentifier("agenda.week")
    }

    private func weekHeaderCell(_ d: LocalDate) -> some View {
        let isToday = d == model.today
        let holiday = model.holidayNames(d) != nil
        return VStack(spacing: 2) {
            Text(ActsClock.weekdaySymbols[ActsClock.weekday(d) - 1])
                .font(.oCaption)
                .foregroundStyle(holiday ? Color.oDanger : Color.oTextMuted)
            Text("\(d.day)")
                .font(.oSubheadlineMedium)
                .foregroundStyle(isToday ? Color.oOnPrimary : Color.oText)
                .frame(width: 28, height: 28)
                .background(Circle().fill(isToday ? Color.oPrimary : Color.clear))
        }
        .contentShape(Rectangle())
    }
}

/// Linha "dia inteiro" da semana: até duas etiquetas por dia e o "+N".
private struct ActsAgendaWeekAllDayRow: View {
    let days: [LocalDate]
    let byDay: [LocalDate: [Activity]]

    var body: some View {
        let lists = days.map { d in (byDay[d] ?? []).filter { !$0.hasScheduledTime } }
        if lists.contains(where: { !$0.isEmpty }) {
            HStack(alignment: .top, spacing: 0) {
                Text("dia\ninteiro")
                    .font(.inter(9, .medium, relativeTo: .caption2))
                    .foregroundStyle(Color.oTextMuted)
                    .multilineTextAlignment(.trailing)
                    .frame(width: ActsAgendaTimeGrid.gutter - 6, alignment: .trailing)
                    .padding(.trailing, 6)
                ForEach(Array(days.enumerated()), id: \.offset) { index, _ in
                    let list = lists[index]
                    VStack(spacing: 2) {
                        ForEach(list.prefix(2)) { a in
                            NavigationLink(value: AppRoute.activity(id: a.id)) {
                                ActsAgendaChip(activity: a, compact: true)
                            }
                            .buttonStyle(.plain)
                        }
                        if list.count > 2 {
                            Text("+\(list.count - 2)").font(.inter(10, .medium, relativeTo: .caption2)).foregroundStyle(Color.oTextMuted)
                        }
                    }
                    .padding(.horizontal, 1)
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
            .padding(.vertical, OSpace.xs)
        }
    }
}

// MARK: - Grade de horas

struct ActsAgendaTimeGrid: View {
    static let gutter: CGFloat = 46
    static let hourHeight: CGFloat = 52

    let days: [LocalDate]
    let byDay: [LocalDate: [Activity]]
    let tz: TimeZone
    let today: LocalDate
    let canCreate: Bool
    let onCreate: (Date) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                ZStack(alignment: .topLeading) {
                    hourLines
                    HStack(spacing: 0) {
                        Color.clear.frame(width: Self.gutter)
                        ForEach(days, id: \.self) { day in
                            ActsAgendaDayColumn(day: day, items: byDay[day] ?? [], tz: tz, isToday: day == today, compact: days.count > 1,
                                            canCreate: canCreate, onCreate: onCreate)
                                .overlay(alignment: .leading) { Rectangle().fill(Color.oBorderSubtle).frame(width: 1) }
                        }
                    }
                }
                .frame(height: Self.hourHeight * 24)
                .padding(.top, OSpace.sm)
                .padding(.bottom, OSpace.xl)
            }
            .onAppear {
                let hour = max(0, ActsClock.hourMinute(Date(), tz).hour - 1)
                let target = days.contains(today) ? hour : 7
                Task { @MainActor in proxy.scrollTo("agenda-hour-\(target)", anchor: .top) }
            }
        }
        .accessibilityIdentifier("agenda.grid")
    }

    private var hourLines: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { h in
                HStack(alignment: .top, spacing: 0) {
                    Text(String(format: "%02d:00", h))
                        .font(.oCaption)
                        .foregroundStyle(Color.oTextMuted)
                        .monospacedDigit()
                        .frame(width: Self.gutter - 6, alignment: .trailing)
                        .padding(.trailing, 6)
                        .offset(y: -7)
                        .opacity(h == 0 ? 0 : 1)
                    Rectangle().fill(Color.oBorderSubtle).frame(height: 1)
                }
                .frame(height: Self.hourHeight, alignment: .top)
                .id("agenda-hour-\(h)")
                .accessibilityHidden(true)
            }
        }
    }
}

private struct ActsAgendaDayColumn: View {
    let day: LocalDate
    let items: [Activity]
    let tz: TimeZone
    let isToday: Bool
    let compact: Bool
    let canCreate: Bool
    let onCreate: (Date) -> Void

    var body: some View {
        GeometryReader { geo in
            let placed = ActsAgendaLayout.place(items, tz: tz, hourHeight: ActsAgendaTimeGrid.hourHeight)
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(0..<24, id: \.self) { h in
                        Color.clear
                            .frame(height: ActsAgendaTimeGrid.hourHeight)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if canCreate { onCreate(ActsClock.instant(day, hour: h, minute: 0, tz)) }
                            }
                    }
                }
                ForEach(placed) { p in
                    let width = geo.size.width / CGFloat(max(1, p.cols))
                    NavigationLink(value: AppRoute.activity(id: p.activity.id)) {
                        ActsAgendaEventBlock(activity: p.activity, tz: tz, compact: compact || p.cols > 2, height: p.height)
                    }
                    .buttonStyle(.plain)
                    .frame(width: max(0, width - 2), height: p.height)
                    .offset(x: CGFloat(p.col) * width + 1, y: p.top)
                }
                if isToday {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        let minutes = CGFloat(ActsClock.minutes(context.date, tz))
                        HStack(spacing: 0) {
                            Circle().fill(Color.oDanger).frame(width: 7, height: 7)
                            Rectangle().fill(Color.oDanger).frame(height: 1.5)
                        }
                        .offset(x: -3, y: minutes / 60 * ActsAgendaTimeGrid.hourHeight - 3.5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: ActsAgendaTimeGrid.hourHeight * 24)
    }
}

/// Bloco da atividade na grade: fundo claro na cor do tipo, faixa à esquerda, título e horário.
private struct ActsAgendaEventBlock: View {
    let activity: Activity
    let tz: TimeZone
    let compact: Bool
    let height: CGFloat

    var body: some View {
        let color = ActsStyle.color(activity.type)
        HStack(spacing: 0) {
            Rectangle().fill(color).frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(activity.title)
                    .font(compact ? Font.inter(10, .semibold, relativeTo: .caption2) : Font.oCaptionMedium)
                    .foregroundStyle(activity.isOpen ? Color.oText : Color.oTextMuted)
                    .strikethrough(!activity.isOpen)
                    .lineLimit(height > 44 ? 2 : 1)
                if height > 34, !compact, let time = ActsText.timeOnly(activity, tz) {
                    Text(time).font(.inter(10, .regular, relativeTo: .caption2)).foregroundStyle(Color.oTextMuted).lineLimit(1)
                }
            }
            .padding(.horizontal, compact ? 2 : 4)
            .padding(.vertical, 2)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(color.opacity(0.16))
        .background(Color.oSurface)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(activity.type.label): \(activity.title), \(ActsText.timeOnly(activity, tz) ?? "")")
    }
}

/// Etiqueta de atividade sem horário (dia inteiro, mês).
struct ActsAgendaChip: View {
    let activity: Activity
    var compact = false

    var body: some View {
        let color = ActsStyle.color(activity.type)
        HStack(spacing: compact ? 3 : 6) {
            if !compact { RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3, height: 16) }
            Text(activity.title)
                .font(compact ? Font.inter(10, .medium, relativeTo: .caption2) : Font.oFootnoteMedium)
                .foregroundStyle(activity.isOpen ? Color.oText : Color.oTextMuted)
                .strikethrough(!activity.isOpen)
                .lineLimit(1)
            Spacer(minLength: 0)
            if !compact, activity.isLate { OBadge("Atrasada", tone: .danger) }
        }
        .padding(.horizontal, compact ? 3 : 8)
        .padding(.vertical, compact ? 2 : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: compact ? 3 : 6, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(activity.type.label): \(activity.title)")
    }
}

/// Posição das atividades com horário: eventos sobrepostos em colunas lado a lado.
struct ActsAgendaPlaced: Identifiable {
    let activity: Activity
    let top: CGFloat
    let height: CGFloat
    let col: Int
    let cols: Int
    var id: String { activity.id }
}

enum ActsAgendaLayout {
    private struct Event {
        let activity: Activity
        let start: Int
        let end: Int
    }

    static func place(_ list: [Activity], tz: TimeZone, hourHeight: CGFloat) -> [ActsAgendaPlaced] {
        var events: [Event] = []
        for a in list where a.hasScheduledTime {
            guard let s = a.startAt else { continue }
            let start = ActsClock.minutes(s, tz)
            var end = start + 60
            if let e = a.endAt {
                if LocalDate(e, timeZone: tz) != LocalDate(s, timeZone: tz) {
                    end = 24 * 60
                } else {
                    end = max(ActsClock.minutes(e, tz), start + 30)
                }
            }
            events.append(Event(activity: a, start: start, end: min(end, 24 * 60)))
        }
        events.sort { $0.start != $1.start ? $0.start < $1.start : $0.end > $1.end }

        var out: [ActsAgendaPlaced] = []
        var group: [Event] = []
        var groupEnd = -1

        func flush() {
            var columnsEnd: [Int] = []
            var placed: [(Event, Int)] = []
            for e in group {
                if let c = columnsEnd.firstIndex(where: { $0 <= e.start }) {
                    columnsEnd[c] = e.end
                    placed.append((e, c))
                } else {
                    columnsEnd.append(e.end)
                    placed.append((e, columnsEnd.count - 1))
                }
            }
            for (e, c) in placed {
                let top = CGFloat(e.start) / 60 * hourHeight
                let height = max(22, CGFloat(e.end - e.start) / 60 * hourHeight - 2)
                out.append(ActsAgendaPlaced(activity: e.activity, top: top, height: height, col: c, cols: columnsEnd.count))
            }
            group = []
        }

        for e in events {
            if e.start >= groupEnd, !group.isEmpty { flush() }
            group.append(e)
            groupEnd = max(groupEnd, e.end)
        }
        if !group.isEmpty { flush() }
        return out
    }
}

// MARK: - Mês

struct ActsAgendaMonthView: View {
    let model: ActsAgendaModel
    let center: ActsActionCenter
    let canCreate: Bool
    let onCreate: (Date) -> Void

    var body: some View {
        let day = model.anchor
        let items = model.dayItems(day)
        VStack(spacing: 0) {
            ActsAgendaMonthGrid(anchor: day, today: model.today, byDay: model.byDay, holidays: Set(model.holidays.keys)) { model.anchor = $0 }
                .padding(.top, OSpace.xs)
                .actsGridCard()
            ActsAgendaDayHeader(day: day, tz: model.tz, holiday: model.holidayNames(day), count: items.count, canCreate: canCreate) {
                onCreate(ActsClock.instant(day, hour: 0, minute: 0, model.tz))
            }
            .padding(.horizontal, OSpace.page + OSpace.xs)
            if items.isEmpty {
                VStack(spacing: OSpace.sm) {
                    Text("Nenhuma atividade neste dia.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                    if canCreate {
                        OButton("Adicionar atividade", icon: .plus, variant: .ghost, size: .small) {
                            onCreate(ActsClock.instant(day, hour: 0, minute: 0, model.tz))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, OSpace.xl)
            } else {
                List {
                    ForEach(items) { a in
                        ActsRow(activity: a, center: center, showsDate: false)
                            .actsRowActions(a, center: center)
                            .listRowInsets(EdgeInsets(top: 0, leading: OSpace.md, bottom: 0, trailing: OSpace.lg))
                            .listRowBackground(Color.oSurface)
                            .listRowSeparatorTint(Color.oBorderSubtle)
                    }
                }
                .listStyle(.insetGrouped)
                .contentMargins(.top, OSpace.xs, for: .scrollContent)
                .scrollContentBackground(.hidden)
                .background(Color.oCanvas)
                .refreshable { await model.load() }
            }
        }
        .accessibilityIdentifier("agenda.month")
    }
}

private struct ActsAgendaMonthGrid: View {
    let anchor: LocalDate
    let today: LocalDate
    let byDay: [LocalDate: [Activity]]
    let holidays: Set<LocalDate>
    let onSelect: (LocalDate) -> Void

    var body: some View {
        let first = ActsClock.startOfWeek(ActsClock.startOfMonth(anchor))
        let last = ActsClock.startOfWeek(ActsClock.endOfMonth(anchor)).adding(days: 6)
        let days = ActsClock.days(from: first, to: last)
        let weeks = stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(ActsClock.weekdaySymbols, id: \.self) { s in
                    Text(s).font(.oCaptionMedium).foregroundStyle(Color.oTextMuted).frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, OSpace.xs)
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { d in
                        Button { onSelect(d) } label: { cell(d) }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(ActsAgendaAccessibility.day(d, count: byDay[d]?.count ?? 0, isToday: d == today))
                            .accessibilityAddTraits(d == anchor ? [.isSelected, .isButton] : .isButton)
                    }
                }
            }
        }
        .padding(.horizontal, OSpace.sm)
        .padding(.bottom, OSpace.sm)
        .gesture(
            DragGesture(minimumDistance: 30)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                    onSelect(ActsClock.startOfMonth(ActsClock.addingMonths(anchor, value.translation.width < 0 ? 1 : -1)))
                }
        )
    }

    private func cell(_ d: LocalDate) -> some View {
        let inMonth = d.month == anchor.month && d.year == anchor.year
        let isSelected = d == anchor
        let isToday = d == today
        let count = byDay[d]?.count ?? 0
        return VStack(spacing: 3) {
            Text("\(d.day)")
                .font(isSelected || isToday ? Font.oCalloutMedium : Font.oCallout)
                .foregroundStyle(numberColor(inMonth: inMonth, isSelected: isSelected, isToday: isToday, holiday: holidays.contains(d)))
                .frame(width: 32, height: 32)
                .background(Circle().fill(isSelected ? Color.oPrimary : (isToday ? Color.oPrimarySoft : Color.clear)))
            if count > 3 {
                Text("\(count)").font(.inter(9, .semibold, relativeTo: .caption2)).foregroundStyle(Color.oTextMuted).frame(height: 6)
            } else {
                ActsAgendaDots(items: byDay[d] ?? [], size: 5)
            }
        }
        .frame(height: 48)
        .opacity(inMonth ? 1 : 0.45)
        .contentShape(Rectangle())
    }

    private func numberColor(inMonth: Bool, isSelected: Bool, isToday: Bool, holiday: Bool) -> Color {
        if isSelected { return .oOnPrimary }
        if isToday { return .oPrimaryText }
        if holiday { return .oDanger }
        return inMonth ? Color.oText : Color.oTextMuted
    }
}

enum ActsAgendaAccessibility {
    static func day(_ d: LocalDate, count: Int, isToday: Bool) -> String {
        let base = BR.longDate(d)
        let items = count == 0 ? "sem atividades" : ActsText.plural(count)
        return isToday ? "Hoje, \(base), \(items)" : "\(base), \(items)"
    }
}

private extension View {
    /// Grade da agenda num cartão branco arredondado sobre o fundo cinza.
    func actsGridCard() -> some View {
        background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            .padding(.horizontal, OSpace.page)
            .padding(.bottom, OSpace.sm)
    }
}
