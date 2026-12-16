import Foundation

/// Only the foreground PlaybackInfo lookup may use this retry. Never replay
/// authentication, progress, encoder creation, file operations or media bytes.
enum PlaybackNegotiation {
    struct Unavailable: LocalizedError {
        let status: Int
        let retryAfter: String?
        var errorDescription: String? { "媒体服务器暂时不可用（HTTP \(status)），请稍后重试。" }
    }

    static func delay(for error: Error, elapsed: Duration) -> Duration? {
        // A slow first response already consumed the user's waiting budget.
        guard elapsed < .seconds(5) else { return nil }
        if let failure = error as? Unavailable {
            guard [502, 503, 504].contains(failure.status) else { return nil }
            if let header = failure.retryAfter {
                guard let seconds = Int(header), (0...2).contains(seconds) else { return nil }
                return max(.milliseconds(650), .seconds(seconds))
            }
            return .milliseconds(650)
        }
        guard let error = error as? URLError else { return nil }
        switch error.code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet, .dnsLookupFailed:
            return .milliseconds(650)
        default: return nil
        }
    }

    static func fetch(reconnecting: @Sendable () async -> Void,
                      request: @Sendable () async throws -> Data) async throws -> Data {
        try Task.checkCancellation()
        let start = ContinuousClock.now
        do { return try await request() }
        catch {
            try Task.checkCancellation()
            guard let delay = delay(for: error, elapsed: start.duration(to: .now)) else { throw error }
            await reconnecting()
            try await Task.sleep(for: delay)
            try Task.checkCancellation()
            return try await request()
        }
    }
}

/// A single writer keeps server events ordered. A pending time update can
/// be superseded by a newer time update or the final position of its own session.
@MainActor
final class PlaybackReportQueue {
    enum Kind { case start, progress, stop }
    private struct Report {
        let session: UUID
        let kind: Kind
        let send: @MainActor () async -> Void
    }
    private var pending: [Report] = []
    private var worker: Task<Void, Never>?
    var pendingCount: Int { pending.count }

    func enqueue(session: UUID, kind: Kind, send: @escaping @MainActor () async -> Void) {
        if kind != .start, let last = pending.last, last.session == session, last.kind == .progress {
            pending.removeLast()
        }
        pending.append(Report(session: session, kind: kind, send: send))
        guard worker == nil else { return }
        // Finish the stop event even if its player has already been dismissed.
        worker = Task {
            defer { worker = nil }
            while !pending.isEmpty {
                let report = pending.removeFirst()
                await report.send()
            }
        }
    }

    func drain() async { await worker?.value }
}
