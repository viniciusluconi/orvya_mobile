import OrvyaKit
import SwiftUI

// ODSign › Envelope: detalhes conferidos no ODSign a cada abertura (Destinatários, Detalhes, Histórico e Documentos).

struct OdsignEnvelopeDetailView: View {
    let id: String

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var loader: Loader<OdsignEnvelopeDetail>?
    @State private var connection: OdsignConnection?
    @State private var tab = 0
    @State private var events: Loader<[OdsignAuditEvent]>?
    @State private var center = OdsignActionCenter()
    @State private var confirmDelete = false
    /// Anulado e excluído pela folha do motivo: a tela só fecha depois que a folha sai, e não com ela ainda aberta.
    @State private var closeAfterSheet = false

    private var service: OdsignService { OdsignService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var connected: Bool { connection?.connected == true }

    var body: some View {
        PlatformLoadView(loader: loader) { d in
            content(d)
        }
        .navigationTitle("Envelope")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let service = service
                let id = id
                loader = Loader { try await service.envelope(id: id) }
            }
            let svc = service
            await loader?.load()
            connection = try? await svc.connection()
        }
        .filePreview(center.previewer)
        .sheet(item: $center.compose) { seed in OdsignComposeView(seed: seed) { _ in } }
    }

    @ViewBuilder
    private func content(_ d: OdsignEnvelopeDetail) -> some View {
        let e = d.summary
        List {
            Group {
                Section {
                    Text(e.subject).font(.orvya(.headline)).lineLimit(3)
                    HStack {
                        StatusBadge(text: e.label, tone: PlatformTone.envelope(e.status))
                        if e.deletedAt != nil { StatusBadge(text: "Excluído do Orvya", tone: .neutral) }
                    }
                    InfoRow(label: "De", value: d.sender?.name ?? e.senderName ?? "—")
                    PlatformCopyRow(label: "Identificador", value: e.odsignId, copiedMessage: "Identificador copiado.", identifier: "odsign.copiarId")
                    if e.inProgress, let at = e.expiresAt { InfoRow(label: "Expira em", value: BR.date(at, timeZone: .saoPaulo)) }
                    if e.inProgress, e.waitingFor != nil { Text("\(e.waitingText) · \(e.progress)% concluído").font(.orvya(.subheadline)).foregroundStyle(.secondary) }
                }
                banners(d)
                Section {
                    Picker("Seção", selection: $tab) {
                        Text("Destinatários (\(d.recipients.count))").tag(0)
                        Text("Detalhes").tag(1)
                        Text("Histórico").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("odsign.abas")
                }
                switch tab {
                case 0: recipients(d)
                case 1: details(d)
                default: history(d)
                }
                documents(d)
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .refreshable {
            await loader?.load()
            await events?.load()
        }
        .onChange(of: tab) { _, t in
            // Ao voltar ao Histórico, a trilha é relida (a seção só carrega sozinha na primeira vez).
            guard t == 2, let events else { return }
            if case .loading = events.state { return }
            Task { await events.load() }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Group {
                Menu { actions(d) } label: { Label("Mais ações", systemImage: "ellipsis") }
                    .accessibilityIdentifier("odsign.acoes")
            }.orvyaHeaderTint() }
        }
        .sheet(item: $center.voiding, onDismiss: { if closeAfterSheet { dismiss() } }) { v in
            PlatformReasonSheet(title: center.voidAndDelete ? "Anular e excluir envelope" : "Anular envelope",
                                message: center.voidAndDelete
                                    ? "“\(v.subject)” está em curso: para sair do Orvya, ele é anulado antes no ODSign. A anulação não pode ser desfeita; o envelope vai para os Excluídos."
                                    : "“\(v.subject)” passa a Anulado e todos os links de assinatura deixam de funcionar. A anulação não pode ser desfeita: para enviar de novo, copie o envelope.",
                                presets: OdsignCatalog.voidReasons, confirmLabel: center.voidAndDelete ? "Anular e excluir envelope" : "Anular envelope",
                                destructive: true, maxLength: 200) { reason in
                await voidEnvelope(v, reason: reason, remove: center.voidAndDelete)
            }
        }
        .sheet(item: $center.linking) { detail in
            OdsignLinkSheet(detail: detail) { updated in loader?.set(updated) }
        }
        .confirmationDialog("Excluir o envelope?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { Task { await remove(e) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("“\(e.subject)” sai da lista, do contato e do processo vinculados e vai para os Excluídos, de onde pode voltar pelo Orvya na web. Na conta ODSign, o envelope continua como está.")
        }
    }

    @ViewBuilder
    private func banners(_ d: OdsignEnvelopeDetail) -> some View {
        let e = d.summary
        if let at = e.deletedAt {
            Section { BannerView(text: "Excluído em \(BR.dateTime(at, timeZone: .saoPaulo))\(e.deletedBy?.name.map { " por \($0)" } ?? ""). Fica nos Excluídos até ser restaurado; na conta ODSign, continua como está.", tone: .neutral, systemImage: "trash") }
        }
        if d.stale {
            Section {
                BannerView(text: "Mostrando a última versão sincronizada. \(d.staleReason ?? "")\(d.lastSyncedAt.map { " Sincronizado em \(BR.dateTime($0, timeZone: .saoPaulo))." } ?? "")", tone: .warning, systemImage: "exclamationmark.icloud")
                if d.missing && center.canDelete(e, connected: connected, readOnly: readOnly) {
                    Button("Excluir do Orvya", role: .destructive) { askDelete(e) }
                }
            }
        }
        switch e.status {
        case "voided": Section { BannerView(text: "Envelope anulado. \(d.voidReason ?? "Os links de assinatura deixaram de funcionar.") Para enviar de novo, use Copiar.", tone: .neutral, systemImage: "nosign") }
        case "declined":
            let declined = d.recipients.first { $0.status == "declined" }
            Section { BannerView(text: declined.map { "\($0.name) recusou\($0.declineReason.map { ": \($0)" } ?? ".")" } ?? "Um destinatário recusou e o envelope foi encerrado.", tone: .danger, systemImage: "xmark.octagon") }
        case "correct": Section { BannerView(text: "A correção foi aberta na conta ODSign, e ninguém assina até ela ser enviada por lá. Para desistir do envio, use Anular.", tone: .warning, systemImage: "pencil.and.outline") }
        case "created" where e.deletedAt == nil: Section { BannerView(text: "Rascunho no ODSign: ainda não saiu para ninguém. Use Enviar para mandá-lo aos destinatários.", tone: .info, systemImage: "doc.badge.clock") }
        default: EmptyView()
        }
    }

    private func recipientStatus(_ r: OdsignRecipient) -> (String, StatusTone) {
        let tz = TimeZone.saoPaulo
        switch r.status {
        case "signed": return ("\(r.type == "viewer" ? "Visualizado" : "Assinado") em \(BR.dateTime(r.signedAt, timeZone: tz))", .success)
        case "completed": return ("Cópia entregue\(r.signedAt.map { " em \(BR.dateTime($0, timeZone: tz))" } ?? "")", .success)
        case "declined": return ("Recusou em \(BR.dateTime(r.declinedAt, timeZone: tz))", .danger)
        case "delivered": return ("Visualizou em \(BR.dateTime(r.deliveredAt, timeZone: tz))", .info)
        case "sent": return (r.sentAt.map { "Enviado em \(BR.dateTime($0, timeZone: tz))" } ?? "Enviado", .neutral)
        default: return (r.statusLabel ?? "Aguardando a vez", .neutral)
        }
    }

    @ViewBuilder
    private func recipients(_ d: OdsignEnvelopeDetail) -> some View {
        Section("Destinatários") {
            ForEach(d.recipients) { r in
                let st = recipientStatus(r)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(r.name).font(.orvya(.headline))
                        if d.signingOrder { StatusBadge(text: "Ordem \(r.routingOrder)") }
                        if r.current { StatusBadge(text: "Atual", tone: .info, filled: true) }
                    }
                    if r.type != "signer" { Text(r.typeLabel ?? r.type).font(.orvya(.caption)).foregroundStyle(.secondary) }
                    if let phone = r.phone, r.channel != "email" {
                        Label("\(OdsignCatalog.formatPhone(phone)) · \(OdsignCatalog.channelLabel(r.channel) ?? "")", systemImage: "message").font(.orvya(.subheadline))
                    } else if let email = r.email {
                        Label(email, systemImage: "envelope").font(.orvya(.subheadline))
                    }
                    if let auth = r.authLabel ?? OdsignCatalog.authLabel(r.authMethod) { Label(auth, systemImage: "checkmark.shield").font(.orvya(.subheadline)) }
                    let codes = [r.hasAccessCode ? "Código de acesso para abrir" : nil, r.smsAuth ? "código por SMS para abrir" : nil, r.whatsappAuth ? "código pelo WhatsApp para abrir" : nil].compactMap { $0 }
                    if !codes.isEmpty { Text(codes.joined(separator: " · ")).font(.orvya(.caption)).foregroundStyle(.secondary) }
                    if let role = r.signAsText { Text("Papel: \(role)").font(.orvya(.caption)).foregroundStyle(.secondary) }
                    if let tax = r.taxId { Text("CPF/CNPJ informado: \(tax)").font(.orvya(.caption)).foregroundStyle(.secondary) }
                    if r.requireTaxId == true, r.taxId == nil, r.status != "signed" { Text("Vai informar o CPF ou o CNPJ antes de assinar").font(.orvya(.caption)).foregroundStyle(.secondary) }
                    if let reason = r.declineReason { Text("Motivo da recusa: \(reason)").font(.orvya(.caption)).foregroundStyle(Color.statusDanger) }
                    if let msg = r.privateMessage { Text("Mensagem privada: \(msg)").font(.orvya(.caption)).foregroundStyle(.secondary) }
                    if !r.attachmentRequests.isEmpty { Text("Documentos pedidos: \(r.attachmentRequests.map(\.name).joined(separator: ", "))").font(.orvya(.caption)).foregroundStyle(.secondary) }
                    if let contact = r.contact {
                        RouteLink(AppRoute.contact(id: contact.id)) { Label(contact.name ?? "Contato", systemImage: "person") }.font(.orvya(.caption))
                    }
                    StatusBadge(text: st.0, tone: st.1)
                }
            }
            if let matter = d.summary.matter {
                RouteLink(AppRoute.matter(id: matter.id)) { Label(matter.title, systemImage: "folder") }
            } else if d.summary.matterRestricted {
                Label("Processo restrito", systemImage: "folder").foregroundStyle(.secondary)
            }
            if let doc = d.signedDocument {
                RouteLink(AppRoute.document(id: doc.id)) { Label(doc.description, systemImage: "doc.text") }
            }
        }
    }

    @ViewBuilder
    private func details(_ d: OdsignEnvelopeDetail) -> some View {
        let e = d.summary
        let tz = TimeZone.saoPaulo
        Section("Detalhes") {
            InfoRow(label: "Assunto", value: e.subject)
            InfoRow(label: "Remetente", value: [d.sender?.name, d.sender?.email].compactMap { $0 }.joined(separator: " · ").nilIfBlank ?? "—")
            InfoRow(label: "Origem", value: e.origin == "ORVYA" ? "Enviado pelo Orvya\(e.createdBy?.name.map { " por \($0)" } ?? "")" : "Importado da conta ODSign")
            InfoRow(label: "Criado em", value: d.createdAt.map { BR.dateTime($0, timeZone: tz) } ?? "—")
            InfoRow(label: "Enviado em", value: d.sentAt.map { BR.dateTime($0, timeZone: tz) } ?? "—")
            InfoRow(label: "Última alteração", value: BR.dateTime(e.updatedAt, timeZone: tz))
            InfoRow(label: "Concluído em", value: e.completedAt.map { BR.dateTime($0, timeZone: tz) })
            InfoRow(label: "Anulado em", value: d.voidedAt.map { BR.dateTime($0, timeZone: tz) })
            InfoRow(label: "Recusado em", value: d.declinedAt.map { BR.dateTime($0, timeZone: tz) })
            InfoRow(label: "Expira em", value: e.expiresAt.map { BR.dateTime($0, timeZone: tz) })
            InfoRow(label: "Ordem de assinatura", value: d.signingOrder ? "Sim (na vez: ordem \(d.currentRoutingOrder))" : "Não")
            InfoRow(label: "Lembretes", value: d.remindersEnabled ? "A partir de \(d.reminderDelayDays ?? "—") dia(s), a cada \(d.reminderFrequencyDays ?? "—") dia(s)" : "Desligados")
            InfoRow(label: "Validade", value: d.expirationEnabled ? "\(d.expireAfterDays ?? "—") dias (aviso \(d.expireWarnDays ?? "—") dia(s) antes)" : "Sem validade")
            InfoRow(label: "Motivo da anulação", value: d.voidReason)
            if let message = d.message { VStack(alignment: .leading) { Text("Mensagem").foregroundStyle(.secondary); Text(message) } }
            if let sha = d.originalSha256 { InfoRow(label: "SHA-256 do original", value: sha) }
            if let sha = d.finalSha256 {
                InfoRow(label: "SHA-256 do documento assinado", value: sha)
                if let url = URL(string: "https://app.odsign.com.br/verificar") {
                    Button("Verificar a autenticidade") { openURL(url) }
                }
            }
            if e.status == "completed" {
                proofRow("Carimbo do tempo", d.timestampProof)
                proofRow("Selo ICP-Brasil", d.sealProof)
            }
        }
    }

    @ViewBuilder
    private func proofRow(_ label: String, _ p: OdsignProof?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).foregroundStyle(.secondary)
            if let p {
                if p.issued {
                    StatusBadge(text: BR.dateTime(p.issuedAt, timeZone: .saoPaulo), tone: .success)
                } else {
                    StatusBadge(text: p.status == "failed" ? "Falhou" : "Pendente", tone: p.status == "failed" ? .danger : .warning)
                }
                if let a = p.authority { Text("\(a)\(p.issuerName.map { " · \($0)" } ?? "")").font(.orvya(.caption)).foregroundStyle(.secondary) }
                if let s = p.serial { Text("Série \(s)").font(.orvya(.caption)).foregroundStyle(.secondary) }
                if let err = p.lastError { Text(err).font(.orvya(.caption)).foregroundStyle(Color.statusDanger) }
            } else {
                Text("Não emitido").font(.orvya(.subheadline))
            }
        }
    }

    @ViewBuilder
    private func history(_ d: OdsignEnvelopeDetail) -> some View {
        Section("Histórico") {
            if !connected {
                Text("Reconecte a conta ODSign para consultar a trilha de auditoria.").foregroundStyle(.secondary)
            } else {
                PlatformLoadView(loader: events) { list in
                    if list.isEmpty { Text("Nenhum evento registrado").foregroundStyle(.secondary) }
                    ForEach(list) { ev in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ev.actionLabel ?? ev.action ?? "Evento").font(.orvya(.headline))
                            if let desc = ev.description { Text(desc).font(.orvya(.subheadline)) }
                            Text([BR.dateTime(ev.createdAt, timeZone: .saoPaulo), ev.actorName, ev.actorEmail, ev.source.map { OdsignCatalog.sourceLabel[$0] ?? $0 }, ev.ip]
                                .compactMap { $0?.nilIfBlank }.joined(separator: " · "))
                                .font(.orvya(.caption)).foregroundStyle(.secondary)
                        }
                        // Só copiar: o compartilhar do histórico saiu a pedido do dono do produto (30/11/2026).
                        .contextMenu {
                            Button { UIPasteboard.general.string = eventText(ev); toasts.success("Evento copiado.") } label: { Label("Copiar evento", systemImage: OrvyaIcon.copy) }
                        }
                    }
                }
                .frame(minHeight: 44)
                .task {
                    if events == nil {
                        let service = service
                        let id = d.id
                        events = Loader { try await service.events(id: id) }
                    }
                    // Na lista, o `.task` é repassado às linhas da seção (carregando, erro e cada evento): só a primeira
                    // carga sai daqui, numa tarefa à parte (a linha que a pediu pode sair da tela no meio). Nenhum evento
                    // relê a trilha ao aparecer, o erro espera o "Tentar novamente" (sem recarregar sozinho em ciclo), e
                    // a volta à aba e o puxar para atualizar releem a trilha.
                    guard let events, case .idle = events.state else { return }
                    Task { await events.load() }
                }
            }
        }
    }

    private func eventText(_ ev: OdsignAuditEvent) -> String {
        [BR.dateTime(ev.createdAt, timeZone: .saoPaulo), ev.actionLabel ?? ev.action, ev.description, ev.actorName, ev.actorEmail, ev.ip]
            .compactMap { $0?.nilIfBlank }.joined(separator: " · ")
    }

    @ViewBuilder
    private func documents(_ d: OdsignEnvelopeDetail) -> some View {
        let e = d.summary
        Section("Documentos") {
            if e.status == "completed" && connected {
                ForEach(OdsignCatalog.downloads.filter { $0.kind != "certificate" || d.hasCertificate || d.packageProof }, id: \.kind) { item in
                    Button {
                        Task { await center.download(e, kind: item.kind, suffix: item.suffix, service: service, toasts: toasts) }
                    } label: {
                        VStack(alignment: .leading) {
                            Label(item.label, systemImage: "arrow.down.doc")
                            if let hint = item.hint { Text(hint).font(.orvya(.caption)).foregroundStyle(.secondary) }
                        }
                    }
                    .accessibilityIdentifier("odsign.baixar.\(item.kind)")
                }
            } else {
                ForEach(d.documents) { doc in
                    HStack {
                        Label(doc.name, systemImage: "doc")
                        Spacer()
                        Text([doc.pages.map { "\($0) pág." }, doc.size.map { BR.fileSize($0) }].compactMap { $0 }.joined(separator: " · "))
                            .font(.orvya(.caption)).foregroundStyle(.secondary)
                    }
                }
                Text(["declined", "voided", "expired"].contains(e.status) ? "Este envelope não terá documento assinado." : "O documento assinado fica disponível quando todos concluírem.")
                    .font(.orvya(.footnote)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func actions(_ d: OdsignEnvelopeDetail) -> some View {
        let e = d.summary
        let writable = center.writable(connected: connected, readOnly: readOnly)
        if !e.isActive {
            if !readOnly { Button { Task { await simple("Envelope restaurado.") { try await service.restore(id: e.id) } } } label: { Label("Restaurar", systemImage: OrvyaIcon.reopen) } }
        } else {
            if writable && e.status == "created" { Button { Task { await simple("Envelope enviado para assinatura.") { try await service.send(id: e.id) } } } label: { Label("Enviar", systemImage: "paperplane") }.accessibilityIdentifier("odsign.enviar") }
            if writable && e.inProgress { Button { Task { await resend(e) } } label: { Label("Reenviar", systemImage: "paperplane") }.accessibilityIdentifier("odsign.reenviar") }
        }
        if connected && e.status == "completed" {
            Button { Task { await center.download(e, service: service, toasts: toasts) } } label: { Label("Baixar documento", systemImage: "arrow.down.doc") }
        }
        if e.isActive {
            if writable && e.status == "completed" && e.signedDocumentId == nil {
                Button { Task { await archive(e) } } label: { Label("Salvar nos documentos do Orvya", systemImage: "archivebox") }
            }
            if !readOnly {
                Button { center.compose = OdsignComposeSeed(copyFrom: e.id) } label: { Label("Copiar", systemImage: OrvyaIcon.duplicate) }
                Button { center.linking = d } label: { Label("Vincular contato ou processo", systemImage: "link") }
            }
            if writable && e.voidable {
                Button(role: .destructive) { center.voidAndDelete = false; center.voiding = e } label: { DestructiveLabel("Anular", systemImage: "nosign") }
                    .accessibilityIdentifier("odsign.anular")
            }
            if center.canDelete(e, connected: connected, readOnly: readOnly) {
                Button(role: .destructive) { askDelete(e) } label: { DestructiveLabel(e.voidable ? "Anular e excluir" : "Excluir", systemImage: OrvyaIcon.delete) }
                    .accessibilityIdentifier("odsign.excluir")
            }
        }
    }

    private func askDelete(_ e: OdsignEnvelope) {
        if e.voidable { center.voidAndDelete = true; center.voiding = e } else { confirmDelete = true }
    }

    private func simple(_ success: String, _ op: @escaping () async throws -> OdsignEnvelopeDetail) async {
        var updated: OdsignEnvelopeDetail?
        if await center.run(toasts, success, { updated = try await op(); return nil }), let updated { loader?.set(updated) }
    }

    private func resend(_ e: OdsignEnvelope) async {
        let service = service
        let id = e.id
        var updated: OdsignEnvelopeDetail?
        _ = await center.run(toasts, "Envelope reenviado aos destinatários.") {
            let r = try await service.resend(id: id)
            updated = r
            return r.notice
        }
        if let updated { loader?.set(updated) }
    }

    private func archive(_ e: OdsignEnvelope) async {
        let service = service
        let id = e.id
        var updated: OdsignEnvelopeDetail?
        _ = await center.run(toasts, "Documento assinado guardado nos documentos do Orvya.") {
            updated = try await service.archive(id: id).envelope
            return nil
        }
        if let updated { loader?.set(updated) }
    }

    private func voidEnvelope(_ e: OdsignEnvelope, reason: String, remove: Bool) async -> Bool {
        let service = service
        let id = e.id
        if remove {
            let ok = await center.run(toasts, "Envelope anulado e excluído do Orvya.") {
                let r = try await service.delete(id: id, reason: reason)
                return r.notice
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
        if let updated { loader?.set(updated) }
        return ok
    }

    private func remove(_ e: OdsignEnvelope) async {
        let service = service
        let id = e.id
        // A lista do app não filtra mais por situação: o aviso não manda filtrar pelos Excluídos.
        if await center.run(toasts, "Envelope excluído do Orvya.", { _ = try await service.delete(id: id); return nil }) {
            dismiss()
        }
    }
}

/// Vínculos do envelope no Orvya: contato, processo e o arquivamento automático do PDF assinado.
struct OdsignLinkSheet: View {
    let detail: OdsignEnvelopeDetail
    let onSaved: (OdsignEnvelopeDetail) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var contact: SuggestOption?
    @State private var matter: SuggestOption?
    @State private var autoArchive = true
    @State private var runner = ActionRunner()
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        EntityPicker(title: "Contato", type: .contact, selection: $contact)
                        EntityPicker(title: "Processo ou caso", type: .matter, selection: $matter)
                    } footer: {
                        if detail.summary.matterRestricted { Text("O envelope está vinculado a um processo que você não pode ver; ele continua vinculado.") }
                    }
                    Section {
                        Toggle("Ao concluir, guardar o documento assinado no contato ou no processo", isOn: $autoArchive)
                    }
                    if let doc = detail.signedDocument {
                        Section { BannerView(text: "Documento assinado já guardado: \(doc.description)", tone: .success, systemImage: "checkmark") }
                    }
                    if let error = runner.error { Section { FieldErrorText(message: error.userMessage) } }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Vincular no Orvya")
            .navigationBarTitleDisplayMode(.inline)
            .orvyaBottomAction("Salvar vínculos", isLoading: runner.isRunning, identifier: "platform.salvar") {
                Task { await save() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                contact = detail.summary.contact.map { SuggestOption(id: $0.id, label: $0.name ?? "Contato") }
                matter = detail.summary.matter.map { SuggestOption(id: $0.id, label: $0.title) }
                autoArchive = detail.autoArchive
            }
        }
    }

    private func save() async {
        let service = OdsignService(client: session.client)
        let id = detail.id
        let contactValue = PlatformNullable(contact?.id)
        let matterValue: PlatformNullable<String>? = detail.summary.matterRestricted && matter == nil ? nil : PlatformNullable(matter?.id)
        let archive = autoArchive
        var updated: OdsignEnvelopeDetail?
        if await runner.run({ _ in updated = try await service.link(id: id, contactId: contactValue, matterId: matterValue, autoArchive: archive) }), let updated {
            onSaved(updated)
            toasts.success("Vínculos do envelope atualizados.")
            dismiss()
        }
    }
}

/// ODSign › Configurações: conta conectada, plano no ODSign e arquivamento automático (administradores).
struct OdsignSettingsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL
    @State private var loader: Loader<OdsignConnection>?
    @State private var busy = false
    @State private var confirmDisconnect = false

    private var service: OdsignService { OdsignService(client: session.client) }

    var body: some View {
        PlatformLoadView(loader: loader) { c in
            List {
                Group {
                    if !c.canManage {
                        Section {
                            BannerView(text: c.connected ? "A conta ODSign \(c.account?.name ?? "") está conectada. Só administradores do escritório configuram a integração." : "Peça a um administrador para conectar a conta ODSign do escritório.", tone: .info, systemImage: "info")
                        }
                    } else {
                        Section("Conta ODSign") {
                            InfoRow(label: "Situação", value: c.statusLabel ?? "Não conectada")
                            if c.status != nil {
                                InfoRow(label: "Conta", value: c.account?.name ?? "—")
                                InfoRow(label: "Conectada como", value: c.connectedAs.map { "\($0.name)\($0.roleLabel.map { " · \($0)" } ?? "")" } ?? "—")
                                InfoRow(label: "Conectada por", value: c.connectedBy.map { "\($0.name ?? "")\(c.connectedAt.map { " em \(BR.dateTime($0, timeZone: .saoPaulo))" } ?? "")" } ?? "—")
                                InfoRow(label: "Última conferência", value: c.lastCheckedAt.map { BR.dateTime($0, timeZone: .saoPaulo) } ?? "—")
                            }
                            if let stopped = c.status, stopped != "ACTIVE" {
                                BannerView(text: c.reason ?? c.lastError ?? "Os envelopes e os vínculos continuam no Orvya.", tone: stopped == "ACCOUNT_INACTIVE" ? .warning : .danger, systemImage: "exclamationmark.triangle")
                            }
                            if c.connected {
                                Button { Task { await refresh() } } label: { Label("Atualizar dados", systemImage: "arrow.clockwise") }.disabled(busy)
                            }
                            if let url = PlatformWeb.url("/app/odsign/settings") {
                                Button { openURL(url) } label: {
                                    Label(c.status == nil ? "Conectar pelo navegador" : (c.connected ? "Trocar de conta pelo navegador" : "Reconectar pelo navegador"), systemImage: "safari")
                                }
                                .disabled(!c.oauthAvailable)
                                .accessibilityIdentifier("odsign.conectarWeb")
                            }
                            if c.status != nil {
                                Button("Desconectar", role: .destructive) { confirmDisconnect = true }.disabled(busy)
                            }
                        }
                        if c.status != nil {
                            Section {
                                Toggle("Guardar o PDF assinado nos documentos do contato ou do processo vinculado", isOn: Binding(get: { c.autoArchive }, set: { v in Task { await save(v) } }))
                                    .disabled(busy)
                                InfoRow(label: "Última sincronização", value: c.lastSyncAt.map { "\(BR.dateTime($0, timeZone: .saoPaulo)) (\(BR.relative($0)))" } ?? "Importando os envelopes da conta…")
                                Button { Task { await sync() } } label: { Label("Sincronizar agora", systemImage: "arrow.triangle.2.circlepath") }.disabled(!c.connected || busy)
                            } header: {
                                Text("Documentos assinados e sincronização")
                            } footer: {
                                Text("Cada envelope pode mudar essa escolha.")
                            }
                        }
                        if let plan = c.plan, c.status != nil {
                            Section("Plano no ODSign") {
                                InfoRow(label: "Plano", value: "\(plan.name ?? "—")\(plan.free ? " (gratuito)" : "")")
                                InfoRow(label: "Situação", value: [plan.statusLabel, plan.until.map { "até \(BR.date($0))" }].compactMap { $0 }.joined(separator: " "))
                                ForEach([("envelopes", "Envelopes"), ("whatsapp", "Envios por WhatsApp"), ("sms", "Envios por SMS")], id: \.0) { item in
                                    if let u = plan.usage(item.0) {
                                        VStack(alignment: .leading) {
                                            LabeledContent(item.1, value: u.text)
                                            if let limit = u.limit, limit > 0 { ProgressView(value: Double(min(u.used, limit)), total: Double(limit)) }
                                        }
                                    }
                                }
                                if !plan.unavailable.isEmpty { Text("Fora do plano: \(plan.unavailable.joined(separator: " · "))").font(.orvya(.footnote)).foregroundStyle(.secondary) }
                                if let url = plan.planLink { Button("Mudar de plano no ODSign") { openURL(url) } }
                            }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .listStyle(.insetGrouped)
            .refreshable { await loader?.load() }
            .confirmationDialog("Desconectar o ODSign?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
                Button("Desconectar", role: .destructive) { Task { await disconnect() } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("O Orvya para de enviar e de acompanhar envelopes, e a conexão é desfeita também no ODSign. Envelopes, vínculos e preferências continuam no Orvya.")
            }
        }
        .navigationTitle("Configurações do ODSign")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let service = service
                loader = Loader { try await service.connection(refresh: true) }
            }
            await loader?.load()
        }
    }

    private func perform(_ success: String?, _ op: () async throws -> OdsignConnection) async {
        busy = true
        defer { busy = false }
        do {
            let c = try await op()
            loader?.set(c)
            toasts.success(c.message ?? success ?? "Feito.")
        } catch {
            await loader?.load()
            toasts.error(error)
        }
    }

    private func save(_ value: Bool) async {
        let service = service
        await perform("Preferência salva.") { try await service.saveConnection(autoArchive: value) }
    }

    private func refresh() async {
        let service = service
        await perform("Dados atualizados.") { try await service.refreshConnection() }
    }

    private func disconnect() async {
        let service = service
        busy = true
        defer { busy = false }
        do {
            let c = try await service.disconnect()
            loader?.set(c)
            toasts.success(c.revokedOnOdsign == false
                           ? "ODSign desconectado no Orvya. O ODSign não respondeu: confira em Configurações › API › Aplicativos conectados, no ODSign."
                           : "ODSign desconectado. Os envelopes e os vínculos continuam no Orvya.")
            await session.refresh()
        } catch {
            toasts.error(error)
        }
    }

    private func sync() async {
        let service = service
        busy = true
        defer { busy = false }
        do {
            let r = try await service.sync()
            toasts.success("Sincronizado: \(r.imported) novo(s) e \(r.updated) alterado(s).")
            await loader?.load()
        } catch {
            toasts.error(error)
        }
    }
}
