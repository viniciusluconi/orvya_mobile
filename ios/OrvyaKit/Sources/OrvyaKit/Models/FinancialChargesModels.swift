import Foundation

// Cobranças do escritório aos seus clientes (Asaas ou Efí), credenciamento do provedor da conta e certificado/extrato
// da Efí. Contrato: backend/app/Modules/{Asaas,Efi,Charges}.

/// O que o provedor da conta oferece; a tela de cobrança se monta a partir disto, não por provedor fixo.
public struct FinChargeCapabilities: Codable, Sendable, Hashable {
    public let customers: Bool?
    public let invoices: Bool?
    public let installments: Bool?
    public let billingTypes: [String]?
    public let installmentBillingTypes: [String]?
    public let webhookAutoSetup: Bool?
    public let editableFields: [String]?
    public let fixedFine: Bool?
    public let postalService: Bool?
    public let feeReporting: Bool?
    public let sandboxOverdue: Bool?
    public let pixOnBoleto: Bool?

    /// Padrão do Asaas (`FULL_CAPABILITIES` do web), usado enquanto o provedor não responde.
    public static let full = FinChargeCapabilities(customers: true, invoices: true, installments: true, billingTypes: ["UNDEFINED", "BOLETO", "CREDIT_CARD", "PIX"],
                                                   installmentBillingTypes: nil, webhookAutoSetup: true,
                                                   editableFields: ["value", "dueDate", "billingType", "description", "fine", "interest", "discount", "postalService"],
                                                   fixedFine: true, postalService: true, feeReporting: true, sandboxOverdue: true, pixOnBoleto: false)

    public init(customers: Bool?, invoices: Bool?, installments: Bool?, billingTypes: [String]?, installmentBillingTypes: [String]?, webhookAutoSetup: Bool?,
                editableFields: [String]?, fixedFine: Bool?, postalService: Bool?, feeReporting: Bool?, sandboxOverdue: Bool?, pixOnBoleto: Bool?) {
        self.customers = customers
        self.invoices = invoices
        self.installments = installments
        self.billingTypes = billingTypes
        self.installmentBillingTypes = installmentBillingTypes
        self.webhookAutoSetup = webhookAutoSetup
        self.editableFields = editableFields
        self.fixedFine = fixedFine
        self.postalService = postalService
        self.feeReporting = feeReporting
        self.sandboxOverdue = sandboxOverdue
        self.pixOnBoleto = pixOnBoleto
    }

    public var types: [String] { billingTypes ?? FinChargeCapabilities.full.billingTypes ?? [] }
    public var editable: [String] { editableFields ?? FinChargeCapabilities.full.editableFields ?? [] }
    public var allowsInvoices: Bool { invoices ?? true }
    public var allowsFixedFine: Bool { fixedFine ?? true }
    public var allowsPostalService: Bool { postalService ?? true }

    /// Parcelamento conforme o provedor: no Asaas qualquer forma; na Efí, só o carnê.
    public func parcelable(_ billingType: String) -> Bool {
        (installments ?? true) && (installmentBillingTypes.map { $0.contains(billingType) } ?? true)
    }
}

public struct FinChargeDiscount: Codable, Sendable, Hashable {
    public var value: FinFlex?
    public var type: String?
    public var dueDateLimitDays: Int?

    public init(value: FinFlex?, type: String?, dueDateLimitDays: Int?) {
        self.value = value
        self.type = type
        self.dueDateLimitDays = dueDateLimitDays
    }
}

/// Padrões de emissão da conta (multa, juros, desconto, instruções).
public struct FinChargeSettings: Codable, Sendable, Hashable {
    public var finePct: FinFlex?
    public var interestPct: FinFlex?
    public var discount: FinChargeDiscount?
    public var instructions: String?
    public var notifyPayer: Bool?
    public var registerFees: Bool?
    public var daysToWriteOff: Int?

    public init(finePct: FinFlex? = FinFlex(2), interestPct: FinFlex? = FinFlex(1), discount: FinChargeDiscount? = nil, instructions: String? = nil,
                notifyPayer: Bool? = false, registerFees: Bool? = true, daysToWriteOff: Int? = nil) {
        self.finePct = finePct
        self.interestPct = interestPct
        self.discount = discount
        self.instructions = instructions
        self.notifyPayer = notifyPayer
        self.registerFees = registerFees
        self.daysToWriteOff = daysToWriteOff
    }

    enum CodingKeys: String, CodingKey { case finePct, interestPct, discount, instructions, notifyPayer, registerFees, daysToWriteOff }

    /// `discount` e `daysToWriteOff` nulos vão como `null` (o servidor apaga o desconto/usa o padrão do provedor).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(finePct, forKey: .finePct)
        try c.encodeIfPresent(interestPct, forKey: .interestPct)
        try c.encode(discount, forKey: .discount)
        try c.encode(instructions, forKey: .instructions)
        try c.encodeIfPresent(notifyPayer, forKey: .notifyPayer)
        try c.encodeIfPresent(registerFees, forKey: .registerFees)
        try c.encode(daysToWriteOff, forKey: .daysToWriteOff)
    }
}

/// Credenciamento da conta (`GET /financial/accounts/{id}/charge-provider`); `webhook` só volta no `connect`.
public struct FinChargeProvider: Codable, Sendable, Hashable {
    public struct Webhook: Codable, Sendable, Hashable {
        public struct Manual: Codable, Sendable, Hashable, Identifiable {
            public let url: String
            public let token: String
            public var id: String { url + token }
        }

        public let status: String?
        public let manualSetup: Manual?
    }

    public let accountId: String
    public let accountName: String?
    /// `ASAAS` | `EFI` | null (não credenciada).
    public let provider: String?
    public let enabled: Bool
    public let environment: String?
    public let keyMasked: String?
    public let walletId: String?
    /// `ACTIVE` | `WEBHOOK_PENDING` | `ERROR`.
    public let status: String?
    public let webhookUrl: String?
    public let webhookId: String?
    public let lastEventAt: Date?
    public let credentialedAt: Date?
    public let lastCheckAt: Date?
    public let settings: FinChargeSettings?
    public let capabilities: FinChargeCapabilities?
    public let listSorts: [String]?
    public let contactLinks: Bool?
    public let providers: [String]?
    public let simulatedAvailable: Bool?
    public let platformMode: String?
    public let webhook: Webhook?

    public var isEfi: Bool { provider == "EFI" }
}

/// Credenciais para testar/credenciar (Asaas: `apiKey`; Efí: `clientId`/`clientSecret`; simulado: nenhuma).
public struct FinChargeCredentials: Encodable, Sendable {
    public var provider: String
    public var environment: String
    public var apiKey: String?
    public var clientId: String?
    public var clientSecret: String?
    public var settings: FinChargeSettings?

    public init(provider: String, environment: String, apiKey: String? = nil, clientId: String? = nil, clientSecret: String? = nil, settings: FinChargeSettings? = nil) {
        self.provider = provider
        self.environment = environment
        self.apiKey = apiKey
        self.clientId = clientId
        self.clientSecret = clientSecret
        self.settings = settings
    }
}

public struct FinChargeTestResult: Codable, Sendable, Hashable {
    public let ok: Bool
    public let walletId: String?
    public let balance: Double?
    public let error: String?
    public let code: String?

    public init(ok: Bool, walletId: String? = nil, balance: Double? = nil, error: String? = nil, code: String? = nil) {
        self.ok = ok
        self.walletId = walletId
        self.balance = balance
        self.error = error
        self.code = code
    }
}

public struct FinChargeGroupSummary: Codable, Sendable, Hashable {
    public let value: String
    public let netValue: String?
    public let count: Int
    public let customers: Int?
    public let share: Double?
}

public struct FinChargeSummary: Codable, Sendable, Hashable {
    public let accountId: String
    public let provider: String?
    public let environment: String?
    public let capabilities: FinChargeCapabilities?
    public let total: String
    public let groups: [String: FinChargeGroupSummary]
}

public struct FinChargeAdjust: Codable, Sendable, Hashable {
    public let value: FinFlex?
    public let type: String?
    public let dueDateLimitDays: Int?
}

public struct FinChargeLinks: Codable, Sendable, Hashable {
    public let view: String?
    public let pdf: String?
    public let cover: String?

    public init(view: String?, pdf: String?, cover: String? = nil) {
        self.view = view
        self.pdf = pdf
        self.cover = cover
    }
}

public struct FinChargeInvoiceRef: Codable, Sendable, Hashable {
    public let id: String
    public let status: String
    public let number: FinFlex?
    public let pdfUrl: String?
}

public struct FinCarnetRef: Codable, Sendable, Hashable {
    public let id: FinFlex
    public let parcels: Int
    public let paid: Int
    public let nextDueDate: String?
}

/// Linha da listagem de cobranças (espelho do provedor). Na Efí, um carnê vira uma linha (`id = carnet:<id>`).
public struct FinChargeRow: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let customerId: String?
    public let customerName: String
    public let customerEmail: String?
    public let contactId: String?
    public let value: String
    public let netValue: String?
    public let description: String?
    public let billingType: String?
    public let billingTypeLabel: String?
    public let status: String?
    public let statusLabel: String?
    /// `RECEIVED` | `CONFIRMED` | `PENDING` | `OVERDUE` | null (estornos e outras).
    public let group: String?
    /// "AAAA-MM-DD" do provedor.
    public let dueDate: String?
    public let paymentDate: String?
    public let dateCreated: String?
    public let invoiceUrl: String?
    public let bankSlipUrl: String?
    public let installment: FinFlex?
    public let installmentNumber: FinFlex?
    public let postalService: Bool?
    public let fine: FinChargeAdjust?
    public let interestPct: Double?
    public let discount: FinChargeAdjust?
    /// `entry` | `bill` | null: cobrança gerada por lançamento/fatura (gerida pelo registro de origem).
    public let origin: String?
    /// `ORVYA` | `PROVIDER`.
    public let source: String?
    public let editable: Bool?
    public let removable: Bool?
    public let printable: Bool?
    public let invoice: FinChargeInvoiceRef?
    /// `CHARGE` | `CARNET`.
    public let kind: String?
    public let carnet: FinCarnetRef?
    /// Aba Cobranças do contato: conta de origem da linha.
    public let accountId: String?
    public let accountName: String?
    /// Parcelas do carnê: links e cancelamento.
    public let links: FinChargeLinks?
    public let canceled: Bool?

    public var isCarnet: Bool { kind == "CARNET" && carnet != nil }
    public var isEditable: Bool { editable == true }
    public var isRemovable: Bool { removable == true }
    public var isPrintable: Bool { printable == true }
    public var isOpen: Bool { status == "PENDING" || status == "OVERDUE" }
    public var due: LocalDate? { dueDate.flatMap(LocalDate.init(iso:)) }
    public var created: LocalDate? { dateCreated.flatMap(LocalDate.init(iso:)) }
    public var paid: LocalDate? { paymentDate.flatMap(LocalDate.init(iso:)) }
    public var typeLabel: String { billingTypeLabel ?? billingType.flatMap { FinChargeLabels.billingTypes[$0] } ?? "" }
    public var stateLabel: String { canceled == true ? "Cancelada" : (statusLabel ?? status.map(FinChargeLabels.status) ?? "") }
    /// Link para o cliente pagar (fatura do provedor ou PDF do boleto).
    public var paymentLink: String? { invoiceUrl ?? bankSlipUrl ?? links?.view ?? links?.pdf }
}

public struct FinChargesPage: Codable, Sendable {
    public let items: [FinChargeRow]
    public let total: Int
    public let totalValue: String
    public let existing: Int
    public let page: Int
    public let pageSize: Int

    public var hasMore: Bool { page * pageSize < total }
}

/// Filtros e ordenação de `GET /financial/charges` (e do resumo/exportação).
public struct FinChargeFilters: Sendable, Hashable {
    public var from: LocalDate?
    public var to: LocalDate?
    /// Grupo (`RECEIVED`, `CONFIRMED`, `PENDING`, `OVERDUE`) ou `OTHER`.
    public var status: String?
    public var billingType: String?
    /// Efí: `ORVYA` | `PROVIDER`.
    public var source: String?
    public var q: String?
    /// `name`, `value`, `description`, `billingType`, `dueDate`, `created`.
    public var sort: String = "dueDate"
    public var ascending = false
    public var fresh = false

    public init(from: LocalDate? = nil, to: LocalDate? = nil, status: String? = nil, billingType: String? = nil, source: String? = nil, q: String? = nil,
                sort: String = "dueDate", ascending: Bool = false, fresh: Bool = false) {
        self.from = from
        self.to = to
        self.status = status
        self.billingType = billingType
        self.source = source
        self.q = q
        self.sort = sort
        self.ascending = ascending
        self.fresh = fresh
    }

    func query(accountId: String, list: Bool) -> Query {
        var q = Query()
        q.add("accountId", accountId)
        q.add("from", from)
        q.add("to", to)
        q.add("billingType", billingType)
        q.add("source", source)
        if fresh { q.add("fresh", "true") }
        if list {
            q.add("status", status)
            q.add("q", self.q?.nilIfBlank)
            q.add("sort", sort)
            q.add("dir", ascending ? "asc" : "desc")
        }
        return q
    }
}

/// Períodos do filtro por vencimento (`PERIOD_LABEL` do web).
public enum FinChargePeriod: String, CaseIterable, Sendable, Hashable {
    case thisMonth = "this-month", lastMonth = "last-month", nextMonth = "next-month", last30 = "last-30", thisYear = "this-year", all

    public var label: String {
        switch self {
        case .thisMonth: "Este mês"
        case .lastMonth: "Mês passado"
        case .nextMonth: "Próximo mês"
        case .last30: "Últimos 30 dias"
        case .thisYear: "Este ano"
        case .all: "Todo o período"
        }
    }

    /// Intervalo a partir de "hoje" (fuso do escritório), como `periodRange` do web.
    public func range(today: LocalDate) -> (from: LocalDate?, to: LocalDate?) {
        func month(_ offset: Int) -> (LocalDate?, LocalDate?) {
            var y = today.year
            var m = today.month + offset
            while m < 1 { m += 12; y -= 1 }
            while m > 12 { m -= 12; y += 1 }
            let b = FinEntryFilters.month(y, m)
            return (b.from, b.to)
        }
        switch self {
        case .thisMonth: return month(0)
        case .lastMonth: return month(-1)
        case .nextMonth: return month(1)
        case .last30: return (today.adding(days: -29), today)
        case .thisYear: return (LocalDate(year: today.year, month: 1, day: 1), LocalDate(year: today.year, month: 12, day: 31))
        case .all: return (nil, nil)
        }
    }
}

public struct FinChargeAdjustInput: Encodable, Sendable, Hashable {
    public var type: String
    public var value: Double
    public var dueDateLimitDays: Int?

    public init(type: String = "PERCENTAGE", value: Double = 0, dueDateLimitDays: Int? = nil) {
        self.type = type
        self.value = value
        self.dueDateLimitDays = dueDateLimitDays
    }
}

/// Nova cobrança (`POST /financial/charges`) ou edição (`PUT`, sem `contactId`/`installmentCount`).
public struct FinChargeInput: Encodable, Sendable {
    public var accountId: String
    public var contactId: String?
    public var billingType: String
    public var value: String
    public var dueDate: String
    public var interestPct: Double
    public var fine: FinChargeAdjustInput
    public var discount: FinChargeAdjustInput
    public var description: String?
    public var postalService: Bool
    public var installmentCount: Int?

    public init(accountId: String, contactId: String?, billingType: String, value: String, dueDate: LocalDate, interestPct: Double, fine: FinChargeAdjustInput,
                discount: FinChargeAdjustInput, description: String?, postalService: Bool, installmentCount: Int?) {
        self.accountId = accountId
        self.contactId = contactId
        self.billingType = billingType
        self.value = value
        self.dueDate = dueDate.iso
        self.interestPct = interestPct
        self.fine = fine
        self.discount = discount
        self.description = description
        self.postalService = postalService
        self.installmentCount = installmentCount
    }
}

public struct FinChargeCustomer: Codable, Sendable, Hashable {
    public let name: String?
    public let document: String?
    public let email: String?
    public let phone: String?
    public let address: String?
}

public struct FinChargeHistory: Codable, Sendable, Hashable {
    public let at: String
    public let message: String
}

public struct FinChargeItem: Codable, Sendable, Hashable {
    public let name: String
    public let value: FinFlex
    public let amount: FinFlex
}

/// Detalhe de cobrança/parcela da Efí (`GET /financial/charges/{id}/detail`).
public struct FinChargeDetail: Codable, Sendable, Hashable {
    public struct Carnet: Codable, Sendable, Hashable {
        public let id: FinFlex
        public let parcel: Int?
        public let parcels: Int?
    }

    public let provider: String?
    public let charge: FinChargeRow
    public let customer: FinChargeCustomer?
    public let history: [FinChargeHistory]?
    public let items: [FinChargeItem]?
    public let links: FinChargeLinks?
    public let carnet: Carnet?
    public let createdAt: String?
}

/// Carnê da Efí (`GET /financial/charges/carnets/{id}`).
public struct FinCarnetDetail: Codable, Sendable, Hashable {
    public let provider: String?
    public let id: FinFlex
    /// `UP_TO_DATE` | `OVERDUE` | `PAID` | `CANCELED`.
    public let status: String
    public let statusLabel: String
    public let value: String
    public let createdAt: String?
    public let parcelsCount: Int
    public let paid: Int
    public let nextDueDate: String?
    public let customer: FinChargeCustomer?
    public let history: [FinChargeHistory]?
    public let items: [FinChargeItem]?
    public let links: FinChargeLinks?
    public let parcels: [FinChargeRow]
}

public struct FinChargeContactCandidates: Codable, Sendable, Hashable {
    public struct Payer: Codable, Sendable, Hashable {
        public let name: String?
        public let document: String?
        public let email: String?
    }

    public struct Candidate: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let kind: String?
        public let email: String?
    }

    public let payer: Payer
    public let linked: FinNamedRef?
    public let candidates: [Candidate]
    public let duplicate: Bool
}

public struct FinChargeContactLinked: Codable, Sendable, Hashable {
    public let contact: FinNamedRef
    public let linked: Int
    public let created: Bool?
}

public struct FinContactCharges: Codable, Sendable {
    public struct Account: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let provider: String?
        public let error: String?
    }

    public let items: [FinChargeRow]
    public let accounts: [Account]
}

public struct FinChargeInvoiceView: Codable, Sendable, Hashable {
    public struct Invoice: Codable, Sendable, Hashable {
        public let id: String
        public let status: String
        public let statusDescription: String?
        public let number: FinFlex?
        public let pdfUrl: String?
        public let xmlUrl: String?
        public let effectiveDate: String?
        public let value: Double?
    }

    public struct Defaults: Codable, Sendable, Hashable {
        public let serviceDescription: String
        public let value: String
        public let effectiveDate: String
        public let customerName: String?
    }

    public let invoice: Invoice?
    public let canIssue: Bool
    public let defaults: Defaults
}

public struct FinMunicipalService: Codable, Sendable, Hashable, Identifiable {
    public let id: FinFlex
    public let description: String
    public let issTax: Double?
}

public struct FinChargeInvoiceTaxes: Encodable, Sendable, Hashable {
    public var retainIss = false
    public var iss: Double = 0
    public var pis: Double = 0
    public var cofins: Double = 0
    public var csll: Double = 0
    public var inss: Double = 0
    public var ir: Double = 0

    public init(retainIss: Bool = false, iss: Double = 0, pis: Double = 0, cofins: Double = 0, csll: Double = 0, inss: Double = 0, ir: Double = 0) {
        self.retainIss = retainIss
        self.iss = iss
        self.pis = pis
        self.cofins = cofins
        self.csll = csll
        self.inss = inss
        self.ir = ir
    }
}

public struct FinChargeInvoiceInput: Encodable, Sendable {
    public var accountId: String
    public var serviceDescription: String
    public var observations: String
    public var value: String
    public var deductions: String
    public var effectiveDate: String
    public var municipalServiceId: String?
    public var municipalServiceName: String
    public var taxes: FinChargeInvoiceTaxes

    public init(accountId: String, serviceDescription: String, observations: String, value: String, deductions: String, effectiveDate: LocalDate,
                municipalServiceId: String?, municipalServiceName: String, taxes: FinChargeInvoiceTaxes) {
        self.accountId = accountId
        self.serviceDescription = serviceDescription
        self.observations = observations
        self.value = value
        self.deductions = deductions
        self.effectiveDate = effectiveDate.iso
        self.municipalServiceId = municipalServiceId
        self.municipalServiceName = municipalServiceName
        self.taxes = taxes
    }
}

public struct FinChargeInvoiceIssued: Codable, Sendable, Hashable {
    public let id: String
    public let status: String?
    public let number: FinFlex?
    public let pdfUrl: String?
}

public struct FinChargeSync: Codable, Sendable, Hashable {
    public let supported: Bool
    public let syncedAt: Date?
    public let from: String?
    public let external: Int?
    public let listed: Int?
    public let written: Int?
}

public struct FinChargeBulkResult: Codable, Sendable, Hashable {
    public struct Failure: Codable, Sendable, Hashable {
        public let id: String
        public let message: String
    }

    public let removed: Int
    public let failed: [Failure]
}

// MARK: - Efí: certificado, saldo e extrato

public struct FinEfiProbe: Codable, Sendable, Hashable {
    public let scope: String
    public let label: String
    public let ok: Bool
    public let message: String?
}

public struct FinEfiCertificate: Codable, Sendable, Hashable {
    public let accountId: String
    public let environment: String?
    public let required: Bool?
    public let present: Bool
    public let fingerprint: String?
    public let expiresAt: Date?
    public let expiringSoon: Bool?
    public let expired: Bool?
    public let available: Bool?
    public let statementSyncedAt: Date?
    public let probes: [FinEfiProbe]?
}

public struct FinEfiBalance: Codable, Sendable, Hashable {
    public let available: String
    public let blocked: String?
    public let at: Date?
    public let simulated: Bool?
}

public struct FinEfiStatementLine: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let source: String?
    public let sourceLabel: String?
    /// `IN` | `OUT`.
    public let direction: String
    public let amount: String
    public let occurredAt: Date?
    public let date: String?
    public let dateOnly: Bool?
    public let status: String?
    public let statusLabel: String?
    public let counted: Bool?
    public let counterpartName: String?
    public let counterpartDoc: String?
    public let counterpartBank: String?
    public let description: String?
    public let txid: String?
    public let endToEndId: String?
    public let chargeId: String?
}

public struct FinEfiStatement: Codable, Sendable {
    public struct Totals: Codable, Sendable, Hashable {
        public let `in`: String
        public let out: String
        public let net: String
    }

    public let from: String?
    public let to: String?
    public let items: [FinEfiStatementLine]
    public let total: Int
    public let page: Int
    public let pageSize: Int
    public let totals: Totals?
    public let syncedAt: Date?

    public var hasMore: Bool { page * pageSize < total }
}
