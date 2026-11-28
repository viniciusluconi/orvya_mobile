import Foundation

// Tipos de apoio do grupo Platform (Portal do Cliente, ODSign e Super Admin): respostas que repassam dados de
// terceiros (ODSign, Asaas, Meta) ou que mudam de tipo conforme a origem (número ou texto).

/// Valor que chega ora como texto, ora como número ou booleano (contadores, valores e campos repassados do ODSign).
public struct PlatformText: Decodable, Sendable, Hashable, CustomStringConvertible {
    public let value: String

    public init(_ value: String) { self.value = value }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            value = s
        } else if let i = try? c.decode(Int64.self) {
            value = String(i)
        } else if let d = try? c.decode(Double.self) {
            value = d.rounded() == d && abs(d) < 1e15 ? String(Int64(d)) : String(d)
        } else if let b = try? c.decode(Bool.self) {
            value = b ? "true" : "false"
        } else {
            value = ""
        }
    }

    public var description: String { value }
    public var int: Int? { Int(value) ?? Double(value).map { Int($0) } }
    public var double: Double? { Double(value) }
}

/// Instante que nunca derruba a decodificação: datas repassadas do ODSign e do provedor de pagamentos podem vir em
/// formatos variados (ISO com fuso, sem milissegundos, só a data).
public struct PlatformInstant: Decodable, Sendable, Hashable {
    public let raw: String
    public let date: Date?

    public init(_ date: Date) {
        self.date = date
        raw = OrvyaJSON.formatInstant(date)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            raw = s
            date = OrvyaJSON.parseInstant(s)
        } else if let ms = try? c.decode(Double.self) {
            raw = String(ms)
            date = Date(timeIntervalSince1970: ms / 1000)
        } else {
            raw = ""
            date = nil
        }
    }
}

/// Referência curta `{ id, name }` (contato, escritório, usuário, responsável).
public struct PlatformRef: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String?

    public init(id: String, name: String?) {
        self.id = id
        self.name = name
    }
}

public extension KeyedDecodingContainer {
    /// Decodifica sem lançar: tipo diferente ou ausente vira `nil` (campos repassados de terceiros).
    func platformLoose<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
}

/// Codificação de corpo parcial em que `nil` some e `.null` desvincula (PATCH de vínculos).
public struct PlatformNullable<Value: Encodable & Sendable>: Encodable, Sendable {
    public let value: Value?

    public init(_ value: Value?) { self.value = value }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let value { try c.encode(value) } else { try c.encodeNil() }
    }
}

enum PlatformPath {
    /// Segmento de caminho seguro (ids vêm do servidor, mas o código de uma rota nunca deve quebrar a URL).
    static func segment(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? s
    }
}
