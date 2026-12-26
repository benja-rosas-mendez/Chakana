import AFPClient
import Foundation

/// One row in a pane: a local file, a file on the Time Capsule, or the ".." row.
struct FileItem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let isDirectory: Bool
    let size: UInt64
    let modified: Date?
    var isParent = false
    var url: URL?
    var entry: Entry?

    static let parent = FileItem(id: "..", name: "..", isDirectory: true, size: 0, modified: nil, isParent: true)

    var dateSortKey: Date { modified ?? .distantPast }
    var isHidden: Bool { name.hasPrefix(".") && !isParent }

    static func == (a: FileItem, b: FileItem) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum LocalFiles {
    /// Renames inside one folder without ever replacing an existing item. Only a change of
    /// letter case may land on the "same" name, since the Mac's disk usually ignores case.
    static func rename(in folder: URL, from oldName: String, to newName: String) throws {
        let source = folder.appendingPathComponent(oldName)
        let target = folder.appendingPathComponent(newName)
        let caseOnly = oldName.precomposedStringWithCanonicalMapping.lowercased()
            == newName.precomposedStringWithCanonicalMapping.lowercased()
        if !caseOnly, FileManager.default.fileExists(atPath: target.path) {
            throw AFPError.alreadyExists(newName)
        }
        // rename(2) via renamex_np with RENAME_EXCL refuses to replace an existing item, even if
        // one appears between the check above and this call.
        let flags: UInt32 = caseOnly ? 0 : UInt32(RENAME_EXCL)
        guard renamex_np(source.path, target.path, flags) == 0 else {
            if errno == EEXIST { throw AFPError.alreadyExists(newName) }
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: source.path,
                NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)])
        }
    }

    static func list(_ folder: URL) throws -> [FileItem] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .isPackageKey]
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)
            .map { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                return FileItem(id: url.lastPathComponent, name: url.lastPathComponent,
                                isDirectory: values?.isDirectory ?? false,
                                size: UInt64(values?.fileSize ?? 0),
                                modified: values?.contentModificationDate, url: url)
            }
    }
}

extension FileItem {
    init(_ entry: Entry) {
        self.init(id: entry.name, name: entry.name, isDirectory: entry.isDirectory, size: entry.size,
                  modified: entry.modified, entry: entry)
    }
}

func formatBytes(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
}
