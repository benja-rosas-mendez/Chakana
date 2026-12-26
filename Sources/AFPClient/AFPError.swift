import Foundation

public enum AFPError: Error, LocalizedError, Equatable {
    case network(String)
    case timeout
    case disconnected
    case malformedReply(String)
    case unsupportedVersion([String])
    case srpUnavailable(offered: [String])
    case unknownSRPGroup
    case wrongCredentials
    case unknownUser(String)
    case serverNotAuthenticated
    case notFound(String)
    case alreadyExists(String)
    case nameTooLong(String)
    case shortTransfer(expected: UInt64, actual: UInt64)
    case verificationFailed
    case cancelled
    case server(code: Int32)

    static let objectExists: Int32 = -5017
    static let objectNotFound: Int32 = -5018
    static let eof: Int32 = -5009
    static let authContinue: Int32 = -5001

    public var errorDescription: String? {
        switch self {
        case .network(let m):
            return localized("Network error: \(m)", es: "Error de red: \(m)")
        case .timeout:
            return localized("The server did not respond in time.", es: "El servidor no respondió a tiempo.")
        case .disconnected:
            return localized("The server closed the connection.", es: "El servidor cerró la conexión.")
        case .malformedReply(let m):
            return localized("Invalid reply from the server: \(m)", es: "Respuesta no válida del servidor: \(m)")
        case .unsupportedVersion(let versions):
            let list = versions.joined(separator: ", ")
            return localized("Unsupported AFP versions: \(list)", es: "Versiones AFP no compatibles: \(list)")
        case .srpUnavailable(let offered):
            let list = offered.joined(separator: ", ")
            return localized("The server does not offer SRP sign-in (it offers: \(list)).",
                             es: "El servidor no ofrece el inicio de sesión SRP (ofrece: \(list)).")
        case .unknownSRPGroup:
            return localized("The server proposed unknown SRP parameters.",
                             es: "El servidor propuso parámetros SRP desconocidos.")
        case .wrongCredentials:
            return localized("Wrong user name or password.", es: "Usuario o contraseña incorrectos.")
        case .unknownUser(let name):
            return localized("The Time Capsule has no user named \"\(name)\". If it is protected with a disk or device password, use the user name \"mac\".",
                             es: "El Time Capsule no tiene un usuario llamado \"\(name)\". Si está protegido con una contraseña de disco o de dispositivo, usa el usuario \"mac\".")
        case .serverNotAuthenticated:
            return localized("The server could not prove it knows the password. Connection canceled.",
                             es: "El servidor no pudo demostrar que conoce la contraseña. Conexión cancelada.")
        case .notFound(let p):
            return localized("Not found: \(p)", es: "No existe: \(p)")
        case .alreadyExists(let p):
            return localized("Already exists and will not be overwritten: \(p)",
                             es: "Ya existe y no se sobrescribe: \(p)")
        case .nameTooLong(let n):
            return localized("Name too long: \(n)", es: "Nombre demasiado largo: \(n)")
        case .shortTransfer(let e, let a):
            return localized("Incomplete copy: expected \(e) bytes, got \(a).",
                             es: "Copia incompleta: se esperaban \(e) bytes y hay \(a).")
        case .verificationFailed:
            return localized("Verification failed: the data read back does not match.",
                             es: "La verificación falló: los datos leídos no coinciden.")
        case .cancelled:
            return localized("Canceled.", es: "Cancelado.")
        case .server(let code):
            guard let name = Self.names[code] else { return "AFP error \(code)" }
            return localized("AFP error \(code): \(name.en)", es: "Error AFP \(code): \(name.es)")
        }
    }

    private static let names: [Int32: (en: String, es: String)] = [
        -5000: ("access denied", "acceso denegado"),
        -5006: ("file is in use", "el archivo está en uso"),
        -5007: ("folder is not empty", "la carpeta no está vacía"),
        -5008: ("disk full", "disco lleno"),
        -5010: ("file is in use", "el archivo está en uso"),
        -5014: ("internal server error", "error interno del servidor"),
        -5019: ("invalid parameter", "parámetro no válido"),
        -5023: ("user not authenticated", "usuario no autenticado"),
        -5024: ("operation not supported", "operación no admitida"),
        -5031: ("volume is locked", "volumen bloqueado"),
        -5032: ("item is locked", "objeto bloqueado"),
    ]

    public static func == (a: AFPError, b: AFPError) -> Bool { a.errorDescription == b.errorDescription }
}
