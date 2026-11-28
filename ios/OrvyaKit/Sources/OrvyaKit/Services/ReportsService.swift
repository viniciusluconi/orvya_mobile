import Foundation

/// Central de relatórios: contagem, PDF, exportação de dados e as listas de apoio dos filtros.
public struct ReportsService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    func filtersQuery(_ filters: ReportFilters) -> [URLQueryItem] {
        var q = Query()
        q.add("filters", filters.json)
        return q.items
    }

    /// `GET /reports/{type}/count?filters=`.
    public func count(_ type: ReportType, filters: ReportFilters) async throws -> ReportCount {
        try await client.send(.get("/reports/\(type.rawValue)/count", query: filtersQuery(filters)))
    }

    /// PDF do relatório (`GET /reports/{type}/print?filters=`).
    public func pdf(_ type: ReportType, filters: ReportFilters) async throws -> DownloadedFile {
        try await client.download(.get("/reports/\(type.rawValue)/print", query: filtersQuery(filters)), fallbackName: "\(type.rawValue).pdf")
    }

    /// Planilha (XLSX) ou CSV dos dados, pelo destino de cada relatório.
    public func export(_ target: ReportExportTarget) async throws -> DownloadedFile {
        try await client.download(.get(target.path, query: target.query), fallbackName: target.fileName)
    }

    /// Planilha de atendimentos com os registros (`GET /reports/consultations/export`).
    public func exportConsultations(filters: ReportFilters) async throws -> DownloadedFile {
        try await client.download(.get("/reports/consultations/export", query: filtersQuery(filters)), fallbackName: "atendimentos.xlsx")
    }

    // MARK: - Listas de apoio

    static func lookups(_ raw: JSONValue) -> [ReportLookup] {
        let list = raw.arrayValue ?? raw["items"]?.arrayValue ?? []
        return list.compactMap { v in
            guard let id = v["id"]?.stringValue else { return nil }
            return ReportLookup(id: id, name: v["name"]?.stringValue ?? id, chargeEnabled: v["chargeEnabled"]?.boolValue == true, chargeProvider: v["chargeProvider"]?.stringValue)
        }
    }

    /// Contas financeiras (`GET /financial/accounts`), com o credenciamento de cobrança.
    public func accounts() async throws -> [ReportLookup] {
        Self.lookups(try await client.send(.get("/financial/accounts"), as: JSONValue.self))
    }

    /// Centros de custo (`GET /financial/cost-centers`).
    public func costCenters() async throws -> [ReportLookup] {
        Self.lookups(try await client.send(.get("/financial/cost-centers"), as: JSONValue.self))
    }

    /// Listas de tarefas (`GET /task-lists`).
    public func taskLists() async throws -> [ReportLookup] {
        Self.lookups(try await client.send(.get("/task-lists"), as: JSONValue.self))
    }
}
