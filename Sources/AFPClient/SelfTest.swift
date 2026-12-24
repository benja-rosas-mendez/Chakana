import Foundation

public struct SelfTestResult: Sendable {
    public let uploadMBps: Double
    public let downloadMBps: Double
}

extension AFPSession {
    /// Round trip with random data held in memory, so the local disk does not affect the speed.
    /// Touches only the file it creates, which it deletes at the end.
    public func selfTest(_ volume: Volume, directory: UInt32, bytes: UInt64,
                         options: TransferOptions = .init()) throws -> SelfTestResult {
        let name = ".chakana-prueba-\(UUID().uuidString)"
        var random = SystemRandomNumberGenerator()
        // An odd-sized pattern, so a block written at the wrong offset is noticed.
        var pattern: [UInt8] = []
        while pattern.count < 4 << 20 { pattern.appendBE(random.next()) }
        pattern.removeLast(3)
        func expected(_ offset: UInt64, _ count: Int) -> [UInt8] {
            var out: [UInt8] = []
            out.reserveCapacity(count)
            var position = Int(offset % UInt64(pattern.count))
            while out.count < count {
                let n = min(count - out.count, pattern.count - position)
                out += pattern[position..<position + n]
                position = (position + n) % pattern.count
            }
            return out
        }

        try createFile(volume, directory: directory, name: name)
        var deleted = false
        defer { if !deleted { try? delete(volume, directory: directory, name: name) } }

        let start = DispatchTime.now().uptimeNanoseconds
        var fork = try openFork(volume, directory: directory, name: name, writing: true)
        var produced: UInt64 = 0
        let written = try write(fork: fork, window: options.window, blockSize: options.blockSize) { count in
            let block = expected(produced, Int(min(UInt64(count), bytes - produced)))
            produced += UInt64(block.count)
            return block
        }
        try flushFork(fork)
        try closeFork(fork)
        let middle = DispatchTime.now().uptimeNanoseconds

        let stored = try entry(volume, directory: directory, name: name)
        guard written == bytes, stored.size == bytes else {
            throw AFPError.shortTransfer(expected: bytes, actual: stored.size)
        }
        fork = try openFork(volume, directory: directory, name: name, writing: false)
        var offset: UInt64 = 0
        try read(fork: fork, size: bytes, window: options.window, blockSize: options.blockSize) { block in
            guard block == expected(offset, block.count) else {
                throw AFPError.malformedReply("los datos bajados no coinciden")
            }
            offset += UInt64(block.count)
        }
        try closeFork(fork)
        let end = DispatchTime.now().uptimeNanoseconds

        try delete(volume, directory: directory, name: name)
        deleted = true
        func speed(_ from: UInt64, _ to: UInt64) -> Double { Double(bytes) / 1e6 / (Double(to - from) / 1e9) }
        return SelfTestResult(uploadMBps: speed(start, middle), downloadMBps: speed(middle, end))
    }
}
