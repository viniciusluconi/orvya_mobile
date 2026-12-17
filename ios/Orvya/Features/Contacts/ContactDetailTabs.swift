import OrvyaKit
import SwiftUI

// Abas do detalhe do contato.

extension ContactsUI {
    // MARK: - Cadastro

    /// Aba "Cadastro": identificação, contato (com ligar, WhatsApp, e-mail e mapa), dados opcionais, conta bancária,
    /// comentários e o Portal do Cliente.
    struct DataTab: View {
        let contact: Contact
        @Environment(SessionStore.self) private var session

        init(contact: Contact) {
            self.contact = contact
        }

        private var showPortal: Bool {
            (session.member?.can(.adminAccess) ?? false) && session.me?.feature("customerPortal") != false && contact.isClient
        }

        var body: some View {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                OSectionCard("Identificação", icon: .idCard) {
                    ContactsInfoList(items: identity)
                }
                OSectionCard("Contato", icon: .addressBook) {
                    ContactChannelsList(contact: contact)
                }
                ForEach(Array(optionalSections.enumerated()), id: \.offset) { _, section in
                    OSectionCard(section.title) {
                        ContactsInfoList(items: section.items)
                    }
                }
                if let comments = contact.comments?.nilIfBlank {
                    OSectionCard("Comentários", icon: .commentAlt) {
                        Text(comments)
                            .font(.oCallout)
                            .foregroundStyle(Color.oText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if contact.aiOptOut == true {
                    OBanner("O cliente pediu para não usar IA nos dados dele.", tone: .neutral, icon: .sparkles)
                }
                if showPortal {
                    ContactPortalAccessCard(contact: contact)
                }
            }
        }

        private var identity: [(String, String?)] {
            let d = contact.documents
            if contact.isPerson {
                let docLabel = (d.cnpj?.isEmpty == false && (d.cpf ?? "").isEmpty) ? "CNPJ" : "CPF"
                return [
                    ("Apelido", contact.nickname),
                    (docLabel, d.mainDocumentLabel.nilIfBlank),
                    ("RG", ContactsUI.join(d.rg?.number, d.rg?.issuer, ContactsUI.dateText(d.rg?.issuedAt).map { "emissão \($0)" })),
                    ("Nascimento", contact.birthDate.map { BR.date($0) }),
                    ("Tratamento", ContactLabels.label(ContactLabels.treatments, contact.treatment)),
                    ("Gênero", ContactLabels.label(ContactLabels.genders, contact.gender)),
                    ("Estado civil", ContactLabels.label(ContactLabels.maritalStatuses, contact.maritalStatus)),
                ]
            }
            return [
                ("Nome fantasia", contact.nickname),
                ("CNPJ", d.mainDocumentLabel.nilIfBlank),
                ("Inscrição estadual", d.stateRegistration),
                ("Atividade econômica", contact.economicActivity),
                ("Código", contact.code),
                ("Origem", contact.origin),
                ("Simples Nacional", contact.simplesNacional ? "Sim" : "Não"),
                ("Pessoa de contato", contact.contactPerson),
                ("Cargo", contact.contactRole),
            ]
        }

        private var optionalSections: [(title: String, items: [(String, String?)])] {
            var sections: [(title: String, items: [(String, String?)])] = []
            if contact.isPerson {
                let complementary = filled([
                    ("Nome do pai", contact.fatherName), ("Nome da mãe", contact.motherName), ("Nacionalidade", contact.nationality),
                    ("Naturalidade", ContactsUI.join(contact.birthplaceCity, contact.birthplaceCountry)), ("Origem", contact.origin),
                    ("Empresa", contact.company), ("Profissão", contact.profession), ("Atividade econômica", contact.economicActivity),
                    ("Código", contact.code), ("Contato falecido?", deceasedText),
                ])
                if !complementary.isEmpty { sections.append((title: "Dados complementares", items: complementary)) }
                let docs = filled(otherDocuments)
                if !docs.isEmpty { sections.append((title: "Outros documentos", items: docs)) }
            }
            if let b = contact.bankAccount, !b.isEmpty {
                let bank = filled([("Tipo", b.typeLabel), ("Banco", b.bank), ("Agência", b.agency), ("Conta", b.account), ("Chave PIX", b.pix)])
                if !bank.isEmpty { sections.append((title: "Conta bancária", items: bank)) }
            }
            return sections
        }

        private var deceasedText: String? {
            guard contact.isDeceased else { return nil }
            return "Sim" + (contact.deathDate.map { " — óbito em \(BR.date($0))" } ?? "")
        }

        private var otherDocuments: [(String, String?)] {
            let d = contact.documents
            return [
                ("CTPS", ContactsUI.join(d.ctps?.number, d.ctps?.series.map { "série \($0)" }, d.ctps?.uf,
                                         ContactsUI.dateText(d.ctps?.issuedAt).map { "emissão \($0)" })),
                ("Título de eleitor", ContactsUI.join(d.voter?.number, d.voter?.zone.map { "zona \($0)" }, d.voter?.section.map { "seção \($0)" })),
                ("PIS", d.pis),
                ("CNH", ContactsUI.join(d.cnh?.number, d.cnh?.category.map { "categoria \($0)" },
                                        ContactsUI.dateText(d.cnh?.expiresAt).map { "vence em \($0)" })),
                ("Certidão reservista", ContactsUI.join(d.reservist?.number, d.reservist?.kind, d.reservist?.category)),
                ("Passaporte", ContactsUI.join(d.passport?.number, d.passport?.type, d.passport?.issuer, d.passport?.authority,
                                               ContactsUI.dateText(d.passport?.expiresAt).map { "vence em \($0)" })),
            ]
        }

        private func filled(_ items: [(String, String?)]) -> [(String, String?)] {
            items.filter { $0.1?.nilIfBlank != nil }
        }
    }

    // MARK: - Processos

    struct MattersTab: View {
        let contactId: String
        let reloadKey: Int
        let canAdd: Bool
        let onAdd: () -> Void

        init(contactId: String, reloadKey: Int, canAdd: Bool, onAdd: @escaping () -> Void) {
            self.contactId = contactId
            self.reloadKey = reloadKey
            self.canAdd = canAdd
            self.onAdd = onAdd
        }
        @Environment(SessionStore.self) private var session

        var body: some View {
            let service = ContactsService(client: session.client)
            let id = contactId
            VStack(alignment: .leading, spacing: OSpace.md) {
                if canAdd {
                    OButton("Adicionar processo", icon: .plus, variant: .outline, size: .small, action: onAdd)
                        .accessibilityIdentifier("contact.matters.add")
                }
                ContactsUI.AsyncBlock(reloadKey: reloadKey, load: { try await service.relatedMatters(id) }) { rows in
                    if rows.isEmpty {
                        OEmptyState(icon: .folder, title: "Nenhum processo encontrado").frame(minHeight: 200)
                    } else {
                        ORowGroup {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 { ODivider() }
                                NavigationLink(value: AppRoute.matter(id: row.id)) {
                                    ContactMatterLine(row: row)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Atendimentos

    struct ConsultationsTab: View {
        let contactId: String
        let reloadKey: Int
        let canAdd: Bool
        let onAdd: () -> Void

        init(contactId: String, reloadKey: Int, canAdd: Bool, onAdd: @escaping () -> Void) {
            self.contactId = contactId
            self.reloadKey = reloadKey
            self.canAdd = canAdd
            self.onAdd = onAdd
        }
        @Environment(SessionStore.self) private var session

        var body: some View {
            let service = ContactsService(client: session.client)
            let id = contactId
            let tz = session.me?.timeZone ?? .current
            VStack(alignment: .leading, spacing: OSpace.md) {
                if canAdd {
                    OButton("Adicionar atendimento", icon: .plus, variant: .outline, size: .small, action: onAdd)
                        .accessibilityIdentifier("contact.consultations.add")
                }
                ContactsUI.AsyncBlock(reloadKey: reloadKey, load: { try await service.relatedConsultations(id) }) { rows in
                    if rows.isEmpty {
                        OEmptyState(icon: .userSound, title: "Nenhum atendimento encontrado").frame(minHeight: 200)
                    } else {
                        ORowGroup {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 { ODivider() }
                                NavigationLink(value: AppRoute.consultation(id: row.id)) {
                                    OListRow(row.subject,
                                             subtitle: ContactsUI.join("Último registro \(BR.date(row.lastNoteAt ?? row.createdAt, timeZone: tz))",
                                                                       row.responsibleName)) {
                                        IconTile(icon: .userSound, tone: .primary, size: 32)
                                    } trailing: {
                                        OBadge(row.status == "ACTIVE" ? "Ativo" : "Encerrado", tone: row.status == "ACTIVE" ? .success : .neutral)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Documentos

    struct DocumentsTab: View {
        let contactId: String
        let reloadKey: Int

        init(contactId: String, reloadKey: Int) {
            self.contactId = contactId
            self.reloadKey = reloadKey
        }
        @Environment(SessionStore.self) private var session

        var body: some View {
            let service = ContactsService(client: session.client)
            let id = contactId
            let tz = session.me?.timeZone ?? .current
            ContactsUI.AsyncBlock(reloadKey: reloadKey, load: { try await service.relatedDocuments(id) }) { rows in
                if rows.isEmpty {
                    OEmptyState(icon: .fileAlt, title: "Nenhum documento encontrado").frame(minHeight: 200)
                } else {
                    ORowGroup {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 { ODivider() }
                            NavigationLink(value: AppRoute.document(id: row.id)) {
                                OListRow(row.description.nilIfBlank ?? (row.fileName ?? "Documento"),
                                         subtitle: ContactsUI.join(row.fileName ?? row.url, row.typeLabel),
                                         detail: ContactsUI.join(row.responsibleName, row.createdAt.map { BR.date($0, timeZone: tz) })) {
                                    IconTile(icon: row.url != nil ? .link : .fileAlt, tone: .neutral, size: 32)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Despesas e honorários

    struct ExpensesTab: View {
        let contactId: String
        let reloadKey: Int
        let summary: ContactSummary.Expenses?

        init(contactId: String, reloadKey: Int, summary: ContactSummary.Expenses?) {
            self.contactId = contactId
            self.reloadKey = reloadKey
            self.summary = summary
        }
        @Environment(SessionStore.self) private var session
        @State private var advances = true

        var body: some View {
            let service = ContactsService(client: session.client)
            let id = contactId
            VStack(alignment: .leading, spacing: OSpace.md) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: OSpace.sm)], spacing: OSpace.sm) {
                    OKPICard(title: "Total adiantado", value: BR.money(summary?.advanced))
                    OKPICard(title: "Total utilizado", value: BR.money(summary?.used))
                    OKPICard(title: "Saldo", value: BR.money(summary?.balance), tone: isNegative(summary?.balance) ? .danger : .success)
                }
                OChips(selection: $advances, options: [(true, "Adiantamentos"), (false, "Despesas")])
                    .padding(.horizontal, -OSpace.page)
                ContactsUI.AsyncBlock(reloadKey: reloadKey, load: { try await service.relatedExpenses(id) }) { all in
                    let rows = all.filter { $0.isAdvance == advances }
                    if rows.isEmpty {
                        ContactsUI.EmptyLine(text: advances ? "Nenhum adiantamento encontrado." : "Nenhuma despesa encontrada.")
                    } else {
                        ORowGroup {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 { ODivider() }
                                expenseRow(row)
                            }
                        }
                    }
                }
            }
        }

        private func isNegative(_ value: String?) -> Bool { (Decimal(string: value ?? "0") ?? 0) < 0 }

        private func expenseRow(_ r: ContactExpenseRow) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Text(r.description).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                    Spacer(minLength: OSpace.sm)
                    Text(BR.money(r.value)).font(.oCalloutMedium).monospacedDigit().foregroundStyle(Color.oText)
                }
                if let line = ContactsUI.join(r.date.map { BR.date($0) }, r.matterTitle, r.billNumber.map { "Fatura \($0)" }) {
                    Text(line).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                Text("Saldo do cliente: \(BR.money(r.clientBalance))")
                    .font(.oFootnote)
                    .foregroundStyle(isNegative(r.clientBalance) ? Color.oDanger : Color.oTextMuted)
            }
            .padding(.vertical, OSpace.md)
            .accessibilityElement(children: .combine)
        }
    }

    struct HonorariesTab: View {
        let contactId: String
        let reloadKey: Int
        let summary: ContactSummary.Honoraries?

        init(contactId: String, reloadKey: Int, summary: ContactSummary.Honoraries?) {
            self.contactId = contactId
            self.reloadKey = reloadKey
            self.summary = summary
        }
        @Environment(SessionStore.self) private var session

        var body: some View {
            let service = ContactsService(client: session.client)
            let id = contactId
            VStack(alignment: .leading, spacing: OSpace.md) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: OSpace.sm)], spacing: OSpace.sm) {
                    OKPICard(title: "Total lançado (bruto)", value: BR.money(summary?.gross))
                    OKPICard(title: "Faturado-recebido (líquido)", value: BR.money(summary?.billedReceived), tone: .success)
                    OKPICard(title: "A faturar (líquido)", value: BR.money(summary?.toBill), tone: .warning)
                }
                ContactsUI.AsyncBlock(reloadKey: reloadKey, load: { try await service.relatedHonoraries(id) }) { rows in
                    if rows.isEmpty {
                        ContactsUI.EmptyLine(text: "Nenhum honorário encontrado.")
                    } else {
                        ORowGroup {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 { ODivider() }
                                honoraryRow(row)
                            }
                        }
                    }
                }
            }
        }

        private func honoraryRow(_ r: ContactHonoraryRow) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Text(r.description).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                    Spacer(minLength: OSpace.sm)
                    OBadge(ContactLabels.billingStatuses[r.status] ?? r.status, tone: ContactsUI.billingTone(r.status))
                }
                if let line = ContactsUI.join(r.dueDate.map { "Vencimento \(BR.date($0))" }, r.matterTitle, r.responsibleName) {
                    Text(line).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                HStack {
                    Text("Valor: \(r.value.map { BR.money($0) } ?? "—")")
                    Spacer()
                    Text("Recebido: \(r.receivedValue.map { BR.money($0) } ?? "—")")
                }
                .font(.oFootnote)
                .monospacedDigit()
                .foregroundStyle(Color.oText)
            }
            .padding(.vertical, OSpace.md)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Notificações por e-mail

    struct NotificationsTab: View {
        let contact: Contact
        let reloadKey: Int
        let readOnly: Bool
        let onChange: () -> Void

        init(contact: Contact, reloadKey: Int, readOnly: Bool, onChange: @escaping () -> Void) {
            self.contact = contact
            self.reloadKey = reloadKey
            self.readOnly = readOnly
            self.onChange = onChange
        }

        @Environment(SessionStore.self) private var session
        @Environment(ToastCenter.self) private var toasts
        @State private var localKey = 0
        @State private var adding = false
        @State private var removing: ContactNotification?

        var body: some View {
            let service = ContactsService(client: session.client)
            let id = contact.id
            let tz = session.me?.timeZone ?? .current
            VStack(alignment: .leading, spacing: OSpace.md) {
                if !readOnly {
                    OButton("Adicionar notificação", icon: .plus, variant: .outline, size: .small) { adding = true }
                        .accessibilityIdentifier("contact.notifications.add")
                }
                ContactsUI.AsyncBlock(reloadKey: reloadKey + localKey, load: { try await service.notifications(id) }) { rows in
                    if rows.isEmpty {
                        OEmptyState(icon: .bell, title: "Nenhuma notificação cadastrada",
                                    message: "Envie ao cliente, por e-mail, os andamentos, as audiências e as faturas.")
                            .frame(minHeight: 220)
                    } else {
                        ORowGroup {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 { ODivider() }
                                notificationRow(row, timeZone: tz)
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $adding) {
                ContactNotificationForm(contact: contact) {
                    localKey += 1
                    onChange()
                }
            }
            .confirmationDialog("Remover notificação", isPresented: isPresent($removing), titleVisibility: .visible, presenting: removing) { n in
                Button("Remover", role: .destructive) { Task { await remove(n) } }
                Button("Cancelar", role: .cancel) {}
            } message: { n in
                Text("Deixar de enviar \"\(n.typeLabel)\" para \(n.email)?")
            }
        }

        private func notificationRow(_ n: ContactNotification, timeZone: TimeZone) -> some View {
            HStack(spacing: OSpace.md) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(n.typeLabel).font(.oHeadline).foregroundStyle(Color.oText)
                    Text(n.email).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                    Text(n.lastSentAt.map { "Último envio \(BR.dateTime($0, timeZone: timeZone))" } ?? "Ainda não enviada")
                        .font(.oFootnote).foregroundStyle(Color.oTextSubtle)
                }
                Spacer(minLength: 0)
                if !readOnly {
                    OIconButton(.trashAlt, label: "Remover notificação", size: 18, tint: .oDanger) { removing = n }
                }
            }
            .padding(.vertical, OSpace.sm)
        }

        private func remove(_ n: ContactNotification) async {
            removing = nil
            do {
                try await ContactsService(client: session.client).removeNotification(contact.id, notificationId: n.id)
                toasts.success("Notificação removida.")
                localKey += 1
                onChange()
            } catch {
                toasts.error(error)
            }
        }
    }
}

// MARK: - Partes das abas

/// Pares rótulo/valor em coluna (o "—" mostra o que falta).
private struct ContactsInfoList: View {
    let items: [(String, String?)]

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                OInfoRow(item.0, item.1, copyable: item.1?.nilIfBlank != nil)
            }
        }
    }
}

/// Telefones (ligar e WhatsApp), e-mails, sites e endereços (abrir no Mapas).
private struct ContactChannelsList: View {
    let contact: Contact
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            if contact.phones.isEmpty { OInfoRow("Telefone", nil) }
            ForEach(Array(contact.phones.enumerated()), id: \.offset) { _, phone in
                phoneRow(phone)
            }
            if contact.emails.isEmpty { OInfoRow("E-mail", nil) }
            ForEach(Array(contact.emails.enumerated()), id: \.offset) { _, email in
                emailRow(email)
            }
            ForEach(Array(contact.websites.enumerated()), id: \.offset) { _, site in
                channelRow(label: "Site", value: site.url, actions: [(icon: OIcon.externalLink, label: "Abrir site", url: site.openableURL)])
            }
            if contact.addresses.isEmpty { OInfoRow("Endereço", nil) }
            ForEach(Array(contact.addresses.enumerated()), id: \.offset) { _, address in
                channelRow(label: "Endereço", value: address.label,
                           actions: [(icon: OIcon.mapMarkerAlt, label: "Abrir no Mapas", url: ContactsUI.mapsURL(address))])
            }
        }
    }

    private func phoneRow(_ phone: ContactPhone) -> some View {
        let type = ContactLabels.label(ContactLabels.phoneTypes, phone.type) ?? "Telefone"
        let value = phone.number + (phone.carrier?.nilIfBlank.map { " (\($0))" } ?? "")
        return channelRow(label: type, value: value, actions: [
            (icon: OIcon.whatsapp, label: "WhatsApp", url: ContactsUI.whatsappURL(phone.number)),
            (icon: OIcon.phone, label: "Ligar", url: ContactsUI.telURL(phone.number)),
        ])
    }

    private func emailRow(_ email: ContactEmail) -> some View {
        let type = ContactLabels.label(ContactLabels.emailTypes, email.type).map { "E-mail \($0.lowercased())" } ?? "E-mail"
        return channelRow(label: type, value: email.address,
                          actions: [(icon: OIcon.envelope, label: "Enviar e-mail", url: URL(string: "mailto:\(email.address)"))])
    }

    private func channelRow(label: String, value: String, actions: [(icon: OIcon, label: String, url: URL?)]) -> some View {
        HStack(alignment: .center, spacing: OSpace.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                Text(value).font(.oCallout).foregroundStyle(Color.oText).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                if let url = action.url {
                    OIconButton(action.icon, label: action.label, size: 18, tint: .oPrimaryText, filled: true) { openURL(url) }
                }
            }
        }
    }
}

/// Linha de processo do contato: título, situação, CNJ e participação.
private struct ContactMatterLine: View {
    let row: ContactMatterRow

    var body: some View {
        HStack(alignment: .center, spacing: OSpace.md) {
            IconTile(icon: .folder, tone: .primary, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                if let cnj = row.cnjNumber?.nilIfBlank {
                    Text(BR.cnj(cnj)).font(.oFootnote).monospacedDigit().foregroundStyle(Color.oTextMuted)
                }
                Text(ContactsUI.join(row.typeLabel, row.isClient ? "Cliente" : "Envolvido", row.responsibleName) ?? "")
                    .font(.oFootnote).foregroundStyle(Color.oTextSubtle).lineLimit(1)
            }
            Spacer(minLength: 0)
            OBadge(row.statusLabel, tone: row.status == "ACTIVE" ? .success : .neutral)
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
    }
}

/// "Adicionar notificação": tipo e e-mail do contato que recebe os avisos.
private struct ContactNotificationForm: View {
    let contact: Contact
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var type = "MOVEMENTS"
    @State private var email = ""
    @State private var runner = ActionRunner()

    var body: some View {
        OFormSheet("Adicionar notificação", confirmTitle: "Adicionar", isSaving: runner.isRunning,
                   canConfirm: !email.trimmingCharacters(in: .whitespaces).isEmpty,
                   error: runner.error.flatMap { $0.fieldMessages.isEmpty ? $0.userMessage : nil },
                   onConfirm: { Task { await save() } }) {
            OSelectField("Tipo", selection: $type, options: ContactLabels.notificationTypes)
            OTextField("E-mail", text: $email, placeholder: "email@exemplo.com.br", required: true, error: runner.message(for: "email"),
                       keyboard: .emailAddress, contentType: .emailAddress, autocapitalization: .never, identifier: "contact.notification.email")
            if !contact.emails.isEmpty {
                OChips(selection: $email, options: contact.emails.map { ($0.address, $0.address) })
                    .padding(.horizontal, -OSpace.page)
            }
            Text("Os avisos são enviados por e-mail ao cliente, sem dados internos do escritório.")
                .font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        .presentationDetents([.medium, .large])
        .onAppear { if email.isEmpty { email = contact.emails.first?.address ?? "" } }
    }

    private func save() async {
        let service = ContactsService(client: session.client)
        let id = contact.id
        let kind = type
        let address = email
        let ok = await runner.run { _ in _ = try await service.addNotification(id, type: kind, email: address) }
        if ok {
            toasts.success("Notificação adicionada.")
            onSaved()
            dismiss()
        } else if let error = runner.error, error.fieldMessages.isEmpty {
            toasts.error(error)
        }
    }
}

// MARK: - Portal do Cliente

/// Acesso do cliente ao Portal do Cliente (administradores, plano `customerPortal`): situação, convite e reenvio.
private struct ContactPortalAccessCard: View {
    let contact: Contact

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var state: LoadState<OfficeMember?> = .idle
    @State private var inviting = false
    @State private var resending = false

    private var readOnly: Bool { session.me?.isReadOnly ?? true }

    var body: some View {
        OSectionCard("Portal do Cliente", icon: .globe) {
            switch state {
            case .idle, .loading:
                HStack { Spacer(); ProgressView(); Spacer() }.padding(.vertical, OSpace.sm)
            case .failed:
                Text("Não foi possível consultar o acesso ao portal.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            case let .loaded(member):
                if let member {
                    memberView(member)
                } else {
                    inviteView
                }
            }
        }
        .task { await load() }
        .sheet(isPresented: $inviting) {
            ContactPortalInviteForm(contact: contact) { Task { await load() } }
        }
    }

    private func memberView(_ m: OfficeMember) -> some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: OSpace.sm) {
                OBadge(m.memberStatus?.label ?? m.status, tone: m.memberStatus == .active ? .success : (m.memberStatus == .invited ? .warning : .neutral))
                Text(m.email).font(.oSubheadline).foregroundStyle(Color.oText).lineLimit(1)
            }
            if let last = m.lastLoginAt {
                Text("Último acesso \(BR.relative(last))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            if !readOnly, m.memberStatus == .invited {
                OButton("Reenviar convite", icon: .paperPlane, variant: .outline, size: .small, isLoading: resending) {
                    Task { await resend(m) }
                }
            }
        }
    }

    private var inviteView: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text("Convide o cliente para acompanhar processos, documentos e faturas pelo portal.")
                .font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            if !readOnly {
                OButton("Convidar para o portal", icon: .userPlus, variant: .outline, size: .small) { inviting = true }
                    .accessibilityIdentifier("contact.portal.invite")
            }
        }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do {
            let list = try await OfficeAdminService(client: session.client).portalClients(query: contact.name)
            state = .loaded(list.first { $0.contactId == contact.id })
        } catch APIError.cancelled {
        } catch {
            if state.value == nil { state = .failed(error) }
        }
    }

    private func resend(_ m: OfficeMember) async {
        resending = true
        defer { resending = false }
        do {
            try await OfficeAdminService(client: session.client).resendPortalInvite(id: m.id)
            toasts.success("Convite reenviado.")
        } catch {
            toasts.error(error)
        }
    }
}

private struct ContactPortalInviteForm: View {
    let contact: Contact
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var runner = ActionRunner()

    var body: some View {
        OFormSheet("Convidar para o portal", confirmTitle: "Convidar", isSaving: runner.isRunning,
                   canConfirm: !email.trimmingCharacters(in: .whitespaces).isEmpty,
                   error: runner.error.flatMap { $0.fieldMessages.isEmpty ? $0.userMessage : nil },
                   onConfirm: { Task { await save() } }) {
            OInfoRow("Cliente", contact.name, icon: .user)
            OTextField("E-mail", text: $email, placeholder: "email@exemplo.com.br", required: true, error: runner.message(for: "email"),
                       keyboard: .emailAddress, contentType: .emailAddress, autocapitalization: .never)
            Text("O cliente recebe um e-mail para criar a senha. Clientes do portal não ocupam vagas de usuário.")
                .font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        .presentationDetents([.medium, .large])
        .onAppear { if email.isEmpty { email = contact.emails.first?.address ?? "" } }
    }

    private func save() async {
        let service = OfficeAdminService(client: session.client)
        let id = contact.id
        let address = email.trimmingCharacters(in: .whitespaces)
        let ok = await runner.run { _ in _ = try await service.invitePortalClient(contactId: id, email: address) }
        if ok {
            toasts.success("Convite enviado para \(address).")
            onSaved()
            dismiss()
        }
    }
}
