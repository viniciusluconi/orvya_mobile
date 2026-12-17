import OrvyaKit
import SwiftUI

// Peças comuns da Assinatura digital (ODSign): tom da situação, linha do envelope, avisos de conexão, ações de
// envelope (as mesmas regras de `useEnvelopeActions` do web), motivo da anulação e vínculos no Orvya.

/// Pedido para abrir o Configurar envelope: novo, cópia de outro envelope, já com um contato ou com um documento do
/// Orvya (aberto pelo detalhe do documento).
struct SigComposeSeed: Identifiable, Hashable {
    let id = UUID()
    var copyFrom: String?
    var contactId: String?
    var documentId: String?
    var documentName: String?
    var documentSize: Int?
    var matter: PickedEntity?
    var contact: PickedEntity?

    init(copyFrom: String? = nil, contactId: String? = nil) {
        self.copyFrom = copyFrom
        self.contactId = contactId
    }

    /// Envelope com um documento do Orvya (o documento padrão vai em PDF), já com os vínculos do documento.
    init(document d: DocumentRecord) {
        documentId = d.id
        documentName = (d.fileName?.nilIfBlank) ?? "\(d.description).pdf"
        documentSize = d.sizeBytes
        matter = d.matter.map { PickedEntity(id: $0.id, label: $0.title) }
        contact = d.contact.map { PickedEntity(id: $0.id, label: $0.name) }
        contactId = d.contact?.id
    }
}

/// Tom do selo da situação do envelope.
enum SigTone {
    static func envelope(_ status: String) -> OTone {
        switch status {
        case "completed": .success
        case "sent", "delivered": .primary
        case "correct", "expired": .warning
        case "declined", "voided": .danger
        default: .neutral
        }
    }

    static func icon(_ status: String) -> OIcon {
        switch status {
        case "completed": .checkCircle
        case "sent", "delivered": .clock
        case "correct": .penToSquare
        case "declined": .timesCircle
        case "voided": .ban
        case "expired": .history
        default: .fileEdit
        }
    }
}

/// Endereço do Orvya na web (para o que só funciona no navegador, como conectar a conta ODSign).
enum SigWeb {
    @MainActor static func url(_ path: String) -> URL? {
        URL(string: path, relativeTo: AppEnvironment.shared.baseURL)?.absoluteURL
    }
}

/// Linha do envelope: assunto, destinatários, situação, quem falta e os vínculos no Orvya.
struct SigEnvelopeRow: View {
    let envelope: OdsignEnvelope
    let timeZone: TimeZone

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            IconTile(icon: SigTone.icon(envelope.status), tone: SigTone.envelope(envelope.status), size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
                    Text(envelope.subject.isEmpty ? "Sem assunto" : envelope.subject)
                        .font(.oHeadline)
                        .foregroundStyle(Color.oText)
                        .lineLimit(2)
                    Spacer(minLength: OSpace.xs)
                    if let date = envelope.deletedAt ?? envelope.updatedAt {
                        Text(BR.date(date, timeZone: timeZone)).font(.oFootnote).foregroundStyle(Color.oTextSubtle)
                    }
                }
                Text(envelope.recipientsText.isEmpty ? "Sem destinatários" : "Para: \(envelope.recipientsText)")
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oTextMuted)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    OBadge(envelope.label, tone: SigTone.envelope(envelope.status))
                    if envelope.inProgress {
                        Text(envelope.waitingText).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
                    }
                }
                links
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// O contato só aparece quando não é um dos destinatários (o nome já está em "Para:").
    @ViewBuilder
    private var links: some View {
        let recipients = envelope.recipientsText.lowercased()
        let contactName = envelope.contact?.name.flatMap { recipients.contains($0.lowercased()) ? nil : $0 }
        if contactName != nil || envelope.matter != nil || envelope.deletedBy?.name != nil {
            HStack(spacing: OSpace.md) {
                if let contactName { DocLibInlineLabel(icon: .user, text: contactName) }
                if let matter = envelope.matter { DocLibInlineLabel(icon: .folder, text: matter.title) }
                if let by = envelope.deletedBy?.name { DocLibInlineLabel(icon: .trashAlt, text: "Excluído por \(by)") }
            }
        }
    }
}

/// Aviso da conexão parada (reconectar, conta parada no ODSign, conexão desfeita).
struct SigConnectionBanner: View {
    let connection: OdsignConnection

    var body: some View {
        if let status = connection.status, status != "ACTIVE" {
            if status == "ACCOUNT_INACTIVE" {
                OBanner("\(connection.reason.map { "\($0) " } ?? "")\(connection.canManage ? "Envios e downloads voltam sozinhos quando a conta for reativada no ODSign." : "Fale com um administrador do escritório.")",
                        title: "A conta está parada no ODSign", tone: .warning, icon: .pause)
            } else {
                OBanner(connection.canManage
                        ? "Reconecte pelo Orvya no navegador, em Configurações do ODSign. Os envelopes e os vínculos continuam aqui."
                        : "Peça a um administrador do escritório para reconectar o ODSign.",
                        title: status == "REVOKED" ? "A conexão foi desfeita no ODSign" : "A conexão com o ODSign está parada",
                        tone: .danger)
            }
        }
    }
}

/// Sem conta conectada. A conexão (OAuth do ODSign) volta ao Orvya pela sessão do navegador, então é feita no
/// Orvya na web; aqui ficam o atalho e o "Já conectei" para conferir de novo.
struct SigNotConnectedView: View {
    let connection: OdsignConnection
    let onRecheck: () async -> Void
    @Environment(\.openURL) private var openURL
    @State private var checking = false

    var body: some View {
        ScrollView {
            VStack(spacing: OSpace.lg) {
                IconView(.odsign, size: 30)
                    .foregroundStyle(Color.oODSign)
                    .frame(width: 64, height: 64)
                    .background(Circle().fill(Color.oODSign.opacity(0.12)))
                Text("Conecte a conta ODSign do escritório")
                    .font(.oTitle3)
                    .foregroundStyle(Color.oText)
                    .multilineTextAlignment(.center)
                Text("Envie documentos para assinatura pelo Orvya, acompanhe cada destinatário e guarde o documento assinado no contato e no processo.")
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oTextMuted)
                    .multilineTextAlignment(.center)
                if connection.canManage {
                    OBanner("A conexão com o ODSign é autorizada no Orvya pelo navegador. Abra as Configurações do ODSign no Orvya web, toque em Conectar com ODSign e volte para cá.",
                            tone: .primary)
                    if let url = SigWeb.url("/app/odsign/settings") {
                        OButton("Conectar pelo navegador", icon: .externalLink, fullWidth: true) { openURL(url) }
                            .disabled(!connection.oauthAvailable)
                            .accessibilityIdentifier("odsign.connect.web")
                    }
                    if !connection.oauthAvailable {
                        Text("A conexão com o ODSign não está disponível no momento. Fale com o suporte do Orvya.")
                            .font(.oFootnote)
                            .foregroundStyle(Color.oTextMuted)
                            .multilineTextAlignment(.center)
                    }
                } else {
                    OBanner("Peça a um administrador do escritório para conectar a conta ODSign.", tone: .neutral)
                }
                OButton("Já conectei", icon: .syncAlt, variant: .ghost, isLoading: checking) {
                    Task {
                        checking = true
                        await onRecheck()
                        checking = false
                    }
                }
                .accessibilityIdentifier("odsign.connect.recheck")
            }
            .padding(OSpace.xxl)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("odsign.notConnected")
    }
}

/// Botão principal da linha e dos detalhes, conforme a situação.
struct SigPrimaryAction {
    let key: String
    let label: String
    let icon: OIcon
}

/// Ações de envelope compartilhadas pela lista e pelos detalhes.
@MainActor
@Observable
final class SigActionCenter {
    var voiding: OdsignEnvelope?
    var voidAndDelete = false
    var linking: OdsignEnvelopeDetail?
    var deleting: OdsignEnvelope?
    var compose: SigComposeSeed?
    var busy = false
    let previewer = FilePreviewer()

    /// Escrita: conta conectada e escritório fora do modo somente leitura.
    func writable(connected: Bool, readOnly: Bool) -> Bool { connected && !readOnly }

    /// Fora de curso, a exclusão é só no Orvya; em curso, ela anula antes no ODSign (precisa da conta conectada).
    func canDelete(_ e: OdsignEnvelope, connected: Bool, readOnly: Bool) -> Bool {
        e.isActive && !readOnly && (connected || !e.voidable)
    }

    func primary(_ e: OdsignEnvelope, connected: Bool, readOnly: Bool) -> SigPrimaryAction? {
        if !e.isActive { return readOnly ? nil : SigPrimaryAction(key: "restore", label: "Restaurar", icon: .undoAlt) }
        if e.status == "created" {
            return writable(connected: connected, readOnly: readOnly) ? SigPrimaryAction(key: "send", label: "Enviar", icon: .paperPlane) : nil
        }
        if e.inProgress {
            return writable(connected: connected, readOnly: readOnly) ? SigPrimaryAction(key: "resend", label: "Reenviar", icon: .`repeat`) : nil
        }
        if e.status == "completed" { return connected ? SigPrimaryAction(key: "download", label: "Baixar", icon: .download) : nil }
        return readOnly ? nil : SigPrimaryAction(key: "copy", label: "Copiar", icon: .copy)
    }

    /// Executa uma ação com aviso de sucesso (ou o `notice` devolvido pelo servidor).
    func run(_ toasts: ToastCenter, _ success: String, _ op: () async throws -> String?) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let notice = try await op()
            toasts.success(notice ?? success)
            ChangeFeed.shared.bump(.envelopes)
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    func download(_ e: OdsignEnvelope, kind: String = "signed", suffix: String = "-assinado.pdf", service: OdsignService, toasts: ToastCenter) async {
        let id = e.id
        let name = "\(e.subject)\(suffix)"
        await previewer.open({ try await service.download(id: id, kind: kind, fallbackName: name) }, toasts: toasts)
    }

    func askDelete(_ e: OdsignEnvelope) {
        if e.voidable {
            voidAndDelete = true
            voiding = e
        } else {
            deleting = e
        }
    }

    func askVoid(_ e: OdsignEnvelope) {
        voidAndDelete = false
        voiding = e
    }

    static func deleteTitle(_ e: OdsignEnvelope?) -> String {
        switch e?.status {
        case "created": "Excluir o rascunho?"
        case "completed": "Excluir o envelope concluído?"
        default: "Excluir o envelope?"
        }
    }

    static func deleteMessage(_ e: OdsignEnvelope) -> String {
        let base = "“\(e.subject)” sai da lista, do contato e do processo vinculados e vai para os Excluídos, de onde pode voltar."
        switch e.status {
        case "created": return base + " Na conta ODSign, o rascunho continua em Rascunhos."
        case "completed":
            let kept = e.signedDocumentId != nil ? ", e o documento já guardado nos documentos do Orvya continua lá" : ""
            return base + " Na conta ODSign, o envelope e o documento assinado continuam guardados\(kept)."
        default: return base + " Na conta ODSign, o envelope continua como está."
        }
    }

    static func voidMessage(_ e: OdsignEnvelope, remove: Bool) -> String {
        remove
            ? "“\(e.subject)” está em curso: para sair do Orvya, ele é anulado antes no ODSign. Os links de assinatura deixam de funcionar e quem já recebeu o convite é avisado, com o motivo."
            : "“\(e.subject)” passa a Anulado e todos os links de assinatura deixam de funcionar. A anulação não pode ser desfeita: para enviar de novo, copie o envelope."
    }
}

// MARK: - Motivo

/// Motivo da anulação (os motivos do ODSign ou outro, com até 200 caracteres).
struct SigReasonSheet: View {
    let title: String
    let message: String
    let confirmTitle: String
    let onConfirm: (String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var choice = OdsignCatalog.voidReasons.first ?? "__other"
    @State private var other = ""
    @State private var running = false
    @State private var error: String?

    private static let otherKey = "__other"
    private static let maxLength = 200

    private var reason: String {
        (choice == Self.otherKey ? other : choice).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        OFormSheet(title, confirmTitle: confirmTitle, isSaving: running, canConfirm: !reason.isEmpty, error: error, onConfirm: confirm) {
            OBanner(message, tone: .danger, icon: .ban)
            OFormSection("Motivo") {
                ORowGroup {
                    ForEach(Array((OdsignCatalog.voidReasons + [Self.otherKey]).enumerated()), id: \.offset) { index, value in
                        if index > 0 { ODivider() }
                        SigRadioRow(title: value == Self.otherKey ? "Outro motivo" : value, isSelected: choice == value) {
                            choice = value
                            error = nil
                        }
                    }
                }
            }
            if choice == Self.otherKey {
                VStack(alignment: .trailing, spacing: 4) {
                    OTextArea("Descreva o motivo", text: $other, placeholder: "O motivo vai para quem recebeu o convite", minHeight: 80,
                              identifier: "odsign.void.reason")
                    Text("\(other.count)/\(Self.maxLength)").font(.oCaption).foregroundStyle(other.count > Self.maxLength ? Color.oDanger : Color.oTextSubtle)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func confirm() {
        guard !reason.isEmpty else {
            error = "Descreva o motivo."
            return
        }
        guard reason.count <= Self.maxLength else {
            error = "Use até \(Self.maxLength) caracteres."
            return
        }
        let value = reason
        running = true
        Task {
            let ok = await onConfirm(value)
            running = false
            if ok { dismiss() }
        }
    }
}

/// Opção única com o círculo de seleção.
struct SigRadioRow: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: OSpace.md) {
                IconView(isSelected ? .checkCircle : .circle, size: 20)
                    .foregroundStyle(isSelected ? Color.oPrimary : Color.oBorder)
                Text(title).font(.oCallout).foregroundStyle(Color.oText).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Vínculos

/// Vínculos do envelope no Orvya: contato, processo e o arquivamento automático do PDF assinado.
struct SigLinkSheet: View {
    let detail: OdsignEnvelopeDetail
    let onSaved: (OdsignEnvelopeDetail) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var contact: PickedEntity?
    @State private var matter: PickedEntity?
    @State private var autoArchive = true
    @State private var runner = ActionRunner()
    @State private var loaded = false

    var body: some View {
        OFormSheet("Vincular no Orvya", isSaving: runner.isRunning, error: runner.error?.userMessage, onConfirm: { Task { await save() } }) {
            OEntityField("Contato", type: .contact, selection: $contact, placeholder: "Nenhum", identifier: "odsign.link.contact")
            OEntityField("Processo ou caso", type: .matter, selection: $matter, placeholder: "Nenhum", identifier: "odsign.link.matter")
            if detail.summary.matterRestricted {
                Text("O envelope está vinculado a um processo que você não pode ver; ele continua vinculado.")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
            }
            OToggleRow("Ao concluir, guardar o documento assinado no contato ou no processo", isOn: $autoArchive)
            if let doc = detail.signedDocument {
                OBanner(doc.description, title: "Documento assinado já guardado", tone: .success)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            contact = detail.summary.contact.map { PickedEntity(id: $0.id, label: $0.name ?? "Contato") }
            matter = detail.summary.matter.map { PickedEntity(id: $0.id, label: $0.title) }
            autoArchive = detail.autoArchive
        }
    }

    private func save() async {
        let service = OdsignService(client: session.client)
        let id = detail.id
        let contactValue = PlatformNullable(contact?.id)
        let matterValue: PlatformNullable<String>? = detail.summary.matterRestricted && matter == nil ? nil : PlatformNullable(matter?.id)
        let archive = autoArchive
        var updated: OdsignEnvelopeDetail?
        let ok = await runner.run { _ in
            updated = try await service.link(id: id, contactId: contactValue, matterId: matterValue, autoArchive: archive)
        }
        guard ok, let updated else { return }
        onSaved(updated)
        toasts.success("Vínculos do envelope atualizados.")
        ChangeFeed.shared.bump(.envelopes)
        dismiss()
    }
}

/// Contato e/ou processo para os envelopes selecionados; o campo em branco mantém o vínculo atual.
struct SigBulkLinkSheet: View {
    let count: Int
    let onSave: (String?, String?) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var contact: PickedEntity?
    @State private var matter: PickedEntity?
    @State private var saving = false

    var body: some View {
        OFormSheet(count == 1 ? "Vincular 1 envelope" : "Vincular \(count) envelopes", isSaving: saving,
                   canConfirm: !(contact == nil && matter == nil), onConfirm: {
            saving = true
            Task {
                await onSave(contact?.id, matter?.id)
                saving = false
                dismiss()
            }
        }) {
            OEntityField("Contato", type: .contact, selection: $contact, placeholder: "Manter o atual")
            OEntityField("Processo ou caso", type: .matter, selection: $matter, placeholder: "Manter o atual")
            Text("O campo em branco mantém o vínculo atual de cada envelope.")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
        }
        .presentationDetents([.medium, .large])
    }
}

/// Filtro por processo da lista.
struct SigMatterFilterSheet: View {
    let current: PickedEntity?
    let onApply: (PickedEntity?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var matter: PickedEntity?
    @State private var loaded = false

    var body: some View {
        OFormSheet("Filtrar por processo", confirmTitle: "Aplicar", onConfirm: {
            onApply(matter)
            dismiss()
        }) {
            OEntityField("Processo", type: .matter, selection: $matter, placeholder: "Todos os processos")
        }
        .presentationDetents([.medium])
        .onAppear {
            guard !loaded else { return }
            loaded = true
            matter = current
        }
    }
}
