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
