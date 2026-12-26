import AFPClient
import Foundation

let usage = localized("""
    Usage: chakana <command> <server> [arguments] [options]

      info    <ip>                               Identify the server (no password needed)
      volumes <ip>                               List the volumes
      ls      <ip> <volume> [path]               List a folder
      get     <ip> <volume> <path> <destination> Copy a file or folder to this Mac
      put     <ip> <volume> <path> <folder>      Copy a file or folder to the server
      rename  <ip> <volume> <path> <new-name>    Rename a file or folder (never replaces one)
      delete  <ip> <volume> <path> --yes         Permanently delete a file or folder (no Trash)
      test    <ip> <volume> [folder]             Upload a test file, download it, compare it, delete it
      cleanup <ip> <volume> [folder]             Delete files left by an interrupted Chakana copy or test

    Options:
      --user <name>      Default: mac
      --port <n>         Default: 548
      --mb <n>           Size of the "test" file (default: 100)
      --window <n>       Requests in flight (default: 4)
      --block-kb <n>     Block size in KB (default: 1024)
      --no-verify        Do not read uploads back to compare them

    Never overwrites files: existing ones are skipped (exit code 2).
    Only "delete" removes your files, and only with --yes.
    The password is asked for when connecting and is never stored.
    Set CHAKANA_LANG=es for Spanish.
    """, es: """
    Uso: chakana <orden> <servidor> [argumentos] [opciones]

      info    <ip>                               Identifica el servidor (no pide contraseña)
      volumes <ip>                               Muestra los volúmenes
      ls      <ip> <volumen> [ruta]              Lista una carpeta
      get     <ip> <volumen> <ruta> <destino>    Copia un archivo o carpeta a esta Mac
      put     <ip> <volumen> <ruta> <carpeta>    Copia un archivo o carpeta al servidor
      rename  <ip> <volumen> <ruta> <nombre>     Renombra un archivo o carpeta (nunca reemplaza otro)
      delete  <ip> <volumen> <ruta> --yes        Borra para siempre un archivo o carpeta (sin Papelera)
      test    <ip> <volumen> [carpeta]           Sube un archivo de prueba, lo baja, lo compara y lo borra
      cleanup <ip> <volumen> [carpeta]           Borra archivos que dejó una copia o prueba de Chakana interrumpida

    Opciones:
      --user <nombre>    Por defecto: mac
      --port <n>         Por defecto: 548
      --mb <n>           Tamaño del archivo de "test" (por defecto: 100)
      --window <n>       Peticiones simultáneas (por defecto: 4)
      --block-kb <n>     Tamaño de bloque en KB (por defecto: 1024)
      --no-verify        No relee lo subido para compararlo

    Nunca sobrescribe archivos: los que ya existen se omiten (código de salida 2).
    Solo "delete" borra tus archivos, y solo con --yes.
    La contraseña se pide al conectar y nunca se guarda.
    """)

struct UsageError: Error {}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func readPassword() -> String {
    if let value = ProcessInfo.processInfo.environment["CHAKANA_PASSWORD"] { return value }
    guard let raw = getpass(localized("Password: ", es: "Contraseña: ")) else {
        fail(localized("Could not read the password.", es: "No se pudo leer la contraseña."))
    }
    return String(cString: raw)
}

func megabytes(_ bytes: UInt64) -> String { String(format: "%.1f MB", Double(bytes) / 1e6) }

func timed<T>(_ label: String, bytes: UInt64, _ body: () throws -> T) rethrows -> T {
    let start = DispatchTime.now().uptimeNanoseconds
    let result = try body()
    let seconds = max(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9, 1e-6)
    let speed = String(format: "%.1f s, %.1f MB/s", seconds, Double(bytes) / 1e6 / seconds)
    print(localized("\(label): \(megabytes(bytes)) in \(speed)", es: "\(label): \(megabytes(bytes)) en \(speed)"))
    return result
}

/// Runs a copy and prints what it did. Exits with an error if anything was skipped.
func summarize(_ copy: () throws -> CopyProgress) throws {
    let start = DispatchTime.now().uptimeNanoseconds
    let progress = try copy()
    let seconds = max(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9, 1e-6)
    let copied = progress.filesDone - progress.skipped.count
    let speed = String(format: "%.1f s, %.1f MB/s", seconds, Double(progress.bytesCopied) / 1e6 / seconds)
    print(localized("\(max(copied, 0)) of \(progress.filesTotal) files copied, \(megabytes(progress.bytesCopied)) in \(speed)",
                    es: "\(max(copied, 0)) de \(progress.filesTotal) archivos copiados, \(megabytes(progress.bytesCopied)) en \(speed)"))
    guard !progress.skipped.isEmpty else { return }
    print(localized("Skipped, already there or not copyable:", es: "Omitidos, ya existían o no se pueden copiar:"))
    for name in progress.skipped { print("  \(name)") }
    exit(2)
}

func run() throws {
    var positional: [String] = []
    var user = "mac", port: UInt16 = 548, testMB = 100, confirmed = false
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
        case "--user": user = try value()
        case "--port": port = UInt16(try number(1...65535))
        case "--mb": testMB = try number(1...10_000)
        case "--window": options.window = try number(1...64)
        case "--block-kb": options.blockSize = try number(4...16_384) * 1024
        case "--no-verify": options.verify = false
        case "--yes": confirmed = true
        case let other where other.hasPrefix("--"): throw UsageError()
        default: positional.append(argument)
        }
    }
    guard positional.count >= 2 else { throw UsageError() }
    let command = positional[0], host = positional[1], rest = Array(positional.dropFirst(2))
    let expected: ClosedRange<Int>
    switch command {
    case "info", "volumes": expected = 0...0
    case "ls", "test", "cleanup": expected = 1...2
    case "delete": expected = 2...2
    case "get", "put", "rename": expected = 3...3
    default: throw UsageError()
    }
    guard expected.contains(rest.count) else { throw UsageError() }

    if command == "info" {
        let info = try AFPSession.serverInfo(host: host, port: port)
        print(localized("Name:     ", es: "Nombre:   ") + info.name)
        print(localized("Model:    ", es: "Modelo:   ") + info.machineType)
        print("AFP:      " + info.afpVersions.joined(separator: ", "))
        print(localized("Sign-in:  ", es: "Acceso:   ") + info.loginMethods.joined(separator: ", "))
        print(info.loginMethods.contains("SRP")
              ? localized("Compatible with Chakana.", es: "Compatible con Chakana.")
              : localized("No SRP sign-in: Chakana cannot connect.", es: "No ofrece SRP: Chakana no podrá entrar."))
        return
    }

    let session = try AFPSession(host: host, port: port, username: user, password: readPassword())
    if command == "volumes" {
        for name in try session.volumeNames() {
            let v = try session.openVolume(name)
            let space = localized("\(megabytes(v.bytesFree)) free of \(megabytes(v.bytesTotal))",
                                  es: "\(megabytes(v.bytesFree)) libres de \(megabytes(v.bytesTotal))")
            let readOnly = v.isReadOnly ? localized(" (read-only)", es: " (solo lectura)") : ""
            print("\(name)\t\(space)\(readOnly)")
        }
        return
    }

    let volume = try session.openVolume(rest[0])
    func folder(_ path: String) throws -> UInt32 {
        guard let entry = try session.resolve(volume, path: path) else { return AFPSession.rootDirectory }
        guard entry.isDirectory else { fail(localized("Not a folder: \(path)", es: "No es una carpeta: \(path)")) }
        return entry.id
    }

    switch command {
    case "ls":
        let entries = try session.list(volume, directory: folder(rest.count > 1 ? rest[1] : ""))
        for e in entries.sorted(by: { ($0.isDirectory ? 0 : 1, $0.name) < ($1.isDirectory ? 0 : 1, $1.name) }) {
            print("\(e.isDirectory ? "<DIR>" : megabytes(e.size))\t\(e.name)")
        }
        print(entries.count == 1 ? localized("1 item", es: "1 elemento")
              : localized("\(entries.count) items", es: "\(entries.count) elementos"))

    case "get":
        guard let item = try session.resolve(volume, path: rest[1]) else {
            fail(localized("Not found: \(rest[1])", es: "No existe: \(rest[1])"))
        }
        let parent = try folder((rest[1] as NSString).deletingLastPathComponent)
        let target = URL(fileURLWithPath: rest[2])
        var isFolder: ObjCBool = false
        let targetIsFolder = FileManager.default.fileExists(atPath: target.path, isDirectory: &isFolder) && isFolder.boolValue
        if !item.isDirectory && !targetIsFolder {
            try timed(localized("Download", es: "Bajada"), bytes: item.size) {
                try session.download(volume, file: item, from: parent, to: target, options: options)
            }
        } else {
            guard targetIsFolder else { fail(localized("Not a folder: \(rest[2])", es: "No es una carpeta: \(rest[2])")) }
            let copier = TreeCopier(session: session, volume: volume, options: options)
            try summarize { try copier.download([item], from: parent, to: target) }
        }

    case "put":
        let source = URL(fileURLWithPath: rest[1])
        guard FileManager.default.fileExists(atPath: source.path) else {
            fail(localized("Not found: \(rest[1])", es: "No existe: \(rest[1])"))
        }
        let destination = try folder(rest[2])
        let copier = TreeCopier(session: session, volume: volume, options: options)
        try summarize { try copier.upload([source], to: destination) }

    case "rename":
        guard try session.resolve(volume, path: rest[1]) != nil else {
            fail(localized("Not found: \(rest[1])", es: "No existe: \(rest[1])"))
        }
        let path = rest[1] as NSString
        try session.renameItem(volume, directory: folder(path.deletingLastPathComponent),
                               from: path.lastPathComponent, to: rest[2])
        print(localized("Renamed to \(rest[2])", es: "Renombrado como \(rest[2])"))

    case "delete":
        guard confirmed else {
            fail(localized("This permanently deletes \(rest[1]) and everything inside it. Add --yes to confirm.",
                           es: "Esto borra para siempre \(rest[1]) y todo lo que contiene. Agrega --yes para confirmar."))
        }
        let path = rest[1] as NSString
        guard !path.lastPathComponent.isEmpty, path.lastPathComponent != "/" else { throw UsageError() }
        var count = 0
        try session.deleteItem(volume, directory: folder(path.deletingLastPathComponent),
                               name: path.lastPathComponent, onDeleted: { _ in count += 1 })
        print(localized("Deleted \(count) item(s).", es: "Se borraron \(count) elemento(s)."))

    case "cleanup":
        let removed = try session.removeLeftovers(volume, directory: folder(rest.count > 1 ? rest[1] : ""))
        for name in removed { print(localized("Deleted: \(name)", es: "Borrado: \(name)")) }
        print(removed.isEmpty ? localized("Nothing to clean up.", es: "No había nada que limpiar.")
                              : localized("\(removed.count) leftover files deleted.", es: "Se borraron \(removed.count) archivos sobrantes."))

    default: // test
        let bytes = UInt64(testMB) * 1_000_000
        guard volume.bytesFree > bytes * 2 else {
            fail(localized("Not enough free space for the test.", es: "No hay espacio suficiente para la prueba."))
        }
        let result = try session.selfTest(volume, directory: folder(rest.count > 1 ? rest[1] : ""),
                                          bytes: bytes, options: options)
        print(String(format: localized("Upload:   %.1f MB/s\nDownload: %.1f MB/s", es: "Subida:  %.1f MB/s\nBajada:  %.1f MB/s"),
                     result.uploadMBps, result.downloadMBps))
        print(localized("The downloaded data matches what was uploaded. The test file was deleted.",
                        es: "Los datos bajados son idénticos a los subidos. El archivo de prueba se borró."))
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
do { try run() } catch is UsageError { fail(usage) } catch { fail(error.localizedDescription) }
