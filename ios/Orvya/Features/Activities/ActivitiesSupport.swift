import Foundation
import Observation
import OrvyaKit
import SwiftUI

// Apoio compartilhado das telas de atividades, agenda, área de trabalho e avisos.

/// Avisa as listas abertas que uma atividade mudou (equivale ao `invalidateActivities` do web).
@MainActor
@Observable
final class ActivityEvents {
    static let shared = ActivityEvents()
    private(set) var revision = 0

    func changed() { revision += 1 }
}

/// Nomes de membros e equipes do escritório (responsável, envolvidos, quem criou), recarregados por contexto.
@MainActor
@Observable
final class ActivityDirectory {
    static let shared = ActivityDirectory()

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
        let fresh = loadedAt.map { Date().timeIntervalSince($0) < 300 } ?? false
        guard force || loadedVersion != session.contextVersion || !fresh, !loading else { return }
        loading = true
        defer { loading = false }
        let version = session.contextVersion
        if loadedVersion != version {
            members = []
            teams = []
        }
        let lookup = LookupService(client: session.client)
        do {
            async let m = lookup.members()
            async let t = lookup.teams()
            let (mm, tt) = try await (m, t)
            guard version == session.contextVersion else { return }
            members = mm
            teams = tt
            loadedVersion = version
            loadedAt = Date()
            failed = false
        } catch {
            failed = true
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

    /// Nome da equipe (sem o prefixo "Equipe") ou do usuário responsável.
    func responsibleName(_ a: Activity) -> String {
        if let team = a.responsibleTeam { return team.name }
        if let t = teamName(a.responsibleTeamId) { return t }
        return name(a.responsibleId)
    }
}

/// Fuso das regras de agenda: o da pessoa (padrão America/Sao_Paulo).
extension SessionStore {
    var activityTimeZone: TimeZone { me?.timeZone ?? .saoPaulo }

    /// Escrita bloqueada: escritório em somente leitura ou acesso de suporte só leitura.
    var activityReadOnly: Bool { me?.isReadOnly ?? true }

    /// O que a pessoa pode fazer na atividade: as permissões do servidor (detalhe) ou a mesma matriz do shared.
    func activityPermissions(_ a: Activity) -> ActivityPermissions {
        guard !activityReadOnly, let member else { return ActivityPermissions(canEdit: false, canDelete: false, canComplete: false) }
        if let p = a.permissions { return p }
        let ref = a.ref
        return ActivityPermissions(canEdit: member.canEditActivity(ref), canDelete: member.canDeleteActivity(ref), canComplete: member.canCompleteActivity(ref))
    }

    /// Tipos que a pessoa pode criar (prazo e audiência ficam fora para o colaborador).
    var creatableActivityTypes: [ActivityType] {
        guard !activityReadOnly, let member else { return [] }
        return ActivityType.scheduled.filter { member.canCreateActivity($0) }
    }
}

enum ActivityClock {
    static func calendar(_ tz: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        c.locale = BR.locale
        return c
    }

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

    /// Mesmo horário em outro dia.
    static func moving(_ date: Date, to day: LocalDate, _ tz: TimeZone) -> Date {
        let hm = hourMinute(date, tz)
        return instant(day, hour: hm.hour, minute: hm.minute, tz)
    }

    /// Próxima meia hora (sugestão de início de eventos e audiências).
    static func nextHalfHour(_ tz: TimeZone, now: Date = Date()) -> Date {
        let cal = calendar(tz)
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let minute = c.minute ?? 0
        var comps = c
        comps.minute = minute < 30 ? 30 : 0
        let base = cal.date(from: comps) ?? now
        return minute < 30 ? base : base.addingTimeInterval(3600)
    }

    static func weekday(_ day: LocalDate) -> Int { Calendar.utc.component(.weekday, from: day.utcDate) }

    static func startOfWeek(_ day: LocalDate) -> LocalDate { day.adding(days: -(weekday(day) - 1)) }

    static func startOfMonth(_ day: LocalDate) -> LocalDate { LocalDate(year: day.year, month: day.month, day: 1) }

    static func endOfMonth(_ day: LocalDate) -> LocalDate { addingMonths(startOfMonth(day), 1).adding(days: -1) }

    static func addingMonths(_ day: LocalDate, _ n: Int) -> LocalDate {
        let date = Calendar.utc.date(byAdding: .month, value: n, to: startOfMonth(day).utcDate) ?? day.utcDate
        return LocalDate(date, timeZone: .utc)
    }

    /// "Seg", "Ter"… (cabeçalho do mês e da semana).
    static let weekdaySymbols = ["Dom", "Seg", "Ter", "Qua", "Qui", "Sex", "Sáb"]
}

extension ActivityType {
    /// Ícone do tipo nas listas e menus.
    var systemImage: String {
        switch self {
        case .task: "checklist"
        case .event: "calendar"
        case .deadline: "hourglass"
        case .hearing: "building.columns"
        case .record: "doc.text"
        }
    }

    /// Cor do tipo (faixa da agenda), dos tokens do catálogo.
    var tint: Color {
        switch self {
        case .task: .brandPrimary
        case .event: .statusSuccess
        case .deadline: .statusDanger
        case .hearing: .statusWarning
        case .record: .graphite
        }
    }

    /// Tom claro da cor do tipo, para a barra à esquerda do título no detalhe da atividade (pedido do dono do produto em
    /// 02/12/2026): a mesma cor, mais suave sobre o fundo, nos dois temas.
    var lightTint: Color { tint.opacity(0.45) }
}

/// Medidas da barra do tipo no detalhe da atividade: fina (2 pt), passando um pouco do título (recuo de 4 pt em cima e
/// embaixo), no tom claro do tipo (pedido do dono do produto em 03/12/2026). A lista e o formulário mostram só o texto, sem
/// a barra (pedido do dono do produto em 09/12/2026).
enum ActivityTypeBar {
    static let width: CGFloat = 2
    static let inset: CGFloat = 4
}

enum ActivityText {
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

    /// Horário para as linhas já agrupadas por dia ("14:30" ou "14:30 – 15:30").
    static func timeOnly(_ a: Activity, _ tz: TimeZone) -> String? {
        guard a.hasScheduledTime, let start = a.startAt else { return nil }
        let end = a.endAt.map { " – " + BR.time($0, timeZone: tz) } ?? ""
        return BR.time(start, timeZone: tz) + end
    }

    static func statusLabel(_ a: Activity) -> String { a.isLate ? "Atrasada" : ActivityStatus.label(a.status) }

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

    /// Assinatura do resultado: "(Nome às dd/mm/aaaa hh:mm)".
    @MainActor
    static func signature(_ a: Activity, _ directory: ActivityDirectory, _ tz: TimeZone) -> String {
        var parts: [String] = []
        if let by = a.completedById { parts.append(directory.name(by)) }
        if let at = a.completedAt { parts.append(BR.dateTime(at, timeZone: tz).replacingOccurrences(of: " às ", with: " ")) }
        return parts.isEmpty ? "" : "(" + parts.joined(separator: " às ") + ")"
    }

    /// Texto plano de um HTML simples (registros), sem marcação.
    static func plainText(fromHTML html: String?) -> String {
        guard let html, !html.isEmpty else { return "" }
        var s = html.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "</(p|div|li|h[1-6]|blockquote|tr)>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&amp;": "&"]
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
}

/// Lembrete por WhatsApp montado no aparelho, como `reminder.ts` do web.
enum ActivityReminder {
    private static let pairs: [(String, String)] = [
        ("Autor", "Réu"), ("Acusante", "Acusado"), ("Adotante", "Adotado"), ("Agravante", "Agravado"), ("Apelante", "Apelado"),
        ("Comunicante", "Comunicado"), ("Corrigente", "Corrigido"), ("Embargante", "Embargado"), ("Excipiente", "Excepto"),
        ("Exequente", "Executado"), ("Expropriante", "Expropriado"), ("Impetrante", "Impetrado"), ("Impugnante", "Impugnado"),
        ("Interpelante", "Interpelado"), ("Inventariante", "Inventariado"), ("Noticiante", "Noticiado"), ("Notificante", "Notificado"),
        ("Nunciante", "Nunciado"), ("Ofendido", "Ofensor"), ("Opoente", "Oposto"), ("Reclamante", "Reclamado"), ("Recorrente", "Recorrido"),
        ("Representante", "Representado"), ("Requerente", "Requerido"), ("Suscitante", "Suscitado"),
    ]

    private static func normalize(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: BR.locale)
    }

    private static let active: Set<String> = Set((pairs.map(\.0) + ["Autora", "Polo Ativo"]).map(normalize))
    private static let passive: Set<String> = Set((pairs.map(\.1) + ["Ré", "Requerida", "Reclamada", "Executada", "Impetrada", "Recorrida", "Apelada", "Agravada", "Polo Passivo"]).map(normalize))

    /// `true` polo ativo, `false` passivo, `nil` outros.
    static func pole(_ roleName: String?) -> Bool? {
        let r = normalize(roleName ?? "")
        if active.contains(r) { return true }
        if passive.contains(r) { return false }
        return nil
    }

    static func message(_ d: ActivityDetail, _ tz: TimeZone) -> String {
        let a = d.activity
        var lines = ["*Lembrete*", "", "\(a.type.label): \(a.title)"]
        let day = a.startAt.map { LocalDate($0, timeZone: tz) } ?? a.dueDate
        if let day { lines.append("Data: \(BR.date(day))") }
        if a.allDay {
            lines.append("Horário: Dia inteiro")
        } else if let start = a.startAt {
            var until = ""
            if let end = a.endAt {
                let endDay = LocalDate(end, timeZone: tz)
                until = " às " + (endDay != LocalDate(start, timeZone: tz) ? BR.date(endDay) + " " : "") + BR.time(end, timeZone: tz)
            }
            lines.append("Horário: \(BR.time(start, timeZone: tz))\(until)")
        }
        if let m = d.matterDetail {
            if let cnj = m.cnjNumber { lines.append("Processo: \(cnj)") }
            let parties = m.parties ?? []
            func names(_ isActive: Bool) -> String {
                parties.filter { pole($0.roleName) == isActive }.map { $0.contactName.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
            }
            let act = names(true)
            let pas = names(false)
            if !act.isEmpty || !pas.isEmpty {
                lines += ["", "Partes:"]
                if !act.isEmpty { lines.append("Polo ativo: \(act)") }
                if !act.isEmpty && !pas.isEmpty { lines.append("X") }
                if !pas.isEmpty { lines.append("Polo passivo: \(pas)") }
            } else {
                lines.append("Processo/caso: \(m.title)")
            }
            let others = parties.filter { pole($0.roleName) == nil }.map { $0.contactName.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !others.isEmpty { lines.append("Outros envolvidos: \(others.joined(separator: ", "))") }
        }
        if let c = a.consultation { lines.append("Atendimento: \(c.subject)") }
        if let m = a.modality { lines.append("Modalidade: \(ActivityModality.label(m))") }
        if let l = a.location?.trimmingCharacters(in: .whitespaces), !l.isEmpty { lines.append("Local: \(l)") }
        let court = [a.courthouse, a.courtRoom].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " — ")
        if !court.isEmpty { lines.append("Fórum/sala: \(court)") }
        if let url = a.meetingUrl?.trimmingCharacters(in: .whitespaces), !url.isEmpty {
            lines += ["", "\(a.type == .hearing ? "Link da audiência" : "Link da reunião"): \(url)"]
        }
        if let desc = a.description?.trimmingCharacters(in: .whitespacesAndNewlines), !desc.isEmpty {
            lines += ["", "Observações:\n\(desc)"]
        }
        return lines.joined(separator: "\n")
    }

    /// `wa.me/?text=`: o WhatsApp abre e a pessoa escolhe a conversa.
    static func whatsappURL(_ d: ActivityDetail, _ tz: TimeZone) -> URL? {
        var comps = URLComponents(string: "https://wa.me/")
        comps?.queryItems = [URLQueryItem(name: "text", value: message(d, tz))]
        return comps?.url
    }
}

/// Selo de prioridade (ponto de exclamação na cor do nível).
struct PriorityMark: View {
    let value: Int

    var body: some View {
        if value > 0 {
            Image(systemName: "exclamationmark")
                .font(.orvya(.caption, weight: .bold))
                .foregroundStyle(color)
                .accessibilityLabel(ActivityPriority.text(value))
        }
    }

    private var color: Color {
        switch value {
        case 3: .statusDanger
        case 2: .statusWarning
        default: .brandPrimary
        }
    }
}

/// Erro compacto dentro de uma seção de lista (o estado de tela inteira fica grande demais numa linha).
struct InlineRetryRow: View {
    let error: Error
    let retry: () async -> Void

    var body: some View {
        HStack(spacing: 12) {
            Label((error as? APIError)?.userMessage ?? APIError.genericMessage, systemImage: "exclamationmark.triangle")
                .font(.orvya(.footnote))
                .foregroundStyle(Color.statusDanger)
            Spacer(minLength: 8)
            Button("Tentar novamente") { Task { await retry() } }
                .font(.orvya(.footnote))
                .buttonStyle(.borderless)
        }
    }
}

/// Barra "Desfazer" depois de uma exclusão em lote (o toast do app não tem ação).
struct UndoBar: View {
    let message: String
    let undo: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(message).font(.orvya(.subheadline)).frame(maxWidth: .infinity, alignment: .leading)
            // Área de toque de 44 pt, sem aumentar a altura da barra (como o X ao lado).
            Button(action: undo) {
                Text("Desfazer")
                    .font(.orvya(.subheadline, weight: .semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .padding(.vertical, -12)
            .accessibilityIdentifier("activities.desfazer")
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .padding(.vertical, -12)
            .accessibilityLabel("Fechar")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .orvyaSurface(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

/// Telas internas do grupo, empilhadas por valor (como o `AppRoute`), para não misturar links por destino com o caminho da aba.
enum ActivitiesRoute: Hashable {
    case agenda(AgendaPreset)
    case trash
    case comments
}

extension View {
    /// Destinos de `ActivitiesRoute`; declarado nas telas do grupo que abrem essas rotas.
    func activitiesDestinations() -> some View {
        navigationDestination(for: ActivitiesRoute.self) { route in
            switch route {
            case let .agenda(p): AgendaScreen(initialMode: p.mode, initialDate: p.date, initialRange: p.range, initialOverdue: p.overdue, title: p.title)
            case .trash: ActivityTrashView()
            case .comments: RecentCommentsView()
            }
        }
    }
}

extension AppRouter {
    /// Empilha uma tela interna do grupo na folha (ou na Pesquisa em tela inteira) aberta ou, sem elas, na pilha da aba.
    func push(_ route: ActivitiesRoute) {
        if sheet != nil || fullScreen != nil {
            sheetPath.append(route)
        } else {
            var path = paths[tab] ?? NavigationPath()
            path.append(route)
            paths[tab] = path
        }
    }
}
