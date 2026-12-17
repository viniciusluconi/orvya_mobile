import OrvyaKit
import SwiftUI
import UIKit

/// Meu perfil › Agenda: fuso horário (`PUT /me/preferences`) e a agenda no seu calendário (feed iCal pessoal:
/// Apple Calendar, Google Agenda e Outlook), como a aba Agenda do web.
struct ProfCalendarScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL

    @State private var selected = ""
    @State private var runner = ActionRunner()
    @State private var feed: LoadState<ActivityIcalFeed> = .idle
    @State private var showGoogleSteps = false

    var body: some View {
        let current = session.me?.preferences?.timezone ?? "America/Sao_Paulo"
        AcctScroll {
            OSectionCard("Fuso horário", icon: .globe) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    OSelectField(nil, selection: $selected, options: TimeZoneOptions.options(including: current).map { ($0.value, $0.label) })
                        .accessibilityIdentifier("profile.timezone")
                    AcctFootnote("As datas e horas da agenda aparecem neste fuso.")
                    HStack {
                        Spacer()
                        OButton("Salvar", icon: .check, isLoading: runner.isRunning) { Task { await saveTimeZone() } }
                            .disabled(selected.isEmpty || selected == current)
                    }
                }
            }
            if session.me?.impersonation == nil {
                OSectionCard("Agenda no seu calendário", icon: .calendarAlt) { icalContent }
            }
        }
        .navigationTitle("Agenda")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if selected.isEmpty { selected = current } }
        .task { if case .idle = feed { await loadFeed() } }
        .sheet(isPresented: $showGoogleSteps) { ProfGoogleCalendarSteps() }
    }

    @ViewBuilder
    private var icalContent: some View {
        switch feed {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity)
        case let .failed(error):
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OBanner((error as? APIError)?.userMessage ?? APIError.genericMessage, tone: .danger)
                OButton("Tentar novamente", variant: .ghost, size: .small) { Task { await loadFeed() } }
            }
        case let .loaded(f):
            VStack(alignment: .leading, spacing: OSpace.md) {
                Text("Assine a sua agenda do Orvya no calendário do celular ou do computador. Os compromissos chegam sozinhos, sem precisar exportar.")
                    .font(.oSubheadline).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                OButton("Adicionar ao Apple Calendar", icon: .calendarPlus, fullWidth: true) {
                    if let url = URL(string: f.webcalUrl) { openURL(url) }
                }
                .accessibilityIdentifier("profile.ical.apple")
                OButton("Adicionar ao Outlook", icon: .externalLink, variant: .secondary, fullWidth: true) {
                    if let url = Self.outlookURL(f.url) { openURL(url) }
                }
                OButton("Google Agenda: copiar link", icon: .copy, variant: .secondary, fullWidth: true) {
                    UIPasteboard.general.string = f.url
                    toasts.success("Link da agenda copiado.")
                    showGoogleSteps = true
                }
                .accessibilityIdentifier("profile.ical.copy")
                OBanner("Não compartilhe este link: quem o tiver vê seus compromissos.", tone: .neutral, icon: .lock)
            }
        }
    }

    private func loadFeed() async {
        feed = .loading
        do {
            feed = .loaded(try await ActivitiesService(client: session.client).icalFeed())
        } catch {
            feed = .failed(error)
        }
    }

    private func saveTimeZone() async {
        let service = AccountProfileService(client: session.client)
        let tz = selected
        let ok = await runner.acctPerform(toasts, success: "Fuso horário atualizado.") { _ in
            _ = try await service.updatePreferences(timezone: tz)
        }
        if ok { await session.refresh() }
    }

    static func outlookURL(_ feed: String) -> URL? {
        var c = URLComponents(string: "https://outlook.live.com/calendar/0/addfromweb")
        c?.queryItems = [URLQueryItem(name: "url", value: feed), URLQueryItem(name: "name", value: "Agenda Orvya")]
        return c?.url
    }

    /// "São Paulo" a partir do fuso gravado (rótulo curto das linhas de Meu perfil).
    static func timeZoneShort(_ tz: String?) -> String {
        let value = tz ?? "America/Sao_Paulo"
        return TimeZoneOptions.all.first { $0.value == value }?.label.components(separatedBy: ",").first ?? value
    }
}

/// Passo a passo do Google Agenda (o link já está copiado).
private struct ProfGoogleCalendarSteps: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private let steps = [
        "O link da sua agenda já foi copiado.",
        "Abra o Google Agenda no computador (calendar.google.com).",
        "No menu lateral, ao lado de Outras agendas, clique em + e escolha Do URL.",
        "Cole o link e clique em Adicionar agenda.",
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: OSpace.md) {
                            Text("\(index + 1)")
                                .font(.oFootnoteMedium)
                                .foregroundStyle(Color.oPrimaryText)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(Color.oPrimarySoft))
                            Text(step).font(.oCallout).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    OButton("Abrir o Google Agenda", icon: .externalLink, variant: .secondary) {
                        if let url = URL(string: "https://calendar.google.com/calendar/u/0/r/settings/addbyurl") { openURL(url) }
                    }
                }
                .padding(OSpace.page)
            }
            .oScreenBackground()
            .navigationTitle("Google Agenda")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Entendi") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Privacidade

/// Meu perfil › Privacidade: medição de anúncios (`GET/PUT /me/privacy`).
struct ProfPrivacyScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var loader: Loader<PrivacySettings>?
    @State private var runner = ActionRunner()
    @State private var page: AcctWebPage?

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { p in content(p) }
            } else {
                OLoadingView()
            }
        }
        .navigationTitle("Privacidade")
        .navigationBarTitleDisplayMode(.inline)
        .acctSafariSheet($page)
        .task {
            if loader == nil {
                let service = AccountProfileService(client: session.client)
                loader = Loader { try await service.privacy() }
            }
        }
    }

    private func content(_ p: PrivacySettings) -> some View {
        AcctScroll {
            OSectionCard("Medição de anúncios", icon: .shieldCheck) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    Text("O Orvya mede, sem cookie e sem pixel, quais campanhas trazem escritórios: guarda a origem do link pelo qual você chegou e, quando a medição estiver ligada, informa às plataformas de anúncio (Google, Meta e Microsoft) eventos como o cadastro e o pagamento, com o e-mail e o celular transformados em código irreversível.")
                        .font(.oSubheadline).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                    OToggleRow("Não usar meus dados na medição de anúncios",
                               isOn: Binding(get: { p.adMeasurementOptOut }, set: { v in Task { await save(v) } }),
                               identifier: "profile.adOptOut")
                        .disabled(runner.isRunning)
                    if p.adMeasurementOptOut, let since = p.since {
                        AcctFootnote("Escolha registrada em \(BR.dateTime(since, timeZone: session.acctTimeZone)). Vale para os envios a partir de agora.")
                    }
                    OTextLink("Política de Privacidade", icon: .externalLink) {
                        if let url = URL(string: "https://orvya.net/privacidade") { page = AcctWebPage(url: url) }
                    }
                }
            }
        }
        .refreshable { await loader?.load() }
    }

    private func save(_ optOut: Bool) async {
        let service = AccountProfileService(client: session.client)
        var saved: PrivacySettings?
        let ok = await runner.acctPerform(toasts, success: optOut ? "Seus dados não serão usados na medição de anúncios." : "Escolha salva.") { _ in
            saved = try await service.updatePrivacy(adMeasurementOptOut: optOut)
        }
        if ok, let saved { loader?.set(saved) }
    }
}
