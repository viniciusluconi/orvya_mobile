import OrvyaKit
import SwiftUI

/// Detalhe do lançamento (`EntryOverlay` do web): dados, cobrança (boleto/Pix), anexos e ações.
struct FinancialEntryDetailScreen: View {
    let id: String
    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<FinEntry>?
    @State private var lookups = FinLookupStore()

    init(id: String) {
        self.id = id
    }

    var body: some View {
        Group {
            if !session.finPerms.financial {
                FinLockedView()
            } else if let loader {
                OAsyncContent(loader) { entry in
                    FinEntryDetailContent(entry: entry, loader: loader, lookups: lookups)
                }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle("Lançamento")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let service = FinancialService(client: session.client)
                let entryId = id
                loader = Loader { try await service.entry(entryId) }
            }
            await lookups.load(client: session.client)
        }
    }
}

private enum FinEntryDetailSheet: Identifiable {
    case edit, settle, emitCharge
    var id: Int { hashValue }
}

private struct FinEntryDetailContent: View {
    let entry: FinEntry
    let loader: Loader<FinEntry>
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: FinEntryDetailSheet?
    @State private var confirmDelete = false
    @State private var confirmUnsettle = false
    @State private var confirmCancelCharge = false
    @State private var charge: FinChargeResult?
    @State private var previewer = FilePreviewer()
    @State private var uploading = false

    private var perms: FinPerms { session.finPerms }
    private var service: FinancialService { FinancialService(client: session.client) }
    private var canEmitCharge: Bool {
        perms.canWrite && entry.isIn && !entry.settled && !entry.transfer && currentCharge == nil
            && (lookups.account(entry.accountId)?.isChargeEnabled ?? entry.account?.chargeEnabled ?? false)
    }

    private var currentCharge: FinChargeResult? { charge ?? entry.charge }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                headerCard
                dataCard
                chargeSection
                if !entry.transfer {
                    FinAttachmentsCard(attachments: entry.attachments ?? [], canEdit: perms.canWrite,
                                       open: { file in Task { await open(file) } },
                                       delete: { file in Task { await deleteAttachment(file) } },
                                       upload: { files in Task { await upload(files) } },
                                       isUploading: uploading)
                }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable {
            await loader.load()
            await loadCharge()
        }
        .filePreview(previewer)
        .accessibilityIdentifier("financial.entry.detail")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { actionsMenu }
        }
        .task(id: entry.chargeExternalId) { await loadCharge() }
        .sheet(item: $sheet) { item in sheetContent(item) }
        .confirmationDialog("Excluir lançamento?", isPresented: $confirmDelete, titleVisibility: .visible) {
            if entry.isRecurringSeries {
                Button("Excluir somente este", role: .destructive) { Task { await delete(scope: "this") } }
                Button("Excluir este e os próximos", role: .destructive) { Task { await delete(scope: "following") } }
            } else {
                Button("Excluir", role: .destructive) { Task { await delete(scope: "this") } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(entry.transfer ? "A transferência será excluída nas duas contas." : "Esta ação não pode ser desfeita.")
        }
        .confirmationDialog("Desfazer baixa?", isPresented: $confirmUnsettle, titleVisibility: .visible) {
            Button("Desfazer baixa") { Task { await unsettle() } }
            Button("Voltar", role: .cancel) {}
        } message: { Text("O lançamento volta a ficar em aberto.") }
        .confirmationDialog("Cancelar cobrança?", isPresented: $confirmCancelCharge, titleVisibility: .visible) {
            Button("Cancelar cobrança", role: .destructive) { Task { await cancelCharge() } }
            Button("Voltar", role: .cancel) {}
        } message: { Text("O boleto/Pix deixa de valer no provedor. O lançamento continua em aberto.") }
    }

    private var header: some View {
        FinDetailHeader(title: entry.description, value: FinFmt.signed(entry.value, direction: entry.direction),
                        valueColor: entry.transfer ? .oText : (entry.isIn ? .oSuccessText : .oDangerText),
                        subtitle: entry.kindLabel) {
            OBadge(entry.transfer ? "Transferência" : entry.statusLabel, tone: entry.transfer ? .neutral : FinTone.entry(entry.status))
            if entry.recurrenceGroupId != nil { OBadge("Mensal", tone: .primary, style: .outline, icon: .syncAlt) }
            if let bill = entry.bill { OBadge("Fatura nº \(bill.number)", tone: .neutral, style: .outline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            header
            if perms.canWrite && (!entry.transfer || canEmitCharge) {
                FinQuickActionsRow {
                    if !entry.transfer {
                        FinQuickAction(title: "Editar", icon: .edit) { sheet = .edit }
                        if entry.settled {
                            FinQuickAction(title: "Desfazer", icon: .undo) { confirmUnsettle = true }
                        } else {
                            FinQuickAction(title: entry.isIn ? "Recebida" : "Paga", icon: .check) { sheet = .settle }
                        }
                    }
                    if canEmitCharge {
                        FinQuickAction(title: "Cobrança", icon: .qrcode) { sheet = .emitCharge }
                    }
                }
            }
        }
        .oCard()
    }

    private var dataCard: some View {
        OSectionCard("Dados do lançamento", icon: .fileAlt) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OInfoRow(entry.isIn ? "A receber em" : "Vencimento", BR.date(entry.dueDate), icon: .calendar)
                if entry.settled {
                    OInfoRow(entry.isIn ? "Recebida em" : "Paga em", BR.date(entry.settledAt), icon: .calendarCheck)
                }
                if let contact = entry.counterpart {
                    NavigationLink(value: AppRoute.contact(id: contact.id)) {
                        FinLinkRow(label: entry.isIn ? "Recebida de" : "Paga para", value: contact.name, icon: .user)
                    }
                    .buttonStyle(.plain)
                }
                OInfoRow("Categoria", entry.category?.name ?? lookups.category(entry.categoryId)?.name, icon: .tag)
                if entry.costCenterId != nil {
                    OInfoRow("Centro de custo", entry.costCenter?.name, icon: .sitemap)
                }
                OInfoRow("Conta", entry.account?.name ?? lookups.account(entry.accountId)?.name, icon: .landmark)
                if let matter = entry.matter {
                    NavigationLink(value: AppRoute.matter(id: matter.id)) {
                        FinLinkRow(label: "Processo", value: matter.title ?? "Processo", icon: .folder)
                    }
                    .buttonStyle(.plain)
                }
                if let number = entry.documentNumber, !number.isEmpty {
                    OInfoRow("Número do documento", number, icon: .receipt, copyable: true)
                }
                if let count = entry.recurrenceCount, count > 0 {
                    OInfoRow("Recorrência", "Mensal · \(FinFmt.plural(count, "ocorrência", "ocorrências"))", icon: .syncAlt)
                }
            }
        }
    }

    @ViewBuilder
    private var chargeSection: some View {
        if let charge = currentCharge {
            FinChargeResultCard(charge: charge, onCancel: perms.canWrite && !entry.settled ? { confirmCancelCharge = true } : nil)
        } else if canEmitCharge {
            OSectionCard("Cobrança", icon: .qrcode) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    Text("Emita um boleto ou Pix para o cliente pagar este lançamento pelo provedor credenciado na conta.")
                        .font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                    OButton("Emitir cobrança", icon: .qrcode, variant: .primary, size: .small) { sheet = .emitCharge }
                        .accessibilityIdentifier("financial.entry.emitCharge")
                }
            }
        }
    }

    private var actionsMenu: some View {
        Menu {
            if perms.canWrite {
                if !entry.transfer {
                    Button { sheet = .edit } label: { Label("Editar", icon: .edit) }
                    if entry.settled {
                        Button { confirmUnsettle = true } label: { Label("Desfazer baixa", icon: .undo) }
                    } else {
                        Button { sheet = .settle } label: { Label(entry.isIn ? "Marcar como recebida" : "Marcar como paga", icon: .check) }
                    }
                }
                if canEmitCharge {
                    Button { sheet = .emitCharge } label: { Label("Emitir cobrança", icon: .qrcode) }
                }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Excluir", icon: .trashAlt) }
            }
        } label: {
            IconView(.ellipsisV, size: 20)
        }
        .disabled(!perms.canWrite)
        .accessibilityLabel("Ações do lançamento")
        .accessibilityIdentifier("financial.entry.actions")
    }

    @ViewBuilder
    private func sheetContent(_ item: FinEntryDetailSheet) -> some View {
        switch item {
        case .edit:
            FinEntryFormSheet(direction: entry.direction, editing: entry, lookups: lookups) { updated in loader.set(updated) }
        case .settle:
            FinSettleSheet(entry: entry, lookups: lookups) { updated in loader.set(updated) }
        case .emitCharge:
            FinEmitChargeSheet(defaultDueDate: max(entry.dueDate, perms.today)) { billingType, dueDate, notify in
                let service = FinancialService(client: session.client)
                let result = try await service.chargeEntry(entry.id, billingType: billingType, dueDate: dueDate, notifyClient: notify)
                charge = result
                await loader.load()
            }
        }
    }

    private func loadCharge() async {
        guard entry.chargeExternalId != nil else { return }
        if let result = try? await service.entryCharge(entry.id) { charge = result }
    }

    private func delete(scope: String) async {
        do {
            try await service.deleteEntry(entry.id, scope: scope)
            toasts.success(entry.transfer ? "Transferência excluída." : "Lançamento excluído.")
            ChangeFeed.shared.bump(.financial)
            dismiss()
        } catch {
            toasts.error(error)
        }
    }

    private func unsettle() async {
        do {
            loader.set(try await service.unsettleEntry(entry.id))
            toasts.success("Baixa desfeita.")
            ChangeFeed.shared.bump(.financial)
        } catch {
            toasts.error(error)
        }
    }

    private func cancelCharge() async {
        do {
            try await service.cancelEntryCharge(entry.id)
            charge = nil
            toasts.success("Cobrança cancelada.")
            await loader.load()
            ChangeFeed.shared.bump(.charges)
        } catch {
            toasts.error(error)
        }
    }

    private func open(_ file: FinAttachment) async {
        let service = self.service
        let entryId = entry.id
        await previewer.open({ try await service.downloadEntryAttachment(entryId, index: file.index, name: file.name) }, toasts: toasts)
    }

    private func deleteAttachment(_ file: FinAttachment) async {
        guard let attachmentId = file.id else { return }
        do {
            loader.set(try await service.deleteEntryAttachment(entry.id, attachmentId: attachmentId))
            toasts.success("Anexo excluído.")
        } catch {
            toasts.error(error)
        }
    }

    private func upload(_ files: [PickedFile]) async {
        uploading = true
        defer { uploading = false }
        do {
            loader.set(try await service.addEntryAttachments(entry.id, files: files.map { FinUpload($0) }))
            toasts.success(files.count == 1 ? "Anexo adicionado." : "Anexos adicionados.")
        } catch {
            toasts.error(error)
        }
    }
}

/// Linha de informação que abre outro registro (contato, processo).
struct FinLinkRow: View {
    let label: String
    let value: String
    var icon: OIcon?

    var body: some View {
        HStack(alignment: .center, spacing: OSpace.md) {
            if let icon { IconView(icon, size: 16).foregroundStyle(Color.oTextMuted) }
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                Text(value).font(.oCallout).foregroundStyle(Color.oPrimaryText).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            OChevron()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Abre o registro")
    }
}

/// Emissão de boleto/Pix para lançamento ou fatura: forma, vencimento e aviso ao cliente.
struct FinEmitChargeSheet: View {
    let defaultDueDate: LocalDate
    let emit: (_ billingType: String, _ dueDate: LocalDate, _ notify: Bool) async throws -> Void
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var runner = ActionRunner()
    @State private var billingType = "UNDEFINED"
    @State private var dueDate = Date()
    @State private var notify = false
    @State private var ready = false

    var body: some View {
        OFormSheet("Emitir cobrança", confirmTitle: "Emitir", isSaving: runner.isRunning, error: runner.error?.userMessage) {
            Task { await save() }
        } content: {
            OBanner("A cobrança é emitida pelo provedor credenciado na conta do lançamento (Asaas ou Efí).", tone: .primary)
            OSelectField("Forma de pagamento", selection: $billingType, options: [
                ("UNDEFINED", "Pergunte ao cliente"), ("BOLETO", "Boleto Bancário"), ("PIX", "Pix"),
            ], error: runner.message(for: "billingType"))
            ODateField("Vencimento", date: $dueDate, required: true, error: runner.message(for: "dueDate"))
            OToggleRow("Avisar o cliente por e-mail", isOn: $notify)
        }
        .onAppear {
            if !ready {
                ready = true
                dueDate = defaultDueDate.localDate
            }
        }
    }

    private func save() async {
        let type = billingType
        let day = dueDate.finLocal
        let shouldNotify = notify
        let ok = await runner.run { _ in try await emit(type, day, shouldNotify) }
        guard ok else { return }
        toasts.success("Cobrança emitida.")
        ChangeFeed.shared.bump(.charges)
        dismiss()
    }
}
