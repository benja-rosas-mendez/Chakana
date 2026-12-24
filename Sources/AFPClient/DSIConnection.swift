import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// DSI: the framing that carries AFP over TCP. Several requests can be in flight at once,
/// which is what hides the network latency when copying. Not thread-safe.
final class DSIConnection {
    enum Command: UInt8 {
        case closeSession = 1, command, getStatus, openSession, tickle, write, attention = 8
    }

    struct Reply {
        let code: Int32
        let payload: [UInt8]
    }

    private static let maxReply = 64 << 20
    private var fd: Int32 = -1
    private var nextID: UInt16 = 1
    private var arrived: [UInt16: Reply] = [:]
    /// Largest payload the server accepts in one request.
    private(set) var serverQuantum = 128 * 1024

    init(host: String, port: UInt16, timeout: Int) throws {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        #if canImport(Darwin)
        hints.ai_socktype = SOCK_STREAM
        #else
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #endif
        var list: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, String(port), &hints, &list)
        guard status == 0 else { throw AFPError.network(String(cString: gai_strerror(status))) }
        defer { freeaddrinfo(list) }

        var lastError = "sin direcciones"
        var candidate = list
        while let info = candidate?.pointee {
            let s = socket(info.ai_family, info.ai_socktype, info.ai_protocol)
            if s >= 0 {
                if let message = Self.connect(s, info.ai_addr, info.ai_addrlen, seconds: min(timeout, 10)) {
                    lastError = message
                    close(s)
                } else {
                    fd = s
                    break
                }
            }
            candidate = info.ai_next
        }
        guard fd >= 0 else { throw AFPError.network("\(host): \(lastError)") }

        var one: Int32 = 1
        let intSize = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(fd, Int32(IPPROTO_TCP), TCP_NODELAY, &one, intSize)
        #if canImport(Darwin)
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, intSize)
        #endif
        var limit = timeval()
        limit.tv_sec = .init(timeout)
        let limitSize = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, limitSize)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, limitSize)
    }

    deinit { if fd >= 0 { close(fd) } }

    /// Returns nil on success, or the reason it failed.
    private static func connect(_ s: Int32, _ address: UnsafeMutablePointer<sockaddr>,
                                _ length: socklen_t, seconds: Int) -> String? {
        let flags = fcntl(s, F_GETFL)
        _ = fcntl(s, F_SETFL, flags | O_NONBLOCK)
        #if canImport(Darwin)
        let result = Darwin.connect(s, address, length)
        #else
        let result = Glibc.connect(s, address, length)
        #endif
        if result != 0 {
            guard errno == EINPROGRESS else { return String(cString: strerror(errno)) }
            var p = pollfd(fd: s, events: Int16(POLLOUT), revents: 0)
            guard poll(&p, 1, Int32(seconds * 1000)) > 0 else { return "sin respuesta" }
            var error: Int32 = 0
            var size = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(s, SOL_SOCKET, SO_ERROR, &error, &size)
            guard error == 0 else { return String(cString: strerror(error)) }
        }
        _ = fcntl(s, F_SETFL, flags)
        return nil
    }

    func openSession() throws {
        // Option 1: how much unsolicited data we accept.
        let id = try send(.openSession, [0x01, 0x04, 0x00, 0x10, 0x00, 0x00])
        let reply = try receive(id)
        guard reply.code == 0 else { throw AFPError.server(code: reply.code) }
        var r = ByteReader(reply.payload)
        while r.remaining >= 2 {
            let type: UInt8 = try r.integer()
            let length: UInt8 = try r.integer()
            let value = try r.bytes(Int(length))
            if type == 0x00, length == 4 {
                var v = ByteReader(value)
                serverQuantum = max(4096, Int(try v.integer(UInt32.self)))
            }
        }
    }

    /// Sends without waiting. For writes, `dataOffset` is where the file data begins.
    @discardableResult
    func send(_ command: Command, _ payload: [UInt8], dataOffset: Int = 0) throws -> UInt16 {
        let id = nextID
        nextID = nextID == .max ? 1 : nextID + 1
        try sendFrame(flags: 0, command.rawValue, id, UInt32(dataOffset), payload)
        return id
    }

    func receive(_ id: UInt16) throws -> Reply {
        while true {
            if let reply = arrived.removeValue(forKey: id) { return reply }
            try readFrame()
        }
    }

    func request(_ payload: [UInt8]) throws -> Reply { try receive(send(.command, payload)) }

    func closeSession() { _ = try? send(.closeSession, []) }

    private func readFrame() throws {
        var r = ByteReader(try readExactly(16))
        let flags: UInt8 = try r.integer()
        let command: UInt8 = try r.integer()
        let id: UInt16 = try r.integer()
        let code: Int32 = try r.integer()
        let length = Int(try r.integer(UInt32.self))
        guard length <= Self.maxReply else { throw AFPError.malformedReply("oversized frame") }
        let payload = try readExactly(length)

        if flags == 1 {
            arrived[id] = Reply(code: code, payload: payload)
        } else if command == Command.tickle.rawValue {
            try sendFrame(flags: 0, command, 0, 0, [])
        } else if command == Command.attention.rawValue {
            try sendFrame(flags: 1, command, id, 0, [])
        } else if command == Command.closeSession.rawValue {
            throw AFPError.disconnected
        }
    }

    private func sendFrame(flags: UInt8, _ command: UInt8, _ id: UInt16, _ field: UInt32,
                           _ payload: [UInt8]) throws {
        var frame: [UInt8] = []
        frame.reserveCapacity(16 + payload.count)
        frame += [flags, command]
        frame.appendBE(id)
        frame.appendBE(field)
        frame.appendBE(UInt32(payload.count))
        frame.appendBE(UInt32(0))
        frame += payload
        #if canImport(Darwin)
        let options: Int32 = 0
        #else
        let options = Int32(MSG_NOSIGNAL)
        #endif
        try frame.withUnsafeBytes { buffer in
            var sent = 0
            while sent < buffer.count {
                let n = Foundation.send(fd, buffer.baseAddress! + sent, buffer.count - sent, options)
                if n > 0 { sent += n } else if errno != EINTR { throw Self.socketError() }
            }
        }
    }

    private func readExactly(_ count: Int) throws -> [UInt8] {
        guard count > 0 else { return [] }
        let descriptor = fd
        return try [UInt8](unsafeUninitializedCapacity: count) { buffer, filled in
            while filled < count {
                let n = recv(descriptor, buffer.baseAddress! + filled, count - filled, 0)
                if n > 0 { filled += n } else if n == 0 { throw AFPError.disconnected }
                else if errno != EINTR { throw Self.socketError() }
            }
        }
    }

    private static func socketError() -> AFPError {
        errno == EAGAIN || errno == EWOULDBLOCK ? .timeout : .network(String(cString: strerror(errno)))
    }
}
