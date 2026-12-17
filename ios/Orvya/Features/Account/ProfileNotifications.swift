import OrvyaKit
import SwiftUI
import UIKit
import UserNotifications

/// Meu perfil › Notificações: as mesmas linhas do web (e-mail e área de notificações), a coluna Celular (push neste
/// iPhone), a permissão do iOS e os avisos pelo WhatsApp do Orvya.
struct ProfNotificationsScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var loader: Loader<AccountPreferences>?
    @State private var draft = NotificationPreferences(nil)
    @State private var original = NotificationPreferences(nil)
    @State private var runner = ActionRunner()
    /// As preferências carregadas já viraram o rascunho (na primeira carga ou num "Tentar novamente" depois de erro).
    @State private var applied = false

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { value in
                    content.onAppear {
                        if !applied {
                            apply(value)
                            applied = true
                        }
                    }
                }
            } else {
                OLoadingView()
            }
        }
        .navigationTitle("Notificações")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if draft != original {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Descartar") { draft = original }
                        .foregroundStyle(Color.oTextMuted)
                        .accessibilityHint("Desfaz as alterações das preferências")
                }
            }
        }
        .task {
            if loader == nil {
                let service = AccountProfileService(client: session.client)
                let l = Loader { try await service.preferences() }
                loader = l
                await l.load()
                if let value = l.value {
                    apply(value)
                    applied = true
                }
            }
        }
    }

    private var content: some View {
        AcctScroll {
            ProfPushCard()
            ForEach(NotificationPreferences.rows(odsign: session.me?.flag("odsign") == true)) { row in
                ProfNotificationRowCard(row: row, draft: $draft)
            }
            ProfWhatsAppCard()
        }
        .refreshable {
            await loader?.load()
            if draft == original { apply(loader?.value) }
        }
        .safeAreaInset(edge: .bottom) {
            if draft != original {
                HStack {
                    OButton("Salvar preferências", icon: .check, size: .large, fullWidth: true, isLoading: runner.isRunning) {
                        Task { await save() }
                    }
                    .accessibilityIdentifier("profile.notifications.save")
                }
                .padding(.horizontal, OSpace.page)
                .padding(.vertical, OSpace.md)
                .background(Color.oBackground.shadow(.drop(color: .black.opacity(0.08), radius: 8, y: -2)))
            }
        }
    }

    private func apply(_ prefs: AccountPreferences?) {
        guard let prefs else { return }
        original = NotificationPreferences(prefs.notificationPrefs)
        draft = original
    }

    private func save() async {
        let service = AccountProfileService(client: session.client)
        let json = draft.json
        var saved: AccountPreferences?
        let ok = await runner.acctPerform(toasts, success: "Preferências de notificação salvas.") { _ in
            saved = try await service.updatePreferences(notificationPrefs: json)
        }
        if ok, let saved {
            loader?.set(saved)
            apply(saved)
            await session.refresh()
        }
    }
}

/// Situação da permissão do iOS para as notificações deste iPhone.
private struct ProfPushCard: View {
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL
    @State private var push = PushCoordinator.shared

    var body: some View {
        OSectionCard("Celular", icon: .mobile) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                status
                AcctFootnote("A opção \"Receber no celular\" envia o aviso como notificação neste iPhone. Ele só sai quando o aviso também vai para a área de notificações.")
            }
        }
        .task { await push.refreshAuthorization() }
    }

    @ViewBuilder
    private var status: some View {
        switch push.authorization {
        case .authorized, .provisional, .ephemeral:
            OBanner("Notificações permitidas neste iPhone.", tone: .success)
        case .denied:
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OBanner("As notificações do Orvya estão desligadas nos Ajustes do iPhone.", tone: .warning, icon: .bellSlash)
                OButton("Abrir os Ajustes", icon: .cog, variant: .secondary, size: .small) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        default:
            VStack(alignment: .leading, spacing: OSpace.sm) {
                Text("Permita as notificações para receber os avisos do Orvya neste iPhone.")
                    .font(.oSubheadline).foregroundStyle(Color.oText)
                OButton("Permitir notificações", icon: .bell, size: .small) {
                    Task {
                        let granted = await PushCoordinator.shared.requestAuthorization()
                        if granted { toasts.success("Notificações permitidas neste iPhone.") }
                    }
                }
                .accessibilityIdentifier("profile.pushAuthorize")
            }
        }
    }
}

/// Uma linha das preferências: opções em rádio (como o web) e, quando cabe, "Receber no celular".
private struct ProfNotificationRowCard: View {
    let row: NotificationPreferences.Row
    @Binding var draft: NotificationPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label).font(.oHeadline).foregroundStyle(Color.oText).accessibilityAddTraits(.isHeader)
                if let hint = row.hint {
                    Text(hint).font(.oFootnote).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach(row.options, id: \.value) { option in
                    ProfRadio(title: option.label, isOn: draft.value(of: row) == option.value) {
                        draft.set(option.value, for: row)
                    }
                }
            }
            if row.id == "movements" { movementsScope }
            if row.pushKeys != nil { pushToggle }
        }
        .oCard()
    }

    private var movementsScope: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Além dos meus processos, incluir:").font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted)
            OCheckbox(title: "Processos que sou envolvido",
                      isOn: Binding(get: { draft.movementsInvolved }, set: { draft.setMovementsScope(involved: $0) }))
            OCheckbox(title: "Todos os processos públicos do escritório",
                      isOn: Binding(get: { draft.movementsAllPublic }, set: { draft.setMovementsScope(allPublic: $0) }))
        }
    }

    private var pushToggle: some View {
        VStack(spacing: 0) {
            ODivider()
            Toggle(isOn: Binding(get: { draft.pushOn(row) }, set: { draft.setPush($0, for: row) })) {
                HStack(spacing: OSpace.sm) {
                    IconView(.mobile, size: 16).foregroundStyle(Color.oTextMuted)
                    Text("Receber no celular").font(.oCallout).foregroundStyle(Color.oText)
                }
            }
            .tint(Color.oPrimary)
            .disabled(draft.pushDisabled(row))
            .padding(.top, OSpace.sm)
            .accessibilityLabel("\(row.label): receber no celular")
            .accessibilityIdentifier("profile.push.\(row.id)")
        }
    }
}

/// Opção em rádio (círculo azul preenchido na escolhida).
struct ProfRadio: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle().strokeBorder(isOn ? Color.oPrimary : Color.oBorder, lineWidth: 1.5)
                    if isOn { Circle().fill(Color.oPrimary).frame(width: 10, height: 10) }
                }
                .frame(width: 20, height: 20)
                .padding(.top, 1)
                Text(title).font(.oCallout).foregroundStyle(Color.oText).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// Avisos pelo WhatsApp do Orvya (com `features.whatsappNotices` e o canal disponível). Cada chave grava na hora.
private struct ProfWhatsAppCard: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var consent: WhatsAppConsent?
    @State private var runner = ActionRunner()

    var body: some View {
        Group {
            if session.me?.flag("whatsappNotices") == true, let c = consent, c.available {
                OSectionCard("WhatsApp do Orvya", icon: .whatsapp) {
                    VStack(alignment: .leading, spacing: OSpace.sm) {
                        if !c.hasPhone {
                            OBanner("Informe o seu celular em Identificação para receber pelo WhatsApp.", tone: .warning)
                        }
                        OToggleRow(c.accountText?.label ?? "Avisos da conta", subtitle: c.accountText?.text,
                                   isOn: Binding(get: { c.account == true }, set: { v in Task { await change(account: v) } }))
                            .disabled(!c.hasPhone || runner.isRunning)
                        ODivider()
                        OToggleRow(c.marketingText?.label ?? "Novidades e ofertas", subtitle: c.marketingText?.text,
                                   isOn: Binding(get: { c.marketing == true }, set: { v in Task { await change(marketing: v) } }))
                            .disabled(!c.hasPhone || runner.isRunning)
                        AcctFootnote("Avisos pelo WhatsApp oficial do Orvya\(c.phone.map { " no seu celular \($0)" } ?? ""). Para parar, desligue aqui ou responda PARAR na conversa.")
                    }
                }
            }
        }
        .task {
            guard session.me?.flag("whatsappNotices") == true else { return }
            consent = try? await AccountProfileService(client: session.client).whatsApp()
        }
    }

    private func change(account: Bool? = nil, marketing: Bool? = nil) async {
        let message: String
        if let account {
            message = account ? "Pronto: os avisos da conta vão chegar no seu WhatsApp." : "Avisos da conta pelo WhatsApp desligados."
        } else {
            message = marketing == true ? "Pronto: você vai receber novidades e dicas no WhatsApp." : "Novidades pelo WhatsApp desligadas."
        }
        let service = AccountProfileService(client: session.client)
        var updated: WhatsAppConsent?
        let ok = await runner.acctPerform(toasts, success: message) { _ in
            updated = try await service.updateWhatsApp(account: account, marketing: marketing)
        }
        if ok, let updated { consent = updated }
    }
}
