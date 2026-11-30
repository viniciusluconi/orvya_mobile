import OrvyaKit
import SwiftUI

/// Detalhe do lançamento (painel `?entry=` do web): dados, cobrança, anexos e ações.
struct FinEntryDetailView: View {
    let entryId: String
    let lookups: FinLookups
    var onChange: () -> Void = {}

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var state = FinState<FinEntry>()
    @State private var editing = false
    @State private var settling = false
    @State private var unsettling = false
    @State private var deleting: FinEntry?
    @State private var showCharge: FinChargeResult?
    @State private var files: [PickedFile] = []
    @State private var uploading = false
    @State private var removingAttachment: FinAttachment?
    @State private var previewer = FilePreviewer()

    private var access: FinAccess { session.finAccess }

    var body: some View {
        Group {
            if let e = state.value {
                content(e)
            } else if let error = state.error {
                ErrorStateView(error: error) { await load() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(state.value.map { $0.isIn ? "Entrada" : "Saída" } ?? "Lançamento")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .filePreview(previewer)
        .sheet(isPresented: $editing) {
            if let e = state.value {
                FinEntryFormView(direction: e.direction, editing: e, lookups: lookups) { _ in
                    Task { await load(); onChange() }
                }
            }
        }
        .sheet(isPresented: $settling) {
            if let e = state.value {
                FinSettleSheet(title: e.isIn ? "Marcar como recebida" : "Marcar como paga", confirmLabel: e.isIn ? "Confirmar recebimento" : "Confirmar pagamento",
                               defaultAccountId: e.accountId, accounts: lookups.activeAccounts) { date, accountId in
                    await settle(date: date, accountId: accountId)
                }
            }
        }
        .sheet(item: $showCharge) { FinChargeResultSheet(charge: $0) }
        .finEntryDeleteDialog($deleting) { e, scope in await remove(e, scope: scope) }
        .confirmationDialog("Desfazer baixa deste lançamento?", isPresented: $unsettling, titleVisibility: .visible) {
            Button("Desfazer baixa") { Task { await unsettle() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O lançamento voltará a ficar em aberto. O saldo da conta será recalculado; esta ação não estorna um pagamento no provedor.")
        }
        .confirmationDialog("Excluir documento?", isPresented: Binding(get: { removingAttachment != nil }, set: { if !$0 { removingAttachment = nil } }),
                            titleVisibility: .visible, presenting: removingAttachment) { att in
            Button("Excluir", role: .destructive) { Task { await removeAttachment(att) } }
            Button("Cancelar", role: .cancel) {}
        } message: { att in
            Text("O arquivo \"\(att.name)\" será excluído do lançamento.")
        }
        .onChange(of: files) { _, picked in
            guard !picked.isEmpty else { return }
            Task { await upload(picked) }
        }
    }

    private func content(_ e: FinEntry) -> some View {
        List {
            Group {
                Section {
                    Text(e.description).font(.orvya(.headline)).lineLimit(3)
                    LabeledContent("Valor") {
                        Text(BR.money(e.value)).font(.orvya(.title3).monospacedDigit().weight(.semibold))
                            .foregroundStyle(e.isIn ? Color.statusSuccess : Color.statusDanger)
                    }
                    LabeledContent("Situação") { StatusBadge(text: e.statusLabel, tone: .finEntry(e.status)) }
                    InfoRow(label: "Vencimento", value: BR.date(e.dueDate))
                    if let s = e.settledAt { InfoRow(label: e.isIn ? "Recebida em" : "Paga em", value: BR.date(s)) }
                    InfoRow(label: e.isIn ? "Recebida de" : "Paga para", value: e.counterpart?.name ?? "—")
                    InfoRow(label: "Conta", value: e.account?.name ?? lookups.account(e.accountId)?.name)
                    InfoRow(label: "Tipo", value: e.kindLabel)
                    InfoRow(label: "Categoria", value: e.category?.name)
                    InfoRow(label: "Centro de custo", value: e.costCenter?.name ?? "—")
                    InfoRow(label: "Número do documento", value: e.documentNumber)
                    if let m = e.matter {
                        RouteLink(AppRoute.matter(id: m.id)) { InfoRow(label: "Processo", value: m.title ?? "Processo") }
                    }
                    if let b = e.bill { InfoRow(label: "Fatura", value: "Nº \(b.number)") }
                    if e.recurrenceGroupId != nil { InfoRow(label: "Recorrência", value: "Mensal") }
                }
                if e.transfer {
                    Section { BannerView(text: "Transferências são sempre realizadas. Para alterar a transferência, exclua-a e crie outra.", tone: .neutral, systemImage: "info") }
                }
                if e.billId != nil {
                    Section { BannerView(text: "Lançamento gerado por uma fatura. A baixa segue as regras da fatura vinculada.", tone: .neutral, systemImage: "info") }
                }
                if let c = e.charge { FinChargeInfoSection(charge: c) }

                Section {
                    ForEach(e.attachments ?? [], id: \.index) { att in
                        Button {
                            Task { await previewer.open({ try await session.finService.downloadEntryAttachment(e.id, index: att.index, name: att.name) }, toasts: toasts) }
                        } label: {
                            Label(att.name, systemImage: "doc")
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if access.canWrite, att.id != nil {
                                Button(role: .destructive) { removingAttachment = att } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                            }
                        }
                    }
                    if access.canWrite {
                        if uploading {
                            HStack { ProgressView(); Text("Enviando documentos…").foregroundStyle(.secondary) }
                        } else {
                            AttachmentPicker(files: $files, label: "Anexar documentos")
                        }
                    }
                } header: {
                    Text("Anexos do lançamento")
                } footer: {
                    if access.canWrite { Text("Os anexos são salvos na hora.") }
                }

                if access.canWrite {
                    Section {
                        if !e.transfer {
                            Button {
                                if e.settled { unsettling = true } else { settling = true }
                            } label: {
                                Label(e.settled ? "Desfazer baixa" : (e.isIn ? "Marcar como recebida" : "Marcar como paga"), systemImage: e.settled ? OrvyaIcon.reopen : OrvyaIcon.complete)
                            }
                            .accessibilityIdentifier("financial.baixar")
                            Button { editing = true } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                                .accessibilityIdentifier("financial.editar")
                        }
                        // Habilitado também no lançamento de fatura: o toque explica que a exclusão é pela fatura (o botão
                        // desabilitado não dizia o motivo).
                        Button(role: .destructive) {
                            if e.billId != nil {
                                toasts.error("Este lançamento foi gerado por uma fatura. Cancele a fatura em Faturas.")
                            } else {
                                deleting = e
                            }
                        } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                            .accessibilityIdentifier("financial.excluir")
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("financial.detalhe")
    }

    private func load() async {
        await state.load { try await session.finService.entry(entryId) }
    }

    private func settle(date: LocalDate, accountId: String?) async -> Bool {
        do {
            state.set(try await session.finService.settleEntry(entryId, date: date, accountId: accountId))
            toasts.success("Baixa registrada.")
            onChange()
            await lookups.reloadAccounts(session)
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    private func unsettle() async {
        do {
            state.set(try await session.finService.unsettleEntry(entryId))
            toasts.success("Baixa desfeita.")
            onChange()
            await lookups.reloadAccounts(session)
        } catch {
            toasts.error(error)
        }
    }

    private func remove(_ e: FinEntry, scope: String) async {
        do {
            try await session.finService.deleteEntry(e.id, scope: scope)
            toasts.success("O lançamento foi excluído.")
            onChange()
            await lookups.reloadAccounts(session)
            dismiss()
        } catch {
            toasts.error(error)
        }
    }

    private func upload(_ picked: [PickedFile]) async {
        uploading = true
        defer { uploading = false; files = [] }
        do {
            state.set(try await session.finService.addEntryAttachments(entryId, files: picked.map(\.finUpload)))
            toasts.success("Arquivo(s) anexado(s).")
        } catch {
            toasts.error(error)
        }
    }

    private func removeAttachment(_ att: FinAttachment) async {
        guard let id = att.id else { return }
        do {
            state.set(try await session.finService.deleteEntryAttachment(entryId, attachmentId: id))
            toasts.success("Documento excluído.")
        } catch {
            toasts.error(error)
            await load()
        }
    }
}
