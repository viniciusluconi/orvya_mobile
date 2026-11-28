import Foundation

/// Cobranças do escritório aos seus clientes no provedor credenciado na conta (Asaas ou Efí), credenciamento do
/// provedor e certificado/saldo/extrato da Efí (backend/app/Modules/{Asaas,Efi}). Todas com `financial.access`;
/// credenciar, trocar padrões e certificado exigem também administrador.
public struct FinancialChargesService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    /// Ids do provedor (`pay_…`, numéricos da Efí, `carnet:<id>`) vão no caminho como estão: o `APIClient` codifica a URL.
    private static func path(_ id: String) -> String { id.replacingOccurrences(of: "/", with: "") }

    private struct AccountBody: Encodable { let accountId: String }

    // MARK: - Situação, listagem e exportação

    public func summary(accountId: String, filters: FinChargeFilters = FinChargeFilters()) async throws -> FinChargeSummary {
        try await client.send(.get("/financial/charges/summary", query: filters.query(accountId: accountId, list: false).items))
    }

    public func list(accountId: String, filters: FinChargeFilters = FinChargeFilters(), page: Int = 1, pageSize: Int = 30) async throws -> FinChargesPage {
        var q = filters.query(accountId: accountId, list: true)
        q.add("page", page)
        q.add("pageSize", pageSize)
        return try await client.send(.get("/financial/charges", query: q.items))
    }

    /// Todas as linhas do filtro (seleção "todos"), de 100 em 100.
    public func listAll(accountId: String, filters: FinChargeFilters, max: Int = 1000) async throws -> [FinChargeRow] {
        var out: [FinChargeRow] = []
        var page = 1
        while true {
            let p = try await list(accountId: accountId, filters: filters, page: page, pageSize: 100)
            out += p.items
            if !p.hasMore || p.items.isEmpty || out.count >= max { break }
            page += 1
        }
        return out
    }

    /// CSV das cobranças do filtro (`cobrancas-AAAA-MM-DD.csv`).
    public func exportCSV(accountId: String, filters: FinChargeFilters = FinChargeFilters()) async throws -> DownloadedFile {
        try await client.download(.get("/financial/charges/export", query: filters.query(accountId: accountId, list: true).items), fallbackName: "cobrancas.csv")
    }

    /// PDF com os boletos (1 a 50 cobranças; `carnet:<id>` traz o carnê).
    public func boletos(accountId: String, ids: [String]) async throws -> DownloadedFile {
        let query = [URLQueryItem(name: "accountId", value: accountId), URLQueryItem(name: "ids", value: ids.joined(separator: ","))]
        return try await client.download(.get("/financial/charges/boletos", query: query), fallbackName: ids.count == 1 ? "boleto-\(ids[0]).pdf" : "boletos.pdf")
    }

    // MARK: - Emissão, edição e remoção

    public func create(_ input: FinChargeInput) async throws -> FinChargeRow {
        try await client.send(.post("/financial/charges", input))
    }

    public func update(_ id: String, _ input: FinChargeInput) async throws -> FinChargeRow {
        var body = input
        body.contactId = nil
        body.installmentCount = nil
        return try await client.send(.put("/financial/charges/\(Self.path(id))", body))
    }

    public func remove(_ id: String, accountId: String) async throws {
        try await client.execute(Endpoint(.delete, "/financial/charges/\(Self.path(id))", query: [URLQueryItem(name: "accountId", value: accountId)]))
    }

    /// Até 50 por chamada; `carnet:<id>` cancela as parcelas em aberto do carnê.
    public func removeMany(accountId: String, ids: [String]) async throws -> FinChargeBulkResult {
        struct Body: Encodable { let accountId: String; let ids: [String] }
        return try await client.send(.post("/financial/charges/bulk-delete", Body(accountId: accountId, ids: ids)))
    }

    // MARK: - Detalhe e ações do provedor (Efí)

    public func detail(_ id: String, accountId: String) async throws -> FinChargeDetail {
        try await client.send(.get("/financial/charges/\(Self.path(id))/detail", query: [URLQueryItem(name: "accountId", value: accountId)]))
    }

    public func carnet(_ carnetId: String, accountId: String) async throws -> FinCarnetDetail {
        try await client.send(.get("/financial/charges/carnets/\(Self.path(carnetId))", query: [URLQueryItem(name: "accountId", value: accountId)]))
    }

    public func cancelCarnet(_ carnetId: String, accountId: String) async throws {
        try await client.execute(.post("/financial/charges/carnets/\(Self.path(carnetId))/cancel", AccountBody(accountId: accountId)))
    }

    /// Baixa manual no provedor (sem movimentar valores).
    public func settle(_ id: String, accountId: String) async throws {
        try await client.execute(.post("/financial/charges/\(Self.path(id))/settle", AccountBody(accountId: accountId)))
    }

    /// Novo vencimento (posterior a hoje).
    public func changeDueDate(_ id: String, accountId: String, dueDate: LocalDate) async throws {
        struct Body: Encodable { let accountId: String; let dueDate: String }
        try await client.execute(.post("/financial/charges/\(Self.path(id))/due-date", Body(accountId: accountId, dueDate: dueDate.iso)))
    }

    private struct NoteBody: Encodable { let accountId: String; let description: String }
    private struct ResendBody: Encodable { let accountId: String; let email: String }

    public func addNote(_ id: String, accountId: String, text: String) async throws {
        try await client.execute(.post("/financial/charges/\(Self.path(id))/notes", NoteBody(accountId: accountId, description: text)))
    }

    public func addCarnetNote(_ carnetId: String, accountId: String, text: String) async throws {
        try await client.execute(.post("/financial/charges/carnets/\(Self.path(carnetId))/notes", NoteBody(accountId: accountId, description: text)))
    }

    public func resend(_ id: String, accountId: String, email: String) async throws {
        try await client.execute(.post("/financial/charges/\(Self.path(id))/resend", ResendBody(accountId: accountId, email: email)))
    }

    public func resendCarnet(_ carnetId: String, accountId: String, email: String) async throws {
        try await client.execute(.post("/financial/charges/carnets/\(Self.path(carnetId))/resend", ResendBody(accountId: accountId, email: email)))
    }

    /// Vincula uma cobrança emitida fora do Orvya a uma entrada em aberto da mesma conta e do mesmo valor.
    public func linkEntry(_ id: String, accountId: String, entryId: String) async throws {
        struct Body: Encodable { let accountId: String; let entryId: String }
        try await client.execute(.post("/financial/charges/\(Self.path(id))/link-entry", Body(accountId: accountId, entryId: entryId)))
    }

    // MARK: - Vínculo com contatos

    public func contactCandidates(_ id: String, accountId: String) async throws -> FinChargeContactCandidates {
        try await client.send(.get("/financial/charges/\(Self.path(id))/contact", query: [URLQueryItem(name: "accountId", value: accountId)]))
    }

    public func linkContact(_ id: String, accountId: String, contactId: String) async throws -> FinChargeContactLinked {
        struct Body: Encodable { let accountId: String; let contactId: String }
        return try await client.send(.post("/financial/charges/\(Self.path(id))/contact", Body(accountId: accountId, contactId: contactId)))
    }

    /// Cadastra o pagador como contato e vincula.
    public func createContactFromPayer(_ id: String, accountId: String) async throws -> FinChargeContactLinked {
        try await client.send(.post("/financial/charges/\(Self.path(id))/contact/new", AccountBody(accountId: accountId)))
    }

    /// Aba Cobranças do contato: todas as contas credenciadas.
    public func byContact(_ contactId: String) async throws -> FinContactCharges {
        try await client.send(.get("/financial/charges/contacts/\(contactId)"))
    }

    // MARK: - Nota fiscal (Asaas)

    public func invoice(_ id: String, accountId: String) async throws -> FinChargeInvoiceView {
        try await client.send(.get("/financial/charges/\(Self.path(id))/invoice", query: [URLQueryItem(name: "accountId", value: accountId)]))
    }

    public func issueInvoice(_ id: String, _ input: FinChargeInvoiceInput) async throws -> FinChargeInvoiceIssued {
        try await client.send(.post("/financial/charges/\(Self.path(id))/invoice", input))
    }

    public func municipalServices(accountId: String, q: String) async throws -> [FinMunicipalService] {
        try await client.send(.get("/financial/charges/municipal-services", query: [URLQueryItem(name: "accountId", value: accountId), URLQueryItem(name: "q", value: q)]))
    }

    // MARK: - Sincronização (Efí)

    public func syncStatus(accountId: String) async throws -> FinChargeSync {
        try await client.send(.get("/financial/charges/sync", query: [URLQueryItem(name: "accountId", value: accountId)]))
    }

    public func sync(accountId: String) async throws -> FinChargeSync {
        try await client.send(.post("/financial/charges/sync", AccountBody(accountId: accountId)))
    }

    // MARK: - Credenciamento do provedor

    private func providerBase(_ accountId: String) -> String { "/financial/accounts/\(accountId)/charge-provider" }

    public func provider(accountId: String) async throws -> FinChargeProvider {
        try await client.send(.get(providerBase(accountId)))
    }

    public func testProvider(accountId: String, _ credentials: FinChargeCredentials) async throws -> FinChargeTestResult {
        var body = credentials
        body.settings = nil
        return try await client.send(.post("\(providerBase(accountId))/test", body))
    }

    /// Salva as credenciais (e os padrões); devolve a visão com `webhook.manualSetup` quando o cadastro automático falhou.
    public func connectProvider(accountId: String, _ credentials: FinChargeCredentials) async throws -> FinChargeProvider {
        try await client.send(.post("\(providerBase(accountId))/connect", credentials))
    }

    public func updateProviderSettings(accountId: String, _ settings: FinChargeSettings) async throws -> FinChargeProvider {
        try await client.send(.put("\(providerBase(accountId))/settings", settings))
    }

    public func verifyWebhook(accountId: String) async throws -> String? {
        struct Status: Decodable { let status: String? }
        let r: Status = try await client.send(.post("\(providerBase(accountId))/webhook/verify"))
        return r.status
    }

    public func disconnectProvider(accountId: String) async throws {
        try await client.execute(.delete(providerBase(accountId)))
    }

    // MARK: - Efí: certificado, saldo e extrato

    private func efiBase(_ accountId: String) -> String { "/financial/efi/\(accountId)" }

    public func efiCertificate(accountId: String) async throws -> FinEfiCertificate {
        try await client.send(.get("\(efiBase(accountId))/certificate"))
    }

    /// Envia o .p12 (até 64 KB); o servidor confere no ambiente da conta e devolve os escopos testados.
    public func uploadEfiCertificate(accountId: String, file: FinUpload) async throws -> FinEfiCertificate {
        var form = MultipartForm()
        form.addFile("file", data: file.data, fileName: file.name, mimeType: file.mimeType)
        return try await client.send(Endpoint(.post, "\(efiBase(accountId))/certificate", body: .multipart(form)))
    }

    public func testEfiCertificate(accountId: String) async throws -> FinEfiCertificate {
        try await client.send(.post("\(efiBase(accountId))/certificate/test"))
    }

    public func deleteEfiCertificate(accountId: String) async throws {
        try await client.execute(.delete("\(efiBase(accountId))/certificate"))
    }

    public func efiBalance(accountId: String, fresh: Bool = false) async throws -> FinEfiBalance {
        var q = Query()
        if fresh { q.add("fresh", "true") }
        return try await client.send(.get("\(efiBase(accountId))/balance", query: q.items))
    }

    private func statementQuery(from: LocalDate?, to: LocalDate?, direction: String?, q: String?) -> Query {
        var query = Query()
        query.add("from", from)
        query.add("to", to)
        query.add("direction", direction)
        query.add("q", q?.nilIfBlank)
        return query
    }

    public func efiStatement(accountId: String, from: LocalDate? = nil, to: LocalDate? = nil, direction: String? = nil, q: String? = nil,
                             page: Int = 1, pageSize: Int = 50) async throws -> FinEfiStatement {
        var query = statementQuery(from: from, to: to, direction: direction, q: q)
        query.add("page", page)
        query.add("pageSize", pageSize)
        return try await client.send(.get("\(efiBase(accountId))/statement", query: query.items))
    }

    public func syncEfiStatement(accountId: String) async throws {
        try await client.execute(.post("\(efiBase(accountId))/statement/sync"))
    }

    public func exportEfiStatement(accountId: String, from: LocalDate? = nil, to: LocalDate? = nil, direction: String? = nil, q: String? = nil) async throws -> DownloadedFile {
        try await client.download(.get("\(efiBase(accountId))/statement/export", query: statementQuery(from: from, to: to, direction: direction, q: q).items),
                                  fallbackName: "extrato-efi.csv")
    }

    public func efiStatementLine(accountId: String, lineId: String) async throws -> FinEfiStatementLine {
        try await client.send(.get("\(efiBase(accountId))/statement/\(Self.path(lineId))"))
    }

    /// Comprovante (PDF) de um Pix do extrato.
    public func efiReceipt(accountId: String, lineId: String) async throws -> DownloadedFile {
        try await client.download(.get("\(efiBase(accountId))/statement/\(Self.path(lineId))/receipt"), fallbackName: "comprovante.pdf")
    }
}
