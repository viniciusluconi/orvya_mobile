import OrvyaKit
import SwiftUI

/// Boas-vindas pela OAB no iPhone (pedido do dono do produto em 03/12/2026, o modal do web): no primeiro acesso ao
/// escritório pelo app, a folha pede a OAB e o Orvya traz os processos em que a pessoa atua, já com o monitoramento, numa
/// busca em segundo plano. Abre sozinha uma vez por pessoa neste aparelho; enquanto as boas-vindas estão pendentes, o
/// Menu tem a linha "Buscar meus processos pela OAB". "Não tenho OAB" encerra as boas-vindas em todos os aparelhos.
enum WelcomeOabGate {
    /// Quem pode informar a OAB: fora de impersonação, num escritório que edita, com cadastro e a busca automática no
    /// plano (a mesma regra do `useWelcomeOabAllowed` do web), e com as boas-vindas pendentes.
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

struct WelcomeOabSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var number = ""
    @State private var uf = ""
    @State private var numberError: String?
    @State private var ufError: String?
    @State private var busy: Busy?
    @FocusState private var focused: Bool

    private enum Busy { case start, decline }

    private var service: LawsuitSearchService { LawsuitSearchService(client: session.client) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Informe sua OAB e nós trazemos os processos em que você atua, já com o monitoramento.")
                        Text("A busca roda em segundo plano: você pode seguir usando o Orvya enquanto ela acontece.")
                    }
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.graphite)

                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Número da OAB*").font(.orvya(.subheadline)).foregroundStyle(Color.graphite).accessibilityHidden(true)
                            TextField("Ex.: 123456", text: $number)
                                .font(.orvya(.body))
                                .keyboardType(.asciiCapable)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .focused($focused)
                                .onChange(of: number) { _, v in
                                    numberError = nil
                                    if v.count > 12 { number = String(v.prefix(12)) }
                                }
                                .orvyaFieldBackground(error: numberError != nil)
                                .accessibilityLabel("Número da OAB")
                                .accessibilityIdentifier("welcomeOab.numero")
                            FieldErrorText(message: numberError)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Estado (UF)*").font(.orvya(.subheadline)).foregroundStyle(Color.graphite).accessibilityHidden(true)
                            Menu {
                                Picker("Estado (UF)", selection: $uf) {
                                    ForEach(PublicationUF.all, id: \.self) { Text($0).tag($0) }
                                }
                            } label: {
                                HStack {
                                    Text(uf.isEmpty ? "UF" : uf)
                                        .foregroundStyle(uf.isEmpty ? Color.graphite : Color.orvyaInk)
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.orvya(.footnote))
                                        .foregroundStyle(Color.orvyaIcon)
                                }
                                .font(.orvya(.body))
                                .orvyaFieldBackground(error: ufError != nil)
                            }
                            .onChange(of: uf) { _, _ in ufError = nil }
                            .accessibilityLabel("Estado (UF)")
                            .accessibilityValue(uf.isEmpty ? "Não escolhido" : uf)
                            .accessibilityIdentifier("welcomeOab.uf")
                            FieldErrorText(message: ufError)
                        }
                        .frame(width: 112)
                    }

                    Text("Os processos já cadastrados não se repetem, e o monitoramento vai até o limite do seu plano.")
                        .font(.orvya(.footnote))
                        .foregroundStyle(Color.graphite)

                    VStack(spacing: 4) {
                        Button { Task { await start() } } label: {
                            if busy == .start { ProgressView().tint(.white) } else { Text("Buscar meus processos") }
                        }
                        .buttonStyle(.orvyaPrimary)
                        .disabled(busy != nil)
                        .accessibilityIdentifier("welcomeOab.buscar")
                        HStack {
                            Button("Agora não") { dismiss() }
                                .disabled(busy != nil)
                                .accessibilityIdentifier("welcomeOab.depois")
                            Spacer()
                            Button { Task { await decline() } } label: {
                                if busy == .decline { ProgressView() } else { Text("Não tenho OAB") }
                            }
                            .font(.orvya(.subheadline))
                            .disabled(busy != nil)
                            .accessibilityIdentifier("welcomeOab.semOab")
                        }
                        .font(.orvya(.body, weight: .medium))
                        .tint(Color.brandPrimary)
                        .frame(minHeight: 44)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, OrvyaLayout.margin)
                .padding(.vertical, 16)
            }
            .background(Color.orvyaCanvas)
            .navigationTitle("Que bom ter você no Orvya!")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton("Fechar") { dismiss() }.disabled(busy != nil)
                }
            }
            .interactiveDismissDisabled(busy != nil)
        }
        .presentationDetents([.large])
        .onAppear {
            if let id = session.me?.user.id { WelcomeOabGate.markShown(userId: id) }
        }
        .accessibilityIdentifier("welcomeOab")
    }

    private func start() async {
        guard busy == nil else { return }
        let normalized = WelcomeOab.normalize(number)
        numberError = normalized == nil ? WelcomeOab.numberError : nil
        ufError = uf.isEmpty ? WelcomeOab.ufError : nil
        guard let normalized, !uf.isEmpty else { return }
        focused = false
        busy = .start
        defer { busy = nil }
        do {
            try await service.startWelcomeOab(number: normalized, uf: uf)
            toasts.success("Busca iniciada. Seus processos serão adicionados automaticamente.")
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
            try await service.declineWelcomeOab()
            toasts.success("Tudo bem! Quando quiser, busque seus processos no Monitor de buscas.")
            await session.refresh()
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}
