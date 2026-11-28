import Foundation
#if canImport(Security)
import Security
#endif

/// Cookies que o backend usa para a sessão: `orvya_sid` (opaco, 256 bits; o banco guarda só o sha256) e
/// `orvya_csrf` (double-submit, repetido no header `X-CSRF-Token`).
public struct SessionCredentials: Codable, Sendable, Equatable {
    public var sessionToken: String?
    public var csrfToken: String?
    /// Expiração informada pelo cookie (sessão "lembrar de mim": 30 dias). Nil = cookie de sessão do navegador.
    public var sessionExpiresAt: Date?

    public init(sessionToken: String? = nil, csrfToken: String? = nil, sessionExpiresAt: Date? = nil) {
        self.sessionToken = sessionToken
        self.csrfToken = csrfToken
        self.sessionExpiresAt = sessionExpiresAt
    }

    public static let empty = SessionCredentials()
}

/// Onde as credenciais ficam guardadas entre aberturas do app.
public protocol CredentialStore: Sendable {
    func load() -> SessionCredentials
    func save(_ credentials: SessionCredentials)
    func clear()
}

/// Para testes e para o Linux (testes de integração no CI).
public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: SessionCredentials

    public init(_ initial: SessionCredentials = .empty) { value = initial }

    public func load() -> SessionCredentials {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    public func save(_ credentials: SessionCredentials) {
        lock.lock()
        defer { lock.unlock() }
        value = credentials
    }

    public func clear() { save(.empty) }
}

#if canImport(Security)
/// Keychain do iOS: item genérico só deste aparelho, disponível após o primeiro desbloqueio (para o app atualizar
/// dados ao abrir por uma notificação), sem sincronizar com o iCloud nem ir para backups de outro aparelho.
public final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    private let service: String
    private let account: String
    private let accessGroup: String?

    public init(service: String = "net.orvya.ios.session", account: String = "default", accessGroup: String? = nil) {
        self.service = service
        self.account = account
        self.accessGroup = accessGroup
    }

    private var baseQuery: [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        return q
    }

    public func load() -> SessionCredentials {
        var q = baseQuery
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let creds = try? JSONDecoder().decode(SessionCredentials.self, from: data) else { return .empty }
        return creds
    }

    public func save(_ credentials: SessionCredentials) {
        guard credentials != .empty else { clear(); return }
        guard let data = try? JSONEncoder().encode(credentials) else { return }
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery
            attrs.forEach { add[$0.key] = $0.value }
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    public func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}
#endif
