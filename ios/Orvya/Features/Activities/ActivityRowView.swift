import OrvyaKit
import SwiftUI

/// Linha de atividade das listas (Atividades e Agenda em lista), no desenho da lista do web: o círculo de concluir à
/// esquerda, o tipo na cor dele, o título, o processo (ou atendimento), a data com o horário e o responsável.
struct ActsRow: View {
    let activity: Activity
    let center: ActsActionCenter
    var showsDate = true
    var showsResponsible = true

    @Environment(SessionStore.self) private var session
    @State private var directory = ActsDirectory.shared

    var body: some View {
        let p = ActsPerms.of(activity, session)
        HStack(alignment: .top, spacing: OSpace.md) {
            ActsCompletionButton(activity: activity, enabled: p.canComplete && !center.busyIds.contains(activity.id)) {
                center.toggleCompletion(activity)
            }
            NavigationLink(value: AppRoute.activity(id: activity.id)) {
                ActsRowContent(activity: activity, showsDate: showsDate, showsResponsible: showsResponsible,
                               responsible: directory.responsibleName(activity))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, OSpace.md)
        .opacity(center.busyIds.contains(activity.id) ? 0.5 : 1)
        .accessibilityIdentifier("activities.row")
        .task { await directory.ensure(session) }
    }
}

/// A mesma linha no modo de seleção: a caixa de seleção no lugar do círculo e o toque marca a linha.
struct ActsSelectableRow: View {
    let activity: Activity
    let isSelected: Bool
    let toggle: () -> Void

    @Environment(SessionStore.self) private var session
    @State private var directory = ActsDirectory.shared

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .top, spacing: OSpace.md) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isSelected ? Color.oPrimary : Color.oSurface)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(isSelected ? Color.oPrimary : Color.oBorder, lineWidth: 1.5)
                    if isSelected { IconView(.check, size: 13).foregroundStyle(Color.oOnPrimary) }
                }
                .frame(width: 22, height: 22)
                .padding(.top, 2)
                ActsRowContent(activity: activity, showsDate: true, showsResponsible: true,
                               responsible: directory.responsibleName(activity))
            }
            .padding(.vertical, OSpace.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task { await directory.ensure(session) }
    }
}

/// Círculo de concluir do web (`ActivityCompletionButton`): vazio em aberto, verde com o visto quando concluída.
struct ActsCompletionButton: View {
    let activity: Activity
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        if activity.isRecord {
            IconView(.fileAlt, size: 20)
                .foregroundStyle(Color.oTextMuted)
                .frame(width: 28, height: 28)
        } else {
            Button(action: action) {
                ZStack {
                    Circle()
                        .strokeBorder(borderColor, lineWidth: 1.5)
                        .background(Circle().fill(fillColor))
                    if activity.isDone {
                        IconView(.check, size: 14).foregroundStyle(Color.white)
                    } else if activity.isCanceled {
                        IconView(.times, size: 13).foregroundStyle(Color.oTextMuted)
                    }
                }
                .frame(width: 24, height: 24)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.5)
            .accessibilityLabel(ActsText.completionLabel(activity))
            .accessibilityIdentifier("activities.row.complete")
        }
    }

    private var borderColor: Color {
        if activity.isDone { return .oSuccess }
        if activity.isCanceled { return .oBorder }
        return ActsStyle.color(activity.type)
    }

    private var fillColor: Color {
        if activity.isDone { return .oSuccess }
        if activity.isCanceled { return .oSubtle }
        return .clear
    }
}

/// Conteúdo da linha (sem o toque).
struct ActsRowContent: View {
    let activity: Activity
    var showsDate = true
    var showsResponsible = true
    var responsible: String = ""

    @Environment(SessionStore.self) private var session

    var body: some View {
        let a = activity
        VStack(alignment: .leading, spacing: 4) {
            typeLine
            Text(a.title)
                .font(.oHeadline)
                .strikethrough(!a.isOpen)
                .foregroundStyle(a.isOpen ? Color.oText : Color.oTextMuted)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let link = a.matter?.title ?? a.consultation?.subject {
                Text(link)
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oTextMuted)
                    .lineLimit(1)
            }
            if let cnj = a.matter?.cnjNumber, !cnj.isEmpty {
                Text(BR.cnj(cnj)).font(.oCaption).foregroundStyle(Color.oTextSubtle).lineLimit(1)
            }
            metaLine
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var typeLine: some View {
        let a = activity
        return HStack(spacing: 6) {
            ODot(color: ActsStyle.color(a.type), size: 7)
            Text(a.type.label)
                .font(.oCaptionMedium)
                .foregroundStyle(a.type == .hearing ? Color.oText : ActsStyle.color(a.type))
            ActsPriorityFlag(value: a.isRecord ? 0 : a.priority)
            if a.isRecurring { IconView(.`repeat`, size: 12).foregroundStyle(Color.oTextMuted).accessibilityLabel("Recorrente") }
            Spacer(minLength: 4)
            statusBadge
        }
    }

    @ViewBuilder private var statusBadge: some View {
        let a = activity
        if a.isDone {
            OBadge("Concluída", tone: .success, style: .solid)
        } else if a.isCanceled {
            OBadge("Cancelada", tone: .danger, style: .solid)
        } else if a.isLate {
            OBadge("Atrasada", tone: .danger, style: .soft)
        }
    }

    private var metaLine: some View {
        let a = activity
        let tz = session.me?.timeZone ?? .current
        return HStack(spacing: OSpace.md) {
            if a.isRecord {
                Text("Registrado em \(BR.dateTime(a.startAt ?? a.createdAt, timeZone: tz))")
                    .lineLimit(1)
            } else {
                if showsDate {
                    HStack(spacing: 4) {
                        IconView(.calendarAlt, size: 12)
                        Text(ActsText.dayLabel(a, tz) ?? "Sem data")
                    }
                    .foregroundStyle(a.isLate ? Color.oDanger : Color.oTextMuted)
                }
                if let time = ActsText.timeOnly(a, tz) {
                    HStack(spacing: 4) {
                        IconView(.clock, size: 12)
                        Text(time)
                    }
                }
                if showsResponsible, !responsible.isEmpty {
                    HStack(spacing: 4) {
                        IconView(a.responsibleTeamId != nil ? OIcon.users : OIcon.user, size: 12)
                        Text(responsible).lineLimit(1)
                    }
                }
            }
            if a.commentCount > 0 {
                HStack(spacing: 3) {
                    IconView(.commentAlt, size: 12)
                    Text("\(a.commentCount)")
                }
                .accessibilityLabel("\(a.commentCount) comentários")
            }
            if a.checklistCount > 0 {
                IconView(.listUl, size: 12).accessibilityLabel("Com checklist")
            }
        }
        .font(.oFootnote)
        .foregroundStyle(Color.oTextMuted)
        .monospacedDigit()
    }
}
