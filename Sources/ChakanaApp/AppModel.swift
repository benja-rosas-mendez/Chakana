import AFPClient
import AppKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    enum Side: Hashable { case left, right }

    struct PendingCopy: Identifiable {
        let id = UUID()
        let from: Side
        let items: [FileItem]
        let destination: String
    }

    struct PendingRename: Identifiable {
        let id = UUID()
        let side: Side
        let item: FileItem
    }

    struct PendingDelete: Identifiable {
        let id = UUID()
        let side: Side
        let items: [FileItem]
    }

    let left = PaneModel(kind: .local)
    let right = PaneModel(kind: .remote)
    @Published var active: Side = .left
    @Published var showConnect = false
    @Published var pendingCopy: PendingCopy?
    @Published var newFolderSide: Side?
    @Published var pendingRename: PendingRename?
    @Published var pendingDelete: PendingDelete?
    @Published var job: CopyJob?
    @Published var notice: String?
    @Published var verifyUploads = true

    private let defaults = UserDefaults.standard

    func pane(_ side: Side) -> PaneModel { side == .left ? left : right }
    func other(_ side: Side) -> Side { side == .left ? .right : .left }

    // MARK: Connection

    var lastHost: String { defaults.string(forKey: "lastHost") ?? "" }
    var lastUser: String { defaults.string(forKey: "lastUser") ?? "mac" }

    /// Reconnects at launch when the password for the last Time Capsule is in the keychain.
    func connectAtLaunch() {
        guard !lastHost.isEmpty, let password = Keychain.password(host: lastHost, user: lastUser) else { return }
        Task { try? await connect(host: lastHost, user: lastUser, password: password, remember: true) }
    }

    func connect(host: String, user: String, password: String, remember: Bool) async throws {
        let connection = try await RemoteConnection.connect(host: host, user: user, password: password)
        defaults.set(host, forKey: "lastHost")
        defaults.set(user, forKey: "lastUser")
        if remember {
            Keychain.save(password, host: host, user: user)
        } else {
            Keychain.delete(host: host, user: user)
        }
        await right.attach(connection)
    }

    func disconnect() { right.detach() }

    // MARK: Commands

    func refreshBoth() {
        Task {
            await left.reload()
            await right.reload()
        }
    }

    func toggleHidden() {
        left.showHidden.toggle()
        right.showHidden = left.showHidden
    }

    func prepareNewFolder() {
        guard pane(active).isReady else { return showConnectIfNeeded() }
        newFolderSide = active
    }

    func prepareDelete() {
        let pane = pane(active)
        guard pane.isReady else { return showConnectIfNeeded() }
        let items = pane.selectedItems
        guard !items.isEmpty else {
            notice = localized("Select the files or folders to delete first.",
                               es: "Primero selecciona los archivos o carpetas que quieres borrar.")
            return
        }
        pendingDelete = PendingDelete(side: active, items: items)
    }

    // MARK: Keyboard

    private var keyMonitor: Any?

    /// Total Commander style keys for the file lists. Ignored while typing in a text field or
    /// while a sheet is open, so those keys keep their usual meaning there.
    func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Local monitors run on the main thread.
            let handled = MainActor.assumeIsolated { self?.handleKey(event) ?? false }
            return handled ? nil : event
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.isKeyWindow, window.attachedSheet == nil,
              !(window.firstResponder is NSText) else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let pane = pane(active)
        switch (event.keyCode, modifiers) {
        case (51, []), (126, [.command]): // Delete (backspace) or ⌘↑: up one folder
            Task { await pane.goUp() }
        case (36, []), (76, []), (125, [.command]): // Return, Enter or ⌘↓: open
            guard let item = pane.focusedItem else { return false }
            Task { await pane.open(item) }
        case (51, [.command]), (117, []): // ⌘Delete or Forward Delete: delete, after asking
            prepareDelete()
        case (48, []), (48, [.shift]): // Tab: other pane
            active = other(active)
        default:
            guard modifiers.isSubset(of: [.shift]), let characters = event.characters,
                  let scalar = characters.unicodeScalars.first,
                  !CharacterSet.controlCharacters.contains(scalar), scalar.value < 0xF700, scalar != " "
            else { return false }
            pane.typeSelect(characters)
        }
        return true
    }

    func prepareRename() {
        let pane = pane(active)
        guard pane.isReady else { return showConnectIfNeeded() }
        let items = pane.selectedItems
        guard items.count == 1, let item = items.first else {
            notice = localized("Select one file or folder to rename.", es: "Selecciona un archivo o carpeta para renombrar.")
            return
        }
        pendingRename = PendingRename(side: active, item: item)
    }

    func prepareCopy() {
        guard job == nil || job?.isFinished == true else {
            notice = localized("A copy is already running.", es: "Ya hay una copia en curso.")
            return
        }
        guard right.isReady else { return showConnectIfNeeded() }
        let source = pane(active)
        let items = source.selectedItems
        guard !items.isEmpty else {
            notice = localized("Select the files or folders to copy first.",
                               es: "Primero selecciona los archivos o carpetas que quieres copiar.")
            return
        }
        pendingCopy = PendingCopy(from: active, items: items, destination: pane(other(active)).title)
    }

    func startCopy(_ pending: PendingCopy) {
        guard let connection = right.connection, let volumeName = right.volumeName else { return }
        let destinationSide = other(pending.from)
        let direction: CopyJob.Direction
        if pending.from == .left {
            direction = .upload(pending.items.compactMap(\.url), toRemotePath: right.remotePath)
        } else {
            direction = .download(pending.items.compactMap(\.entry), fromRemotePath: right.remotePath, to: left.localURL)
        }
        let count = pending.items.count
        let job = CopyJob(title: localized("Copying \(count) item(s) to \(pending.destination)",
                                           es: "Copiando \(count) elemento(s) a \(pending.destination)"))
        self.job = job
        job.run(direction, connection: connection, volumeName: volumeName, verify: verifyUploads) { [weak self] in
            guard let self else { return }
            Task { await self.pane(destinationSide).reload() }
        }
    }

    private func showConnectIfNeeded() {
        if !right.isReady { showConnect = true }
    }
}
