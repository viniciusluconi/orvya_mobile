import OrvyaKit
import SwiftUI

/// Quem vê as boas-vindas pela OAB: fora de impersonação, num escritório que edita, com a busca automática no plano
/// (a regra do `useWelcomeOabAllowed` do web) e com as boas-vindas pendentes (`user.welcomeOabPending`).
enum OnboardingOabGate {
    @MainActor
    static func pending(_ session: SessionStore) -> Bool {
        guard let me = session.me, me.impersonation == nil, me.tenant != nil, !me.isReadOnly,
              me.user.welcomeOabPending == true, me.feature("lawsuitSearch"),
              session.member?.can(.recordsCreate) == true else { return false }
        return true
    }

    private static func key(_ userId: String) -> String { "welcomeOab.autoShown.\(userId)" }

    /// A folha abre sozinha só no primeiro acesso desta pessoa neste aparelho.
    @MainActor
    static func shouldAutoOpen(_ session: SessionStore) -> Bool {
        guard !AppEnvironment.shared.isUITesting, pending(session), let id = session.me?.user.id else { return false }
        return !UserDefaults.standard.bool(forKey: key(id))
    }

    static func markShown(userId: String) {
        UserDefaults.standard.set(true, forKey: key(userId))
    }
}

/// Boas-vindas pela OAB (o modal `WelcomeOabHost` do web): a pessoa informa a OAB e o Orvya traz os processos em que ela
/// atua, já com o monitoramento, numa busca em segundo plano. "Não tenho OAB" encerra as boas-vindas em todos os
/// aparelhos; "Agora não" só fecha.
struct OnboardingOabSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var number = ""
    @State private var uf = ""
    @State private var numberError: String?
    @State private var ufError: String?
    @State private var busy: Busy?

    private enum Busy { case start, decline }

    init() {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.xl) {
                    header
                    fields
                    Text("Os processos já cadastrados não se repetem, e o monitoramento vai até o limite do seu plano.")
                        .font(.oFootnote).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
                    actions
                }
                .padding(OSpace.page)
                .oReadableWidth(560)
            }
            .scrollDismissesKeyboard(.interactively)
            .oScreenBackground()
            .navigationTitle("Boas-vindas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                        .foregroundStyle(Color.oTextMuted)
                        .disabled(busy != nil)
                }
            }
        }
        .interactiveDismissDisabled(busy != nil)
        .presentationDetents([.large])
        .onAppear {
            if let id = session.me?.user.id { OnboardingOabGate.markShown(userId: id) }
        }
        .accessibilityIdentifier("welcomeOab")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            IconTile(icon: .gavel, tone: .primary, size: 52)
            Text("Que bom ter você no Orvya!").font(.oTitle).foregroundStyle(Color.oText)
            Text("Informe sua OAB e nós trazemos os processos em que você atua, já com o monitoramento.")
                .font(.oCallout).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
            Text("A busca roda em segundo plano: você pode seguir usando o Orvya enquanto ela acontece.")
                .font(.oSubheadline).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var fields: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            OTextField("Número da OAB", text: $number, placeholder: "Ex.: 123456", required: true, error: numberError,
                       keyboard: .asciiCapable, autocapitalization: .characters, identifier: "welcomeOab.numero")
                .onChange(of: number) { _, v in
                    numberError = nil
                    if v.count > 12 { number = String(v.prefix(12)) }
                }
            OSelectField("Estado (UF)", selection: $uf, options: AcctUF.options, required: true, error: ufError, placeholder: "UF")
                .frame(width: 116)
                .onChange(of: uf) { _, _ in ufError = nil }
                .accessibilityIdentifier("welcomeOab.uf")
        }
    }

    private var actions: some View {
        VStack(spacing: OSpace.sm) {
            OButton("Buscar meus processos", icon: .search, size: .large, fullWidth: true, isLoading: busy == .start) {
                Task { await start() }
            }
            .disabled(busy != nil)
            .accessibilityIdentifier("welcomeOab.buscar")
            HStack {
                OButton("Agora não", variant: .cancel) { dismiss() }
                    .disabled(busy != nil)
                    .accessibilityIdentifier("welcomeOab.depois")
                Spacer()
                OButton("Não tenho OAB", variant: .ghost, isLoading: busy == .decline) { Task { await decline() } }
                    .disabled(busy != nil)
                    .accessibilityIdentifier("welcomeOab.semOab")
            }
        }
    }

    private func start() async {
        guard busy == nil else { return }
        let normalized = WelcomeOab.normalize(number)
        numberError = normalized == nil ? WelcomeOab.numberError : nil
        ufError = uf.isEmpty ? WelcomeOab.ufError : nil
        guard let normalized, !uf.isEmpty else { return }
        busy = .start
        defer { busy = nil }
        do {
            try await LawsuitSearchService(client: session.client).startWelcomeOab(number: normalized, uf: uf)
            toasts.success("Busca iniciada. Seus processos serão adicionados automaticamente.")
            ChangeFeed.shared.bump(.lawsuitSearches)
            await session.refresh()
            dismiss()
        } catch let e as APIError {
            if let m = e.fieldMessages["oabNumber"] { numberError = m }
            if let m = e.fieldMessages["oabUf"] { ufError = m }
            if e.fieldMessages.isEmpty { toasts.error(e.userMessage) }
        } catch {
            toasts.error(error)
        }
    }

    private func decline() async {
        guard busy == nil else { return }
        busy = .decline
        defer { busy = nil }
        do {
            try await LawsuitSearchService(client: session.client).declineWelcomeOab()
            toasts.success("Tudo bem! Quando quiser, busque seus processos no Monitor de buscas.")
            await session.refresh()
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}
