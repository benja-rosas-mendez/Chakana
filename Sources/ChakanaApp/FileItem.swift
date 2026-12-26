import AFPClient
import Foundation
import SwiftUI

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

/// Broad file families, each with its own icon and color. Decided by extension only.
enum FileKind {
    case parent, folder, image, video, audio, archive, pdf, text, spreadsheet, presentation
    case code, application, diskImage, other

    init(_ item: FileItem) {
        if item.isParent { self = .parent; return }
        let ext = (item.name as NSString).pathExtension.lowercased()
        if item.isDirectory {
            self = ext == "app" ? .application : .folder
            return
        }
        self = Self.byExtension[ext] ?? .other
    }

    private static let byExtension: [String: FileKind] = {
        var map: [String: FileKind] = [:]
        func add(_ kind: FileKind, _ list: String) { for e in list.split(separator: " ") { map[String(e)] = kind } }
        add(.image, "jpg jpeg png gif heic heif tif tiff bmp webp raw cr2 cr3 nef arw dng svg psd ico")
        add(.video, "mov mp4 m4v avi mkv wmv flv webm mpg mpeg 3gp mts m2ts vob")
        add(.audio, "mp3 m4a aac wav aif aiff flac ogg opus wma alac caf mid midi")
        add(.archive, "zip rar 7z tar gz tgz bz2 xz zst sit sitx cab")
        add(.pdf, "pdf")
        add(.text, "txt rtf md doc docx odt pages tex log csv")
        add(.spreadsheet, "xls xlsx ods numbers")
        add(.presentation, "ppt pptx odp key")
        add(.code, "swift c h m cpp hpp py js ts json html htm css java kt rb go rs sh php sql xml yml yaml plist")
        add(.application, "pkg mpkg exe msi apk ipa")
        add(.diskImage, "dmg iso img sparseimage sparsebundle toast")
        return map
    }()

    var symbol: String {
        switch self {
        case .parent: "arrow.turn.left.up"
        case .folder: "folder.fill"
        case .image: "photo.fill"
        case .video: "film.fill"
        case .audio: "music.note"
        case .archive: "archivebox.fill"
        case .pdf: "doc.richtext.fill"
        case .text: "doc.text.fill"
        case .spreadsheet: "tablecells.fill"
        case .presentation: "play.rectangle.fill"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .application: "app.fill"
        case .diskImage: "opticaldiscdrive.fill"
        case .other: "doc.fill"
        }
    }

    var color: Color {
        switch self {
        case .parent: .secondary
        case .folder: .blue
        case .image: .purple
        case .video: .pink
        case .audio: .orange
        case .archive: .brown
        case .pdf: .red
        case .text: .indigo
        case .spreadsheet: .green
        case .presentation: .yellow
        case .code: .teal
        case .application: .cyan
        case .diskImage: .gray
        case .other: .secondary
        }
    }
}

func formatBytes(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
}
