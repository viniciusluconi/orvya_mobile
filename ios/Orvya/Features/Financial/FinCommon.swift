import CoreImage
import CoreImage.CIFilterBuiltins
import Observation
import OrvyaKit
import SwiftUI
import UIKit

// Peças compartilhadas pelas telas do Financeiro, Honorários e Cobranças.

// MARK: - Serviços e permissões

/// Permissões e plano do Financeiro (como `perms.can`/`perms.feature` do web).
struct FinAccess {
    let me: Me?

    var member: MemberContext? { me?.membership }
    var financial: Bool { member?.can(.financialAccess) == true }
    var honoraries: Bool { member?.can(.honorariesAccess) == true }
    var admin: Bool { member?.can(.adminAccess) == true }
    /// Fluxo de caixa, faturas e escrita das configurações.
    var planFinancial: Bool { me?.feature("financial") ?? false }
    /// Honorários e despesas.
    var planBilling: Bool { me?.feature("billing") ?? false }
    var readOnly: Bool { me?.isReadOnly ?? true }
    var canWrite: Bool { !readOnly }
    var timeZone: TimeZone { me?.timeZone ?? .saoPaulo }
    var today: LocalDate { LocalDate(Date(), timeZone: timeZone) }
    var userId: String { me?.user.id ?? "" }
    var userName: String { me?.user.name ?? "" }
}

extension SessionStore {
    var finAccess: FinAccess { FinAccess(me: me) }
    var finService: FinancialService { FinancialService(client: client) }
    var finBilling: FinancialBillingService { FinancialBillingService(client: client) }
    var finCharges: FinancialChargesService { FinancialChargesService(client: client) }
}

// MARK: - Estado de carregamento

/// Valor carregado sob demanda, mantendo o último resultado ao atualizar (e sem trocar por erro de rede).
@MainActor
@Observable
final class FinState<Value: Sendable> {
    private(set) var value: Value?
    private(set) var error: Error?
    private(set) var loading = false
    private var generation = 0

    init(_ value: Value? = nil) { self.value = value }

    var loadedOnce: Bool { value != nil || error != nil }

    func load(_ fetch: () async throws -> Value) async {
        generation += 1
        let gen = generation
        loading = true
        defer { if gen == generation { loading = false } }
        do {
            let v = try await fetch()
            guard gen == generation else { return }
            value = v
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            guard gen == generation else { return }
            if value != nil, (error as? APIError)?.isNetwork == true { return }
            self.error = error
        }
    }

    func set(_ v: Value?) { value = v }
}

/// Lista paginada por cursor com um dado extra da primeira página (totais).
@MainActor
@Observable
final class FinCursorList<Item: Decodable & Identifiable & Sendable, Meta: Sendable> where Item.ID == String {
    typealias Fetch = (_ cursor: String?) async throws -> (page: Page<Item>, meta: Meta?)

    private(set) var items: [Item] = []
    private(set) var total: Int?
    private(set) var meta: Meta?
    private(set) var loading = false
    private(set) var loadingMore = false
    private(set) var error: Error?
    private(set) var loadedOnce = false
    private var cursor: String?
    private var generation = 0
    @ObservationIgnored var fetch: Fetch

    init(_ fetch: @escaping Fetch = { _ in throw CancellationError() }) { self.fetch = fetch }

    var hasMore: Bool { cursor != nil }

    func reload() async {
        generation += 1
        let gen = generation
        loading = true
        defer { if gen == generation { loading = false } }
        do {
            let r = try await fetch(nil)
            guard gen == generation else { return }
            items = r.page.items
            total = r.page.total
            meta = r.meta
            cursor = r.page.nextCursor
            error = nil
            loadedOnce = true
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            guard gen == generation else { return }
            self.error = error
            loadedOnce = true
        }
    }

    func loadMore(after item: Item) async {
        guard cursor != nil, !loadingMore, items.last?.id == item.id else { return }
        loadingMore = true
        let gen = generation
        defer { loadingMore = false }
        do {
            let r = try await fetch(cursor)
            guard gen == generation else { return }
            let known = Set(items.map(\.id))
            items += r.page.items.filter { !known.contains($0.id) }
            cursor = r.page.nextCursor
        } catch {
            cursor = nil
        }
    }

    func remove(_ id: String) {
        items.removeAll { $0.id == id }
        if let t = total { total = max(0, t - 1) }
    }

    func replace(_ item: Item) {
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = item }
    }
}

/// Contas, categorias e centros de custo usados nos formulários e filtros.
@MainActor
@Observable
final class FinLookups {
    private(set) var accounts: [FinAccount] = []
    private(set) var categories: FinCategoryList?
    private(set) var costCenters: [FinCostCenter] = []
    private(set) var members: [MemberLookup] = []
    private(set) var error: Error?
    private(set) var loaded = false

    var activeAccounts: [FinAccount] { accounts.filter(\.isActive) }
    var defaultAccount: FinAccount? { accounts.first { $0.isDefault && $0.isActive } ?? activeAccounts.first }
    func account(_ id: String?) -> FinAccount? { accounts.first { $0.id == id } }
    func category(_ id: String?) -> FinCategory? { categories?.flattened.first { $0.id == id } }
    func memberName(_ id: String?) -> String { members.first { $0.userId == id }?.name ?? "" }

    func load(_ session: SessionStore, force: Bool = false) async {
        if loaded && !force { return }
        let fin = session.finService
        let lookup = LookupService(client: session.client)
        do {
            async let a = fin.accounts()
            async let c = fin.categories()
            async let cc = fin.costCenters()
            async let m = lookup.members()
            accounts = try await a
            categories = try await c
            costCenters = try await cc
            members = (try? await m) ?? []
            error = nil
            loaded = true
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }

    func reloadAccounts(_ session: SessionStore) async {
        if let a = try? await session.finService.accounts() { accounts = a }
    }
}

// MARK: - Formatação

enum FinFormat {
    static func money(_ value: String?) -> String { BR.money(value) }

    static func signedMoney(_ value: String, direction: String) -> String {
        direction == "OUT" ? "− " + BR.money(value) : BR.money(value)
    }

    /// Texto de entrada a partir da string da API ("1234.5" → "1.234,50").
    static func input(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "" }
        let f = NumberFormatter()
        f.locale = BR.locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f.string(from: Decimal(finAPI: value) as NSDecimalNumber) ?? value
    }

    /// "1.234,56" → "1234.56"; vazio → nil.
    static func api(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        return BR.parseMoney(t)
    }

    /// Percentual digitado ("2,5" ou "2.5") → 2.5. Com vírgula, o ponto é separador de milhar (como `BR.parseMoney`);
    /// sem vírgula, o ponto é a casa decimal: o teclado decimal de um iPhone fora da região Brasil mostra o ponto, e
    /// "2.5" virava 25.
    static func number(_ text: String) -> Double {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.contains(",") { t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        return Double(t) ?? 0
    }

    static func numberInput(_ value: Double?) -> String {
        guard let value else { return "" }
        let f = NumberFormatter()
        f.locale = BR.locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: value)) ?? ""
    }

    static func monthTitle(_ year: Int, _ month: Int) -> String {
        BR.monthYear(LocalDate(year: year, month: month, day: 1))
    }

    static func isNegative(_ value: String?) -> Bool { Decimal(finAPI: value) < 0 }

    /// Data do provedor ("2026-10-28 15:16:52") em "28/10/2026 15:16".
    static func providerDateTime(_ s: String?) -> String {
        guard let s, let d = LocalDate(iso: s) else { return "—" }
        let time = s.count >= 16 ? String(s.dropFirst(11).prefix(5)) : ""
        return BR.date(d) + (time.isEmpty || time == "00:00" ? "" : " \(time)")
    }
}

extension Binding where Value == LocalDate {
    /// Seletor de data (`DatePicker`) sobre uma data civil.
    var finDate: Binding<Date> {
        Binding<Date>(get: { wrappedValue.localDate }, set: { wrappedValue = LocalDate($0) })
    }
}

// MARK: - Componentes

/// Campo de valor em reais (teclado decimal, "1.234,56").
struct FinMoneyField: View {
    let title: String
    @Binding var text: String
    var error: String?
    var allowsNegative = false
    var identifier: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title) {
                HStack(spacing: 4) {
                    Text("R$").foregroundStyle(.secondary)
                    TextField("0,00", text: $text)
                        .keyboardType(allowsNegative ? .numbersAndPunctuation : .decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel(title)
                        .accessibilityIdentifier(identifier ?? "financial.valor")
                }
            }
            FieldErrorText(message: error)
        }
    }
}

/// Campo de percentual.
struct FinPercentField: View {
    let title: String
    @Binding var text: String
    var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title) {
                HStack(spacing: 4) {
                    TextField("0", text: $text)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel(title)
                    Text("%").foregroundStyle(.secondary)
                }
            }
            FieldErrorText(message: error)
        }
    }
}

/// Erro geral do formulário (sem campo específico).
struct FinFormError: View {
    let runner: ActionRunner

    var body: some View {
        if let e = runner.error, e.fieldMessages.isEmpty {
            Section {
                Label(e.userMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.statusDanger)
                    .font(.orvya(.footnote))
                    .accessibilityIdentifier("financial.erro")
            }
        } else if let e = runner.error, !e.fieldMessages.isEmpty {
            Section {
                Label(APIError.validationMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.statusDanger)
                    .font(.orvya(.footnote))
                    .accessibilityIdentifier("financial.erro")
            }
        }
    }
}

/// Indicador (KPI) compacto.
struct FinKpi: View {
    let label: String
    let value: String
    var hint: String?
    var tone: StatusTone = .neutral
    var action: (() -> Void)?

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(2)
            Text(value).font(.orvya(.headline).monospacedDigit()).foregroundStyle(tone == .neutral ? Color.orvyaInk : tone.color).lineLimit(1).minimumScaleFactor(0.7)
            if let hint { Text(hint).font(.orvya(.caption2)).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: OrvyaRadius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        if let action {
            Button(action: action) { content }.buttonStyle(.plain)
        } else {
            content
        }
    }
}

/// Grade de indicadores em duas colunas.
struct FinKpiGrid<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) { content }
    }
}

/// Navegação de mês ("‹ Novembro de 2026 ›").
struct FinMonthNav: View {
    @Binding var year: Int
    @Binding var month: Int

    var body: some View {
        HStack {
            Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Mês anterior")
            Spacer()
            Text(FinFormat.monthTitle(year, month)).font(.orvya(.headline))
            Spacer()
            Button { shift(1) } label: { Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Próximo mês")
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("financial.mes")
    }

    private func shift(_ n: Int) {
        var m = month + n
        var y = year
        if m < 1 { m = 12; y -= 1 }
        if m > 12 { m = 1; y += 1 }
        month = m
        year = y
    }
}

extension StatusTone {
    static func finEntry(_ status: String) -> StatusTone {
        switch status {
        case "settled": .success
        case "overdue": .danger
        default: .warning
        }
    }

    static func finBill(_ status: String) -> StatusTone {
        switch status {
        case "PAID": .success
        case "OVERDUE": .danger
        case "OPEN": .info
        default: .neutral
        }
    }

    static func finBilling(_ status: String) -> StatusTone {
        switch status {
        case "TO_BILL", "TO_REIMBURSE": .warning
        case "BILLED": .info
        case "RECEIVED", "REIMBURSED": .success
        case "ADVANCED": .info
        default: .neutral
        }
    }

    static func finChargeGroup(_ group: String?) -> StatusTone {
        switch group {
        case "RECEIVED", "CONFIRMED": .success
        case "PENDING": .info
        case "OVERDUE": .danger
        default: .neutral
        }
    }

    static func finCarnet(_ status: String) -> StatusTone {
        switch status {
        case "UP_TO_DATE": .info
        case "OVERDUE": .danger
        case "PAID": .success
        default: .neutral
        }
    }
}

/// Cor da categoria ("#RRGGBB").
extension Color {
    init(finHex hex: String?) {
        let s = (hex ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard s.count == 6, let v = UInt32(s, radix: 16) else { self = .secondary; return }
        self = Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    /// "#RRGGBB" a partir de uma cor (seletor de cor das categorias).
    var finHex: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ v: CGFloat) -> Int { max(0, min(255, Int((v * 255).rounded()))) }
        return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
    }
}

// MARK: - Copiar, compartilhar e QR Code

enum FinClipboard {
    @MainActor
    static func copy(_ text: String, toasts: ToastCenter, message: String) {
        UIPasteboard.general.string = text
        toasts.success(message)
    }
}

/// QR Code gerado no aparelho (Pix copia e cola ou link de pagamento).
struct FinQRCode: View {
    let payload: String
    var size: CGFloat = 220

    var body: some View {
        if let image = Self.image(payload) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .padding(12)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("QR Code para pagamento")
        }
    }

    static func image(_ payload: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        let context = CIContext()
        guard let cg = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Valor longo (linha digitável, Pix, link) com copiar e compartilhar.
struct FinCopyRow: View {
    let label: String
    let value: String
    let copiedMessage: String
    var identifier: String

    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.orvya(.caption)).foregroundStyle(.secondary)
            Text(value).font(.orvya(.footnote).monospaced()).textSelection(.enabled).lineLimit(4)
            HStack(spacing: 16) {
                Button {
                    FinClipboard.copy(value, toasts: toasts, message: copiedMessage)
                } label: {
                    Label("Copiar", systemImage: OrvyaIcon.copy)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("\(identifier).copiar")
                ShareLink(item: value) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("\(identifier).compartilhar")
            }
            .font(.orvya(.subheadline))
        }
    }
}

/// Cobrança (boleto/Pix) emitida para lançamento ou fatura: situação, linha digitável, Pix com QR, links.
struct FinChargeInfoSection: View {
    let charge: FinChargeResult

    var body: some View {
        Section("Cobrança (boleto/Pix)") {
            if let s = charge.statusLabel { InfoRow(label: "Situação da cobrança", value: s) }
            if let line = charge.identificationField, !line.isEmpty {
                FinCopyRow(label: "Linha digitável", value: line, copiedMessage: "Linha digitável copiada.", identifier: "financial.linha")
            }
            if let pix = charge.pix?.payload, !pix.isEmpty {
                VStack(alignment: .center, spacing: 8) {
                    FinQRCode(payload: pix)
                    if let exp = charge.pix?.expiresAt {
                        Text("Válido até \(BR.dateTime(exp, timeZone: .saoPaulo))").font(.orvya(.caption)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                FinCopyRow(label: "Pix copia e cola", value: pix, copiedMessage: "Código Pix copiado.", identifier: "financial.pix")
            }
            if let link = charge.invoiceUrl, let url = URL(string: link) {
                FinCopyRow(label: "Link da fatura", value: link, copiedMessage: "Link copiado.", identifier: "financial.link")
                Link(destination: url) { Label("Abrir fatura", systemImage: "safari") }
            }
            if let slip = charge.bankSlipUrl, let url = URL(string: slip) {
                Link(destination: url) { Label("Baixar boleto", systemImage: "arrow.down.doc") }
            }
        }
    }
}

/// Tela da cobrança emitida (depois de "Emitir boleto/Pix").
struct FinChargeResultSheet: View {
    let charge: FinChargeResult
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if charge.simulated == true {
                    Section { BannerView(text: "Ambiente simulado: a cobrança é fictícia.", tone: .info, systemImage: "info") }
                }
                if let value = charge.value {
                    Section {
                        InfoRow(label: "Valor", value: BR.money(value))
                        InfoRow(label: "Vencimento", value: BR.date(charge.dueDate))
                    }
                }
                FinChargeInfoSection(charge: charge)
            }
            .orvyaCanvas()
            .navigationTitle("Cobrança emitida")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Group {
                    Button("Concluir") { dismiss() }.accessibilityIdentifier("financial.concluir")
                }.orvyaHeaderTint() }
            }
        }
    }
}

/// Vários arquivos baixados (faturas, boletos) para compartilhar ou salvar em Arquivos.
struct FinFilesSheet: View, Identifiable {
    let id = UUID()
    let title: String
    let urls: [URL]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(urls, id: \.self) { url in
                        ShareLink(item: url) { Label(url.lastPathComponent, systemImage: "doc") }
                    }
                } footer: {
                    Text("Toque num arquivo para compartilhar, imprimir ou salvar em Arquivos.")
                }
            }
            .orvyaCanvas()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() }
                ToolbarItem(placement: .confirmationAction) { Group {
                    ShareLink(items: urls) { Label("Compartilhar todos", systemImage: "square.and.arrow.up") }
                        .accessibilityLabel("Compartilhar todos")
                }.orvyaHeaderTint() }
            }
        }
    }
}

/// Seleção de membro do escritório (responsável) num `Picker`.
struct FinMemberPicker: View {
    let title: String
    let members: [MemberLookup]
    @Binding var selection: String
    var fallbackName: String

    var body: some View {
        Picker(title, selection: $selection) {
            if members.isEmpty {
                Text(fallbackName).tag(selection)
            }
            ForEach(members.filter { $0.status == nil || $0.status == "ACTIVE" || $0.userId == selection }) { m in
                Text(m.name).tag(m.userId)
            }
        }
    }
}

/// Upload de arquivos escolhidos (PickedFile) para o OrvyaKit.
extension PickedFile {
    var finUpload: FinUpload { FinUpload(name: name, data: data, mimeType: mimeType) }
}

/// Estado vazio para quem não tem acesso (como os empty states de bloqueio do web).
struct FinLockedView: View {
    let title: String
    let message: String

    var body: some View {
        OrvyaUnavailableView {
            Label(title, systemImage: "lock")
        } description: {
            Text(message)
        }
        .accessibilityIdentifier("financial.bloqueado")
    }
}
