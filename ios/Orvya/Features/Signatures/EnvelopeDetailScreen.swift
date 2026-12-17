import OrvyaKit
import SwiftUI

/// Envelope do ODSign (`/app/odsign/{id}`): situação, destinatários e o status de cada um, detalhes, histórico
/// (trilha de auditoria), documentos (original e assinado), vínculos no Orvya e as ações conforme a situação.
struct EnvelopeDetailScreen: View {
    let id: String

    init(id: String) { self.id = id }

    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<OdsignEnvelopeDetail>?
    @State private var connection: OdsignConnection?

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { d in
                    SigEnvelopeDetailContent(detail: d, loader: loader, connection: connection)
                }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .navigationTitle("Envelope")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let service = OdsignService(client: session.client)
            if loader == nil {
                let id = id
                loader = Loader { try await service.envelope(id: id) }
            }
            if connection == nil { connection = try? await service.connection() }
        }
    }
}

private enum SigDetailTab: Hashable {
    case recipients, details, history, documents
}

private struct SigEnvelopeDetailContent: View {
    let detail: OdsignEnvelopeDetail
    let loader: Loader<OdsignEnvelopeDetail>
    let connection: OdsignConnection?

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @State private var tab: SigDetailTab = .recipients
    @State private var events: Loader<[OdsignAuditEvent]>?
    @State private var center = SigActionCenter()
    /// Anulado e excluído pela folha do motivo: a tela fecha depois que a folha sai.
    @State private var closeAfterSheet = false

    private var e: OdsignEnvelope { detail.summary }
    private var service: OdsignService { OdsignService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var connected: Bool { connection?.connected == true }
    private var writable: Bool { center.writable(connected: connected, readOnly: readOnly) }
    private var timeZone: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                header
                banners
                linksCard
                OTabs(selection: $tab, tabs: tabs)
                .padding(.horizontal, -OSpace.page)
                .accessibilityIdentifier("envelope.tabs")
                tabContent
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable {
            await loader.load()
            await events?.load()
        }
        .accessibilityIdentifier("envelope.detail")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .task { await Badges.shared.refreshEnvelopes() }
        .onChange(of: tab) { _, value in
            if value == .history { Task { await loadEvents(force: true) } }
        }
        .sheet(item: $center.voiding, onDismiss: { if closeAfterSheet { dismiss() } }) { v in
            SigReasonSheet(title: center.voidAndDelete ? "Anular e excluir envelope" : "Anular envelope",
                           message: SigActionCenter.voidMessage(v, remove: center.voidAndDelete),
                           confirmTitle: center.voidAndDelete ? "Anular e excluir" : "Anular") { reason in
                await voidEnvelope(reason: reason, remove: center.voidAndDelete)
            }
        }
        .sheet(item: $center.linking) { d in
            SigLinkSheet(detail: d) { updated in loader.set(updated) }
        }
        .sheet(item: $center.compose) { seed in
            EnvelopeComposeSheet(seed: seed) { id in router.push(.envelope(id: id)) }
        }
        .confirmationDialog(SigActionCenter.deleteTitle(center.deleting), isPresented: isPresent($center.deleting),
                            titleVisibility: .visible, presenting: center.deleting) { env in
            Button("Excluir", role: .destructive) { Task { await remove() } }
            Button("Cancelar", role: .cancel) {}
        } message: { env in
            Text(SigActionCenter.deleteMessage(env))
        }
        .filePreview(center.previewer)
    }

    private var tabs: [(value: SigDetailTab, title: String, count: Int?)] {
        let recipientsCount: Int? = detail.recipients.count
        return [
            (value: .recipients, title: "Destinatários", count: recipientsCount),
            (value: .details, title: "Detalhes", count: nil),
            (value: .history, title: "Histórico", count: nil),
            (value: .documents, title: "Documentos", count: nil),
        ]
    }

    // MARK: Cabeçalho

    private var header: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            Text(e.subject.isEmpty ? "Sem assunto" : e.subject)
                .font(.oTitle)
                .foregroundStyle(Color.oText)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                OBadge(e.label, tone: SigTone.envelope(e.status), icon: SigTone.icon(e.status))
                if e.deletedAt != nil { OBadge("Excluído do Orvya", tone: .neutral, icon: .trashAlt) }
            }
            if e.inProgress {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(e.waitingText).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                        Spacer()
                        Text("\(e.progress)% concluído").font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted)
                    }
                    OProgressBar(value: Double(e.progress) / 100)
                }
            }
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OInfoRow("De", detail.sender?.name ?? e.senderName, icon: .user)
                if e.inProgress, let at = e.expiresAt {
                    OInfoRow("Expira em", BR.dateTime(at, timeZone: timeZone), icon: .clock)
                }
                if !e.odsignId.isEmpty {
                    OInfoRow("Identificador no ODSign", e.odsignId, icon: .tag, copyable: true)
                }
            }
            quickActions
        }
        .oCard()
        .accessibilityIdentifier("envelope.header")
    }

    @ViewBuilder
    private var banners: some View {
        if let at = e.deletedAt {
            OBanner("Excluído em \(BR.dateTime(at, timeZone: timeZone))\(e.deletedBy?.name.map { " por \($0)" } ?? ""). Fica nos Excluídos até ser restaurado; na conta ODSign, continua como está.",
                    tone: .neutral, icon: .trashAlt)
        }
        if detail.stale {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OBanner("\(detail.staleReason ?? "")\(detail.lastSyncedAt.map { " Sincronizado em \(BR.dateTime($0, timeZone: timeZone))." } ?? "")",
                        title: "Mostrando a última versão sincronizada", tone: .warning)
                if detail.missing && center.canDelete(e, connected: connected, readOnly: readOnly) {
                    OButton("Excluir do Orvya", icon: .trashAlt, variant: .dangerGhost) { center.askDelete(e) }
                }
            }
        }
        if let notice = detail.notice, !notice.isEmpty {
            OBanner(notice, tone: .primary)
        }
        statusBanner
    }

    @ViewBuilder
    private var statusBanner: some View {
        switch e.status {
        case "voided":
            OBanner("\(detail.voidReason ?? "Os links de assinatura deixaram de funcionar.") Para enviar de novo, use Copiar.",
                    title: "Envelope anulado", tone: .neutral, icon: .ban)
        case "declined":
            let declined = detail.recipients.first { $0.status == "declined" }
            OBanner(declined.map { "\($0.name) recusou\($0.declineReason.map { ": \($0)" } ?? ".")" } ?? "Um destinatário recusou e o envelope foi encerrado.",
                    title: "Envelope recusado", tone: .danger, icon: .timesOctagon)
        case "correct":
            OBanner("A correção foi aberta na conta ODSign, e ninguém assina até ela ser enviada por lá. Para desistir do envio, use Anular.",
                    title: "Em correção", tone: .warning, icon: .penToSquare)
        case "created" where e.deletedAt == nil:
            OBanner("Rascunho no ODSign: ainda não saiu para ninguém. Use Enviar para mandá-lo aos destinatários.",
                    title: "Rascunho", tone: .primary, icon: .fileEdit)
        default:
            EmptyView()
        }
    }

    /// Ações rápidas em círculos com o rótulo embaixo: a principal da situação, salvar no Orvya, copiar e vincular.
    @ViewBuilder
    private var quickActions: some View {
        let primary = center.primary(e, connected: connected, readOnly: readOnly)
        let canArchive = e.isActive && writable && e.status == "completed" && e.signedDocumentId == nil
        let canCopy = e.isActive && !readOnly && primary?.key != "copy"
        let canLink = e.isActive && !readOnly
        if primary != nil || canArchive || canCopy || canLink {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: OSpace.sm) {
                    if let p = primary {
                        DocLibCircleAction(p.label, icon: p.icon, isLoading: center.busy) { Task { await runPrimary(p.key) } }
                            .accessibilityIdentifier("envelope.primary")
                    }
                    if canArchive {
                        DocLibCircleAction("Salvar no Orvya", icon: .archive) { Task { await archive() } }
                            .accessibilityIdentifier("envelope.archive")
                    }
                    if canCopy {
                        DocLibCircleAction("Copiar", icon: .copy) { center.compose = SigComposeSeed(copyFrom: e.id) }
                            .accessibilityIdentifier("envelope.copy")
                    }
                    if canLink {
                        DocLibCircleAction("Vincular", icon: .link) { center.linking = detail }
                            .accessibilityIdentifier("envelope.header.link")
                    }
                }
            }
            .padding(.top, OSpace.xs)
        }
    }

    // MARK: Vínculos

    private var linksCard: some View {
        OSectionCard("Vínculos no Orvya", icon: .link, trailing: {
            if !readOnly && e.isActive {
                OTextLink("Alterar", icon: .edit) { center.linking = detail }
                    .font(.oFootnoteMedium)
                    .accessibilityIdentifier("envelope.link")
            }
        }) {
            VStack(alignment: .leading, spacing: 0) {
                if let contact = e.contact {
                    SigNavRow(route: .contact(id: contact.id), icon: .user, label: "Contato", value: contact.name ?? "Contato")
                }
                if let matter = e.matter {
                    if e.contact != nil { ODivider() }
                    SigNavRow(route: .matter(id: matter.id), icon: .folder, label: "Processo", value: matter.title)
                } else if e.matterRestricted {
                    Text("Vinculado a um processo restrito.").font(.oSubheadline).foregroundStyle(Color.oTextMuted).padding(.vertical, OSpace.sm)
                }
                if let doc = detail.signedDocument {
                    if e.contact != nil || e.matter != nil { ODivider() }
                    SigNavRow(route: .document(id: doc.id), icon: .fileSignature, label: "Documento assinado no Orvya", value: doc.description)
                }
                if e.contact == nil && e.matter == nil && !e.matterRestricted && detail.signedDocument == nil {
                    Text("Sem contato ou processo vinculado.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                }
                Text(detail.autoArchive ? "Ao concluir, o documento assinado é guardado no contato ou no processo." : "O documento assinado não é guardado automaticamente.")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextSubtle)
                    .padding(.top, OSpace.sm)
            }
        }
    }

    // MARK: Abas

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .recipients: recipients
        case .details: details
        case .history: history
        case .documents: documents
        }
    }

    private var recipients: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            if detail.recipients.isEmpty {
                Text("Sem destinatários.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            }
            if detail.signingOrder {
                Text("Com ordem de assinatura: na vez, a ordem \(detail.currentRoutingOrder).")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
            }
            ForEach(detail.recipients) { r in
                SigRecipientCard(recipient: r, signingOrder: detail.signingOrder, timeZone: timeZone)
            }
        }
    }

    private var details: some View {
        OSectionCard("Detalhes", icon: .infoCircle) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OInfoRow("Assunto", e.subject)
                OInfoRow("Remetente", [detail.sender?.name, detail.sender?.email].compactMap { $0 }.joined(separator: " · "))
                OInfoRow("Origem", e.origin == "ORVYA" ? "Enviado pelo Orvya\(e.createdBy?.name.map { " por \($0)" } ?? "")" : "Importado da conta ODSign")
                OInfoRow("Criado em", detail.createdAt.map { BR.dateTime($0, timeZone: timeZone) })
                OInfoRow("Enviado em", detail.sentAt.map { BR.dateTime($0, timeZone: timeZone) })
                OInfoRow("Última alteração", e.updatedAt.map { BR.dateTime($0, timeZone: timeZone) })
                if let at = e.completedAt { OInfoRow("Concluído em", BR.dateTime(at, timeZone: timeZone)) }
                if let at = detail.voidedAt { OInfoRow("Anulado em", BR.dateTime(at, timeZone: timeZone)) }
                if let at = detail.declinedAt { OInfoRow("Recusado em", BR.dateTime(at, timeZone: timeZone)) }
                if let at = e.expiresAt { OInfoRow("Expira em", BR.dateTime(at, timeZone: timeZone)) }
                OInfoRow("Ordem de assinatura", detail.signingOrder ? "Sim (na vez: ordem \(detail.currentRoutingOrder))" : "Não")
                OInfoRow("Lembretes", detail.remindersEnabled
                         ? "A partir de \(detail.reminderDelayDays ?? "—") dia(s), a cada \(detail.reminderFrequencyDays ?? "—") dia(s)"
                         : "Desligados")
                OInfoRow("Validade", detail.expirationEnabled
                         ? "\(detail.expireAfterDays ?? "—") dias (aviso \(detail.expireWarnDays ?? "—") dia(s) antes)"
                         : "Sem validade")
                if let reason = detail.voidReason { OInfoRow("Motivo da anulação", reason) }
                if let message = detail.message?.nilIfBlank { OInfoRow("Mensagem", message) }
                if let sha = detail.originalSha256 { OInfoRow("SHA-256 do original", sha, copyable: true) }
                if let sha = detail.finalSha256 {
                    OInfoRow("SHA-256 do documento assinado", sha, copyable: true)
                    if let url = URL(string: "https://app.odsign.com.br/verificar") {
                        OTextLink("Verificar a autenticidade", icon: .shieldCheck) { openURL(url) }
                            .font(.oSubheadlineMedium)
                    }
                }
                if e.status == "completed" {
                    SigProofRow(label: "Carimbo do tempo", proof: detail.timestampProof, timeZone: timeZone)
                    SigProofRow(label: "Selo ICP-Brasil", proof: detail.sealProof, timeZone: timeZone)
                }
            }
        }
    }

    @ViewBuilder
    private var history: some View {
        if !connected {
            OBanner("Reconecte a conta ODSign para consultar a trilha de auditoria.", tone: .neutral)
        } else if let events {
            switch events.state {
            case .idle, .loading:
                OLoadingView().frame(minHeight: 160)
            case let .failed(error):
                OErrorState(error: error) { await events.load() }.frame(minHeight: 280)
            case let .loaded(list):
                if list.isEmpty {
                    Text("Nenhum evento registrado.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, ev in
                            SigEventRow(event: ev, timeZone: timeZone, isLast: index == list.count - 1)
                        }
                    }
                    .oCard()
                }
            }
        } else {
            OLoadingView().frame(minHeight: 160)
                .task { await loadEvents(force: false) }
        }
    }

    private var documents: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            if e.status == "completed" && connected {
                ORowGroup {
                    let items = OdsignCatalog.downloads.filter { $0.kind != "certificate" || detail.hasCertificate || detail.packageProof }
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        if index > 0 { ODivider() }
                        Button {
                            Task { await center.download(e, kind: item.kind, suffix: item.suffix, service: service, toasts: toasts) }
                        } label: {
                            HStack(spacing: OSpace.md) {
                                DocLibFileIcon(icon: item.kind == "package" ? .fileZipper : .filePdf, size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.label).font(.oCalloutMedium).foregroundStyle(Color.oText)
                                    if let hint = item.hint { Text(hint).font(.oFootnote).foregroundStyle(Color.oTextMuted) }
                                }
                                Spacer(minLength: 0)
                                IconView(.download, size: 16).foregroundStyle(Color.oPrimaryText)
                            }
                            .padding(.vertical, OSpace.sm)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("envelope.download.\(item.kind)")
                    }
                }
            } else {
                if !detail.documents.isEmpty {
                    ORowGroup {
                        ForEach(Array(detail.documents.enumerated()), id: \.offset) { index, doc in
                            if index > 0 { ODivider() }
                            HStack(spacing: OSpace.md) {
                                DocLibFileIcon(icon: DocLibFileType.icon(fileName: doc.name), size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(doc.name).font(.oCallout).foregroundStyle(Color.oText).lineLimit(2)
                                    let meta = [doc.pages.map { "\($0) pág." }, doc.size.map { BR.fileSize($0) }].compactMap { $0 }
                                    if !meta.isEmpty {
                                        Text(meta.joined(separator: " · ")).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, OSpace.sm)
                        }
                    }
                }
                Text(["declined", "voided", "expired"].contains(e.status)
                     ? "Este envelope não terá documento assinado."
                     : "O documento assinado fica disponível quando todos concluírem.")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
            }
            if let doc = detail.signedDocument {
                NavigationLink(value: AppRoute.document(id: doc.id)) {
                    HStack(spacing: OSpace.sm) {
                        IconView(.checkCircle, size: 16).foregroundStyle(Color.oSuccess)
                        Text("Guardado no Orvya: \(doc.description)").font(.oSubheadlineMedium).foregroundStyle(Color.oPrimaryText).lineLimit(2)
                        Spacer(minLength: 0)
                        OChevron()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Menu

    private var menu: some View {
        Menu { menuItems } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 36, height: 36).contentShape(Rectangle())
        }
        .accessibilityLabel("Mais ações")
        .accessibilityIdentifier("envelope.menu")
    }

    @ViewBuilder
    private var menuItems: some View {
        if !e.isActive {
            if !readOnly { Button { Task { await runPrimary("restore") } } label: { Label("Restaurar", icon: .undoAlt) } }
        } else {
            if writable && e.status == "created" {
                Button { Task { await runPrimary("send") } } label: { Label("Enviar", icon: .paperPlane) }
            }
            if writable && e.inProgress {
                Button { Task { await runPrimary("resend") } } label: { Label("Reenviar", icon: .`repeat`) }
            }
        }
        if connected && e.status == "completed" {
            Button { Task { await center.download(e, service: service, toasts: toasts) } } label: { Label("Baixar documento", icon: .download) }
        }
        Button { tab = .history } label: { Label("Histórico", icon: .history) }
        if e.isActive {
            if writable && e.status == "completed" && e.signedDocumentId == nil {
                Button { Task { await archive() } } label: { Label("Salvar nos documentos do Orvya", icon: .archive) }
            }
            if !readOnly {
                Button { center.compose = SigComposeSeed(copyFrom: e.id) } label: { Label("Copiar", icon: .copy) }
                Button { center.linking = detail } label: { Label("Vincular contato ou processo", icon: .link) }
            }
            if writable && e.voidable || center.canDelete(e, connected: connected, readOnly: readOnly) {
                Divider()
            }
            if writable && e.voidable {
                Button(role: .destructive) { center.askVoid(e) } label: { Label("Anular", icon: .ban) }
                    .accessibilityIdentifier("envelope.void")
            }
            if center.canDelete(e, connected: connected, readOnly: readOnly) {
                Button(role: .destructive) { center.askDelete(e) } label: { Label(e.voidable ? "Anular e excluir" : "Excluir", icon: .trashAlt) }
                    .accessibilityIdentifier("envelope.delete")
            }
        }
    }

    // MARK: Ações

    private func loadEvents(force: Bool) async {
        if events == nil {
            let service = service
            let id = detail.id
            events = Loader { try await service.events(id: id) }
        }
        guard let events else { return }
        if case .loading = events.state { return }
        if !force, case .loaded = events.state { return }
        await events.load()
    }

    private func runPrimary(_ key: String) async {
        let service = service
        let id = e.id
        var updated: OdsignEnvelopeDetail?
        switch key {
        case "send":
            _ = await center.run(toasts, "Envelope enviado para assinatura.") {
                updated = try await service.send(id: id)
                return nil
            }
        case "resend":
            _ = await center.run(toasts, "Envelope reenviado aos destinatários. Quem está na vez recebe um novo link.") {
                let r = try await service.resend(id: id)
                updated = r
                return r.notice
            }
        case "restore":
            _ = await center.run(toasts, "Envelope restaurado.") {
                updated = try await service.restore(id: id)
                return nil
            }
        case "download":
            await center.download(e, service: service, toasts: toasts)
        case "copy":
            center.compose = SigComposeSeed(copyFrom: id)
        default:
            break
        }
        if let updated { loader.set(updated) }
    }

    private func archive() async {
        let service = service
        let id = e.id
        var updated: OdsignEnvelopeDetail?
        let ok = await center.run(toasts, "Documento assinado guardado nos documentos do Orvya.") {
            updated = try await service.archive(id: id).envelope
            return nil
        }
        if ok { ChangeFeed.shared.bump(.documents) }
        if let updated { loader.set(updated) }
    }

    private func voidEnvelope(reason: String, remove: Bool) async -> Bool {
        let service = service
        let id = e.id
        if remove {
            let ok = await center.run(toasts, "Envelope anulado e excluído do Orvya.") {
                try await service.delete(id: id, reason: reason).notice
            }
            // A folha do motivo fecha ao receber `ok`; o `onDismiss` dela fecha esta tela.
            if ok { closeAfterSheet = true }
            return ok
        }
        var updated: OdsignEnvelopeDetail?
        let ok = await center.run(toasts, "Envelope anulado. Os destinatários já avisados recebem a notificação com o motivo.") {
            updated = try await service.void(id: id, reason: reason)
            return nil
        }
        if let updated { loader.set(updated) }
        return ok
    }

    private func remove() async {
        let service = service
        let id = e.id
        center.deleting = nil
        let ok = await center.run(toasts, "Envelope excluído do Orvya. Para vê-lo de novo, abra a situação Excluídos.") {
            _ = try await service.delete(id: id)
            return nil
        }
        if ok { dismiss() }
    }
}

// MARK: - Peças do detalhe

/// Linha de vínculo que abre o registro.
private struct SigNavRow: View {
    let route: AppRoute
    let icon: OIcon
    let label: String
    let value: String

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: OSpace.md) {
                IconView(icon, size: 16).foregroundStyle(Color.oTextMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    Text(value).font(.oCalloutMedium).foregroundStyle(Color.oPrimaryText).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                OChevron()
            }
            .padding(.vertical, OSpace.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label): \(value)")
    }
}

/// Cartão do destinatário: função, contato, autenticação, papel, documentos pedidos e o status dele.
private struct SigRecipientCard: View {
    let recipient: OdsignRecipient
    let signingOrder: Bool
    let timeZone: TimeZone

    private var r: OdsignRecipient { recipient }

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(alignment: .top, spacing: OSpace.md) {
                OAvatar(name: r.name, size: 36)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(r.name.isEmpty ? "Destinatário" : r.name).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                        if signingOrder { OBadge("Ordem \(r.routingOrder)", tone: .neutral, style: .outline) }
                        if r.current { OBadge("Na vez", tone: .primary) }
                    }
                    Text(typeLabel)
                        .font(.oFootnote)
                        .foregroundStyle(Color.oTextMuted)
                    let status = statusInfo
                    OBadge(status.text, tone: status.tone)
                }
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 6) {
                if let phone = r.phone, r.channel != "email", !phone.isEmpty {
                    DocLibInlineLabel(icon: r.channel == "whatsapp" ? .whatsapp : .sms,
                                      text: "\(OdsignCatalog.formatPhone(phone)) · \(OdsignCatalog.channelLabel(r.channel) ?? "")")
                } else if let email = r.email, !email.isEmpty {
                    DocLibInlineLabel(icon: .envelope, text: email)
                }
                if let auth = r.authLabel ?? OdsignCatalog.authLabel(r.authMethod) {
                    DocLibInlineLabel(icon: .shieldCheck, text: auth)
                }
                let codes = [r.hasAccessCode ? "Código de acesso para abrir" : nil, r.smsAuth ? "código por SMS para abrir" : nil,
                             r.whatsappAuth ? "código pelo WhatsApp para abrir" : nil].compactMap { $0 }
                if !codes.isEmpty { DocLibInlineLabel(icon: .key, text: codes.joined(separator: " · ")) }
                if let role = r.signAsText ?? r.signAsLabel { DocLibInlineLabel(icon: .userTag, text: "Papel: \(role)") }
                if let tax = r.taxId { DocLibInlineLabel(icon: .idCard, text: "CPF/CNPJ informado: \(tax)") }
                if r.requireTaxId == true, r.taxId == nil, r.status != "signed" {
                    DocLibInlineLabel(icon: .idCard, text: "Vai informar o CPF ou o CNPJ antes de assinar")
                }
                if r.initials { DocLibInlineLabel(icon: .signature, text: "Rubrica em todas as páginas") }
                if !r.attachmentRequests.isEmpty {
                    DocLibInlineLabel(icon: .paperclip, text: "Documentos pedidos: \(r.attachmentRequests.map(\.name).joined(separator: ", "))")
                }
                if let msg = r.privateMessage?.nilIfBlank {
                    Text("Mensagem privada: \(msg)").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                if let reason = r.declineReason?.nilIfBlank {
                    Text("Motivo da recusa: \(reason)").font(.oFootnote).foregroundStyle(Color.oDanger)
                }
                if let contact = r.contact {
                    NavigationLink(value: AppRoute.contact(id: contact.id)) {
                        HStack(spacing: 4) {
                            IconView(.user, size: 12)
                            Text(contact.name ?? "Contato do Orvya").lineLimit(1)
                        }
                        .font(.oFootnoteMedium)
                        .foregroundStyle(Color.oPrimaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 48)
        }
        .oCard(padding: OSpace.md)
    }

    private var typeLabel: String {
        if let label = r.typeLabel?.nilIfBlank { return label }
        return OdsignCatalog.recipientTypes.first(where: { $0.value == r.type })?.label ?? r.type
    }

    private var statusInfo: (text: String, tone: OTone) {
        switch r.status {
        case "signed":
            return ("\(r.type == "viewer" ? "Visualizado" : "Assinado") em \(BR.dateTime(r.signedAt, timeZone: timeZone))", .success)
        case "completed":
            return ("Cópia entregue\(r.signedAt.map { " em \(BR.dateTime($0, timeZone: timeZone))" } ?? "")", .success)
        case "declined":
            return ("Recusou em \(BR.dateTime(r.declinedAt, timeZone: timeZone))", .danger)
        case "delivered":
            return ("Visualizou em \(BR.dateTime(r.deliveredAt, timeZone: timeZone))", .primary)
        case "sent":
            return (r.sentAt.map { "Enviado em \(BR.dateTime($0, timeZone: timeZone))" } ?? "Enviado", .neutral)
        default:
            return (r.statusLabel ?? "Aguardando a vez", .neutral)
        }
    }
}

/// Carimbo do tempo / selo ICP-Brasil.
private struct SigProofRow: View {
    let label: String
    let proof: OdsignProof?
    let timeZone: TimeZone

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            if let p = proof {
                if p.issued {
                    OBadge(p.issuedAt.map { "Emitido em \(BR.dateTime($0, timeZone: timeZone))" } ?? "Emitido", tone: .success)
                } else {
                    OBadge(p.status == "failed" ? "Falhou" : "Pendente", tone: p.status == "failed" ? .danger : .warning)
                }
                if let a = p.authority {
                    Text("\(a)\(p.issuerName.map { " · \($0)" } ?? "")").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                if let s = p.serial { Text("Série \(s)").font(.oFootnote).foregroundStyle(Color.oTextMuted) }
                if let err = p.lastError { Text(err).font(.oFootnote).foregroundStyle(Color.oDanger) }
            } else {
                Text("Não emitido").font(.oCallout).foregroundStyle(Color.oText)
            }
        }
    }
}

/// Evento da trilha de auditoria, numa linha do tempo; toque e segure para copiar.
private struct SigEventRow: View {
    let event: OdsignAuditEvent
    let timeZone: TimeZone
    let isLast: Bool
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            VStack(spacing: 0) {
                ODot(color: Color.oPrimary, size: 10).padding(.top, 5)
                if !isLast { Rectangle().fill(Color.oBorderSubtle).frame(width: 2).frame(maxHeight: .infinity) }
            }
            .frame(width: 12)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.actionLabel ?? event.action ?? "Evento").font(.oCalloutMedium).foregroundStyle(Color.oText)
                if let desc = event.description?.nilIfBlank {
                    Text(desc).font(.oSubheadline).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                }
                Text(meta).font(.oFootnote).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, OSpace.md)
            Spacer(minLength: 0)
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = copyText
                toasts.success("Evento copiado.")
            } label: { Label("Copiar evento", icon: .copy) }
        }
        .accessibilityElement(children: .combine)
    }

    private var meta: String {
        [BR.dateTime(event.createdAt, timeZone: timeZone), event.actorName, event.actorEmail,
         event.source.map { OdsignCatalog.sourceLabel[$0] ?? $0 }, event.ip.map { "IP \($0)" }]
            .compactMap { $0?.nilIfBlank }
            .joined(separator: " · ")
    }

    private var copyText: String {
        [BR.dateTime(event.createdAt, timeZone: timeZone), event.actionLabel ?? event.action, event.description, event.actorName, event.actorEmail, event.ip]
            .compactMap { $0?.nilIfBlank }
            .joined(separator: " · ")
    }
}
