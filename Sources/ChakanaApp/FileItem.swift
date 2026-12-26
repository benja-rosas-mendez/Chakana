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
