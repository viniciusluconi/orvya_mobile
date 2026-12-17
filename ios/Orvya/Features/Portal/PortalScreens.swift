import OrvyaKit
import SwiftUI
import UIKit

// Telas do portal do cliente (`modules/portal` do web): processos, documentos, pagamentos, novidades e perfil.

// MARK: - Meus processos

struct PtlMattersScreen: View {
    let office: String?

    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<[PortalMatter]>?
    @State private var filter = "ACTIVE"

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { matters in list(matters) }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                loader = Loader { try await service.matters() }
            }
        }
        .accessibilityIdentifier("portal.matters")
    }

    private func list(_ all: [PortalMatter]) -> some View {
        let shown = all.filter { filter == "ALL" || (filter == "ACTIVE" ? $0.isActive : !$0.isActive) }
        return List {
            Section {
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    if let office {
                        Text("Portal do Cliente · \(office)").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                            .padding(.horizontal, OSpace.page)
                    }
                    OChips(selection: $filter, options: [("ACTIVE", "Ativos"), ("CLOSED", "Encerrados"), ("ALL", "Todos")])
                }
                .padding(.horizontal, -OSpace.page)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            if shown.isEmpty {
                OEmptyState(icon: .folder, title: "Nenhum processo disponível",
                            message: "Os processos que o escritório compartilhar com você aparecem aqui.")
                    .frame(minHeight: 320)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(shown) { m in
                        NavigationLink(value: PtlRoute.matter(id: m.id, title: m.title)) { PtlMatterRow(matter: m) }
                            .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
                            .listRowBackground(Color.oSurface)
                            .listRowSeparatorTint(Color.oBorderSubtle)
                            .accessibilityIdentifier("portal.processo.\(m.id)")
                    }
                }
            }
        }
        .acctCardList()
        .refreshable { await loader?.load() }
    }
}

private struct PtlMatterRow: View {
    let matter: PortalMatter
    @Environment(SessionStore.self) private var session

    var body: some View {
        let m = matter
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
                Text(m.title).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                Spacer(minLength: 0)
                OBadge(PortalLabels.matterStatus(m.status), tone: m.isActive ? .success : .neutral)
            }
            if let cnj = m.cnjFormatted ?? m.cnjNumber {
                Text(cnj).font(.oSubheadline).foregroundStyle(Color.oTextMuted).monospacedDigit()
            }
            Text([PortalLabels.matterType(m.type), m.actionType, m.court.nilIfBlank].compactMap { $0 }.joined(separator: " · "))
                .font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(2)
            HStack(spacing: OSpace.md) {
                if let last = m.lastMovementAt {
                    Label { Text("Último andamento \(BR.date(last, timeZone: session.acctTimeZone))") } icon: { IconView(.history, size: 12) }
                        .font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                if let shared = m.sharedMovements, shared > 0 {
                    Text(shared == 1 ? "1 andamento compartilhado" : "\(shared) andamentos compartilhados")
                        .font(.oCaption).foregroundStyle(Color.oPrimaryText)
                }
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
    }
}

// MARK: - Processo

struct PtlMatterDetailScreen: View {
    let id: String
    let title: String

    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var loader: Loader<PortalMatterDetail>?
    @State private var previewer = FilePreviewer()

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { d in content(d) }
            } else {
                OLoadingView()
            }
        }
        .navigationTitle(loader?.value?.title ?? title)
        .navigationBarTitleDisplayMode(.inline)
        .filePreview(previewer)
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                let id = id
                loader = Loader { try await service.matter(id: id) }
            }
        }
    }

    private func content(_ d: PortalMatterDetail) -> some View {
        let tz = session.acctTimeZone
        return AcctScroll {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                Text(d.title).font(.oTitle).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                if let cnj = d.cnjFormatted ?? d.cnjNumber {
                    Text(cnj).font(.oSubheadline).foregroundStyle(Color.oTextMuted).monospacedDigit()
                }
                HStack(spacing: OSpace.sm) {
                    OBadge(PortalLabels.matterStatus(d.status), tone: d.status == "ACTIVE" ? .success : .neutral)
                    OBadge(PortalLabels.matterType(d.type), tone: .neutral)
                }
            }
            .oCard()
            OSectionCard("Andamentos", icon: .history) {
                if d.movements.isEmpty {
                    Text("Nenhum andamento compartilhado. O escritório compartilha aqui os andamentos relevantes.")
                        .font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(d.movements.enumerated()), id: \.element.id) { index, mv in
                            if index > 0 { ODivider() }
                            PtlMovementRow(movement: mv, timeZone: tz)
                        }
                    }
                }
            }
            OSectionCard("Dados do processo", icon: .fileAlt) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    OInfoRow("Número", d.cnjFormatted ?? d.cnjNumber, copyable: true)
                    OInfoRow("Ficha", d.recordNumber)
                    OInfoRow("Classe", d.actionType)
                    OInfoRow("Assunto", d.subject)
                    OInfoRow("Juízo", d.court)
                    OInfoRow("Distribuído em", d.distributedAt.map { BR.date($0, timeZone: .utc) })
                    OInfoRow("Advogado responsável", d.responsibleName)
                }
            }
            OSectionCard("Próximas audiências", icon: .calendarAlt) {
                if d.hearings.isEmpty {
                    Text("Nenhuma audiência agendada").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(d.hearings.enumerated()), id: \.element.id) { index, h in
                            if index > 0 { ODivider() }
                            PtlHearingRow(hearing: h, timeZone: tz)
                        }
                    }
                }
            }
            OSectionCard("Documentos", icon: .paperclip) {
                if d.documents.isEmpty {
                    Text("Nenhum documento compartilhado").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(d.documents.enumerated()), id: \.element.id) { index, doc in
                            if index > 0 { ODivider() }
                            PtlDocumentRow(document: doc, previewer: previewer)
                        }
                    }
                }
            }
        }
        .refreshable { await loader?.load() }
    }
}

private struct PtlMovementRow: View {
    let movement: PortalMatterDetail.Movement
    let timeZone: TimeZone
    @State private var showText = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(BR.dateTime(movement.occurredAt, timeZone: timeZone)).font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted)
            if let explanation = movement.explanation {
                VStack(alignment: .leading, spacing: 4) {
                    Text(explanation.text).font(.oCallout).foregroundStyle(Color.oText).textSelection(.enabled)
                    Label { Text("Explicação do escritório") } icon: { IconView(.commentAlt, size: 12) }
                        .font(.oCaption).foregroundStyle(Color.oPrimaryText)
                }
                .padding(OSpace.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.oSubtle, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                if let html = movement.contentHtml {
                    Button { withAnimation { showText.toggle() } } label: {
                        HStack(spacing: 4) {
                            Text(showText ? "Ocultar o texto do andamento" : "Ver o texto do andamento")
                            IconView(showText ? .angleUp : .angleDown, size: 12)
                        }
                        .font(.oFootnoteMedium)
                        .foregroundStyle(Color.oPrimaryText)
                    }
                    .buttonStyle(.plain)
                    if showText {
                        Text(ConsultationHTML.plainText(html)).font(.oSubheadline).foregroundStyle(Color.oText).textSelection(.enabled)
                    }
                }
            } else if let html = movement.contentHtml {
                Text(ConsultationHTML.plainText(html)).font(.oCallout).foregroundStyle(Color.oText).textSelection(.enabled)
            }
        }
        .padding(.vertical, OSpace.md)
    }
}

private struct PtlHearingRow: View {
    let hearing: PortalMatterDetail.Hearing
    let timeZone: TimeZone
    @Environment(\.openURL) private var openURL

    var body: some View {
        let h = hearing
        VStack(alignment: .leading, spacing: 4) {
            Text(h.title).font(.oHeadline).foregroundStyle(Color.oText)
            Text(BR.dateTime(h.startAt, timeZone: timeZone)).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            if !h.place.isEmpty { Text(h.place).font(.oFootnote).foregroundStyle(Color.oTextMuted) }
            if let raw = h.meetingUrl, let url = URL(string: raw) {
                OButton("Acessar sala virtual", icon: .externalLink, variant: .ghost, size: .small) { openURL(url) }
                    .accessibilityIdentifier("portal.salaVirtual")
            }
        }
        .padding(.vertical, OSpace.md)
    }
}

/// Documento compartilhado: baixa e abre no Quick Look, ou abre o link no navegador.
struct PtlDocumentRow: View {
    let document: PortalDocument
    let previewer: FilePreviewer

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button(action: open) {
            HStack(spacing: OSpace.md) {
                IconView(document.isLink ? .link : PtlFileIcon.of(document), size: 16).foregroundStyle(Color.oTextMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(document.description).font(.oHeadline).foregroundStyle(Color.oText).multilineTextAlignment(.leading)
                    Text(detail).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                Spacer(minLength: 0)
                IconView(document.isLink ? .externalLink : .download, size: 16).foregroundStyle(Color.oTextMuted)
            }
            .padding(.vertical, OSpace.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("portal.documento.\(document.id)")
        .accessibilityHint(document.isLink ? "Abre o link no navegador" : "Baixa e abre o documento")
    }

    private var detail: String {
        [document.createdAt.map { BR.date($0, timeZone: session.acctTimeZone) }, document.sizeBytes.map { BR.fileSize($0) }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func open() {
        if document.isLink, let raw = document.url, let url = URL(string: raw) {
            openURL(url)
        } else {
            let service = PortalService(client: session.client)
            let id = document.id
            let name = document.fileName ?? "\(document.description).pdf"
            Task { await previewer.open({ try await service.download(documentId: id, fallbackName: name) }, toasts: toasts) }
        }
    }
}

enum PtlFileIcon {
    static func of(_ d: PortalDocument) -> OIcon {
        let mime = d.mimeType ?? ""
        let name = (d.fileName ?? "").lowercased()
        if mime.contains("pdf") || name.hasSuffix(".pdf") { return .filePdf }
        if mime.hasPrefix("image/") { return .fileImage }
        if name.hasSuffix(".doc") || name.hasSuffix(".docx") { return .fileWord }
        if name.hasSuffix(".xls") || name.hasSuffix(".xlsx") { return .fileExcel }
        return .fileAlt
    }
}

// MARK: - Documentos

struct PtlDocumentsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<[PortalDocument]>?
    @State private var previewer = FilePreviewer()

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { docs in list(docs) }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .filePreview(previewer)
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                loader = Loader { try await service.documents() }
            }
        }
    }

    private func list(_ docs: [PortalDocument]) -> some View {
        List {
            Section {
                AcctFootnote("Documentos compartilhados pelo escritório sem ligação com um processo. Os documentos de cada processo ficam na ficha dele.")
                    .padding(.top, OSpace.sm)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            if docs.isEmpty {
                OEmptyState(icon: .fileAlt, title: "Nenhum documento compartilhado")
                    .frame(minHeight: 300)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(docs) { doc in
                        PtlDocumentRow(document: doc, previewer: previewer)
                            .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
                            .listRowBackground(Color.oSurface)
                            .listRowSeparatorTint(Color.oBorderSubtle)
                    }
                }
            }
        }
        .acctCardList()
        .refreshable { await loader?.load() }
    }
}

// MARK: - Pagamentos

struct PtlPaymentsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<[PortalInvoice]>?
    @State private var selected: PortalInvoice?

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { invoices in list(invoices) }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .sheet(item: $selected) { inv in PtlPaymentSheet(invoice: inv) }
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                loader = Loader { try await service.invoices() }
            }
        }
    }

    private func list(_ invoices: [PortalInvoice]) -> some View {
        List {
            if invoices.isEmpty {
                OEmptyState(icon: .receipt, title: "Nenhuma fatura por aqui")
                    .frame(minHeight: 360)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            ForEach(invoices) { inv in
                Button { selected = inv } label: { PtlInvoiceRow(invoice: inv) }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
                    .listRowBackground(Color.oSurface)
                    .listRowSeparatorTint(Color.oBorderSubtle)
                    .accessibilityIdentifier("portal.fatura.\(inv.id)")
                    .accessibilityHint(inv.isPaid ? "" : "Ver opções de pagamento")
            }
        }
        .acctCardList()
        .refreshable { await loader?.load() }
    }
}

private struct PtlInvoiceRow: View {
    let invoice: PortalInvoice
    @Environment(SessionStore.self) private var session

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Fatura nº \(invoice.number.map(String.init) ?? "—")").font(.oHeadline).foregroundStyle(Color.oText)
                Text("Emissão \(BR.date(invoice.issueDate)) · Vencimento \(BR.date(invoice.dueDate))")
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
                if !invoice.isPaid && invoice.status != "CANCELED" {
                    Text("Ver opções de pagamento").font(.oFootnoteMedium).foregroundStyle(Color.oPrimaryText)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                Text(BR.money(invoice.netValue)).font(.oHeadline).foregroundStyle(Color.oText).monospacedDigit()
                badge
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var badge: some View {
        if invoice.isPaid {
            OBadge(invoice.paidAt.map { "Paga em \(BR.date($0, timeZone: session.acctTimeZone))" } ?? "Paga", tone: .success)
        } else if invoice.overdue == true {
            OBadge("Vencida", tone: .danger)
        } else {
            OBadge(PortalLabels.billStatus(invoice.status), tone: invoice.status == "CANCELED" ? .neutral : .primary)
        }
    }
}

/// Opções de pagamento da fatura do escritório: Pix copia e cola, linha digitável, boleto e fatura no provedor.
private struct PtlPaymentSheet: View {
    let invoice: PortalInvoice
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    VStack(alignment: .leading, spacing: 0) {
                        AcctValueRow("Valor", value: BR.money(invoice.netValue))
                        ODivider()
                        AcctValueRow("Vencimento", value: BR.date(invoice.dueDate))
                        ODivider()
                        AcctValueRow("Situação", value: invoice.overdue == true && !invoice.isPaid ? "Vencida" : PortalLabels.billStatus(invoice.status))
                    }
                    .oCard(padding: OSpace.md)
                    options
                }
                .padding(OSpace.page)
            }
            .oScreenBackground(.oCanvas)
            .navigationTitle("Fatura nº \(invoice.number.map(String.init) ?? "—")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { OCloseButton { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var options: some View {
        if invoice.isPaid {
            OBanner("Esta fatura já está paga.", tone: .success)
        } else if !invoice.hasPaymentOptions {
            OBanner("Fale com o escritório para receber a cobrança.", tone: .neutral)
        } else {
            if let pix = invoice.pixPayload, !pix.isEmpty {
                copyCard(title: "Pix copia e cola", value: pix, copied: "Código Pix copiado.", icon: .qrcode, identifier: "portal.copiarPix")
            }
            if let line = invoice.identificationField, !line.isEmpty {
                copyCard(title: "Linha digitável", value: line, copied: "Linha digitável copiada.", icon: .receipt, identifier: "portal.copiarLinha")
            }
            if let raw = invoice.boletoUrl, let url = URL(string: raw) {
                OButton("Abrir boleto", icon: .filePdf, variant: .secondary, fullWidth: true) { openURL(url) }
                    .accessibilityIdentifier("portal.abrirBoleto")
            }
            if let raw = invoice.chargeUrl, let url = URL(string: raw) {
                OButton("Abrir fatura no provedor", icon: .externalLink, variant: .secondary, fullWidth: true) { openURL(url) }
            }
        }
    }

    private func copyCard(title: String, value: String, copied: String, icon: OIcon, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: OSpace.sm) {
                IconView(icon, size: 16).foregroundStyle(Color.oTextMuted)
                Text(title).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
            }
            Text(value)
                .font(.inter(13, .regular, relativeTo: .footnote))
                .foregroundStyle(Color.oText)
                .lineLimit(3)
                .textSelection(.enabled)
            OButton("Copiar", icon: .copy, size: .small) {
                UIPasteboard.general.string = value
                toasts.success(copied)
            }
            .accessibilityIdentifier(identifier)
        }
        .oCard(padding: OSpace.md)
    }
}

// MARK: - Novidades

struct PtlNewsScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var loader: Loader<[PortalNewsItem]>?

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { items in content(items) }
            } else {
                OLoadingView()
            }
        }
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                loader = Loader { try await service.news() }
            }
        }
    }

    private func content(_ items: [PortalNewsItem]) -> some View {
        AcctScroll {
            if items.isEmpty {
                OEmptyState(icon: .bullhorn, title: "Nenhuma novidade no momento").frame(minHeight: 360)
            }
            ForEach(items) { n in
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    Text(n.title).font(.oHeadline).foregroundStyle(Color.oText)
                    if let d = n.localDate { Text(BR.date(d)).font(.oFootnote).foregroundStyle(Color.oTextMuted) }
                    if let body = n.body { Text(body).font(.oCallout).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true) }
                    if let raw = n.link, let url = URL(string: raw) {
                        OTextLink("Saiba mais", icon: .externalLink) { openURL(url) }
                    }
                }
                .oCard()
            }
        }
        .refreshable { await loader?.load() }
    }
}

// MARK: - Meu perfil

struct PtlProfileScreen: View {
    let header: PortalMe?

    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<PortalProfile>?
    @State private var editing = false
    @State private var confirmLogout = false

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { p in content(p) }
            } else {
                OLoadingView()
            }
        }
        .confirmationDialog("Sair do Portal do Cliente?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { Task { await session.logout() } }
            Button("Cancelar", role: .cancel) {}
        }
        .task {
            if loader == nil {
                let service = PortalService(client: session.client)
                loader = Loader { try await service.profile() }
            }
        }
    }

    private func content(_ p: PortalProfile) -> some View {
        AcctScroll {
            HStack(spacing: OSpace.lg) {
                OAvatar(name: p.name, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(.oTitle).foregroundStyle(Color.oText)
                    Text("Acesso com \(session.me?.user.email ?? "")").font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
                    if let office = header?.office?.name {
                        Text(office).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    }
                }
                Spacer(minLength: 0)
            }
            .oCard()
            OSectionCard("Telefones", icon: .phone) {
                if p.phones.isEmpty { PtlNone(text: "Nenhum telefone") }
                ForEach(Array(p.phones.enumerated()), id: \.offset) { _, ph in
                    OInfoRow(PortalLabels.phoneTypes.first { $0.code == ph.type }?.label ?? ph.type, BR.phone(ph.number.filter(\.isNumber)), copyable: true)
                }
            }
            OSectionCard("E-mails", icon: .envelope) {
                if p.emails.isEmpty { PtlNone(text: "Nenhum e-mail") }
                ForEach(Array(p.emails.enumerated()), id: \.offset) { _, e in
                    OInfoRow(PortalLabels.emailTypes.first { $0.code == e.type }?.label ?? e.type, e.address, copyable: true)
                }
            }
            OSectionCard("Endereços", icon: .mapMarkerAlt) {
                if p.addresses.isEmpty { PtlNone(text: "Nenhum endereço") }
                ForEach(Array(p.addresses.enumerated()), id: \.offset) { _, a in
                    OInfoRow(PortalLabels.emailTypes.first { $0.code == a.type }?.label ?? "Endereço",
                             "\(a.street), \(a.number)\(a.complement?.nilIfBlank.map { " — \($0)" } ?? "")\n\(a.district) · \(a.city)/\(a.state) · \(a.zipCode)")
                }
            }
            OButton("Editar meus dados", icon: .edit, variant: .secondary, fullWidth: true) { editing = true }
                .accessibilityIdentifier("portal.editarPerfil")
            ORowGroup {
                Button { confirmLogout = true } label: {
                    AcctRowLabel(title: "Sair", icon: .signOut, tint: .oDanger, showsChevron: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("portal.sair")
                ODivider()
                NavigationLink(value: PtlRoute.deleteAccount) {
                    AcctRowLabel(title: "Excluir minha conta", icon: .userTimes, tint: .oDanger)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("portal.deleteAccount")
            }
            Text("Orvya para iPhone \(AppEnvironment.appVersion)")
                .font(.oFootnote).foregroundStyle(Color.oTextMuted).frame(maxWidth: .infinity)
        }
        .refreshable { await loader?.load() }
        .sheet(isPresented: $editing) {
            PtlProfileForm(profile: p) { saved in loader?.set(saved) }
        }
    }
}

private struct PtlNone: View {
    let text: String
    var body: some View { Text(text).font(.oSubheadline).foregroundStyle(Color.oTextMuted) }
}

/// Item editável com identidade estável (remover um item não troca os campos dos outros).
private struct PtlEditable<Value: Hashable>: Identifiable, Hashable {
    let id = UUID()
    var value: Value
}

/// Telefones, e-mails e endereços do cadastro do cliente (`PUT portal/profile`), com os erros de campo do servidor.
private struct PtlProfileForm: View {
    let profile: PortalProfile
    let onSaved: (PortalProfile) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var phones: [PtlEditable<PortalPhone>] = []
    @State private var emails: [PtlEditable<PortalEmail>] = []
    @State private var addresses: [PtlEditable<PortalAddress>] = []
    @State private var runner = ActionRunner()
    @State private var loaded = false

    private var dirty: Bool {
        loaded && (phones.map(\.value) != profile.phones || emails.map(\.value) != profile.emails || addresses.map(\.value) != profile.addresses)
    }

    var body: some View {
        OFormSheet("Meus dados", isSaving: runner.isRunning, canConfirm: dirty, error: generalError, onConfirm: { Task { await save() } }) {
            phonesSection
            emailsSection
            addressesSection
        }
        .interactiveDismissDisabled(dirty)
        .onAppear {
            guard !loaded else { return }
            phones = profile.phones.map { PtlEditable(value: $0) }
            emails = profile.emails.map { PtlEditable(value: $0) }
            addresses = profile.addresses.map { PtlEditable(value: $0) }
            loaded = true
        }
    }

    private var generalError: String? {
        guard let e = runner.error, e.fieldMessages.isEmpty else { return nil }
        return e.userMessage
    }

    private var phonesSection: some View {
        OFormSection("Telefones") {
            ForEach($phones) { $item in
                let i = phones.firstIndex { $0.id == item.id } ?? 0
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    HStack(alignment: .top, spacing: OSpace.sm) {
                        OSelectField(nil, selection: $item.value.type, options: PortalLabels.phoneTypes.map { ($0.code, $0.label) })
                        removeButton("Remover telefone") { phones.removeAll { $0.id == item.id } }
                    }
                    OTextField(nil, text: $item.value.number, placeholder: "Número", error: runner.message(for: "phones.\(i).number"),
                               keyboard: .phonePad, contentType: .telephoneNumber, identifier: "portal.telefone.\(i)")
                }
                .padding(.bottom, OSpace.sm)
            }
            if phones.count < PortalProfileUpdate.maxPhones {
                OButton("Adicionar telefone", icon: .plus, variant: .ghost, size: .small) { phones.append(PtlEditable(value: PortalPhone())) }
            }
        }
    }

    private var emailsSection: some View {
        OFormSection("E-mails") {
            ForEach($emails) { $item in
                let i = emails.firstIndex { $0.id == item.id } ?? 0
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    HStack(alignment: .top, spacing: OSpace.sm) {
                        OSelectField(nil, selection: $item.value.type, options: PortalLabels.emailTypes.map { ($0.code, $0.label) })
                        removeButton("Remover e-mail") { emails.removeAll { $0.id == item.id } }
                    }
                    OTextField(nil, text: $item.value.address, placeholder: "E-mail", error: runner.message(for: "emails.\(i).address"),
                               keyboard: .emailAddress, contentType: .emailAddress, autocapitalization: .never)
                }
                .padding(.bottom, OSpace.sm)
            }
            if emails.count < PortalProfileUpdate.maxEmails {
                OButton("Adicionar e-mail", icon: .plus, variant: .ghost, size: .small) { emails.append(PtlEditable(value: PortalEmail())) }
            }
        }
    }

    private var addressesSection: some View {
        OFormSection("Endereços") {
            ForEach($addresses) { $item in
                let i = addresses.firstIndex { $0.id == item.id } ?? 0
                PtlAddressFields(address: $item.value, index: i, runner: runner) { addresses.removeAll { $0.id == item.id } }
                    .padding(.bottom, OSpace.md)
            }
            if addresses.count < PortalProfileUpdate.maxAddresses {
                OButton("Adicionar endereço", icon: .plus, variant: .ghost, size: .small) { addresses.append(PtlEditable(value: PortalAddress())) }
            }
        }
    }

    private func removeButton(_ label: String, action: @escaping () -> Void) -> some View {
        OIconButton(.trashAlt, label: label, size: 20, tint: .oDanger, action: action)
    }

    private func save() async {
        let update = PortalProfileUpdate(phones: phones.map(\.value), emails: emails.map(\.value), addresses: addresses.map(\.value))
        let service = PortalService(client: session.client)
        var saved: PortalProfile?
        let ok = await runner.run { _ in saved = try await service.updateProfile(update) }
        if ok, let saved {
            toasts.success("Dados atualizados.")
            onSaved(saved)
            dismiss()
        }
    }
}

private struct PtlAddressFields: View {
    @Binding var address: PortalAddress
    let index: Int
    let runner: ActionRunner
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(alignment: .top, spacing: OSpace.sm) {
                OSelectField(nil, selection: $address.type, options: PortalLabels.emailTypes.map { ($0.code, $0.label) })
                OIconButton(.trashAlt, label: "Remover endereço", size: 20, tint: .oDanger, action: onRemove)
            }
            OTextField("CEP", text: $address.zipCode, error: err("zipCode"), keyboard: .numberPad, contentType: .postalCode)
                .onChange(of: address.zipCode) { _, cep in Task { await fillCep(cep) } }
            OTextField("Rua", text: $address.street, error: err("street"))
            HStack(alignment: .top, spacing: OSpace.sm) {
                OTextField("Número", text: $address.number, error: err("number"))
                OTextField("Complemento", text: Binding(get: { address.complement ?? "" }, set: { address.complement = $0 }), error: err("complement"))
            }
            OTextField("Bairro", text: $address.district, error: err("district"))
            HStack(alignment: .top, spacing: OSpace.sm) {
                OTextField("Cidade", text: $address.city, error: err("city"))
                OSelectField("UF", selection: $address.state, options: AcctUF.options, error: err("state"), placeholder: "UF")
                    .frame(width: 100)
            }
        }
        .oCard(padding: OSpace.md)
    }

    private func err(_ key: String) -> String? { runner.message(for: "addresses.\(index).\(key)") }

    private func fillCep(_ cep: String) async {
        guard let r = await AcctViaCep.lookup(cep), address.zipCode.filter(\.isNumber) == cep.filter(\.isNumber) else { return }
        if address.street.isEmpty { address.street = r.street }
        if address.district.isEmpty { address.district = r.district }
        if address.city.isEmpty { address.city = r.city }
        if address.state.isEmpty { address.state = r.state }
    }
}
