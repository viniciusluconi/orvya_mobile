import OrvyaKit
import SwiftUI

/// Mini calendário do Início (o `MiniCalendar` grande do web): mês por extenso com as setas, semana de domingo a sábado,
/// o dia de hoje em azul e o número de compromissos em aberto no canto de cada dia. Tocar num dia abre a Agenda.
struct WorkspaceCalendarCard: View {
    let model: WorkspaceHomeModel
    @Environment(AppRouter.self) private var router

    private static let weekdays = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"]

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            header
            HStack(spacing: 4) {
                ForEach(Self.weekdays, id: \.self) { day in
                    Text(day)
                        .font(.oCaptionMedium)
                        .foregroundStyle(Color.oTextMuted)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        WorkspaceCalendarDay(day: day, isToday: day == model.today, count: counts[day.iso] ?? 0) {
                            router.select(.agenda)
                        }
                    } else {
                        Color.clear.frame(height: 38)
                    }
                }
            }
            if case .failed = model.calendar.state {
                HStack(spacing: OSpace.sm) {
                    Text("Não foi possível carregar os compromissos do mês.")
                        .font(.oFootnote)
                        .foregroundStyle(Color.oDangerText)
                    OTextLink("Tentar novamente") { Task { await model.calendar.load() } }
                        .font(.oFootnoteMedium)
                }
            }
            HStack {
                Spacer()
                OTextLink("Mostrar agenda completa", icon: .calendarAlt) { router.select(.agenda) }
                    .font(.oFootnoteMedium)
            }
        }
        .oCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workspace.calendar")
    }

    private var header: some View {
        HStack(spacing: OSpace.xs) {
            Text(BR.monthYear(model.visibleMonth))
                .font(.inter(18, .regular, relativeTo: .title3))
                .foregroundStyle(Color.oText)
                .accessibilityAddTraits(.isHeader)
            if monthTotal > 0 {
                OCounter(value: monthTotal, tone: .neutral)
                    .accessibilityLabel("\(monthTotal) compromissos no mês")
            }
            Spacer(minLength: 0)
            OIconButton(.angleLeft, label: "Mês anterior", size: 18) {
                Task { await model.showMonth(offset: -1) }
            }
            .accessibilityIdentifier("workspace.calendar.previous")
            OIconButton(.angleRight, label: "Próximo mês", size: 18) {
                Task { await model.showMonth(offset: 1) }
            }
            .accessibilityIdentifier("workspace.calendar.next")
        }
    }

    private var counts: [String: Int] { model.calendar.value?.days ?? [:] }

    private var monthTotal: Int {
        let prefix = String(model.visibleMonth.iso.prefix(8))
        return counts.reduce(0) { sum, entry in entry.key.hasPrefix(prefix) ? sum + entry.value : sum }
    }

    /// Dias do mês com os espaços antes do primeiro domingo e depois do último sábado.
    private var cells: [LocalDate?] {
        let month = model.visibleMonth
        let first = month.utcDate
        let weekday = Calendar.utc.component(.weekday, from: first)
        let total = Calendar.utc.range(of: .day, in: .month, for: first)?.count ?? 30
        var out: [LocalDate?] = Array(repeating: nil, count: max(0, weekday - 1))
        for day in 1...total {
            out.append(LocalDate(year: month.year, month: month.month, day: day))
        }
        while out.count % 7 != 0 { out.append(nil) }
        return out
    }
}

private struct WorkspaceCalendarDay: View {
    let day: LocalDate
    let isToday: Bool
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("\(day.day)")
                .font(isToday ? .oCalloutMedium : .oCallout)
                .monospacedDigit()
                .foregroundStyle(isToday ? Color.oOnPrimary : Color.oText)
                .frame(width: 34, height: 34)
                .background {
                    if isToday {
                        Circle().fill(Color.oPrimary)
                    } else if count > 0 {
                        Circle().fill(Color.oPrimarySoft)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(count > 99 ? "99+" : "\(count)")
                            .font(.inter(9, .semibold, relativeTo: .caption2))
                            .monospacedDigit()
                            .foregroundStyle(Color.oTextMuted)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Capsule().fill(Color.oSubtle))
                            .overlay(Capsule().strokeBorder(Color.oSurface, lineWidth: 1.5))
                            .offset(x: 7, y: -5)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Abre a agenda")
        .accessibilityIdentifier("workspace.calendar.day.\(day.iso)")
    }

    private var accessibilityText: String {
        var text = BR.longDate(day)
        if isToday { text = "Hoje, " + text }
        if count > 0 { text += count == 1 ? ", 1 compromisso" : ", \(count) compromissos" }
        return text
    }
}
