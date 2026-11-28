import Foundation

// Modelos do Financeiro (lançamentos, contas, categorias, centros de custo, transferências, fluxo de caixa, faturas,
// faturamento) e de Honorários/Despesas (módulo billing). Contrato: backend/app/Modules/{Financial,Billing}.

/// Número que a API manda ora como string decimal ("4.65", "100"), ora como número JSON (4.65): guarda o texto.
public struct FinFlex: Codable, Sendable, Hashable, CustomStringConvertible {
    public let raw: String

    public init(_ raw: String) { self.raw = raw }
    public init(_ value: Double) { raw = FinFlex.format(value) }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { raw = s; return }
        if let i = try? c.decode(Int64.self) { raw = String(i); return }
        if let d = try? c.decode(Double.self) { raw = FinFlex.format(d); return }
        if let b = try? c.decode(Bool.self) { raw = b ? "1" : "0"; return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Número inválido")
    }

    /// Envia como número JSON (percentuais e retenções); valores monetários vão como string pelos próprios campos.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let d = Double(raw) { try c.encode(d) } else { try c.encode(raw) }
    }

    static func format(_ d: Double) -> String {
        if d.rounded() == d, abs(d) < 1e15 { return String(Int64(d)) }
        return String(d)
    }

    public var description: String { raw }
    public var double: Double { Double(raw) ?? 0 }
    public var decimal: Decimal { Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")) ?? 0 }
    public var int: Int? { Int(raw) ?? Double(raw).map { Int($0) } }
}

public extension Decimal {
    /// Decimal a partir da string da API ("1234.5"); vazio ou inválido vira 0.
    init(finAPI value: String?) {
        self = Decimal(string: value ?? "0", locale: Locale(identifier: "en_US_POSIX")) ?? 0
    }
}

// MARK: - Referências

/// Par valor/rótulo dos seletores.
public struct FinOption: Sendable, Hashable, Identifiable {
    public let value: String
    public let label: String
    public init(_ value: String, _ label: String) { self.value = value; self.label = label }
    public var id: String { value }
}

public struct FinNamedRef: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

/// Vínculo genérico das linhas de faturamento (`client {id,name}`, `matter {id,title,type}`, `consultation {id,subject}`).
public struct FinRef: Codable, Sendable, Hashable {
    public let id: String
    public let name: String?
    public let title: String?
    public let subject: String?
    public let type: String?

    public var label: String { name ?? title ?? subject ?? "" }
}

public struct FinAccountRef: Codable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let chargeProvider: String?
    public let chargeEnabled: Bool?
}

public struct FinCategoryRef: Codable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let color: String?
    public let parentId: String?
}

public struct FinMatterRef: Codable, Sendable, Hashable {
    public let id: String
    public let title: String?
}

public struct FinAttachment: Codable, Sendable, Hashable {
    /// Hash estável do anexo (sha256 da chave): a exclusão usa este id.
    public let id: String?
    public let index: Int
    public let name: String
}

// MARK: - Contas, categorias, centros de custo

public struct FinAccount: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let kind: String
    public let isDefault: Bool
    public let isActive: Bool
    public let startDate: LocalDate?
    public let openingBalance: String?
    public let bankCode: String?
    public let agency: String?
    public let accountNumber: String?
    public let managerContactId: String?
    public let manager: FinNamedRef?
    public let chargeProvider: String?
    public let chargeEnabled: Bool?
    public let chargeStatus: String?
    public let chargeEnvironment: String?
    public let chargeKeyLast4: String?
    public let balance: String?
    public let pendingIn: String?
    public let pendingOut: String?
    public let forecastBalance: String?

    public var isChargeEnabled: Bool { chargeEnabled == true }
    public var kindLabel: String { kind == "CHECKING" ? "Conta corrente" : "Outros" }
    /// Contas que aparecem em Cobranças: credenciadas e ativas.
    public var isChargeAccount: Bool { isChargeEnabled && isActive }
}

public struct FinAccountInput: Encodable, Sendable {
    public var name: String
    public var kind: String
    public var isDefault: Bool
    public var isActive: Bool
    public var startDate: String?
    public var openingBalance: String
    public var bankCode: String?
    public var agency: String?
    public var accountNumber: String?
    public var managerContactId: String?

    public init(name: String, kind: String = "CHECKING", isDefault: Bool = false, isActive: Bool = true, startDate: LocalDate? = nil,
                openingBalance: String = "0", bankCode: String? = nil, agency: String? = nil, accountNumber: String? = nil, managerContactId: String? = nil) {
        self.name = name
        self.kind = kind
        self.isDefault = isDefault
        self.isActive = isActive
        self.startDate = startDate?.iso
        self.openingBalance = openingBalance
        self.bankCode = bankCode
        self.agency = agency
        self.accountNumber = accountNumber
        self.managerContactId = managerContactId
    }
}

public struct FinCategory: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let color: String
    public let parentId: String?
    public let allowsEntries: Bool
    public let isSystem: Bool?
    public let defaultFor: String?
    public let status: String
    public let entriesCount: Int?
    public let children: [FinCategory]?

    public var isActive: Bool { status == "ACTIVE" }
}

public struct FinCategoryList: Codable, Sendable, Hashable {
    public let count: Int
    public let items: [FinCategory]

    /// Raízes e filhas numa lista só (filtros e seleção).
    public var flattened: [FinCategory] { items.flatMap { [$0] + ($0.children ?? []) } }

    /// Opções do seletor de categoria do lançamento: ativas que aceitam lançamento (como `categoryOptions` do web).
    public func entryOptions(current: String? = nil) -> [FinCategoryOption] {
        var out: [FinCategoryOption] = []
        for c in items {
            let visible = c.isActive || c.id == current
            let kids = (c.children ?? []).filter { $0.isActive || $0.id == current }
            if !visible && kids.isEmpty { continue }
            if c.allowsEntries && visible { out.append(FinCategoryOption(category: c, isChild: false)) }
            for k in kids where k.allowsEntries { out.append(FinCategoryOption(category: k, isChild: true)) }
        }
        return out
    }
}

public struct FinCategoryOption: Sendable, Hashable, Identifiable {
    public let category: FinCategory
    public let isChild: Bool
    public var id: String { category.id }
}

public struct FinCategoryInput: Encodable, Sendable {
    public var name: String
    public var color: String
    public var parentId: String?
    public var allowsEntries: Bool
    public var status: String

    public init(name: String, color: String = "#626E85", parentId: String? = nil, allowsEntries: Bool = true, status: String = "ACTIVE") {
        self.name = name
        self.color = color
        self.parentId = parentId
        self.allowsEntries = allowsEntries
        self.status = status
    }
}

public struct FinCostCenter: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let status: String
    public let entriesCount: Int?

    public var isActive: Bool { status == "ACTIVE" }
}

public struct FinCostCenterInput: Encodable, Sendable {
    public var name: String
    public var status: String
    public init(name: String, status: String = "ACTIVE") { self.name = name; self.status = status }
}

// MARK: - Lançamentos

public struct FinBillRef: Codable, Sendable, Hashable {
    public let id: String
    public let number: Int
    public let status: String
}

public struct FinEntry: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let direction: String
    public let kind: String
    public let settled: Bool
    public let dueDate: LocalDate
    public let settledAt: LocalDate?
    public let counterpartId: String?
    public let counterpart: FinNamedRef?
    public let description: String
    public let value: String
    public let documentNumber: String?
    public let attachments: [FinAttachment]?
    public let categoryId: String
    public let category: FinCategoryRef?
    public let costCenterId: String?
    public let costCenter: FinNamedRef?
    public let accountId: String
    public let account: FinAccountRef?
    public let matterId: String?
    public let matter: FinMatterRef?
    public let recurringMonthly: Bool?
    public let recurrenceGroupId: String?
    public let transferId: String?
    public let billId: String?
    /// `settled` | `pending` | `overdue`.
    public let status: String
    public let isTransfer: Bool?
    public let chargeExternalId: String?
    public let chargeStatus: String?
    public let chargeUrl: String?
    public let boletoUrl: String?
    public let identificationField: String?
    public let pixPayload: String?
    public let recurrenceCount: Int?
    public let bill: FinBillRef?
    /// Só na criação: ids das ocorrências criadas (12 com "Repetir mensalmente").
    public let createdIds: [String]?

    public var isIn: Bool { direction == "IN" }
    public var transfer: Bool { isTransfer == true || transferId != nil }
    public var isRecurringSeries: Bool { recurrenceGroupId != nil && recurringMonthly == true }

    /// "Recebida", "A pagar", "Vencida" (`ENTRY_STATUS_LABEL` do web).
    public var statusLabel: String { FinEntry.statusLabel(status, direction: direction) }

    public static func statusLabel(_ status: String, direction: String) -> String {
        switch status {
        case "settled": direction == "IN" ? "Recebida" : "Paga"
        case "overdue": "Vencida"
        default: direction == "IN" ? "A receber" : "A pagar"
        }
    }

    public var kindLabel: String {
        if transfer { return "Transferência" }
        return (isIn ? FinEntry.inKinds : FinEntry.outKinds).first { $0.value == kind }?.label ?? kind
    }

    public static let inKinds: [FinOption] = [FinOption("STANDALONE", "Entrada avulsa"), FinOption("ADVANCE", "Adiantamento de despesa"), FinOption("HONORARY", "Honorário")]
    public static let outKinds: [FinOption] = [FinOption("STANDALONE", "Saída avulsa"), FinOption("CLIENT_EXPENSE", "Despesa de cliente")]

    /// Cobrança já emitida para o lançamento (boleto/Pix), no formato da emissão.
    public var charge: FinChargeResult? {
        FinChargeResult.fromRecord(status: chargeStatus, url: chargeUrl, boletoUrl: boletoUrl, identificationField: identificationField, pixPayload: pixPayload)
    }
}

public struct FinEntriesTotals: Codable, Sendable, Hashable {
    public let `in`: String
    public let out: String
    public let balance: String
    public let inSettled: String
    public let outSettled: String
    public let settledBalance: String
    public let inPending: String
    public let outPending: String
    public let settledCount: Int
    public let inPendingCount: Int
    public let outPendingCount: Int
}

public struct FinEntriesPage: Codable, Sendable {
    public let items: [FinEntry]
    public let nextCursor: String?
    public let total: Int?
    public let totals: FinEntriesTotals?

    public var page: Page<FinEntry> { Page(items: items, nextCursor: nextCursor, total: total) }
}

public struct FinEntrySummary: Codable, Sendable, Hashable {
    public struct Group: Codable, Sendable, Hashable {
        public let count: Int
        public let value: String
    }

    public let groups: [String: Group]
}

/// Filtros da lista de lançamentos (`GET /financial/entries`).
public struct FinEntryFilters: Sendable, Hashable {
    public var q: String?
    public var from: LocalDate?
    public var to: LocalDate?
    public var accountIds: [String] = []
    public var categoryIds: [String] = []
    public var costCenterIds: [String] = []
    /// `IN` | `OUT`.
    public var direction: String?
    /// `settled` | `pending` | `overdue`.
    public var status: String?
    public var counterpartId: String?
    public var matterId: String?

    public init(q: String? = nil, from: LocalDate? = nil, to: LocalDate? = nil, accountIds: [String] = [], categoryIds: [String] = [],
                costCenterIds: [String] = [], direction: String? = nil, status: String? = nil, counterpartId: String? = nil, matterId: String? = nil) {
        self.q = q
        self.from = from
        self.to = to
        self.accountIds = accountIds
        self.categoryIds = categoryIds
        self.costCenterIds = costCenterIds
        self.direction = direction
        self.status = status
        self.counterpartId = counterpartId
        self.matterId = matterId
    }

    /// Primeiro e último dia do mês ("AAAA-MM"), como `monthBounds` do web.
    public static func month(_ year: Int, _ month: Int) -> (from: LocalDate, to: LocalDate) {
        let first = LocalDate(year: year, month: month, day: 1)
        let next = month == 12 ? LocalDate(year: year + 1, month: 1, day: 1) : LocalDate(year: year, month: month + 1, day: 1)
        return (first, next.adding(days: -1))
    }

    var query: Query {
        var q = Query()
        q.add("q", self.q?.nilIfBlank)
        q.add("from", from)
        q.add("to", to)
        if !accountIds.isEmpty { q.add("accountId", accountIds.joined(separator: ",")) }
        if !categoryIds.isEmpty { q.add("categoryId", categoryIds.joined(separator: ",")) }
        if !costCenterIds.isEmpty { q.add("costCenterId", costCenterIds.joined(separator: ",")) }
        q.add("direction", direction)
        q.add("status", status)
        q.add("counterpartId", counterpartId)
        q.add("matterId", matterId)
        return q
    }
}

/// Corpo da criação (`POST /financial/entries`) e da edição (`PUT`, sem `direction`/`recurringMonthly`, com `scope`).
public struct FinEntryInput: Encodable, Sendable {
    public var direction: String?
    public var kind: String
    public var settled: Bool
    public var dueDate: String
    public var settledAt: String?
    public var counterpartId: String
    public var description: String
    public var value: String
    public var documentNumber: String?
    public var categoryId: String
    public var costCenterId: String?
    public var accountId: String
    public var matterId: String?
    public var recurringMonthly: Bool?
    public var scope: String?

    public init(direction: String?, kind: String, settled: Bool, dueDate: LocalDate, settledAt: LocalDate?, counterpartId: String,
                description: String, value: String, documentNumber: String?, categoryId: String, costCenterId: String?, accountId: String,
                matterId: String?, recurringMonthly: Bool? = nil, scope: String? = nil) {
        self.direction = direction
        self.kind = kind
        self.settled = settled
        self.dueDate = dueDate.iso
        self.settledAt = settledAt?.iso
        self.counterpartId = counterpartId
        self.description = description
        self.value = value
        self.documentNumber = documentNumber
        self.categoryId = categoryId
        self.costCenterId = costCenterId
        self.accountId = accountId
        self.matterId = matterId
        self.recurringMonthly = recurringMonthly
        self.scope = scope
    }

    /// Opcionais vazios vão como `null` (o backend limpa o campo), e não omitidos.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(direction, forKey: .direction)
        try c.encode(kind, forKey: .kind)
        try c.encode(settled, forKey: .settled)
        try c.encode(dueDate, forKey: .dueDate)
        try c.encode(settledAt, forKey: .settledAt)
        try c.encode(counterpartId, forKey: .counterpartId)
        try c.encode(description, forKey: .description)
        try c.encode(value, forKey: .value)
        try c.encode(documentNumber, forKey: .documentNumber)
        try c.encode(categoryId, forKey: .categoryId)
        try c.encode(costCenterId, forKey: .costCenterId)
        try c.encode(accountId, forKey: .accountId)
        try c.encode(matterId, forKey: .matterId)
        try c.encodeIfPresent(recurringMonthly, forKey: .recurringMonthly)
        try c.encodeIfPresent(scope, forKey: .scope)
    }

    enum CodingKeys: String, CodingKey {
        case direction, kind, settled, dueDate, settledAt, counterpartId, description, value, documentNumber, categoryId, costCenterId, accountId, matterId, recurringMonthly, scope
    }
}

public struct FinTransfer: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let fromAccountId: String
    public let toAccountId: String
    public let date: LocalDate
    public let value: String
    public let documentNumber: String?
    public let description: String
    public let responsibleId: String?
    public let entries: [FinEntry]?
}

public struct FinTransferInput: Encodable, Sendable {
    public var fromAccountId: String
    public var toAccountId: String
    public var date: String
    public var value: String
    public var documentNumber: String?
    public var description: String
    public var responsibleId: String

    public init(fromAccountId: String, toAccountId: String, date: LocalDate, value: String, documentNumber: String?, description: String, responsibleId: String) {
        self.fromAccountId = fromAccountId
        self.toAccountId = toAccountId
        self.date = date.iso
        self.value = value
        self.documentNumber = documentNumber
        self.description = description
        self.responsibleId = responsibleId
    }
}

// MARK: - Fluxo de caixa

public struct FinCashCell: Codable, Sendable, Hashable {
    public let realized: String
    public let forecast: String

    public func value(forecast useForecast: Bool) -> String { useForecast ? forecast : realized }
}

public struct FinCashMonth: Codable, Sendable, Hashable, Identifiable {
    public let index: Int
    public let label: String
    /// `past` | `current` | `future`.
    public let kind: String
    public var id: Int { index }
}

public struct FinCashRow: Codable, Sendable, Hashable, Identifiable {
    public let categoryId: String
    public let name: String
    public let color: String?
    public let parentName: String?
    public let values: [FinCashCell]
    public var id: String { categoryId }
}

public struct FinCashFlow: Codable, Sendable, Hashable {
    public let year: Int
    public let currentMonth: Int?
    public let months: [FinCashMonth]
    public let openingBalance: [FinCashCell]
    public let inflows: [FinCashRow]
    public let inflowTotal: [FinCashCell]
    public let outflows: [FinCashRow]
    public let outflowTotal: [FinCashCell]
    public let transfers: [FinCashCell]?
    public let periodBalance: [FinCashCell]
    public let closingBalance: [FinCashCell]
}

// MARK: - Faturas

public struct FinTaxItem: Codable, Sendable, Hashable {
    public let name: String
    public let pct: FinFlex
    public let base: FinFlex?
    public let value: FinFlex
    public let applied: Bool
}

public struct FinBillTaxes: Codable, Sendable, Hashable {
    public let taxableBase: FinFlex?
    public let expensesTotal: FinFlex?
    public let totalRetained: FinFlex?
    public let simplesNacional: Bool?
    public let items: [FinTaxItem]?
}

public struct FinBillEntry: Codable, Sendable, Hashable {
    public let id: String
    public let settled: Bool?
    public let settledAt: LocalDate?
    public let accountId: String?
    public let account: FinAccountRef?
}

public struct FinBill: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let number: Int
    public let clientId: String
    public let client: FinNamedRef?
    public let issueDate: LocalDate
    public let dueDate: LocalDate
    public let grossValue: String
    public let netValue: String
    public let taxes: FinBillTaxes?
    /// `OPEN` | `OVERDUE` | `PAID` | `CANCELED`.
    public let status: String
    public let statusLabel: String?
    public let paidAt: LocalDate?
    public let entryId: String?
    public let notes: String?
    public let chargeExternalId: String?
    public let chargeStatus: String?
    public let chargeUrl: String?
    public let boletoUrl: String?
    public let identificationField: String?
    public let pixPayload: String?
    public let entry: FinBillEntry?
    /// Só no detalhe (`GET /financial/bills/{id}`).
    public let honoraries: [FinHonorary]?
    public let expenses: [FinExpense]?

    public var isOpen: Bool { status == "OPEN" || status == "OVERDUE" }
    public var label: String { statusLabel ?? FinBill.statusLabels[status] ?? status }

    public static let statusLabels = ["OPEN": "Em aberto", "OVERDUE": "Vencida", "PAID": "Paga", "CANCELED": "Cancelada"]

    public var charge: FinChargeResult? {
        FinChargeResult.fromRecord(status: chargeStatus, url: chargeUrl, boletoUrl: boletoUrl, identificationField: identificationField, pixPayload: pixPayload)
    }
}

public struct FinBillList: Codable, Sendable {
    public struct Totals: Codable, Sendable, Hashable {
        public let gross: String
        public let net: String
        public let paid: String
    }

    public let items: [FinBill]
    public let count: Int
    public let totals: Totals
}

public struct FinToBillRow: Codable, Sendable, Hashable, Identifiable {
    public let clientId: String
    public let clientName: String
    public let expenses: String
    public let honoraries: String
    public let total: String
    public let itemsCount: Int
    public var id: String { clientId }
}

public struct FinToBillList: Codable, Sendable {
    public struct Totals: Codable, Sendable, Hashable {
        public let expenses: String
        public let honoraries: String
        public let total: String
    }

    public let items: [FinToBillRow]
    public let totals: Totals
}

public struct FinToBillClient: Codable, Sendable {
    public struct Client: Codable, Sendable, Hashable {
        public let id: String
        public let name: String
        public let kind: String?
        public let simplesNacional: Bool?
    }

    public let client: Client
    public let honoraries: [FinHonorary]
    public let expenses: [FinExpense]
    public let simplesNacional: Bool?
}

public struct FinBillPreview: Codable, Sendable, Hashable {
    public let honoraries: String
    public let expenses: String
    public let gross: String
    public let net: String
    public let taxes: FinBillTaxes
}

public struct FinBillingTaxRule: Codable, Sendable, Hashable {
    public var name: String
    public var pct: FinFlex
    public var minRetention: FinFlex

    public init(name: String, pct: FinFlex, minRetention: FinFlex) {
        self.name = name
        self.pct = pct
        self.minRetention = minRetention
    }
}

/// Faturamento do escritório (`/office/billing-settings`, só administrador e plano `financial`).
public struct FinBillingSettings: Codable, Sendable, Hashable {
    public var nextInvoiceNumber: Int
    public var serviceType: String?
    public var notes: String?
    public var taxes: [FinBillingTaxRule]
    public var simplesNacional: Bool

    public init(nextInvoiceNumber: Int, serviceType: String? = nil, notes: String? = nil, taxes: [FinBillingTaxRule], simplesNacional: Bool) {
        self.nextInvoiceNumber = nextInvoiceNumber
        self.serviceType = serviceType
        self.notes = notes
        self.taxes = taxes
        self.simplesNacional = simplesNacional
    }
}

// MARK: - Emissão de boleto/Pix a partir de lançamento ou fatura

public struct FinChargeResult: Codable, Sendable, Hashable, Identifiable {
    public struct Pix: Codable, Sendable, Hashable {
        public let payload: String
        public let expiresAt: Date?
    }

    public let entryId: String?
    public let billId: String?
    public let accountId: String?
    public let chargeExternalId: String?
    public let status: String?
    public let billingType: String?
    public let value: String?
    public let dueDate: LocalDate?
    public let invoiceUrl: String?
    public let bankSlipUrl: String?
    public let identificationField: String?
    public let pix: Pix?
    public let simulated: Bool?
    public let environment: String?

    public init(status: String?, invoiceUrl: String?, bankSlipUrl: String?, identificationField: String?, pix: Pix?) {
        entryId = nil
        billId = nil
        accountId = nil
        chargeExternalId = nil
        self.status = status
        billingType = nil
        value = nil
        dueDate = nil
        self.invoiceUrl = invoiceUrl
        self.bankSlipUrl = bankSlipUrl
        self.identificationField = identificationField
        self.pix = pix
        simulated = nil
        environment = nil
    }

    /// Campos de cobrança gravados no lançamento/fatura (`chargeFromRecord` do web).
    public static func fromRecord(status: String?, url: String?, boletoUrl: String?, identificationField: String?, pixPayload: String?) -> FinChargeResult? {
        if status == nil && url == nil && identificationField == nil && pixPayload == nil { return nil }
        return FinChargeResult(status: status, invoiceUrl: url, bankSlipUrl: boletoUrl, identificationField: identificationField,
                               pix: pixPayload.map { Pix(payload: $0, expiresAt: nil) })
    }

    public var statusLabel: String? { status.map(FinChargeLabels.status) }
    public var id: String { chargeExternalId ?? (identificationField ?? "") + (invoiceUrl ?? "") + (pix?.payload ?? "") }
}

/// Rótulos das cobranças (`CHARGE_*_LABEL` do backend).
public enum FinChargeLabels {
    public static let statuses: [String: String] = [
        "PENDING": "Aguardando pagamento", "AWAITING_RISK_ANALYSIS": "Pagamento em análise", "RECEIVED": "Recebida",
        "RECEIVED_IN_CASH": "Recebida em dinheiro", "CONFIRMED": "Confirmada", "OVERDUE": "Vencida", "REFUNDED": "Estornada",
        "REFUND_REQUESTED": "Estorno solicitado", "REFUND_IN_PROGRESS": "Estorno em processamento", "CHARGEBACK_REQUESTED": "Chargeback recebido",
        "CHARGEBACK_DISPUTE": "Em disputa de chargeback", "AWAITING_CHARGEBACK_REVERSAL": "Aguardando repasse da disputa",
        "DUNNING_REQUESTED": "Em negativação", "DUNNING_RECEIVED": "Recuperada", "CANCELED": "Cancelada", "DELETED": "Removida",
    ]

    public static func status(_ code: String) -> String { statuses[code] ?? code }

    public static let billingTypes: [String: String] = [
        "UNDEFINED": "Pergunte ao cliente", "BOLETO": "Boleto Bancário", "CREDIT_CARD": "Cartão de crédito", "PIX": "Pix", "CARNET": "Carnê",
        "DEBIT_CARD": "Cartão de débito", "TRANSFER": "Transferência", "DEPOSIT": "Depósito",
    ]
    public static let billingTypeOrder = ["UNDEFINED", "BOLETO", "CREDIT_CARD", "PIX", "CARNET"]

    public static let groups = ["RECEIVED", "CONFIRMED", "PENDING", "OVERDUE"]
    public static let groupLabels = ["RECEIVED": "Recebidas", "CONFIRMED": "Confirmadas", "PENDING": "Aguardando pagamento", "OVERDUE": "Vencidas"]
    public static let invoiceStatuses = ["SCHEDULED": "Agendada", "AUTHORIZED": "Emitida", "PROCESSING_CANCELLATION": "Cancelamento em processamento",
                                         "CANCELED": "Cancelada", "CANCELLATION_DENIED": "Cancelamento negado", "ERROR": "Erro na emissão"]
    public static let providers = ["ASAAS": "Asaas", "EFI": "Efí Bank"]

    public static func provider(_ code: String?) -> String { code.flatMap { providers[$0] } ?? "Asaas" }

    /// Ambiente para exibição (na Efí, o sandbox se chama homologação).
    public static func environment(provider: String?, _ env: String?) -> String {
        guard let env else { return "" }
        if provider == "EFI" && env == "SANDBOX" { return "Homologação" }
        return ["SANDBOX": "Sandbox", "PRODUCTION": "Produção", "SIMULATED": "Simulado"][env] ?? env
    }
}

// MARK: - Honorários e despesas (módulo billing)

public struct FinHonorary: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    /// `FIXED` | `SUCCESS_PERCENTAGE`.
    public let kind: String
    public let description: String
    public let dueDate: LocalDate?
    public let value: String?
    public let successPct: String?
    public let alertOnClose: Bool?
    public let recurringMonthly: Bool?
    /// `TO_BILL` | `BILLED` | `RECEIVED` | `PENDING_SUCCESS`.
    public let status: String
    public let receivedValue: String?
    public let matterId: String?
    public let consultationId: String?
    public let clientId: String
    public let responsibleId: String
    public let billId: String?
    public let client: FinRef?
    public let matter: FinRef?
    public let consultation: FinRef?

    public var isSuccess: Bool { kind == "SUCCESS_PERCENTAGE" }
    public var isEditable: Bool { status == "TO_BILL" || status == "PENDING_SUCCESS" }
    public var statusLabel: String { FinHonorary.statusLabels[status] ?? status }
    public static let statusLabels = ["TO_BILL": "A faturar", "BILLED": "Faturado", "RECEIVED": "Recebido", "PENDING_SUCCESS": "Aguardando êxito"]
}

public struct FinExpense: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    /// `CLIENT_EXPENSE` | `ADVANCE`.
    public let kind: String
    public let date: LocalDate
    public let value: String
    public let description: String
    /// `TO_REIMBURSE` | `BILLED` | `REIMBURSED` | `ADVANCED`.
    public let status: String
    public let attachments: [FinAttachment]?
    public let matterId: String?
    public let consultationId: String?
    public let clientId: String
    public let responsibleId: String
    public let billId: String?
    public let client: FinRef?
    public let matter: FinRef?
    public let consultation: FinRef?

    public var isAdvance: Bool { kind == "ADVANCE" }
    public var isEditable: Bool { status == "TO_REIMBURSE" || status == "ADVANCED" }
    public var statusLabel: String { FinExpense.statusLabels[status] ?? status }
    public static let statusLabels = ["TO_REIMBURSE": "A reembolsar", "BILLED": "Faturada", "REIMBURSED": "Reembolsada", "ADVANCED": "Adiantado"]
}

public struct FinBillingSummary: Codable, Sendable, Hashable {
    public struct Honoraries: Codable, Sendable, Hashable {
        public let count: Int
        public let gross: String
        public let billedReceivedNet: String
        public let toBillNet: String
        public let toBillGross: String
    }

    public struct Expenses: Codable, Sendable, Hashable {
        public let count: Int
        public let reimbursed: String
        public let toReimburse: String
    }

    public struct Advances: Codable, Sendable, Hashable {
        public let count: Int
        public let advanced: String
        public let used: String
        public let balance: String
    }

    public let honoraries: Honoraries
    public let expenses: Expenses
    public let advances: Advances

    public var isEmpty: Bool { honoraries.count + expenses.count + advances.count == 0 }
}

/// Filtros de `GET /honoraries` e `GET /expenses`.
public struct FinBillingFilters: Sendable, Hashable {
    public var q: String?
    public var status: [String] = []
    public var kind: String?
    public var clientId: String?
    public var matterId: String?
    public var consultationId: String?
    public var responsibleId: String?
    public var from: LocalDate?
    public var to: LocalDate?

    public init(q: String? = nil, status: [String] = [], kind: String? = nil, clientId: String? = nil, matterId: String? = nil,
                consultationId: String? = nil, responsibleId: String? = nil, from: LocalDate? = nil, to: LocalDate? = nil) {
        self.q = q
        self.status = status
        self.kind = kind
        self.clientId = clientId
        self.matterId = matterId
        self.consultationId = consultationId
        self.responsibleId = responsibleId
        self.from = from
        self.to = to
    }

    var query: Query {
        var q = Query()
        q.add("q", self.q?.nilIfBlank)
        if !status.isEmpty { q.add("status", status.joined(separator: ",")) }
        q.add("kind", kind)
        q.add("clientId", clientId)
        q.add("matterId", matterId)
        q.add("consultationId", consultationId)
        q.add("responsibleId", responsibleId)
        q.add("from", from)
        q.add("to", to)
        return q
    }
}

public struct FinHonoraryRowInput: Encodable, Sendable {
    public var dueDate: String
    public var value: String
    public var description: String
    public var recurringMonthly: Bool

    public init(dueDate: LocalDate, value: String, description: String, recurringMonthly: Bool = false) {
        self.dueDate = dueDate.iso
        self.value = value
        self.description = description
        self.recurringMonthly = recurringMonthly
    }
}

/// Vínculos comuns (processo **ou** atendimento, cliente e responsável).
public struct FinBillingLinks: Sendable, Hashable {
    public var matterId: String?
    public var consultationId: String?
    public var clientId: String
    public var responsibleId: String

    public init(matterId: String?, consultationId: String?, clientId: String, responsibleId: String) {
        self.matterId = matterId
        self.consultationId = consultationId
        self.clientId = clientId
        self.responsibleId = responsibleId
    }
}

public struct FinHonoraryCreateInput: Encodable, Sendable {
    public var kind: String
    public var items: [FinHonoraryRowInput]
    public var successPct: Double?
    public var alertOnClose: Bool
    public var description: String?
    public var links: FinBillingLinks

    public init(kind: String, items: [FinHonoraryRowInput] = [], successPct: Double? = nil, alertOnClose: Bool = false, description: String? = nil, links: FinBillingLinks) {
        self.kind = kind
        self.items = items
        self.successPct = successPct
        self.alertOnClose = alertOnClose
        self.description = description
        self.links = links
    }

    enum CodingKeys: String, CodingKey { case kind, items, successPct, alertOnClose, description, matterId, consultationId, clientId, responsibleId }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(items, forKey: .items)
        try c.encodeIfPresent(successPct, forKey: .successPct)
        try c.encode(alertOnClose, forKey: .alertOnClose)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encode(links.matterId, forKey: .matterId)
        try c.encode(links.consultationId, forKey: .consultationId)
        try c.encode(links.clientId, forKey: .clientId)
        try c.encode(links.responsibleId, forKey: .responsibleId)
    }
}

/// Edição de honorário: só os campos do tipo (fixo: vencimento, valor; êxito: percentual, alerta) e os vínculos.
public struct FinHonoraryUpdateInput: Encodable, Sendable {
    public var dueDate: LocalDate?
    public var value: String?
    public var description: String
    public var successPct: Double?
    public var alertOnClose: Bool?
    public var links: FinBillingLinks

    public init(dueDate: LocalDate? = nil, value: String? = nil, description: String, successPct: Double? = nil, alertOnClose: Bool? = nil, links: FinBillingLinks) {
        self.dueDate = dueDate
        self.value = value
        self.description = description
        self.successPct = successPct
        self.alertOnClose = alertOnClose
        self.links = links
    }

    enum CodingKeys: String, CodingKey { case dueDate, value, description, successPct, alertOnClose, matterId, consultationId, clientId, responsibleId }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(dueDate?.iso, forKey: .dueDate)
        try c.encodeIfPresent(value, forKey: .value)
        try c.encode(description, forKey: .description)
        try c.encodeIfPresent(successPct, forKey: .successPct)
        try c.encodeIfPresent(alertOnClose, forKey: .alertOnClose)
        try c.encode(links.matterId, forKey: .matterId)
        try c.encode(links.consultationId, forKey: .consultationId)
        try c.encode(links.clientId, forKey: .clientId)
        try c.encode(links.responsibleId, forKey: .responsibleId)
    }
}

public struct FinExpenseRowInput: Encodable, Sendable {
    public var date: String
    public var value: String
    public var description: String

    public init(date: LocalDate, value: String, description: String) {
        self.date = date.iso
        self.value = value
        self.description = description
    }
}

public struct FinExpenseCreateInput: Encodable, Sendable {
    public var kind: String
    public var items: [FinExpenseRowInput]
    public var links: FinBillingLinks

    public init(kind: String, items: [FinExpenseRowInput], links: FinBillingLinks) {
        self.kind = kind
        self.items = items
        self.links = links
    }

    enum CodingKeys: String, CodingKey { case kind, items, matterId, consultationId, clientId, responsibleId }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(items, forKey: .items)
        try c.encode(links.matterId, forKey: .matterId)
        try c.encode(links.consultationId, forKey: .consultationId)
        try c.encode(links.clientId, forKey: .clientId)
        try c.encode(links.responsibleId, forKey: .responsibleId)
    }
}

public struct FinExpenseUpdateInput: Encodable, Sendable {
    public var kind: String
    public var date: LocalDate
    public var value: String
    public var description: String
    public var links: FinBillingLinks

    public init(kind: String, date: LocalDate, value: String, description: String, links: FinBillingLinks) {
        self.kind = kind
        self.date = date
        self.value = value
        self.description = description
        self.links = links
    }

    enum CodingKeys: String, CodingKey { case kind, date, value, description, matterId, consultationId, clientId, responsibleId }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(date.iso, forKey: .date)
        try c.encode(value, forKey: .value)
        try c.encode(description, forKey: .description)
        try c.encode(links.matterId, forKey: .matterId)
        try c.encode(links.consultationId, forKey: .consultationId)
        try c.encode(links.clientId, forKey: .clientId)
        try c.encode(links.responsibleId, forKey: .responsibleId)
    }
}

/// Arquivo para envio (multipart), sem depender da interface.
public struct FinUpload: Sendable, Hashable {
    public let name: String
    public let data: Data
    public let mimeType: String

    public init(name: String, data: Data, mimeType: String) {
        self.name = name
        self.data = data
        self.mimeType = mimeType
    }
}
