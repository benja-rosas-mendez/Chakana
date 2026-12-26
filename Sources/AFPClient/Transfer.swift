import Foundation

public struct TransferOptions: Sendable {
    /// Requests kept in flight. 1 disables pipelining.
    public var window = 4
    public var blockSize = 1 << 20
    /// Reads the uploaded file back and compares it before giving it its final name.
    public var verify = true
    /// Checked between blocks: returning true stops the copy and removes its temporary file.
    public var isCancelled: @Sendable () -> Bool = { false }
    public init() {}
}

/// Copies never replace an existing file: data goes to a temporary name first,
/// and takes the final name only once it is complete.
extension AFPSession {
    public typealias Progress = (UInt64) -> Void

    public func download(_ volume: Volume, file: Entry, from directory: UInt32, to destination: URL,
                         options: TransferOptions = .init(), progress: Progress = { _ in }) throws {
        let files = FileManager.default
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(Self.temporaryName())
        guard !files.fileExists(atPath: destination.path) else { throw AFPError.alreadyExists(destination.path) }
        try Data().write(to: temporary, options: .withoutOverwriting)
        var completed = false
        defer { if !completed { try? files.removeItem(at: temporary) } }

        let output = try FileHandle(forWritingTo: temporary)
        defer { try? output.close() }
        var done: UInt64 = 0
        try withFork(volume, directory, file.name, writing: false) { fork in
            try read(fork: fork, size: file.size, window: options.window, blockSize: options.blockSize) {
                if options.isCancelled() { throw AFPError.cancelled }
                try output.write(contentsOf: Data($0))
                done += UInt64($0.count)
                progress(done)
            }
        }
        try output.synchronize()
        try files.setAttributes([.modificationDate: file.modified], ofItemAtPath: temporary.path)
        // moveItem refuses to replace an existing file.
        try files.moveItem(at: temporary, to: destination)
        completed = true
    }

    public func upload(_ source: URL, to volume: Volume, directory: UInt32, name: String,
                       options: TransferOptions = .init(), progress: Progress = { _ in }) throws {
        do {
            _ = try entry(volume, directory: directory, name: name)
            throw AFPError.alreadyExists(name)
        } catch AFPError.notFound { /* free to use */ }

        let attributes = try FileManager.default.attributesOfItem(atPath: source.path)
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }

        let temporary = Self.temporaryName()
        try createFile(volume, directory: directory, name: temporary)
        var completed = false
        defer { if !completed { try? delete(volume, directory: directory, name: temporary) } }

        var done: UInt64 = 0
        let size = try withFork(volume, directory, temporary, writing: true) { fork in
            let written = try write(fork: fork, window: options.window, blockSize: options.blockSize) { count in
                if options.isCancelled() { throw AFPError.cancelled }
                let data = [UInt8](try input.read(upToCount: count) ?? Data())
                done += UInt64(data.count)
                progress(done)
                return data
            }
            try flushFork(fork)
            return written
        }
        let stored = try entry(volume, directory: directory, name: temporary)
        guard stored.size == size else { throw AFPError.shortTransfer(expected: size, actual: stored.size) }
        if options.verify { try compare(volume, directory, stored, with: input, options) }
        if let date = attributes[.modificationDate] as? Date {
            try setModified(volume, directory: directory, name: temporary, date: date)
        }
        try rename(volume, directory: directory, from: temporary, to: name)
        completed = true
    }

    private func compare(_ volume: Volume, _ directory: UInt32, _ stored: Entry, with input: FileHandle,
                         _ options: TransferOptions) throws {
        try input.seek(toOffset: 0)
        try withFork(volume, directory, stored.name, writing: false) { fork in
            try read(fork: fork, size: stored.size, window: options.window, blockSize: options.blockSize) { block in
                guard [UInt8](try input.read(upToCount: block.count) ?? Data()) == block else {
                    throw AFPError.verificationFailed
                }
            }
        }
    }

    /// Always closes the fork, so a failed copy can still delete its temporary file.
    func withFork<T>(_ volume: Volume, _ directory: UInt32, _ name: String, writing: Bool,
                             _ body: (UInt16) throws -> T) throws -> T {
        let fork = try openFork(volume, directory: directory, name: name, writing: writing)
        let result: T
        do { result = try body(fork) } catch {
            try? closeFork(fork)
            throw error
        }
        try closeFork(fork)
        return result
    }

    static let temporaryPrefix = ".chakana-"
    static let temporarySuffix = ".partial"

    private static func temporaryName() -> String { "\(temporaryPrefix)\(UUID().uuidString)\(temporarySuffix)" }

    /// Deletes files that an interrupted Chakana copy or test left behind in one folder.
    /// Only files with Chakana's own temporary names are touched. Returns their names.
    public func removeLeftovers(_ volume: Volume, directory: UInt32) throws -> [String] {
        let leftovers = try list(volume, directory: directory).filter {
            !$0.isDirectory && ($0.name.hasPrefix(Self.temporaryPrefix + "test-")
                || ($0.name.hasPrefix(Self.temporaryPrefix) && $0.name.hasSuffix(Self.temporarySuffix)))
        }
        for file in leftovers { try delete(volume, directory: directory, name: file.name) }
        return leftovers.map(\.name)
    }
}
