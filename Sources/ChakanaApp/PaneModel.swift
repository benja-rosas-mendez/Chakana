import AFPClient
import AppKit
import Foundation

/// One side of the window: a folder on this Mac, or a folder on the Time Capsule.
@MainActor
final class PaneModel: ObservableObject {
    enum Kind { case local, remote }

    let kind: Kind
    @Published private(set) var items: [FileItem] = []
    @Published var selection = Set<FileItem.ID>()
    @Published var sortOrder = [KeyPathComparator(\FileItem.name, comparator: .localizedStandard)] {
        didSet { arrange() }
    }
    @Published private(set) var localURL = FileManager.default.homeDirectoryForCurrentUser
    @Published private(set) var remotePath: [String] = []
    @Published private(set) var connection: RemoteConnection?
    @Published private(set) var volumeName: String?
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published var showHidden = false { didSet { arrange() } }

    private var loaded: [FileItem] = []

    init(kind: Kind) { self.kind = kind }

    var isReady: Bool { kind == .local || (connection != nil && volumeName != nil) }

    var canGoUp: Bool { kind == .local ? localURL.path != "/" : !remotePath.isEmpty }

    var title: String {
        switch kind {
        case .local:
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let path = localURL.path
            return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
        case .remote:
            guard let connection else { return localized("Time Capsule (not connected)", es: "Time Capsule (sin conexión)") }
            return ([connection.serverName, volumeName ?? ""] + remotePath).joined(separator: " › ")
        }
    }

    var selectedItems: [FileItem] { items.filter { selection.contains($0.id) && !$0.isParent } }

    // MARK: Loading

    func reload() async {
        guard isReady else {
            loaded = []
            arrange()
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let listed: [FileItem]
            switch kind {
            case .local:
                let folder = localURL
                listed = try await Task.detached(priority: .userInitiated) { try LocalFiles.list(folder) }.value
            case .remote:
                guard let connection, let volumeName else { return }
                let path = remotePath.joined(separator: "/")
                listed = try await connection.perform { session, volume in
                    let volume = try volume(volumeName)
                    let folder = try session.resolve(volume, path: path)?.id ?? AFPSession.rootDirectory
                    return try session.list(volume, directory: folder).map(FileItem.init)
                }
            }
            loaded = (canGoUp ? [.parent] : []) + listed
            errorMessage = nil
        } catch {
            loaded = canGoUp ? [.parent] : []
            errorMessage = error.localizedDescription
        }
        arrange()
    }

    /// Folders first, then files, each sorted by the chosen column. ".." always stays on top.
    private func arrange() {
        let visible = loaded.filter { showHidden || !$0.isHidden }
        let folders = visible.filter { $0.isDirectory && !$0.isParent }.sorted(using: sortOrder)
        let files = visible.filter { !$0.isDirectory }.sorted(using: sortOrder)
        items = visible.filter(\.isParent) + folders + files
        selection.formIntersection(items.map(\.id))
    }

    // MARK: Navigation

    func open(_ item: FileItem) async {
        if item.isParent { return await goUp() }
        guard item.isDirectory else {
            if kind == .local, let url = item.url { NSWorkspace.shared.open(url) }
            return
        }
        switch kind {
        case .local: localURL = localURL.appendingPathComponent(item.name, isDirectory: true)
        case .remote: remotePath.append(item.name)
        }
        selection = []
        await reload()
    }

    func goUp() async {
        guard canGoUp else { return }
        let left: String
        switch kind {
        case .local:
            left = localURL.lastPathComponent
            localURL = localURL.deletingLastPathComponent()
        case .remote:
            left = remotePath.removeLast()
        }
        await reload()
        selection = [left]
    }

    /// Jumps straight to a folder above the current one, from the path bar.
    struct Crumb: Identifiable {
        let id: Int
        let title: String
    }

    var crumbs: [Crumb] {
        switch kind {
        case .local:
            let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.pathComponents
            let parts = localURL.standardizedFileURL.pathComponents
            let start = parts.starts(with: home) ? home.count - 1 : 0
            return (start..<parts.count).map { i in
                Crumb(id: i, title: i == start && start > 0 ? "~" : parts[i] == "/" ? "/" : parts[i])
            }
        case .remote:
            guard connection != nil, let volumeName else { return [] }
            return [Crumb(id: 0, title: volumeName)]
                + remotePath.enumerated().map { Crumb(id: $0.offset + 1, title: $0.element) }
        }
    }

    func jump(to crumb: Crumb) async {
        let left: String?
        switch kind {
        case .local:
            let parts = localURL.standardizedFileURL.pathComponents
            guard crumb.id < parts.count - 1 else { return }
            left = parts[crumb.id + 1]
            localURL = URL(fileURLWithPath: NSString.path(withComponents: Array(parts.prefix(crumb.id + 1))), isDirectory: true)
        case .remote:
            guard crumb.id < remotePath.count else { return }
            left = remotePath[crumb.id]
            remotePath = Array(remotePath.prefix(crumb.id))
        }
        await reload()
        if let left { selection = [left] }
    }

    /// Type-to-select: typing letters selects the first item whose name starts with them.
    private var typed = ""
    private var lastTyped = Date.distantPast

    func typeSelect(_ characters: String) {
        let now = Date()
        typed = now.timeIntervalSince(lastTyped) > 1 ? characters : typed + characters
        lastTyped = now
        let prefix = typed.lowercased()
        if let match = items.first(where: { !$0.isParent && $0.name.lowercased().hasPrefix(prefix) }) {
            selection = [match.id]
        }
    }

    var focusedItem: FileItem? {
        let chosen = items.filter { selection.contains($0.id) }
        return chosen.count == 1 ? chosen.first : nil
    }

    // MARK: Time Capsule connection

    func attach(_ connection: RemoteConnection) async {
        self.connection = connection
        volumeName = connection.volumeNames.contains("Data") ? "Data" : connection.volumeNames.first
        remotePath = []
        selection = []
        await reload()
    }

    func selectVolume(_ name: String) async {
        volumeName = name
        remotePath = []
        selection = []
        await reload()
    }

    func detach() {
        connection = nil
        volumeName = nil
        remotePath = []
        loaded = []
        selection = []
        arrange()
    }

    // MARK: Delete

    /// Local items go to the Trash. Items on the Time Capsule are deleted permanently,
    /// folders with everything inside. Callers must have asked the user first.
    func delete(_ chosen: [FileItem], flag: CancelFlag) async throws {
        let chosen = chosen.filter { !$0.isParent }
        guard !chosen.isEmpty else { return }
        defer { Task { await reload() } }
        switch kind {
        case .local:
            let urls = chosen.compactMap(\.url)
            try await Task.detached(priority: .userInitiated) {
                for url in urls {
                    if flag.isCancelled { throw AFPError.cancelled }
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                }
            }.value
        case .remote:
            guard let connection, let volumeName else { return }
            let path = remotePath.joined(separator: "/")
            let names = chosen.map(\.name)
            try await connection.perform { session, volume in
                let volume = try volume(volumeName)
                let folder = try session.resolve(volume, path: path)?.id ?? AFPSession.rootDirectory
                for name in names {
                    try session.deleteItem(volume, directory: folder, name: name, isCancelled: { flag.isCancelled })
                }
            }
        }
        selection = []
    }

    // MARK: Rename

    /// Renames one item in the current folder. Never replaces: an existing name is refused.
    func rename(_ item: FileItem, to newName: String) async throws {
        guard !item.isParent, item.name != newName else { return }
        switch kind {
        case .local:
            let folder = localURL
            let oldName = item.name
            try await Task.detached(priority: .userInitiated) {
                try LocalFiles.rename(in: folder, from: oldName, to: newName)
            }.value
        case .remote:
            guard let connection, let volumeName else { return }
            let path = remotePath.joined(separator: "/")
            let oldName = item.name
            try await connection.perform { session, volume in
                let volume = try volume(volumeName)
                let folder = try session.resolve(volume, path: path)?.id ?? AFPSession.rootDirectory
                try session.renameItem(volume, directory: folder, from: oldName, to: newName)
            }
        }
        await reload()
        selection = [newName]
    }

    // MARK: New folder

    func createFolder(named name: String) async throws {
        switch kind {
        case .local:
            try FileManager.default.createDirectory(at: localURL.appendingPathComponent(name), withIntermediateDirectories: false)
        case .remote:
            guard let connection, let volumeName else { return }
            let path = remotePath.joined(separator: "/")
            _ = try await connection.perform { session, volume in
                let volume = try volume(volumeName)
                let folder = try session.resolve(volume, path: path)?.id ?? AFPSession.rootDirectory
                return try session.createDirectory(volume, directory: folder, name: name)
            }
        }
        await reload()
        selection = [name]
    }
}
