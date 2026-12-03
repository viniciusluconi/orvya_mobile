import OrvyaKit
import SwiftUI

/// Linha de atividade das listas (agenda e outras listas de atividades), no padrão do Astrea: a legenda do tipo na cor dele, o
/// título em seminegrito e, em grafite, o vínculo, a data (ou o horário) e, fora da agenda, o responsável,
/// com os selos de situação e o resultado. Na lista por dia da agenda vira o bloco do Calendário do iPhone, sem fundo e sem
/// cantos arredondados: a barra na cor do tipo à esquerda, só o título numa linha (sem o tipo, que a barra já mostra), as
/// partes (ou o assunto do atendimento) na linha de baixo, as duas com "..." quando não cabem, e o horário (início e fim) à
/// direita (pedido do dono do produto em 30/11/2026).
/// Sem o círculo de concluir na linha (decisão do dono do produto, 28/11/2026): concluir fica no deslizar e no detalhe.
struct ActivityRow: View {
    let activity: Activity
    let center: ActivityActionCenter
    var showsDate = true
    /// Bloco com a barra do tipo (lista por dia da agenda) no lugar da linha entre divisórias.
    var bordered = false
    /// Responsável na linha da data (a agenda não mostra, por decisão do dono do produto em 29/11/2026).
    var showsResponsible = true

    @Environment(SessionStore.self) private var session
    @Environment(\.editMode) private var editMode
    @State private var directory = ActivityDirectory.shared

    var body: some View {
        Group {
            // Na seleção em lote o toque marca a linha; fora dela, abre o detalhe.
            if editMode?.wrappedValue.isEditing == true {
                label.accessibilityElement(children: .combine)
            } else {
                RouteLink(.activity(id: activity.id)) { label }
            }
        }
        .cardShape(bordered)
        .padding(.vertical, bordered ? 0 : 2)
        .accessibilityIdentifier("activities.linha")
        .task { await directory.ensure(session) }
    }

    @ViewBuilder private var label: some View {
        if bordered {
            // Como os eventos do Calendário do iPhone: sem fundo e sem recorte (que cortava a barra), a barra no tom claro
            // do tipo à esquerda (2 pt, quase da altura do bloco) e o horário à direita, sem negrito.
            HStack(alignment: .top, spacing: 12) {
                blockDetails
                timeColumn
            }
            .padding(.vertical, 8)
            .padding(.leading, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(activity.type.lightTint)
                    .frame(width: ActivityTypeBar.width)
                    .padding(.vertical, ActivityTypeBar.inset)
                    .accessibilityHidden(true)
            }
        } else {
            details
        }
    }

    /// Horário à direita do bloco: o início em cima e o fim embaixo, em grafite; sem hora marcada, "dia inteiro".
    @ViewBuilder private var timeColumn: some View {
        let a = activity
        let tz = session.activityTimeZone
        if a.hasScheduledTime, let start = a.startAt {
            VStack(alignment: .trailing, spacing: 2) {
                Text(BR.time(start, timeZone: tz))
                    .font(.orvya(.subheadline, weight: .regular))
                    .foregroundStyle(Color.orvyaInk)
                if let end = a.endAt {
                    Text(BR.time(end, timeZone: tz))
                        .font(.orvya(.footnote))
                        .foregroundStyle(Color.graphite)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .accessibilityElement(children: .combine)
        } else if !a.isRecord {
            Text("dia inteiro")
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
                .lineLimit(1)
                .fixedSize()
        }
    }

    /// Texto do bloco da agenda: só o título e, embaixo, as partes do processo (ou o assunto do atendimento), cada um
    /// numa linha só, com "..." no fim quando não cabe. O tipo e a situação (concluída, cancelada, atrasada) vão na leitura
    /// de tela.
    private var blockDetails: some View {
        let a = activity
        return VStack(alignment: .leading, spacing: 2) {
            Text(a.title)
                .font(.orvya(.body, weight: .semibold))
                .strikethrough(!a.isOpen)
                .foregroundStyle(a.isOpen ? Color.orvyaInk : Color.graphite)
                .lineLimit(1)
                .truncationMode(.tail)
            if let parties = a.matter?.title ?? a.consultation?.subject {
                Text(parties)
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.graphite)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityValue([a.type.label, a.isDone ? "Concluída" : nil, a.isCanceled ? "Cancelada" : nil, a.isLate ? "Atrasada" : nil,
                             a.isRecurring ? "Recorrente" : nil].compactMap { $0 }.joined(separator: ", "))
    }

    private var details: some View {
        let a = activity
        let tz = session.activityTimeZone
        // No bloco da agenda, o horário fica na coluna da direita (`timeColumn`).
        let when = bordered && !showsDate ? nil : whenText(a, tz)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                // O ícone do tipo antes da legenda, sempre na cor do tipo.
                TypeCaption(text: a.type.label, tint: a.type.tint, systemImage: a.type.systemImage)
                    .accessibilityLabel(a.type.label)
                PriorityMark(value: a.priority)
                Spacer(minLength: 4)
                // Selos de situação e recorrência na linha da legenda, à direita.
                if a.isDone { StatusBadge(text: "Concluída", tone: .success, filled: true) }
                if a.isCanceled { StatusBadge(text: "Cancelada", tone: .danger, filled: true) }
                if a.isLate { StatusBadge(text: "Atrasada", tone: .danger) }
                if a.isRecurring {
                    Image(systemName: "repeat")
                        .font(.orvya(.caption))
                        .foregroundStyle(Color.graphite)
                        .accessibilityLabel("Recorrente")
                }
            }
            Text(a.title)
                .font(.orvya(.body, weight: .semibold))
                .strikethrough(!a.isOpen)
                .foregroundStyle(a.isOpen ? Color.orvyaInk : Color.graphite)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let m = a.matter {
                Text(m.title)
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.graphite)
                    .lineLimit(2)
            } else if let c = a.consultation {
                Text(c.subject)
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.graphite)
                    .lineLimit(2)
            }
            if a.isRecord {
                Text("Registrado por \(directory.name(a.createdById)) em \(BR.dateTime(a.createdAt, timeZone: tz))")
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
            }
            if when != nil || showsResponsible {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let when {
                        Text(when)
                            .foregroundStyle(showsDate && a.isLate ? Color.statusDanger : Color.graphite)
                    }
                    Spacer(minLength: 4)
                    if showsResponsible {
                        Text(directory.responsibleName(a))
                            .foregroundStyle(Color.graphite)
                            .lineLimit(1)
                    }
                }
                .font(.orvya(.subheadline))
            }
            if !a.isOpen, let result = a.completionResult?.nilIfBlank {
                Text("\(a.isCanceled ? "Motivo do cancelamento" : "Resultado"): \(result) \(ActivityText.signature(a, directory, tz))")
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
                    .lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Data e hora (ou "Sem data"); nas listas já agrupadas por dia, só o horário ou "Dia todo".
    private func whenText(_ a: Activity, _ tz: TimeZone) -> String? {
        if showsDate { return ActivityText.when(a, tz).nilIfBlank ?? "Sem data" }
        if let time = ActivityText.timeOnly(a, tz) { return time }
        return a.isRecord ? nil : "Dia todo"
    }
}

private extension View {
    /// Prévia do menu de contexto do bloco da agenda em retângulo reto, sem recorte arredondado (que cortava a barra do tipo).
    @ViewBuilder func cardShape(_ enabled: Bool) -> some View {
        if enabled {
            contentShape(.contextMenuPreview, Rectangle())
        } else {
            self
        }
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
