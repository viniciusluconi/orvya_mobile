import OrvyaKit
import SwiftUI

/// Detalhe do contato (web: `ContactDetailPage`): cabeçalho com atalhos de ligar, WhatsApp, e-mail e mapa; abas
/// Cadastro, Processos, Atendimentos, Documentos, Despesas e Honorários (com permissão) e Notificações; ações de
/// adicionar processo, atendimento e atividade, editar, excluir e perguntar ao Assistente.
struct ContactDetailScreen: View {
    let id: String

    init(id: String) {
        self.id = id
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var loader: Loader<Contact>?
    @State private var summary: ContactSummary?
    @State private var tab: ContactDetailTab = .data
    @State private var reloadKey = 0
    @State private var sheet: ContactDetailSheet?
    @State private var confirmDelete = false

    private var readOnly: Bool { session.me?.isReadOnly ?? true }
    private var contactsVersion: Int { ChangeFeed.shared.version(for: .contacts) }
    private var relatedVersion: Int {
        let feed = ChangeFeed.shared
        return feed.version(for: .matters) + feed.version(for: .consultations) + feed.version(for: .documents)
            + feed.version(for: .financial) + feed.version(for: .activities)
    }

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { c in
                    content(c)
                }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle(loader?.value?.name ?? "Contato")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let c = loader?.value { actionsMenu(c) }
            }
        }
        .task {
            if loader == nil {
                let service = ContactsService(client: session.client)
                let contactId = id
                loader = Loader { try await service.get(contactId) }
            }
            await loadSummary()
        }
        .onChange(of: contactsVersion) { _, _ in
            Task {
                await loader?.load()
                await loadSummary()
            }
        }
        .onChange(of: relatedVersion) { _, _ in
            reloadKey += 1
            Task { await loadSummary() }
        }
        .sheet(item: $sheet) { item in
            sheetView(item)
        }
        .confirmationDialog("Excluir contato", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { Task { await delete() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Confirma a exclusão do contato \(loader?.value?.name ?? "")? Contatos vinculados a processos ativos não podem ser excluídos.")
        }
    }

    // MARK: Conteúdo

    private func content(_ c: Contact) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ContactDetailHeader(contact: c, timeZone: session.me?.timeZone ?? .current) {
                    router.push(.assistantChat(id: nil, draft: .contact(id: c.id, name: c.name)))
                }
                .padding(.horizontal, OSpace.page)
                .padding(.vertical, OSpace.lg)
                .background(Color.oBackground)
                OTabs(selection: $tab, tabs: tabs)
                    .background(Color.oBackground)
                    .accessibilityIdentifier("contact.tabs")
                tabContent(c)
                    .padding(OSpace.page)
            }
            .oReadableWidth()
        }
        .refreshable {
            await loader?.load()
            await loadSummary()
            reloadKey += 1
        }
        .accessibilityIdentifier("contact.detail")
    }

    private var canMoney: Bool {
        (session.member?.can(.honorariesAccess) ?? false) && (session.me?.feature("billing") ?? false) && summary?.counts.expenses != nil
    }

    private var tabs: [(value: ContactDetailTab, title: String, count: Int?)] {
        let counts = summary?.counts
        var list: [(value: ContactDetailTab, title: String, count: Int?)] = [
            (value: .data, title: "Cadastro", count: nil),
            (value: .matters, title: "Processos", count: counts?.matters),
            (value: .consultations, title: "Atendimentos", count: counts?.consultations),
            (value: .documents, title: "Documentos", count: counts?.documents),
        ]
        if canMoney {
            list.append((value: .expenses, title: "Despesas", count: counts?.expenses))
            list.append((value: .honoraries, title: "Honorários", count: counts?.honoraries))
        }
        list.append((value: .notifications, title: "Notificações", count: counts?.notifications))
        return list
    }

    @ViewBuilder
    private func tabContent(_ c: Contact) -> some View {
        switch tab {
        case .data:
            ContactsUI.DataTab(contact: c)
        case .matters:
            ContactsUI.MattersTab(contactId: c.id, reloadKey: reloadKey, canAdd: !readOnly) { sheet = .matter }
        case .consultations:
            ContactsUI.ConsultationsTab(contactId: c.id, reloadKey: reloadKey, canAdd: !readOnly) { sheet = .consultation }
        case .documents:
            ContactsUI.DocumentsTab(contactId: c.id, reloadKey: reloadKey)
        case .expenses:
            ContactsUI.ExpensesTab(contactId: c.id, reloadKey: reloadKey, summary: summary?.expenses)
        case .honoraries:
            ContactsUI.HonorariesTab(contactId: c.id, reloadKey: reloadKey, summary: summary?.honoraries)
        case .notifications:
            ContactsUI.NotificationsTab(contact: c, reloadKey: reloadKey, readOnly: readOnly) {
                Task { await loadSummary() }
            }
        }
    }

    // MARK: Ações

    private func actionsMenu(_ c: Contact) -> some View {
        Menu {
            if !readOnly {
                Section("Adicionar ao contato") {
                    Button { sheet = .matter } label: { Label("Processo", icon: .folder) }
                    Button { sheet = .consultation } label: { Label("Atendimento", icon: .userSound) }
                    ForEach(ActivityType.scheduled, id: \.self) { type in
                        if session.member?.canCreateActivity(type) != false {
                            Button { sheet = .activity(type) } label: { Label(type.label, icon: Self.icon(for: type)) }
                        }
                    }
                }
            }
            if Badges.shared.assistantVisible {
                Button {
                    router.push(.assistantChat(id: nil, draft: .contact(id: c.id, name: c.name)))
                } label: { Label("Perguntar ao Assistente", icon: .captain) }
                .accessibilityIdentifier("contact.assistant")
            }
            if !readOnly, c.canEdit == true {
                Button { sheet = .edit } label: { Label("Editar contato", icon: .edit) }
                    .accessibilityIdentifier("contact.edit")
            }
            if !readOnly, c.canDelete == true {
                Divider()
                Button(role: .destructive) { confirmDelete = true } label: { Label("Excluir contato", icon: .trashAlt) }
                    .accessibilityIdentifier("contact.delete")
            }
        } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel("Ações do contato")
        .accessibilityIdentifier("contact.menu")
    }

    static func icon(for type: ActivityType) -> OIcon {
        switch type {
        case .task: .checkSquare
        case .event: .calendar
        case .deadline: .clock
        case .hearing: .gavel
        case .record: .fileAlt
        }
    }

    @ViewBuilder
    private func sheetView(_ item: ContactDetailSheet) -> some View {
        let name = loader?.value?.name
        switch item {
        case .edit:
            ContactFormScreen(contactId: id)
        case .matter:
            MatterFormScreen(matterId: nil, clientId: id)
        case .consultation:
            ConsultationFormScreen(consultationId: nil, contactId: id, matterId: nil)
        case let .activity(type):
            ActivityFormScreen(activityId: nil, type: type, context: ActivityFormContext(contactId: id, contactName: name))
        }
    }

    private func loadSummary() async {
        if let s = try? await ContactsService(client: session.client).summary(id) { summary = s }
    }

    private func delete() async {
        do {
            try await ContactsService(client: session.client).delete(id)
            toasts.success("O contato foi excluído.")
            ChangeFeed.shared.bump(.contacts)
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}

private enum ContactDetailTab: Hashable {
    case data, matters, consultations, documents, expenses, honoraries, notifications
}

private enum ContactDetailSheet: Identifiable {
    case edit, matter, consultation
    case activity(ActivityType)

    var id: String {
        switch self {
        case .edit: "edit"
        case .matter: "matter"
        case .consultation: "consultation"
        case let .activity(type): "activity.\(type.rawValue)"
        }
    }
}

// MARK: - Cabeçalho

/// Avatar, nome, selos (perfil e tipo), criação e os atalhos de contato no estilo do app Contatos do iOS.
private struct ContactDetailHeader: View {
    let contact: Contact
    let timeZone: TimeZone
    let onAskAssistant: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            HStack(alignment: .center, spacing: OSpace.md) {
                OAvatar(name: contact.name, size: 56)
                VStack(alignment: .leading, spacing: 6) {
                    Text(contact.name)
                        .font(.oTitle3)
                        .foregroundStyle(Color.oText)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    HStack(spacing: 6) {
                        OBadge(contact.profileLabel, tone: contact.isClient ? .primary : .neutral)
                        OBadge(contact.kindLabel, tone: .neutral, style: .outline, icon: contact.isPerson ? OIcon.user : OIcon.building)
                        if contact.isDeceased { OBadge("Falecido", tone: .neutral) }
                    }
                }
                Spacer(minLength: 0)
            }
            if let created = createdText {
                Text(created).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            quickActions
            if Badges.shared.assistantVisible {
                OButton("Perguntar ao Assistente", icon: .captain, variant: .outline, size: .small, action: onAskAssistant)
                    .accessibilityIdentifier("contact.header.assistant")
            }
        }
        .accessibilityIdentifier("contact.header")
    }

    private var createdText: String? {
        guard let created = contact.createdAt else { return nil }
        let by = contact.createdByName.map { " por \($0)" } ?? ""
        return "Criado em \(BR.date(created, timeZone: timeZone))\(by)"
    }

    @ViewBuilder
    private var quickActions: some View {
        let phone = contact.phones.first?.number
        let email = contact.emails.first?.address.nilIfBlank
        let address = contact.addresses.first
        if phone != nil || email != nil || address != nil {
            HStack(spacing: OSpace.sm) {
                if let phone, let url = ContactsUI.telURL(phone) {
                    quickAction("Ligar", icon: .phone, url: url)
                }
                if let phone, let url = ContactsUI.whatsappURL(phone) {
                    quickAction("WhatsApp", icon: .whatsapp, url: url)
                }
                if let email, let url = URL(string: "mailto:\(email)") {
                    quickAction("E-mail", icon: .envelope, url: url)
                }
                if let address, let url = ContactsUI.mapsURL(address) {
                    quickAction("Mapa", icon: .mapMarkerAlt, url: url)
                }
            }
        }
    }

    private func quickAction(_ title: String, icon: OIcon, url: URL) -> some View {
        Link(destination: url) {
            VStack(spacing: 4) {
                IconView(icon, size: 18)
                Text(title).font(.oCaptionMedium)
            }
            .foregroundStyle(Color.oPrimaryText)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color.oPrimarySoft, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
        }
        .accessibilityLabel(title)
    }
}
