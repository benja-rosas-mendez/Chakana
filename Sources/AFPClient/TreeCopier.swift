import Foundation

public struct CopyProgress: Sendable {
    public var currentName = ""
    public var bytesDone: UInt64 = 0
    public var bytesTotal: UInt64 = 0
    /// Bytes actually transferred, leaving out skipped files.
    public var bytesCopied: UInt64 = 0
    public var filesDone = 0
    public var filesTotal = 0
    /// Items left alone because something with the same name already exists, or that cannot be copied.
    public var skipped: [String] = []
    public init() {}
}

/// Copies files and whole folders between this Mac and an AFP volume.
/// Nothing at the destination is ever replaced: an existing file is skipped, and an existing
/// folder is reused so that new files can be added to it.
public final class TreeCopier {
    private let session: AFPSession
    private let volume: Volume
    private let options: TransferOptions
    private let onProgress: (CopyProgress) -> Void
    private var progress = CopyProgress()

    /// Finder metadata that is never worth copying.
    static let ignored: Set<String> = [".DS_Store"]

    public init(session: AFPSession, volume: Volume, options: TransferOptions = .init(),
                onProgress: @escaping (CopyProgress) -> Void = { _ in }) {
        self.session = session
        self.volume = volume
        self.options = options
        self.onProgress = onProgress
    }

    // MARK: Mac to server

    private struct LocalItem {
        let url: URL
        let path: [String]
        let isDirectory: Bool
        let size: UInt64
    }

    public func upload(_ sources: [URL], to directory: UInt32) throws -> CopyProgress {
        var items: [LocalItem] = []
        for source in sources { try collect(source, path: [source.lastPathComponent], into: &items) }
        progress.filesTotal = items.filter { !$0.isDirectory }.count
        progress.bytesTotal = items.reduce(0) { $0 + $1.size }
        report()

        var folders: [[String]: UInt32] = [[]: directory]
        var skippedFolders: [[String]] = []
        for item in items {
            try checkCancelled()
            if skippedFolders.contains(where: { item.path.starts(with: $0) }) { continue }
            guard let parent = folders[Array(item.path.dropLast())] else { continue }
            let name = item.path.last!
            progress.currentName = item.path.joined(separator: "/")
            if item.isDirectory {
                do {
                    folders[item.path] = try session.createDirectory(volume, directory: parent, name: name)
                } catch AFPError.alreadyExists {
                    let existing = try session.entry(volume, directory: parent, name: name)
                    if existing.isDirectory {
                        folders[item.path] = existing.id
                    } else {
                        skip(item.path, &skippedFolders)
                    }
                }
                continue
            }
            let before = progress.bytesDone
            do {
                try session.upload(item.url, to: volume, directory: parent, name: name, options: options) { done in
                    self.progress.bytesDone = before + done
                    self.report()
                }
                progress.bytesCopied += item.size
            } catch AFPError.alreadyExists {
                progress.skipped.append(progress.currentName)
            }
            progress.bytesDone = before + item.size
            progress.filesDone += 1
            report()
        }
        return progress
    }

    private func collect(_ url: URL, path: [String], into items: inout [LocalItem]) throws {
        guard !Self.ignored.contains(url.lastPathComponent) else { return }
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .isRegularFileKey])
        if values.isSymbolicLink == true {
            progress.skipped.append(path.joined(separator: "/"))
        } else if values.isDirectory == true {
            items.append(LocalItem(url: url, path: path, isDirectory: true, size: 0))
            let children = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                try collect(child, path: path + [child.lastPathComponent], into: &items)
            }
        } else if values.isRegularFile == true {
            items.append(LocalItem(url: url, path: path, isDirectory: false, size: UInt64(values.fileSize ?? 0)))
        } else {
            progress.skipped.append(path.joined(separator: "/"))
        }
    }

    // MARK: Server to Mac

    private struct RemoteItem {
        let entry: Entry
        let parent: UInt32
        let path: [String]
    }

    public func download(_ entries: [Entry], from directory: UInt32, to folder: URL) throws -> CopyProgress {
        var items: [RemoteItem] = []
        for entry in entries { try collect(entry, parent: directory, path: [entry.name], into: &items) }
        progress.filesTotal = items.filter { !$0.entry.isDirectory }.count
        progress.bytesTotal = items.reduce(0) { $0 + $1.entry.size }
        report()

        let files = FileManager.default
        var skippedFolders: [[String]] = []
        for item in items {
            try checkCancelled()
            if skippedFolders.contains(where: { item.path.starts(with: $0) }) { continue }
            let target = item.path.reduce(folder) { $0.appendingPathComponent($1) }
            progress.currentName = item.path.joined(separator: "/")
            if item.entry.isDirectory {
                var isFolder: ObjCBool = false
                if files.fileExists(atPath: target.path, isDirectory: &isFolder) {
                    if !isFolder.boolValue { skip(item.path, &skippedFolders) }
                } else {
                    try files.createDirectory(at: target, withIntermediateDirectories: false)
                }
                continue
            }
            let before = progress.bytesDone
            do {
                try session.download(volume, file: item.entry, from: item.parent, to: target, options: options) { done in
                    self.progress.bytesDone = before + done
                    self.report()
                }
                progress.bytesCopied += item.entry.size
            } catch AFPError.alreadyExists {
                progress.skipped.append(progress.currentName)
            }
            progress.bytesDone = before + item.entry.size
            progress.filesDone += 1
            report()
        }
        return progress
    }

    private func collect(_ entry: Entry, parent: UInt32, path: [String], into items: inout [RemoteItem]) throws {
        guard !Self.ignored.contains(entry.name) else { return }
        try checkCancelled()
        items.append(RemoteItem(entry: entry, parent: parent, path: path))
        guard entry.isDirectory else { return }
        let children = try session.list(volume, directory: entry.id).sorted { $0.name < $1.name }
        for child in children { try collect(child, parent: entry.id, path: path + [child.name], into: &items) }
    }

    // MARK: Helpers

    private func skip(_ path: [String], _ skippedFolders: inout [[String]]) {
        skippedFolders.append(path)
        progress.skipped.append(path.joined(separator: "/"))
    }

    private func checkCancelled() throws {
        if options.isCancelled() { throw AFPError.cancelled }
    }

    private func report() { onProgress(progress) }
}
