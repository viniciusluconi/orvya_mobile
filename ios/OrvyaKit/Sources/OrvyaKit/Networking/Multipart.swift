import Foundation

/// Corpo multipart/form-data. Campos repetidos seguem como `nome[]`, que o PHP lê como lista (como `multipartForm` do web).
public struct MultipartForm: Sendable {
    public struct Part: Sendable {
        public let name: String
        public let value: Data
        public let fileName: String?
        public let mimeType: String?
    }

    /// Limite total do envio, igual ao `UPLOAD_MAX_TOTAL_BYTES` do pacote shared (a folga cobre os delimitadores).
    public static let maxTotalBytes = 29 * 1024 * 1024
    /// Limite por arquivo (`UPLOAD_MAX_FILE_BYTES`) e de arquivos por envio (`UPLOAD_MAX_FILES`).
    public static let maxFileBytes = 25 * 1024 * 1024
    public static let maxFiles = 20

    public private(set) var parts: [Part] = []
    public let boundary: String

    public init(boundary: String = "OrvyaBoundary-\(UUID().uuidString)") {
        self.boundary = boundary
    }

    public mutating func add(_ name: String, _ value: String?) {
        guard let value else { return }
        parts.append(Part(name: name, value: Data(value.utf8), fileName: nil, mimeType: nil))
    }

    public mutating func addFile(_ name: String, data: Data, fileName: String, mimeType: String) {
        parts.append(Part(name: name, value: data, fileName: fileName, mimeType: mimeType))
    }

    public var payloadBytes: Int { parts.reduce(0) { $0 + $1.value.count } }

    public var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    public func encoded() -> Data {
        var counts: [String: Int] = [:]
        for p in parts { counts[p.name, default: 0] += 1 }
        var out = Data()
        for p in parts {
            let name = (counts[p.name] ?? 0) > 1 && !p.name.hasSuffix("]") ? p.name + "[]" : p.name
            out.append(Data("--\(boundary)\r\n".utf8))
            var disposition = "Content-Disposition: form-data; name=\"\(Self.escape(name))\""
            if let f = p.fileName { disposition += "; filename=\"\(Self.escape(f))\"" }
            out.append(Data((disposition + "\r\n").utf8))
            if let m = p.mimeType { out.append(Data("Content-Type: \(m)\r\n".utf8)) }
            out.append(Data("\r\n".utf8))
            out.append(p.value)
            out.append(Data("\r\n".utf8))
        }
        out.append(Data("--\(boundary)--\r\n".utf8))
        return out
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "%22")
            .replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
    }

    /// Tipo MIME pela extensão (os uploads do Orvya conferem o conteúdo no servidor).
    public static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "pdf": "application/pdf"
        case "jpg", "jpeg": "image/jpeg"
        case "png": "image/png"
        case "heic": "image/heic"
        case "webp": "image/webp"
        case "gif": "image/gif"
        case "doc": "application/msword"
        case "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case "xls": "application/vnd.ms-excel"
        case "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        case "odt": "application/vnd.oasis.opendocument.text"
        case "txt": "text/plain"
        case "csv": "text/csv"
        case "json": "application/json"
        case "rtf": "application/rtf"
        case "zip": "application/zip"
        case "mp3": "audio/mpeg"
        case "m4a": "audio/mp4"
        case "mp4": "video/mp4"
        case "mov": "video/quicktime"
        default: "application/octet-stream"
        }
    }
}
