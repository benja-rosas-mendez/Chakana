import Foundation

public struct ServerInfo: Sendable {
    public let name: String
    public let machineType: String
    public let afpVersions: [String]
    public let loginMethods: [String]
}

public struct Volume: Sendable {
    public let name: String
    public let id: UInt16
    public let isReadOnly: Bool
    public let bytesFree: UInt64
    public let bytesTotal: UInt64
}

public struct Entry: Sendable, Hashable {
    public let name: String
    public let isDirectory: Bool
    public let id: UInt32
    public let size: UInt64
    public let modified: Date

    public init(name: String, isDirectory: Bool, id: UInt32, size: UInt64, modified: Date) {
        self.name = name
        self.isDirectory = isDirectory
        self.id = id
        self.size = size
        self.modified = modified
    }
}

/// One logged-in AFP connection. Not thread-safe: use one per thread.
public final class AFPSession {
    public static let rootDirectory: UInt32 = 2
    private static let epoch = Date(timeIntervalSince1970: 946_684_800) // 2000-01-01 UTC
    private let dsi: DSIConnection

    /// Asks the server who it is. Needs no password.
    public static func serverInfo(host: String, port: UInt16 = 548) throws -> ServerInfo {
        let dsi = try DSIConnection(host: host, port: port, timeout: 15)
        let reply = try dsi.receive(dsi.send(.getStatus, [0x0F, 0x00]))
        guard reply.code == 0 else { throw AFPError.server(code: reply.code) }
        return try parseServerInfo(reply.payload)
    }

    static func parseServerInfo(_ data: [UInt8]) throws -> ServerInfo {
        var r = ByteReader(data)
        let machine = Int(try r.integer(UInt16.self))
        let versions = Int(try r.integer(UInt16.self))
        let methods = Int(try r.integer(UInt16.self))
        _ = try r.bytes(4) // icon offset, flags
        let name = try r.pascal()
        func strings(at offset: Int) throws -> [String] {
            var r = ByteReader(data, at: offset)
            let count: UInt8 = try r.integer()
            return try (0..<count).map { _ in try r.pascal() }
        }
        var m = ByteReader(data, at: machine)
        return ServerInfo(name: name, machineType: try m.pascal(),
                          afpVersions: try strings(at: versions), loginMethods: try strings(at: methods))
    }

    /// The timeout is generous because the Time Capsule spins its disk down when idle.
    public init(host: String, port: UInt16 = 548, username: String, password: String,
                timeout: Int = 60) throws {
        let info = try Self.serverInfo(host: host, port: port)
        // SRP only: never fall back to a method that would weaken the login.
        guard info.loginMethods.contains("SRP") else {
            throw AFPError.srpUnavailable(offered: info.loginMethods)
        }
        guard let version = ["AFP3.4", "AFP3.3", "AFP3.2", "AFP3.1"].first(where: info.afpVersions.contains) else {
            throw AFPError.unsupportedVersion(info.afpVersions)
        }
        dsi = try DSIConnection(host: host, port: port, timeout: timeout)
        try dsi.openSession()
        try login(version: version, username: username, password: password)
    }

    deinit { dsi.closeSession() }

    private func login(version: String, username: String, password: String) throws {
        var message: [UInt8] = [0x3F, 0, 0, 0]
        try message.appendPascal(version)
        try message.appendPascal("SRP")
        message.append(3)
        message.appendBE(UInt16(username.utf8.count))
        message += Array(username.utf8)
        message += [3, 0, 0] // empty directory path
        message.appendBE(UInt16(1))
        let challenge = try dsi.request(message)
        switch challenge.code {
        case AFPError.authContinue: break
        case -5023: throw AFPError.wrongCredentials
        // A Time Capsule answers "invalid parameter" when the user name does not exist.
        case -5019: throw AFPError.unknownUser(username)
        default: throw AFPError.server(code: challenge.code)
        }

        var r = ByteReader(challenge.payload)
        let context: UInt16 = try r.integer()
        let group: UInt16 = try r.integer()
        let N = BigUInt(bytes: try r.lengthPrefixed())
        let g = BigUInt(bytes: try r.lengthPrefixed())
        let salt = try r.lengthPrefixed()
        let B = try r.lengthPrefixed()
        guard group == 2, N == SRPClient.prime, g == SRPClient.generator else {
            throw AFPError.unknownSRPGroup
        }
        let srp = try SRPClient(username: username, password: password, salt: salt, serverKey: B)

        message = [0x13, 0]
        message.appendBE(context)
        message.appendBE(UInt16(3))
        message.appendBE(UInt16(srp.publicKey.count))
        message += srp.publicKey
        message.appendBE(UInt16(srp.proof.count))
        message += srp.proof
        let result = try dsi.request(message)
        switch result.code {
        case 0: break
        case -6754, -5023: throw AFPError.wrongCredentials
        default: throw AFPError.server(code: result.code)
        }
        var p = ByteReader(result.payload)
        _ = try p.integer(UInt16.self)
        guard srp.verify(serverProof: try p.lengthPrefixed()) else { throw AFPError.serverNotAuthenticated }
    }

    @discardableResult
    private func call(_ message: [UInt8], _ subject: String = "") throws -> [UInt8] {
        try Self.check(dsi.request(message), subject)
    }

    @discardableResult
    private static func check(_ reply: DSIConnection.Reply, _ subject: String = "") throws -> [UInt8] {
        switch reply.code {
        case 0: return reply.payload
        case AFPError.objectNotFound: throw AFPError.notFound(subject)
        case AFPError.objectExists: throw AFPError.alreadyExists(subject)
        default: throw AFPError.server(code: reply.code)
        }
    }

    // MARK: Volumes and folders

    public func volumeNames() throws -> [String] {
        var r = ByteReader(try call([0x10, 0]))
        _ = try r.bytes(4) // server time
        let count: UInt8 = try r.integer()
        return try (0..<count).map { _ in
            _ = try r.bytes(1)
            return try r.pascal()
        }
    }

    public func openVolume(_ name: String) throws -> Volume {
        var message: [UInt8] = [0x18, 0]
        message.appendBE(UInt16(0x0621)) // attributes, ID, bytes free, bytes total
        try message.appendPascal(name)
        var r = ByteReader(try call(message, name))
        _ = try r.integer(UInt16.self)
        let attributes: UInt16 = try r.integer()
        return Volume(name: name, id: try r.integer(), isReadOnly: attributes & 1 != 0,
                      bytesFree: try r.integer(), bytesTotal: try r.integer())
    }

    private static let fileBitmap: UInt16 = 0x2908 // modified, ID, data size, name
    private static let directoryBitmap: UInt16 = 0x2108 // modified, ID, name

    public func list(_ volume: Volume, directory: UInt32) throws -> [Entry] {
        var entries: [Entry] = []
        while true {
            var message: [UInt8] = [0x44, 0]
            message.appendBE(volume.id)
            message.appendBE(directory)
            message.appendBE(Self.fileBitmap)
            message.appendBE(Self.directoryBitmap)
            message.appendBE(UInt16(200))
            message.appendBE(UInt32(entries.count + 1))
            message.appendBE(UInt32(min(dsi.serverQuantum, 64 * 1024)))
            try Self.appendName("", to: &message)
            let reply = try dsi.request(message)
            if reply.code == AFPError.objectNotFound { return entries }
            var r = ByteReader(try Self.check(reply))
            _ = try r.bytes(4)
            let count: UInt16 = try r.integer()
            guard count > 0 else { return entries }
            for _ in 0..<count {
                let start = r.position
                let length = Int(try r.integer(UInt16.self))
                let isDirectory = try r.integer(UInt8.self) & 0x80 != 0
                _ = try r.bytes(1)
                entries.append(try Self.parseEntry(ByteReader(r.data, at: r.position), isDirectory))
                guard length >= 4 else { throw AFPError.malformedReply("directory entry") }
                r.position = start + length
            }
        }
    }

    public func entry(_ volume: Volume, directory: UInt32, name: String) throws -> Entry {
        var message: [UInt8] = [0x22, 0]
        message.appendBE(volume.id)
        message.appendBE(directory)
        message.appendBE(Self.fileBitmap)
        message.appendBE(Self.directoryBitmap)
        try Self.appendName(name, to: &message)
        var r = ByteReader(try call(message, name))
        _ = try r.bytes(4)
        let isDirectory = try r.integer(UInt8.self) & 0x80 != 0
        _ = try r.bytes(1)
        return try Self.parseEntry(r, isDirectory)
    }

    /// Walks a "/"-separated path from the root. Returns nil for the root itself.
    public func resolve(_ volume: Volume, path: String) throws -> Entry? {
        var current: Entry?
        for part in path.split(separator: "/") {
            if let current, !current.isDirectory { throw AFPError.notFound(path) }
            current = try entry(volume, directory: current?.id ?? Self.rootDirectory, name: String(part))
        }
        return current
    }

    private static func parseEntry(_ reader: ByteReader, _ isDirectory: Bool) throws -> Entry {
        var r = reader
        let start = r.position
        let seconds: Int32 = try r.integer()
        let id: UInt32 = try r.integer()
        let size: UInt64 = isDirectory ? 0 : try r.integer()
        let nameOffset = Int(try r.integer(UInt16.self))
        var n = ByteReader(r.data, at: start + nameOffset)
        _ = try n.bytes(4) // text encoding hint
        // The server sends decomposed UTF-8; precomposed is what the rest of the Mac expects.
        let wire = String(decoding: try n.lengthPrefixed(), as: UTF8.self).precomposedStringWithCanonicalMapping
        return Entry(name: wire.replacingOccurrences(of: "/", with: ":"), isDirectory: isDirectory, id: id,
                     size: size, modified: epoch.addingTimeInterval(TimeInterval(seconds)))
    }

    /// AFP wants decomposed UTF-8, and allows "/" in names where Unix shows ":".
    static func appendName(_ name: String, to message: inout [UInt8]) throws {
        let wire = Array(name.replacingOccurrences(of: ":", with: "/").decomposedStringWithCanonicalMapping.utf8)
        guard wire.count <= 765, !wire.contains(0) else { throw AFPError.nameTooLong(name) }
        message.append(3)
        message.appendBE(UInt32(0x0800_0103)) // UTF-8 hint
        message.appendBE(UInt16(wire.count))
        message += wire
    }

    // MARK: Files

    /// Creates a folder and returns its ID. Fails with `.alreadyExists` if the name is taken.
    public func createDirectory(_ volume: Volume, directory: UInt32, name: String) throws -> UInt32 {
        var message: [UInt8] = [0x06, 0]
        message.appendBE(volume.id)
        message.appendBE(directory)
        try Self.appendName(name, to: &message)
        var r = ByteReader(try call(message, name))
        return try r.integer()
    }

    /// Fails with `.alreadyExists` rather than replacing anything.
    func createFile(_ volume: Volume, directory: UInt32, name: String) throws {
        var message: [UInt8] = [0x07, 0]
        message.appendBE(volume.id)
        message.appendBE(directory)
        try Self.appendName(name, to: &message)
        try call(message, name)
    }

    /// Fails with `.alreadyExists` if the new name is taken.
    /// Renames an item inside one folder. Refuses when the new name is already taken, so nothing is
    /// ever replaced; the server refuses too (object exists).
    public func renameItem(_ volume: Volume, directory: UInt32, from: String, to: String) throws {
        guard from != to else { return }
        let caseOnly = from.precomposedStringWithCanonicalMapping.lowercased()
            == to.precomposedStringWithCanonicalMapping.lowercased()
        if !caseOnly {
            do {
                _ = try entry(volume, directory: directory, name: to)
                throw AFPError.alreadyExists(to)
            } catch AFPError.notFound {
                // Free name: go ahead.
            }
        }
        try rename(volume, directory: directory, from: from, to: to)
    }

    func rename(_ volume: Volume, directory: UInt32, from: String, to: String) throws {
        var message: [UInt8] = [0x1C, 0]
        message.appendBE(volume.id)
        message.appendBE(directory)
        try Self.appendName(from, to: &message)
        try Self.appendName(to, to: &message)
        try call(message, to)
    }

    /// Permanently deletes one item the user chose, and for a folder everything inside it.
    /// AFP has no trash, so callers must ask the user first. Stops at the first error, leaving
    /// whatever was not deleted yet in place. `isCancelled` is checked before each item.
    public func deleteItem(_ volume: Volume, directory: UInt32, name: String,
                           isCancelled: () -> Bool = { false },
                           onDeleted: (String) -> Void = { _ in }) throws {
        let item = try entry(volume, directory: directory, name: name)
        try deleteTree(volume, parent: directory, item: item, path: name, isCancelled: isCancelled, onDeleted: onDeleted)
    }

    private func deleteTree(_ volume: Volume, parent: UInt32, item: Entry, path: String,
                            isCancelled: () -> Bool, onDeleted: (String) -> Void) throws {
        if isCancelled() { throw AFPError.cancelled }
        if item.isDirectory {
            for child in try list(volume, directory: item.id) {
                try deleteTree(volume, parent: item.id, item: child, path: path + "/" + child.name,
                               isCancelled: isCancelled, onDeleted: onDeleted)
            }
        }
        try delete(volume, directory: parent, name: item.name)
        onDeleted(path)
    }

    /// Deletes one file or empty folder. Used for Chakana's own temporary files, and by
    /// `deleteItem` for items the user chose.
    func delete(_ volume: Volume, directory: UInt32, name: String) throws {
        var message: [UInt8] = [0x08, 0]
        message.appendBE(volume.id)
        message.appendBE(directory)
        try Self.appendName(name, to: &message)
        try call(message, name)
    }

    func setModified(_ volume: Volume, directory: UInt32, name: String, date: Date) throws {
        var message: [UInt8] = [0x1E, 0]
        message.appendBE(volume.id)
        message.appendBE(directory)
        message.appendBE(UInt16(0x0008))
        try Self.appendName(name, to: &message)
        if message.count % 2 != 0 { message.append(0) }
        message.appendBE(Int32(clamping: Int64(date.timeIntervalSince(Self.epoch).rounded(.down))))
        try call(message, name)
    }

    func openFork(_ volume: Volume, directory: UInt32, name: String, writing: Bool) throws -> UInt16 {
        var message: [UInt8] = [0x1A, 0]
        message.appendBE(volume.id)
        message.appendBE(directory)
        message.appendBE(UInt16(0))
        message.appendBE(UInt16(writing ? 0x0023 : 0x0001)) // write also denies other writers
        try Self.appendName(name, to: &message)
        var r = ByteReader(try call(message, name))
        _ = try r.integer(UInt16.self)
        return try r.integer()
    }

    func closeFork(_ fork: UInt16) throws {
        var message: [UInt8] = [0x04, 0]
        message.appendBE(fork)
        try call(message)
    }

    func flushFork(_ fork: UInt16) throws {
        var message: [UInt8] = [0x0B, 0]
        message.appendBE(fork)
        try call(message)
    }

    /// Reads `size` bytes in order, keeping `window` requests in flight.
    /// A server may return fewer bytes than asked for (the Time Capsule stops at 256 KB),
    /// so requests stay within its quantum and any missing tail is asked for again.
    func read(fork: UInt16, size: UInt64, window: Int, blockSize: Int,
              _ consume: ([UInt8]) throws -> Void) throws {
        let block = UInt64(max(4096, min(blockSize, dsi.serverQuantum)))
        var pending: [(id: UInt16, offset: UInt64, count: UInt64)] = []
        var asked: UInt64 = 0, received: UInt64 = 0

        func request(_ offset: UInt64, _ count: UInt64) throws -> UInt16 {
            var message: [UInt8] = [0x3C, 0]
            message.appendBE(fork)
            message.appendBE(offset)
            message.appendBE(count)
            return try dsi.send(.command, message)
        }
        func answer(_ id: UInt16) throws -> DSIConnection.Reply {
            let reply = try dsi.receive(id)
            guard reply.code == 0 || reply.code == AFPError.eof else { throw AFPError.server(code: reply.code) }
            return reply
        }

        while received < size {
            while pending.count < max(1, window), asked < size {
                let count = min(block, size - asked)
                pending.append((try request(asked, count), asked, count))
                asked += count
            }
            let next = pending.removeFirst()
            var data = try answer(next.id).payload
            while UInt64(data.count) < next.count {
                let missing = next.count - UInt64(data.count)
                let more = try answer(request(next.offset + UInt64(data.count), missing)).payload
                guard !more.isEmpty else {
                    throw AFPError.shortTransfer(expected: size, actual: received + UInt64(data.count))
                }
                data += more.prefix(Int(missing))
            }
            guard UInt64(data.count) == next.count else {
                throw AFPError.malformedReply("read returned more data than requested")
            }
            try consume(data)
            received += next.count
        }
    }

    /// Writes everything `produce` returns until it gives an empty block. Returns the bytes written.
    func write(fork: UInt16, window: Int, blockSize: Int, _ produce: (Int) throws -> [UInt8]) throws -> UInt64 {
        // The server's limit covers the 20-byte command as well.
        let block = max(4096, min(blockSize, dsi.serverQuantum - 20))
        var pending: [(id: UInt16, end: UInt64)] = []
        var offset: UInt64 = 0
        var finished = false
        while !finished || !pending.isEmpty {
            while !finished, pending.count < max(1, window) {
                let data = try produce(block)
                guard !data.isEmpty else { finished = true; break }
                var message: [UInt8] = [0x3D, 0]
                message.appendBE(fork)
                message.appendBE(offset)
                message.appendBE(UInt64(data.count))
                message += data
                offset += UInt64(data.count)
                pending.append((try dsi.send(.write, message, dataOffset: 20), offset))
            }
            guard !pending.isEmpty else { break }
            let next = pending.removeFirst()
            var r = ByteReader(try Self.check(dsi.receive(next.id)))
            let written: UInt64 = try r.integer()
            guard written == next.end else { throw AFPError.shortTransfer(expected: next.end, actual: written) }
        }
        return offset
    }
}
