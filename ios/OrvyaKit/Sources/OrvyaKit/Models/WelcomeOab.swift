import Foundation

/// Boas-vindas pela OAB (`/lawsuit-monitors/welcome-oab`): no primeiro acesso, a pessoa informa a OAB e o Orvya traz os
/// processos em que ela atua, já com o monitoramento, numa busca em segundo plano. Mesmo fluxo do modal do web
/// (`WelcomeOabHost`).
public enum WelcomeOab {
    /// Número da OAB como o `oabNumberSchema` do shared: sem pontos, espaços, barras e hífens, em maiúsculas, com 2 a 8
    /// dígitos e uma letra opcional no fim (123456 ou 123456A). Nil quando não confere.
    public static func normalize(_ input: String) -> String? {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[.\s/-]"#, with: "", options: .regularExpression)
            .uppercased()
        return cleaned.range(of: #"^\d{2,8}[A-Z]?$"#, options: .regularExpression) != nil ? cleaned : nil
    }

    public static let numberError = "Informe o número da OAB (ex.: 123456 ou 123456A)."
    public static let ufError = "Selecione o estado."
}

/// Andamento da busca das boas-vindas (`GET /lawsuit-monitors/welcome-oab` → `search`).
public struct WelcomeOabProgress: Decodable, Sendable, Equatable {
    public let id: String
    public let status: String
    public let pending: Bool
    public let found: Int
    public let imported: Int
    public let monitored: Int?
    public let monitoringFull: Bool?
    public let failed: Int
    public let errorMessage: String?

    /// Ainda buscando ou importando.
    public var searching: Bool { pending || status == "QUEUED" || status == "RUNNING" }
}
