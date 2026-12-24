import Foundation

public enum AFPError: Error, LocalizedError, Equatable {
    case network(String)
    case timeout
    case disconnected
    case malformedReply(String)
    case unsupportedServer(String)
    case wrongCredentials
    case serverNotAuthenticated
    case notFound(String)
    case alreadyExists(String)
    case nameTooLong(String)
    case shortTransfer(expected: UInt64, actual: UInt64)
    case server(code: Int32)

    static let objectExists: Int32 = -5017
    static let objectNotFound: Int32 = -5018
    static let eof: Int32 = -5009
    static let authContinue: Int32 = -5001

    public var errorDescription: String? {
        switch self {
        case .network(let m): return "Error de red: \(m)"
        case .timeout: return "El servidor no respondió a tiempo."
        case .disconnected: return "El servidor cerró la conexión."
        case .malformedReply(let m): return "Respuesta no válida del servidor: \(m)"
        case .unsupportedServer(let m): return "Servidor no compatible: \(m)"
        case .wrongCredentials: return "Usuario o contraseña incorrectos."
        case .serverNotAuthenticated:
            return "El servidor no pudo demostrar que conoce la contraseña. Conexión cancelada."
        case .notFound(let p): return "No existe: \(p)"
        case .alreadyExists(let p): return "Ya existe y no se sobrescribe: \(p)"
        case .nameTooLong(let n): return "Nombre demasiado largo: \(n)"
        case .shortTransfer(let e, let a): return "Copia incompleta: se esperaban \(e) bytes y hay \(a)."
        case .server(let code): return "Error AFP \(code)\(Self.names[code].map { ": \($0)" } ?? "")"
        }
    }

    private static let names: [Int32: String] = [
        -5000: "acceso denegado", -5006: "el archivo está en uso", -5008: "disco lleno",
        -5010: "el archivo está en uso", -5014: "error interno del servidor", -5019: "parámetro no válido",
        -5023: "usuario no autenticado", -5024: "operación no admitida", -5031: "volumen bloqueado",
        -5032: "objeto bloqueado",
    ]
}
