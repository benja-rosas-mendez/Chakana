import AFPClient
import Foundation

/// Thread-safe flag that a running copy checks between blocks.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}

/// A copy between this Mac and the Time Capsule, running in the background on its own session.
@MainActor
final class CopyJob: ObservableObject {
    enum Direction {
        case upload([URL], toRemotePath: [String])
        case download([Entry], fromRemotePath: [String], to: URL)
    }

    let title: String
    @Published private(set) var progress = CopyProgress()
    @Published private(set) var isFinished = false
    @Published private(set) var outcome: String?
    @Published private(set) var failed = false
    private let started = Date()
    private let flag = CancelFlag()

    init(title: String) { self.title = title }

    var bytesPerSecond: Double {
        let seconds = Date().timeIntervalSince(started)
        return seconds > 0.5 ? Double(progress.bytesDone) / seconds : 0
    }

    func cancel() { flag.cancel() }

    func run(_ direction: Direction, connection: RemoteConnection, volumeName: String,
             verify: Bool, completion: @escaping @MainActor () -> Void) {
        let flag = self.flag
        DispatchQueue.global(qos: .userInitiated).async {
            var options = TransferOptions()
            options.verify = verify
            options.isCancelled = { flag.isCancelled }
            var lastReport = DispatchTime.now().uptimeNanoseconds
            do {
                let session = try connection.makeTransferSession()
                let volume = try session.openVolume(volumeName)
                let copier = TreeCopier(session: session, volume: volume, options: options) { progress in
                    let now = DispatchTime.now().uptimeNanoseconds
                    guard now - lastReport > 100_000_000 else { return }
                    lastReport = now
                    Task { @MainActor in self.progress = progress }
                }
                let result: CopyProgress
                switch direction {
                case .upload(let urls, let path):
                    let folder = try session.resolve(volume, path: path.joined(separator: "/"))?.id ?? AFPSession.rootDirectory
                    result = try copier.upload(urls, to: folder)
                case .download(let entries, let path, let target):
                    let folder = try session.resolve(volume, path: path.joined(separator: "/"))?.id ?? AFPSession.rootDirectory
                    result = try copier.download(entries, from: folder, to: target)
                }
                Task { @MainActor in
                    self.finish(result, error: nil)
                    completion()
                }
            } catch {
                Task { @MainActor in
                    self.finish(nil, error: error)
                    completion()
                }
            }
        }
    }

    private func finish(_ result: CopyProgress?, error: Error?) {
        isFinished = true
        if let result {
            progress = result
            let copied = result.filesDone - result.skipped.count
            var text = localized("\(copied) of \(result.filesTotal) files copied (\(formatBytes(result.bytesCopied))).",
                                 es: "\(copied) de \(result.filesTotal) archivos copiados (\(formatBytes(result.bytesCopied))).")
            if !result.skipped.isEmpty {
                text += " " + localized("\(result.skipped.count) skipped because they already exist.",
                                        es: "\(result.skipped.count) omitidos porque ya existen.")
            }
            outcome = text
        } else if case AFPError.cancelled? = error {
            outcome = localized("Copy canceled. Files copied so far are kept; the unfinished one was removed.",
                                es: "Copia cancelada. Lo ya copiado se conserva; el archivo a medias se borró.")
        } else {
            failed = true
            outcome = error?.localizedDescription
        }
    }
}
