import CoreImage
import CoreImage.CIFilterBuiltins
import Observation
import OrvyaKit
import SwiftUI
import UIKit

// Peças compartilhadas pelas telas do Financeiro, Honorários e Cobranças (grupo G).

// MARK: - Permissões e plano

/// Permissões e plano do Financeiro (como `perms.can`/`perms.feature` do web).
struct FinPerms {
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
    var timeZone: TimeZone { me?.timeZone ?? .current }
    var today: LocalDate { LocalDate(Date(), timeZone: timeZone) }
    var userId: String { me?.user.id ?? "" }
    var userName: String { me?.user.name ?? "" }
}

extension SessionStore {
    var finPerms: FinPerms { FinPerms(me: me) }
}

// MARK: - Contas, categorias e centros de custo

/// Contas, categorias, centros de custo e pessoas usados nos formulários e filtros do Financeiro.
@MainActor
@Observable
final class FinLookupStore {
    private(set) var accounts: [FinAccount] = []
    private(set) var categories: FinCategoryList?
    private(set) var costCenters: [FinCostCenter] = []
    private(set) var members: [MemberLookup] = []
    private(set) var loaded = false
    private(set) var error: Error?

    var activeAccounts: [FinAccount] { accounts.filter(\.isActive) }
    var defaultAccount: FinAccount? { accounts.first { $0.isDefault && $0.isActive } ?? activeAccounts.first }
    var chargeAccounts: [FinAccount] { accounts.filter(\.isChargeAccount) }
    var allCategories: [FinCategory] { categories?.flattened ?? [] }

    func account(_ id: String?) -> FinAccount? { accounts.first { $0.id == id } }
    func category(_ id: String?) -> FinCategory? { allCategories.first { $0.id == id } }
    func memberName(_ id: String?) -> String? { members.first { $0.userId == id }?.name }

    func load(client: APIClient, force: Bool = false) async {
        if loaded && !force { return }
        let service = FinancialService(client: client)
        let lookup = LookupService(client: client)
        do {
            async let a = service.accounts()
            async let c = service.categories()
            async let cc = service.costCenters()
            async let m = lookup.members()
            accounts = try await a
            categories = try await c
            costCenters = try await cc
            members = (try? await m) ?? []
            error = nil
            loaded = true
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }

    func reloadAccounts(client: APIClient) async {
        if let list = try? await FinancialService(client: client).accounts() { accounts = list }
    }

    /// Opções do seletor de categoria (ativas que aceitam lançamento; subcategorias recuadas).
    func categoryOptions(current: String) -> [(String, String)] {
        var out: [(String, String)] = [("", "Selecione")]
        for option in categories?.entryOptions(current: current.isEmpty ? nil : current) ?? [] {
            out.append((option.category.id, option.isChild ? "   \(option.category.name)" : option.category.name))
        }
        return out
    }

    func costCenterOptions(current: String, noneTitle: String = "Nenhum") -> [(String, String)] {
        [("", noneTitle)] + costCenters.filter { $0.isActive || $0.id == current }.map { ($0.id, $0.name) }
    }

    func accountOptions(current: String, noneTitle: String = "Selecione") -> [(String, String)] {
        [("", noneTitle)] + accounts.filter { $0.isActive || $0.id == current }.map { ($0.id, $0.name) }
    }
}

// MARK: - Formatação

enum FinFmt {
    /// Valor com sinal de saída ("− R$ 10,00").
    static func signed(_ value: String?, direction: String) -> String {
        direction == "OUT" ? "− " + BR.money(value) : BR.money(value)
    }

    static func isNegative(_ value: String?) -> Bool { Decimal(finAPI: value) < 0 }

    static func decimal(_ value: String?) -> Decimal { Decimal(finAPI: value) }

    static func double(_ value: String?) -> Double { NSDecimalNumber(decimal: Decimal(finAPI: value)).doubleValue }

    /// Percentual digitado ("2,5" ou "2.5") → 2.5.
    static func number(_ text: String) -> Double {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.contains(",") { t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        return Double(t) ?? 0
    }

    /// 2.5 → "2,5".
    static func numberText(_ value: Double?) -> String {
        guard let value else { return "" }
        let f = NumberFormatter()
        f.locale = BR.locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: value)) ?? ""
    }

    static func percent(_ value: Double?) -> String { BR.percent(value ?? 0) }

    static func monthTitle(_ year: Int, _ month: Int) -> String {
        BR.monthYear(LocalDate(year: year, month: month, day: 1))
    }

    /// Data do provedor ("2026-10-28 15:16:52") em "28/10/2026 15:16".
    static func providerDateTime(_ s: String?) -> String {
        guard let s, let d = LocalDate(iso: String(s.prefix(10))) else { return "—" }
        let time = s.count >= 16 ? String(s.dropFirst(11).prefix(5)) : ""
        return BR.date(d) + (time.isEmpty || time == "00:00" ? "" : " \(time)")
    }

    static func providerDate(_ s: String?) -> String {
        guard let s, let d = LocalDate(iso: String(s.prefix(10))) else { return "—" }
        return BR.date(d)
    }

    static func plural(_ count: Int, _ singular: String, _ plural: String) -> String {
        "\(count) \(count == 1 ? singular : plural)"
    }
}

/// Tons dos selos de situação (mesmas cores dos selos do web).
enum FinTone {
    static func entry(_ status: String) -> OTone {
        switch status {
        case "settled": .success
        case "overdue": .danger
        default: .warning
        }
    }

    static func chargeGroup(_ group: String?) -> OTone {
        switch group {
        case "RECEIVED", "CONFIRMED": .success
        case "PENDING": .warning
        case "OVERDUE": .danger
        default: .neutral
        }
    }

    static func chargeStatus(_ status: String?) -> OTone {
        switch status {
        case "RECEIVED", "RECEIVED_IN_CASH", "CONFIRMED", "DUNNING_RECEIVED": .success
        case "PENDING", "AWAITING_RISK_ANALYSIS": .warning
        case "OVERDUE", "CHARGEBACK_REQUESTED", "CHARGEBACK_DISPUTE": .danger
        default: .neutral
        }
    }

    static func bill(_ status: String) -> OTone {
        switch status {
        case "PAID": .success
        case "OPEN": .warning
        case "OVERDUE": .danger
        default: .neutral
        }
    }

    static func honorary(_ status: String) -> OTone {
        switch status {
        case "RECEIVED": .success
        case "BILLED": .primary
        case "TO_BILL": .warning
        default: .neutral
        }
    }

    static func expense(_ status: String) -> OTone {
        switch status {
        case "REIMBURSED": .success
        case "BILLED": .primary
        case "TO_REIMBURSE": .warning
        default: .neutral
        }
    }

    static func carnet(_ status: String) -> OTone {
        switch status {
        case "PAID": .success
        case "UP_TO_DATE": .warning
        case "OVERDUE": .danger
        default: .neutral
        }
    }
}

extension Date {
    /// Data civil no calendário do aparelho (o mesmo dos seletores de data).
    var finLocal: LocalDate { LocalDate(self, timeZone: .current) }
}

// MARK: - Componentes

/// Tela de bloqueio (sem permissão ou fora do plano).
struct FinLockedView: View {
    var title = "Acesso restrito"
    var message = "Você não tem permissão para acessar o módulo financeiro. Solicite ao administrador do escritório."

    var body: some View {
        OEmptyState(icon: .lock, title: title, message: message)
            .oScreenBackground()
            .accessibilityIdentifier("financial.locked")
    }
}

/// Valor em reais colorido pela direção (entrada verde, saída vermelha).
struct FinAmountText: View {
    let value: String?
    var direction: String = "IN"
    var font: Font = .oHeadline

    var body: some View {
        Text(FinFmt.signed(value, direction: direction))
            .font(font)
            .monospacedDigit()
            .foregroundStyle(direction == "OUT" ? Color.oDangerText : Color.oSuccessText)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Grade de indicadores (2 colunas no iPhone, 4 no iPad).
struct FinKPIGrid<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let count = sizeClass == .regular ? 4 : 2
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: OSpace.sm, alignment: .top), count: count), spacing: OSpace.sm) {
            content()
        }
    }
}

/// Navegação de período por mês: "‹ Dezembro de 2026 ›".
struct FinMonthBar: View {
    @Binding var year: Int
    @Binding var month: Int
    var onToday: (() -> Void)?

    var body: some View {
        HStack(spacing: OSpace.xs) {
            OIconButton(.angleLeft, label: "Mês anterior") { shift(-1) }
            Spacer(minLength: 0)
            Button {
                onToday?()
            } label: {
                Text(FinFmt.monthTitle(year, month))
                    .font(.oHeadline)
                    .foregroundStyle(Color.oText)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Volta para o mês atual")
            Spacer(minLength: 0)
            OIconButton(.angleRight, label: "Próximo mês") { shift(1) }
        }
        .accessibilityIdentifier("financial.period")
    }

    private func shift(_ delta: Int) {
        var m = month + delta
        var y = year
        if m < 1 { m = 12; y -= 1 }
        if m > 12 { m = 1; y += 1 }
        year = y
        month = m
    }
}

/// Navegação por ano: "‹ 2026 ›".
struct FinYearBar: View {
    @Binding var year: Int

    var body: some View {
        HStack(spacing: OSpace.xs) {
            OIconButton(.angleLeft, label: "Ano anterior") { year -= 1 }
            Spacer(minLength: 0)
            Text(String(year)).font(.oHeadline).foregroundStyle(Color.oText)
            Spacer(minLength: 0)
            OIconButton(.angleRight, label: "Próximo ano") { year += 1 }
        }
    }
}

/// Botão "Adicionar ˅" que abre um menu (o "Adicionar ▾" do web), no cabeçalho das listas — sem botão flutuante, que
/// colidiria com a cápsula do Assistente no rodapé das telas raiz.
struct FinAddMenuButton<Items: View>: View {
    var label = "Adicionar"
    @ViewBuilder var items: () -> Items

    var body: some View {
        Menu {
            items()
        } label: {
            HStack(spacing: 6) {
                IconView(.plus, size: 16)
                Text("Adicionar").oButtonText()
                IconView(.angleDown, size: 12)
            }
            .foregroundStyle(Color.oOnPrimary)
            .padding(.horizontal, 16)
            .frame(minHeight: OSize.controlSmall)
            .background(Capsule(style: .continuous).fill(Color.oPrimary))
            .contentShape(Capsule())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier("financial.add")
    }
}

// MARK: - Listas próprias (cartões brancos sobre o cinza, como o `OPagedList`)

extension View {
    /// `List` do Financeiro no desenho das listas do app: `insetGrouped`, fundo cinza e linhas em cartões brancos.
    func finListStyle() -> some View {
        listStyle(.insetGrouped)
            .listSectionSpacing(OSpace.md)
            .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color.oCanvas)
            .environment(\.defaultMinListRowHeight, 1)
    }

    /// Linha dentro do cartão branco da lista, com divisória fina.
    func finCardRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
            .listRowSeparatorTint(Color.oBorderSubtle)
            .listRowBackground(Color.oSurface)
    }

    /// Linha solta sobre o fundo cinza (cabeçalho, vazio, erro), na largura toda.
    func finBareRow() -> some View {
        listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }
}

/// Campo de percentual ("2,5 %").
struct FinPercentField: View {
    let label: String
    @Binding var text: String
    var error: String?

    var body: some View {
        OFieldFrame(label: label, error: error) {
            HStack(spacing: 6) {
                TextField("0", text: $text)
                    .font(.oCallout)
                    .keyboardType(.decimalPad)
                    .accessibilityLabel(label)
                Text("%").font(.oCallout).foregroundStyle(Color.oTextMuted)
            }
        }
    }
}

/// QR Code de um texto (link de pagamento ou Pix copia e cola).
struct FinQRCode: View {
    let payload: String
    var size: CGFloat = 180

    var body: some View {
        if let image = FinQRCode.image(for: payload) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .padding(OSpace.sm)
                // O QR Code fica sempre sobre o branco (também no tema escuro), para a leitura pela câmera.
                .background(Color(uiColor: .white), in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                .accessibilityLabel("QR Code de pagamento")
        }
    }

    static func image(for payload: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        guard let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Texto para copiar e compartilhar (link, linha digitável, Pix copia e cola).
struct FinCopyBox: View {
    let label: String
    let value: String
    var copiedMessage = "Copiado."
    var identifier: String?
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            Text(value)
                .font(.inter(13, .regular, relativeTo: .footnote))
                .foregroundStyle(Color.oText)
                .lineLimit(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(OSpace.sm)
                .background(Color.oField, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
            HStack(spacing: OSpace.sm) {
                OButton("Copiar", icon: .copy, variant: .secondary, size: .small) {
                    UIPasteboard.general.string = value
                    toasts.success(copiedMessage)
                }
                .accessibilityIdentifier(identifier ?? "")
                ShareLink(item: value) {
                    HStack(spacing: 6) {
                        IconView(.shareAlt, size: 16)
                        Text("Compartilhar")
                    }
                }
                .buttonStyle(.o(.ghost, size: .small))
            }
        }
    }
}

/// Cobrança (boleto/Pix) emitida a partir de lançamento ou fatura: situação, QR Code, links e textos para copiar.
struct FinChargeResultCard: View {
    let charge: FinChargeResult
    var onCancel: (() -> Void)?

    var body: some View {
        OSectionCard("Cobrança", icon: .qrcode, trailing: {
            if let label = charge.statusLabel { OBadge(label, tone: FinTone.chargeStatus(charge.status)) }
        }) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                if let pix = charge.pix?.payload, !pix.isEmpty {
                    FinQRCode(payload: pix).frame(maxWidth: .infinity)
                    FinCopyBox(label: "Pix copia e cola", value: pix, copiedMessage: "Código Pix copiado.", identifier: "financial.charge.pix")
                } else if let link = charge.invoiceUrl, !link.isEmpty {
                    FinQRCode(payload: link).frame(maxWidth: .infinity)
                }
                if let line = charge.identificationField, !line.isEmpty {
                    FinCopyBox(label: "Linha digitável", value: line, copiedMessage: "Linha digitável copiada.", identifier: "financial.charge.line")
                }
                if let link = charge.invoiceUrl, !link.isEmpty {
                    FinCopyBox(label: "Link da cobrança", value: link, copiedMessage: "Link copiado.", identifier: "financial.charge.link")
                }
                FinChargeLinksRow(view: charge.invoiceUrl, pdf: charge.bankSlipUrl)
                if let expires = charge.pix?.expiresAt {
                    Text("Pix válido até \(BR.dateTime(expires))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                if let onCancel {
                    OButton("Cancelar cobrança", icon: .ban, variant: .dangerGhost, size: .small, action: onCancel)
                        .accessibilityIdentifier("financial.charge.cancel")
                }
            }
        }
    }
}

/// Botões "Abrir cobrança" e "Boleto (PDF)".
struct FinChargeLinksRow: View {
    let view: String?
    let pdf: String?

    var body: some View {
        let viewURL = view.flatMap(URL.init(string:))
        let pdfURL = pdf.flatMap(URL.init(string:))
        if viewURL != nil || pdfURL != nil {
            HStack(spacing: OSpace.sm) {
                if let viewURL {
                    Link(destination: viewURL) {
                        HStack(spacing: 6) { IconView(.externalLink, size: 16); Text("Abrir cobrança") }
                    }
                    .buttonStyle(.o(.outline, size: .small))
                }
                if let pdfURL, pdf != view {
                    Link(destination: pdfURL) {
                        HStack(spacing: 6) { IconView(.filePdf, size: 16); Text("Boleto") }
                    }
                    .buttonStyle(.o(.outline, size: .small))
                }
            }
        }
    }
}

/// Faixa de cabeçalho dos detalhes: título, valor grande e selos.
struct FinDetailHeader<Badges: View>: View {
    let title: String
    let value: String
    var valueColor: Color = .oText
    var subtitle: String?
    @ViewBuilder var badges: () -> Badges

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text(title).font(.oTitle).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
            if let subtitle { Text(subtitle).font(.oSubheadline).foregroundStyle(Color.oTextMuted) }
            Text(value)
                .font(.inter(24, .semibold, relativeTo: .title))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: OSpace.xs) { badges() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Ação rápida do cabeçalho dos detalhes: ícone num círculo de 44 pt com contorno fino e o rótulo embaixo.
struct FinQuickActionLabel: View {
    let title: String
    let icon: OIcon

    var body: some View {
        VStack(spacing: 6) {
            IconView(icon, size: 20)
                .foregroundStyle(Color.oText)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.oSurface))
                .overlay(Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            Text(title).font(.oCaption).foregroundStyle(Color.oText).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(minWidth: 64)
        .contentShape(Rectangle())
    }
}

/// Botão de ação rápida (círculo com rótulo).
struct FinQuickAction: View {
    let title: String
    let icon: OIcon
    let action: () -> Void

    var body: some View {
        Button(action: action) { FinQuickActionLabel(title: title, icon: icon) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
    }
}

/// Fileira de ações rápidas, alinhada à esquerda, abaixo do cabeçalho do detalhe.
struct FinQuickActionsRow<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.sm) {
            content()
            Spacer(minLength: 0)
        }
        .padding(.top, OSpace.xs)
    }
}

/// Linha de total (rótulo à esquerda, valor à direita).
struct FinTotalLine: View {
    let label: String
    let value: String
    var bold = false
    var color: Color = .oText

    var body: some View {
        HStack {
            Text(label).font(bold ? .oCalloutMedium : .oCallout).foregroundStyle(bold ? Color.oText : Color.oTextMuted)
            Spacer(minLength: OSpace.sm)
            Text(value).font(bold ? .oCalloutMedium : .oCallout).monospacedDigit().foregroundStyle(color)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

extension FinUpload {
    init(_ file: PickedFile) {
        self.init(name: file.name, data: file.data, mimeType: file.mimeType)
    }
}

/// Lista de anexos (abrir no Quick Look, excluir) com o botão de anexar.
struct FinAttachmentsCard: View {
    let attachments: [FinAttachment]
    var canEdit: Bool
    let open: (FinAttachment) -> Void
    let delete: (FinAttachment) -> Void
    let upload: ([PickedFile]) -> Void
    var isUploading = false
    @State private var picked: [PickedFile] = []

    var body: some View {
        OSectionCard("Anexos", icon: .paperclip, trailing: {
            if isUploading { ProgressView().controlSize(.small) }
        }) {
            VStack(alignment: .leading, spacing: 0) {
                if attachments.isEmpty {
                    Text("Nenhum anexo.").font(.oSubheadline).foregroundStyle(Color.oTextMuted).padding(.vertical, OSpace.xs)
                }
                ForEach(Array(attachments.enumerated()), id: \.offset) { index, file in
                    if index > 0 { ODivider() }
                    HStack(spacing: OSpace.md) {
                        Button { open(file) } label: {
                            HStack(spacing: OSpace.sm) {
                                IconView(.fileAlt, size: 16).foregroundStyle(Color.oTextMuted)
                                Text(file.name).font(.oCallout).foregroundStyle(Color.oPrimaryText).lineLimit(2).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if canEdit {
                            OIconButton(.trashAlt, label: "Excluir \(file.name)", tint: .oTextMuted) { delete(file) }
                        }
                    }
                }
                if canEdit {
                    AttachmentPicker(files: $picked)
                        .padding(.top, OSpace.sm)
                }
            }
        }
        .onChange(of: picked) { _, files in
            guard !files.isEmpty else { return }
            upload(files)
            picked = []
        }
    }
}
