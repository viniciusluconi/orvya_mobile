import LocalAuthentication
import Observation
import SwiftUI

/// Bloqueio local do app por Face ID/Touch ID (ou o código do aparelho). Não substitui a sessão do servidor: a
/// autenticação e as permissões continuam no backend; o bloqueio só impede que outra pessoa veja o app aberto.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()
    private static let key = "orvya.appLock.enabled"

    var isEnabled: Bool = UserDefaults.standard.bool(forKey: AppLock.key) {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.key) }
    }

    private(set) var isLocked = false
    private var backgroundedAt: Date?

    var biometryName: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "código do iPhone"
        }
    }

    var isAvailable: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func lockOnLaunch() { if isEnabled { isLocked = true } }

    func didEnterBackground() { backgroundedAt = Date() }

    /// Volta do segundo plano: bloqueia depois de 1 minuto fora.
    func willEnterForeground() {
        guard isEnabled, let at = backgroundedAt, Date().timeIntervalSince(at) > 60 else { return }
        isLocked = true
    }

    func unlock() async {
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Cancelar"
        do {
            if try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Desbloquear o Orvya") { isLocked = false }
        } catch {
            // Continua bloqueado; a pessoa pode tentar de novo ou sair da conta.
        }
    }

    /// Liga pedindo a autenticação uma vez, para confirmar que funciona neste aparelho.
    func enable() async -> Bool {
        let ctx = LAContext()
        guard (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Ativar o bloqueio do Orvya")) == true else { return false }
        isEnabled = true
        return true
    }

    func reset() {
        isEnabled = false
        isLocked = false
    }
}

struct AppLockOverlay: View {
    @Environment(SessionStore.self) private var session
    let lock: AppLock

    var body: some View {
        if lock.isLocked {
            VStack(spacing: 24) {
                Image("Symbol").resizable().scaledToFit().frame(width: 64, height: 64).accessibilityHidden(true)
                Text("O Orvya está bloqueado").font(.orvya(.title3, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                Button("Desbloquear com \(lock.biometryName)") { Task { await lock.unlock() } }
                    .buttonStyle(.orvyaPrimary)
                    .padding(.horizontal, OrvyaLayout.margin)
                    .accessibilityIdentifier("applock.unlock")
                Button("Sair da conta") {
                    lock.reset()
                    Task { await session.logout() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.orvyaCanvas)
            .task { await lock.unlock() }
        }
    }
}

/// Ajuste em Meu perfil › Segurança.
struct AppLockToggle: View {
    @State private var lock = AppLock.shared
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        Toggle(isOn: Binding(get: { lock.isEnabled }, set: { on in
            if on {
                Task { if !(await lock.enable()) { toasts.error("Não foi possível ativar o bloqueio neste aparelho.") } }
            } else {
                lock.isEnabled = false
            }
        })) {
            VStack(alignment: .leading) {
                Text("Bloquear com \(lock.biometryName)")
                Text("Pede a autenticação do aparelho ao abrir o app.").font(.orvya(.caption)).foregroundStyle(.secondary)
            }
        }
        // Sem biometria nem código no aparelho, só não deixa ligar: quem já está com o bloqueio ligado ainda pode desligá-lo.
        .disabled(!lock.isAvailable && !lock.isEnabled)
        .accessibilityIdentifier("profile.appLock")
    }
}
