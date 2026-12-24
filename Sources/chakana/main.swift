import AFPClient
import Foundation

let usage = """
    Uso: chakana <orden> <servidor> [argumentos] [opciones]

      info   <ip>                              Identifica el servidor (no pide contraseña)
      vols   <ip>                              Muestra los volúmenes
      ls     <ip> <volumen> [ruta]             Lista una carpeta
      get    <ip> <volumen> <ruta> <destino>   Copia un archivo a la Mac
      put    <ip> <volumen> <archivo> <carpeta>  Copia un archivo al servidor
      probar <ip> <volumen> [carpeta]          Sube un archivo de prueba, lo baja, lo compara y lo borra

    Opciones:
      --usuario <nombre>   Por defecto: admin
      --puerto <n>         Por defecto: 548
      --mb <n>             Tamaño del archivo de "probar" (por defecto: 100)
      --ventana <n>        Peticiones simultáneas (por defecto: 4)
      --bloque <KB>        Tamaño de bloque (por defecto: 1024)
      --sin-verificar      No relee lo subido para compararlo

    Nunca sobrescribe archivos. La contraseña se pide al conectar y no se guarda.
    """

struct UsageError: Error {}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func readPassword() -> String {
    if let value = ProcessInfo.processInfo.environment["CHAKANA_PASSWORD"] { return value }
    guard let raw = getpass("Contraseña: ") else { fail("No se pudo leer la contraseña.") }
    return String(cString: raw)
}

func megabytes(_ bytes: UInt64) -> String { String(format: "%.1f MB", Double(bytes) / 1e6) }

@discardableResult
func timed<T>(_ label: String, bytes: UInt64, _ body: () throws -> T) rethrows -> T {
    let start = DispatchTime.now().uptimeNanoseconds
    let result = try body()
    let seconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
    print("\(label): \(megabytes(bytes)) en \(String(format: "%.1f s, %.1f MB/s", seconds, Double(bytes) / 1e6 / seconds))")
    return result
}

func run() throws {
    var positional: [String] = []
    var user = "admin", port: UInt16 = 548, testMB = 100
    var options = TransferOptions()
    var arguments = CommandLine.arguments.dropFirst()

    func value() throws -> String {
        guard let next = arguments.popFirst() else { throw UsageError() }
        return next
    }
    func number(_ range: ClosedRange<Int>) throws -> Int {
        guard let n = Int(try value()), range.contains(n) else { throw UsageError() }
        return n
    }
    while let argument = arguments.popFirst() {
        switch argument {
        case "--usuario": user = try value()
        case "--puerto": port = UInt16(try number(1...65535))
        case "--mb": testMB = try number(1...10_000)
        case "--ventana": options.window = try number(1...64)
        case "--bloque": options.blockSize = try number(4...16_384) * 1024
        case "--sin-verificar": options.verify = false
        case let other where other.hasPrefix("--"): throw UsageError()
        default: positional.append(argument)
        }
    }
    guard positional.count >= 2 else { throw UsageError() }
    let command = positional[0], host = positional[1], rest = Array(positional.dropFirst(2))
    let expected: ClosedRange<Int>
    switch command {
    case "info", "vols": expected = 0...0
    case "ls", "probar": expected = 1...2
    case "get", "put": expected = 3...3
    default: throw UsageError()
    }
    guard expected.contains(rest.count) else { throw UsageError() }

    if command == "info" {
        let info = try AFPSession.serverInfo(host: host, port: port)
        print("Nombre:   \(info.name)")
        print("Modelo:   \(info.machineType)")
        print("AFP:      \(info.afpVersions.joined(separator: ", "))")
        print("Acceso:   \(info.loginMethods.joined(separator: ", "))")
        print(info.loginMethods.contains("SRP") ? "Compatible con Chakana." : "No ofrece SRP: Chakana no podrá entrar.")
        return
    }

    let session = try AFPSession(host: host, port: port, username: user, password: readPassword())
    if command == "vols" {
        for name in try session.volumeNames() {
            let v = try session.openVolume(name)
            print("\(name)\t\(megabytes(v.bytesFree)) libres de \(megabytes(v.bytesTotal))\(v.isReadOnly ? " (solo lectura)" : "")")
        }
        return
    }

    let volume = try session.openVolume(rest[0])
    func folder(_ path: String) throws -> UInt32 {
        guard let entry = try session.resolve(volume, path: path) else { return AFPSession.rootDirectory }
        guard entry.isDirectory else { fail("No es una carpeta: \(path)") }
        return entry.id
    }

    switch command {
    case "ls":
        let entries = try session.list(volume, directory: folder(rest.count > 1 ? rest[1] : ""))
        for e in entries.sorted(by: { ($0.isDirectory ? 0 : 1, $0.name) < ($1.isDirectory ? 0 : 1, $1.name) }) {
            print("\(e.isDirectory ? "<DIR>" : megabytes(e.size))\t\(e.name)")
        }
        print("\(entries.count) elementos")

    case "get":
        guard let file = try session.resolve(volume, path: rest[1]), !file.isDirectory else {
            fail("No es un archivo: \(rest[1])")
        }
        let parent = try folder((rest[1] as NSString).deletingLastPathComponent)
        var target = URL(fileURLWithPath: rest[2])
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: target.path, isDirectory: &isFolder), isFolder.boolValue {
            target.appendPathComponent(file.name)
        }
        try timed("Bajada", bytes: file.size) {
            try session.download(volume, file: file, from: parent, to: target, options: options)
        }

    case "put":
        let source = URL(fileURLWithPath: rest[1])
        let size = try FileManager.default.attributesOfItem(atPath: source.path)[.size] as? UInt64 ?? 0
        try timed(options.verify ? "Subida y verificación" : "Subida", bytes: size) {
            try session.upload(source, to: volume, directory: folder(rest[2]),
                               name: source.lastPathComponent, options: options)
        }

    default: // probar
        let bytes = UInt64(testMB) * 1_000_000
        guard volume.bytesFree > bytes * 2 else { fail("No hay espacio suficiente para la prueba.") }
        let result = try session.selfTest(volume, directory: folder(rest.count > 1 ? rest[1] : ""),
                                          bytes: bytes, options: options)
        print(String(format: "Subida:  %.1f MB/s\nBajada:  %.1f MB/s", result.uploadMBps, result.downloadMBps))
        print("Los datos bajados son idénticos a los subidos. El archivo de prueba se borró.")
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
do { try run() } catch is UsageError { fail(usage) } catch { fail(error.localizedDescription) }
