import AFPClient
import Foundation

/// A signed-in connection to the Time Capsule, used for browsing.
/// Calls run one at a time on their own queue, because an AFP session is not thread-safe.
/// Copies open a separate session, so browsing stays responsive while they run.
final class RemoteConnection: @unchecked Sendable {
    let host: String
    let user: String
    let serverName: String
    let volumeNames: [String]
    private let password: String
    private let queue = DispatchQueue(label: "chakana.browse")
    private var session: AFPSession?
    private var volumes: [String: Volume] = [:]

    private init(host: String, user: String, password: String) throws {
        self.host = host
        self.user = user
        self.password = password
        let session = try AFPSession(host: host, username: user, password: password)
        self.session = session
        volumeNames = try session.volumeNames()
        serverName = (try? AFPSession.serverInfo(host: host).name) ?? host
    }

    static func connect(host: String, user: String, password: String) async throws -> RemoteConnection {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try RemoteConnection(host: host, user: user, password: password) })
            }
        }
    }

    /// Runs `body` with the browsing session, signing in again once if the connection was lost,
    /// for instance after the Time Capsule went to sleep.
    func perform<T: Sendable>(_ body: @escaping (AFPSession, (String) throws -> Volume) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    do {
                        return try body(self.liveSession(), self.volume)
                    } catch let error as AFPError where Self.isConnectionLoss(error) {
                        self.session = nil
                        return try body(self.liveSession(), self.volume)
                    }
                })
            }
        }
    }

    /// A new session for a copy, so that browsing is not blocked while it runs.
    func makeTransferSession() throws -> AFPSession {
        try AFPSession(host: host, username: user, password: password)
    }

    private func liveSession() throws -> AFPSession {
        if let session { return session }
        volumes = [:]
        let session = try AFPSession(host: host, username: user, password: password)
        self.session = session
        return session
    }

    private func volume(_ name: String) throws -> Volume {
        if let volume = volumes[name] { return volume }
        let volume = try liveSession().openVolume(name)
        volumes[name] = volume
        return volume
    }

    private static func isConnectionLoss(_ error: AFPError) -> Bool {
        switch error {
        case .disconnected, .timeout, .network: return true
        default: return false
        }
    }
}
