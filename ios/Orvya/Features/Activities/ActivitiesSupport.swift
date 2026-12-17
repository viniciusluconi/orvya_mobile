import Foundation
import Observation
import OrvyaKit
import SwiftUI

// Apoio compartilhado das telas da Agenda e das Atividades (cores dos tipos, datas, nomes das pessoas e permissões).

// MARK: - Rotas internas

/// Telas internas do grupo empilhadas a partir das raízes (Agenda e Atividades).
enum ActsRoute: Hashable {
    case trash
    case comments
}

extension View {
    /// Destinos de `ActsRoute`; aplicado nas telas raiz do grupo.
    func actsDestinations() -> some View {
        navigationDestination(for: ActsRoute.self) { route in
            switch route {
            case .trash: ActsTrashScreen()
            case .comments: ActsRecentCommentsScreen()
            }
        }
    }
}

// MARK: - Aparência dos tipos

/// Cores, tons e ícones por tipo, como o web (`TYPE_COLOR`): tarefa azul, evento verde, prazo vermelho e audiência navy.
enum ActsStyle {
    static func color(_ type: ActivityType) -> Color {
        switch type {
        case .task: .oPrimary
        case .event: .oSuccess
        case .deadline: .oDanger
        case .hearing: .oNavy
        case .record: .oTextMuted
        }
    }

    static func tone(_ type: ActivityType) -> OTone {
        switch type {
        case .task: .primary
        case .event: .success
        case .deadline: .danger
        case .hearing: .navy
        case .record: .neutral
        }
    }

    static func icon(_ type: ActivityType) -> OIcon {
        switch type {
        case .task: .checkSquare
        case .event: .calendar
        case .deadline: .clock
        case .hearing: .gavel
        case .record: .fileAlt
        }
    }

    /// Bandeira da prioridade: vermelha (alta), laranja (média) e azul (baixa).
    static func priorityColor(_ value: Int) -> Color {
        switch value {
        case 3: .oDanger
        case 2: .oWarning
        case 1: .oPrimary
        default: .oTextSubtle
        }
    }
}

// MARK: - Datas

/// Contas de calendário no fuso da pessoa.
enum ActsClock {
    static func calendar(_ tz: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        c.locale = BR.locale
        return c
    }

    static func today(_ tz: TimeZone) -> LocalDate { LocalDate(Date(), timeZone: tz) }

    /// Instante de `hour:minute` no dia, no fuso informado.
    static func instant(_ day: LocalDate, hour: Int, minute: Int, _ tz: TimeZone) -> Date {
        calendar(tz).date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute)) ?? day.utcDate
    }

    /// Meio-dia do dia no fuso: valor estável para seletores só de data.
    static func noon(_ day: LocalDate, _ tz: TimeZone) -> Date { instant(day, hour: 12, minute: 0, tz) }

    static func hourMinute(_ date: Date, _ tz: TimeZone) -> (hour: Int, minute: Int) {
        let c = calendar(tz).dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0, c.minute ?? 0)
    }

    /// Minutos desde a meia-noite (no fuso).
    static func minutes(_ date: Date, _ tz: TimeZone) -> Int {
        let hm = hourMinute(date, tz)
        return hm.hour * 60 + hm.minute
    }

    /// Mesmo horário em outro dia.
    static func moving(_ date: Date, to day: LocalDate, _ tz: TimeZone) -> Date {
        let hm = hourMinute(date, tz)
        return instant(day, hour: hm.hour, minute: hm.minute, tz)
    }

    /// Próxima meia hora (sugestão de início de eventos e audiências).
    static func nextHalfHour(_ tz: TimeZone, now: Date = Date()) -> Date {
        let cal = calendar(tz)
        var c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let minute = c.minute ?? 0
        c.minute = minute < 30 ? 30 : 0
        c.second = 0
        let base = cal.date(from: c) ?? now
        return minute < 30 ? base : base.addingTimeInterval(3600)
    }

    /// 1 = domingo … 7 = sábado.
    static func weekday(_ day: LocalDate) -> Int { Calendar.utc.component(.weekday, from: day.utcDate) }

    static func startOfWeek(_ day: LocalDate) -> LocalDate { day.adding(days: -(weekday(day) - 1)) }

    static func startOfMonth(_ day: LocalDate) -> LocalDate { LocalDate(year: day.year, month: day.month, day: 1) }

    static func endOfMonth(_ day: LocalDate) -> LocalDate { addingMonths(startOfMonth(day), 1).adding(days: -1) }

    static func addingMonths(_ day: LocalDate, _ n: Int) -> LocalDate {
        let date = Calendar.utc.date(byAdding: .month, value: n, to: startOfMonth(day).utcDate) ?? day.utcDate
        return LocalDate(date, timeZone: .utc)
    }

    static func days(from: LocalDate, to: LocalDate) -> [LocalDate] {
        var out: [LocalDate] = []
        var d = from
        while d <= to, out.count < 62 {
            out.append(d)
            d = d.adding(days: 1)
        }
        return out
    }

    /// "Dom", "Seg"… (cabeçalhos da semana e do mês).
    static let weekdaySymbols = ["Dom", "Seg", "Ter", "Qua", "Qui", "Sex", "Sáb"]
    /// "D", "S", "T"… (faixa da semana).
    static let weekdayLetters = ["D", "S", "T", "Q", "Q", "S", "S"]
    static let months = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro",
                         "outubro", "novembro", "dezembro"]
    static let shortMonths = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]
}

// MARK: - Textos

enum ActsText {
    /// Data e hora de exibição (dd/mm/aaaa [HH:mm – HH:mm]), como `whenLabel` do web.
    static func when(_ a: Activity, _ tz: TimeZone) -> String {
        if a.type == .record, let start = a.startAt {
            return a.allDay ? BR.date(start, timeZone: tz) : BR.dateTime(start, timeZone: tz)
        }
        if a.hasScheduledTime, let start = a.startAt {
            let end = a.endAt.map { " – " + BR.time($0, timeZone: tz) } ?? ""
            return "\(BR.date(start, timeZone: tz)) \(BR.time(start, timeZone: tz))\(end)"
        }
        if let due = a.dueDate { return BR.date(due) }
        if let start = a.startAt { return BR.date(start, timeZone: tz) }
        return ""
    }

    /// Só a data, com "Hoje" e "Amanhã" por extenso.
    static func dayLabel(_ a: Activity, _ tz: TimeZone) -> String? {
        guard let day = a.scheduleDay(timeZone: tz) else { return nil }
        return relativeDay(day, tz)
    }

    static func relativeDay(_ day: LocalDate, _ tz: TimeZone) -> String {
        let today = ActsClock.today(tz)
        if day == today { return "Hoje" }
        if day == today.adding(days: 1) { return "Amanhã" }
        if day == today.adding(days: -1) { return "Ontem" }
        return BR.date(day)
    }

    /// Horário ("14:30" ou "14:30 – 15:30") quando há hora marcada.
    static func timeOnly(_ a: Activity, _ tz: TimeZone) -> String? {
        guard a.hasScheduledTime, let start = a.startAt else { return nil }
        let end = a.endAt.map { " – " + BR.time($0, timeZone: tz) } ?? ""
        return BR.time(start, timeZone: tz) + end
    }

    /// Cabeçalho de dia: "Hoje · qua., 17 de dez." ou "qua., 17 de dez.".
    static func dayHeader(_ day: LocalDate, _ tz: TimeZone) -> String {
        let today = ActsClock.today(tz)
        let base = BR.weekdayShort(day)
        if day == today { return "Hoje · \(base)" }
        if day == today.adding(days: 1) { return "Amanhã · \(base)" }
        return base.capitalizedFirst
    }

    static func statusLabel(_ a: Activity) -> String { a.isLate ? "Atrasada" : ActivityStatus.label(a.status) }

    static func statusTone(_ a: Activity) -> OTone {
        if a.isLate { return .danger }
        if a.isDone { return .success }
        if a.isCanceled { return .neutral }
        return .primary
    }

    /// "1 dia antes", "2 horas antes".
    static func alert(_ a: Activity) -> String? {
        guard let n = a.alertAmount, n > 0 else { return nil }
        let unit = a.alertUnit == "HOURS" ? (n == 1 ? "hora" : "horas") : (n == 1 ? "dia" : "dias")
        return "\(n) \(unit) antes"
    }

    static func completionLabel(_ a: Activity) -> String {
        if a.isOpen { return "Concluir \(a.type.noun)" }
        return a.type == .task && a.isDone ? "Marcar como não concluída" : "Reabrir \(a.type.noun)"
    }

    static func plural(_ n: Int) -> String { n == 1 ? "1 atividade" : "\(n) atividades" }

    static func recurrence(_ a: Activity) -> String? {
        guard let rule = a.recurrenceRule else { return nil }
        return ActivityRecurrence.label(rule) + (a.recurrenceUntil.map { " até \(BR.date($0))" } ?? "")
    }

    /// Texto plano de um HTML simples (registros), sem marcação.
    static func plainText(fromHTML html: String?) -> String {
        guard let html, !html.isEmpty else { return "" }
        var s = html.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "</(p|div|li|h[1-6]|blockquote|tr)>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities: [(String, String)] = [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        return s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Texto simples → HTML de parágrafos (registros escritos no iPhone).
    static func html(fromPlain text: String) -> String {
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\n\n")
            .map { "<p>" + escape($0).replacingOccurrences(of: "\n", with: "<br>") + "</p>" }
            .joined()
    }

    /// O HTML tem marcação além de parágrafos e quebras (negrito, listas…)?
    static func hasRichFormatting(_ html: String?) -> Bool {
        guard let html else { return false }
        let stripped = html.replacingOccurrences(of: "</?(p|br)\\s*/?>", with: "", options: [.regularExpression, .caseInsensitive])
        return stripped.range(of: "<[a-zA-Z]", options: .regularExpression) != nil
    }

    static func errorMessage(_ error: Error) -> String {
        (error as? APIError)?.userMessage ?? (error as? LocalizedError)?.errorDescription ?? APIError.genericMessage
    }
}

// MARK: - Pessoas e equipes

/// Responsável escolhido: um usuário ou uma equipe.
enum ActsResponsible: Hashable, Sendable {
    case user(String)
    case team(String)

    static func of(_ a: Activity) -> ActsResponsible? {
        if let team = a.responsibleTeamId { return .team(team) }
        return a.responsibleId.map { .user($0) }
    }

    var patch: ActivityQuickPatch {
        switch self {
        case let .user(id): ActivityQuickPatch(responsibleId: id)
        case let .team(id): ActivityQuickPatch(responsibleTeamId: id)
        }
    }
}

/// Nomes dos membros e das equipes do escritório (responsável, envolvidos, quem criou), relidos por contexto.
@MainActor
@Observable
final class ActsDirectory {
    static let shared = ActsDirectory()

    private(set) var members: [MemberLookup] = []
    private(set) var teams: [TeamLookup] = []
    private(set) var failed = false
    @ObservationIgnored private var loadedVersion: Int?
    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private var loading = false

    var activeMembers: [MemberLookup] { members.filter { $0.status == nil || $0.status == "ACTIVE" } }
    /// Equipes com membros (só elas podem responder por atividades).
    var assignableTeams: [TeamLookup] { teams.filter { !$0.memberIds.isEmpty } }

    func ensure(_ session: SessionStore, force: Bool = false) async {
        let version = session.contextVersion
        let fresh = loadedAt.map { Date().timeIntervalSince($0) < 300 } ?? false
        guard force || loadedVersion != version || !fresh, !loading else { return }
        loading = true
        defer { loading = false }
        if loadedVersion != version {
            members = []
            teams = []
        }
        let lookup = LookupService(client: session.client)
        do {
            let list = try await lookup.members()
            guard version == session.contextVersion else { return }
            members = list
            failed = false
            loadedVersion = version
            loadedAt = Date()
        } catch {
            failed = true
            return
        }
        if let list = try? await lookup.teams(), version == session.contextVersion {
            teams = list
        }
    }

    func name(_ userId: String?) -> String {
        guard let userId else { return "—" }
        return members.first { $0.userId == userId }?.name ?? "Usuário"
    }

    func teamName(_ teamId: String?) -> String? {
        guard let teamId else { return nil }
        return teams.first { $0.id == teamId }?.name
    }

    /// Nome da equipe ou do usuário responsável.
    func responsibleName(_ a: Activity) -> String {
        if let team = a.responsibleTeam { return team.name }
        if let t = teamName(a.responsibleTeamId) { return t }
        if a.responsibleId == nil { return "Sem responsável" }
        return name(a.responsibleId)
    }

    func label(_ choice: ActsResponsible?) -> String {
        switch choice {
        case let .user(id): name(id)
        case let .team(id): teamName(id) ?? "Equipe"
        case nil: "Selecione"
        }
    }
}

// MARK: - Permissões

/// O que a pessoa pode fazer na atividade: as permissões do servidor (detalhe) ou a mesma matriz do web.
@MainActor
enum ActsPerms {
    static let none = ActivityPermissions(canEdit: false, canDelete: false, canComplete: false)

    static func readOnly(_ session: SessionStore) -> Bool { session.me?.isReadOnly ?? true }

    static func of(_ a: Activity, _ session: SessionStore) -> ActivityPermissions {
        guard !readOnly(session), let m = session.member else { return none }
        if let p = a.permissions { return p }
        if a.isRecord {
            return ActivityPermissions(canEdit: m.canEditRecord(createdById: a.createdById, responsibleId: a.responsibleId),
                                       canDelete: m.canDeleteRecord(createdById: a.createdById), canComplete: false)
        }
        let ref = a.ref
        return ActivityPermissions(canEdit: m.canEditActivity(ref), canDelete: m.canDeleteActivity(ref), canComplete: m.canCompleteActivity(ref))
    }

    static func of(_ d: ActivityDetail, _ session: SessionStore) -> ActivityPermissions {
        guard !readOnly(session), session.member != nil else { return none }
        return d.permissions
    }

    /// Tipos que a pessoa pode criar (prazo e audiência ficam fora para o colaborador).
    static func creatableTypes(_ session: SessionStore) -> [ActivityType] {
        guard !readOnly(session), let m = session.member else { return [] }
        return ActivityType.scheduled.filter { m.canCreateActivity($0) }
    }

    static func canCreate(_ session: SessionStore) -> Bool { !creatableTypes(session).isEmpty }
}

// MARK: - Peças visuais

/// Selo do tipo na cor dele ("TAREFA", "PRAZO").
struct ActsTypeBadge: View {
    let type: ActivityType

    var body: some View {
        OBadge(type.label, tone: ActsStyle.tone(type), icon: ActsStyle.icon(type))
    }
}

/// Bandeira de prioridade (some em "sem prioridade").
struct ActsPriorityFlag: View {
    let value: Int

    var body: some View {
        if value > 0 {
            IconView(.flag, size: 12)
                .foregroundStyle(ActsStyle.priorityColor(value))
                .accessibilityHidden(false)
                .accessibilityLabel(ActivityPriority.text(value))
        }
    }
}

/// Faixa vertical na cor do tipo (agenda e cabeçalho do detalhe).
struct ActsTypeStripe: View {
    let type: ActivityType
    var width: CGFloat = 3

    var body: some View {
        RoundedRectangle(cornerRadius: width / 2, style: .continuous)
            .fill(ActsStyle.color(type))
            .frame(width: width)
            .accessibilityHidden(true)
    }
}

/// Erro compacto dentro de um cartão, com "Tentar novamente".
struct ActsInlineError: View {
    let error: Error
    let retry: () async -> Void

    var body: some View {
        HStack(spacing: OSpace.sm) {
            IconView(.exclamationTriangle, size: 12).foregroundStyle(Color.oDanger)
            Text(ActsText.errorMessage(error)).font(.oFootnote).foregroundStyle(Color.oDanger)
            Spacer(minLength: OSpace.sm)
            OTextLink("Tentar novamente") { Task { await retry() } }
                .font(.oFootnoteMedium)
        }
    }
}

/// Aparência da ficha de filtro (`OChip`) para usar como rótulo de `Menu`: pílula branca com contorno e a seta "˅";
/// ativa, fica no azul claro.
struct ActsChipLabel: View {
    let title: String
    var icon: OIcon?
    var isSelected = false
    var showsChevron = true

    var body: some View {
        HStack(spacing: 5) {
            if let icon { IconView(icon, size: 12) }
            Text(title).font(.oSubheadline).lineLimit(1)
            if showsChevron { IconView(.angleDown, size: 12) }
        }
        .foregroundStyle(isSelected ? Color.oPrimaryText : Color.oText)
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .background(Capsule().fill(isSelected ? Color.oPrimarySoft : Color.oSurface))
        .overlay(Capsule().strokeBorder(isSelected ? Color.oPrimary.opacity(0.6) : Color.oBorder, lineWidth: 1))
        .contentShape(Capsule())
    }
}

/// Esqueleto de carregamento dentro de um cartão branco, sobre o fundo cinza.
struct ActsSkeletonCard: View {
    var rows = 6

    var body: some View {
        VStack(spacing: 0) {
            OSkeletonList(rows: rows)
                .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
                .padding(OSpace.page)
            Spacer(minLength: 0)
        }
    }
}
