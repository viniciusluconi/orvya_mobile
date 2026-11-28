import Foundation

/// Área de trabalho: resumo, mini calendário, widgets e os indicadores de outros módulos exibidos nela.
public struct WorkspaceService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    /// Compromissos (hoje, atrasados, próximos 7 dias) e processos (andamentos hoje, parados 30/60 dias).
    public func summary(responsibleIds: [String] = []) async throws -> WorkspaceSummary {
        var q = Query()
        q.add("responsibleIds", responsibleIds.joined(separator: ","))
        return try await client.send(.get("/workspace/summary", query: q.items))
    }

    /// Compromissos em aberto por dia do mês (`month` = "YYYY-MM").
    public func calendar(year: Int, month: Int) async throws -> WorkspaceCalendar {
        var q = Query()
        q.add("month", String(format: "%04d-%02d", year, month))
        return try await client.send(.get("/workspace/calendar", query: q.items))
    }

    public func myActivities(period: WorkspacePeriod = .week, responsibleIds: [String] = [], allPeople: Bool = false) async throws -> WorkspaceMyActivities {
        var q = Query()
        q.add("period", period.rawValue)
        q.add("responsibleIds", responsibleIds.joined(separator: ","))
        q.add("scope", allPeople ? "ALL" : "MINE")
        return try await client.send(.get("/dashboards/my-activities", query: q.items))
    }

    public func statistics() async throws -> WorkspaceStatistics {
        try await client.send(.get("/workspace/statistics"))
    }

    public func reminders() async throws -> WorkspaceReminders {
        try await client.send(.get("/workspace/reminders"))
    }

    public func matters() async throws -> [WorkspaceMatter] {
        try await client.send(.get("/workspace/matters"))
    }

    // MARK: - Card Financeiro (com `financial.access`)

    public func financialAccounts() async throws -> [WorkspaceFinancialAccount] {
        try await client.send(.get("/financial/accounts"))
    }

    /// Totais de Financeiro › Lançamentos no período (uma linha basta: interessa só `totals`).
    public func entriesTotals(from: LocalDate, to: LocalDate) async throws -> WorkspaceEntriesTotals? {
        var q = Query()
        q.add("from", from)
        q.add("to", to)
        q.add("limit", 1)
        let page: WorkspaceEntriesPage = try await client.send(.get("/financial/entries", query: q.items))
        return page.totals
    }

    public func chargeSummary(accountId: String, from: LocalDate, to: LocalDate) async throws -> WorkspaceChargeSummary {
        var q = Query()
        q.add("accountId", accountId)
        q.add("from", from)
        q.add("to", to)
        return try await client.send(.get("/financial/charges/summary", query: q.items))
    }

    // MARK: - Card Assinaturas eletrônicas (com o módulo `odsign`)

    public func envelopeCounts() async throws -> WorkspaceEnvelopeCounts {
        try await client.send(.get("/odsign/envelopes/counts"))
    }

    /// Concluídos hoje e na semana pela data de conclusão, a partir dos concluídos alterados nos últimos 7 dias
    /// (como `useCompletedEnvelopes` do web: até 10 páginas de 100).
    public func completedEnvelopes(today: LocalDate, timeZone: TimeZone) async throws -> WorkspaceEnvelopeTotals {
        let weekStart = Self.weekStart(of: today)
        var todayCount = 0
        var weekCount = 0
        var cursor: String?
        for _ in 0..<10 {
            var q = Query()
            q.add("folder", "completed")
            q.add("period", "7d")
            q.add("limit", 100)
            q.add("cursor", cursor)
            let page: Page<WorkspaceCompletedEnvelope> = try await client.send(.get("/odsign/envelopes", query: q.items))
            for e in page.items {
                guard let at = e.completedAt else { continue }
                let day = LocalDate(at, timeZone: timeZone)
                if day == today { todayCount += 1 }
                if day >= weekStart && day <= today { weekCount += 1 }
            }
            guard let next = page.nextCursor else { break }
            cursor = next
        }
        return WorkspaceEnvelopeTotals(today: todayCount, week: weekCount)
    }

    /// Domingo da semana (a semana vai de domingo a sábado, como na agenda).
    public static func weekStart(of day: LocalDate) -> LocalDate {
        let weekday = Calendar.utc.component(.weekday, from: day.utcDate) // 1 = domingo
        return day.adding(days: -(weekday - 1))
    }
}
