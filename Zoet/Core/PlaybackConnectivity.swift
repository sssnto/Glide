import Foundation

/// One foreground open, including any follow-up selection of source or tracks.
/// Only PlaybackInfo may retry. Never replay media, progress or file operations.
actor PlaybackNegotiation {
    enum Stage: String, Codable, Sendable {
        case source = "source_detail"
        case info = "playback_info"
        case retry = "playback_info_retry"
        case subtitle = "server_subtitle"
        case master = "hls_master"

        var title: String {
            switch self {
            case .source: return "读取媒体信息"
            case .info: return "获取播放地址"
            case .retry: return "重新获取播放地址"
            case .subtitle: return "读取服务器字幕"
            case .master: return "读取播放列表"
            }
        }
    }
    enum Event: Sendable {
        case stage(Stage)
        case response(seconds: TimeInterval, timedOut: Bool)
        case masterFallback
    }
    let notify: @Sendable (Event) async -> Void
    private var retried = false

    init(notify: @escaping @Sendable (Event) async -> Void) {
        self.notify = notify
    }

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

    /// A URLSession idle timeout alone can be reset indefinitely by a trickle
    /// of bytes. Race only cancellable network I/O, never a shared cache task.
    static func bounded(_ limit: Duration, request: @escaping @Sendable () async throws -> Data) async throws -> Data {
        try Task.checkCancellation()
        return try await withThrowingTaskGroup(of: Data.self) { group in
            defer { group.cancelAll() }
            group.addTask {
                try Task.checkCancellation()
                return try await request()
            }
            group.addTask {
                try await Task.sleep(for: limit)
                throw URLError(.timedOut)
            }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }

    func fetch(request: @escaping @Sendable () async throws -> Data) async throws -> Data {
        try Task.checkCancellation()
        await notify(.stage(.info))
        while true {
            try Task.checkCancellation()
            let start = ContinuousClock.now
            do {
                // Leave time for one retry within the existing 5 s eligibility window.
                let data = try await Self.bounded(retried ? .seconds(8) : .seconds(4), request: request)
                try Task.checkCancellation()
                await notify(.response(seconds: start.duration(to: .now).timeInterval, timedOut: false))
                return data
            } catch {
                try Task.checkCancellation()
                let elapsed = start.duration(to: .now)
                await notify(.response(seconds: elapsed.timeInterval, timedOut: (error as? URLError)?.code == .timedOut))
                guard !retried, let delay = Self.delay(for: error, elapsed: elapsed) else { throw error }
                retried = true
                await notify(.stage(.retry))
                try await Task.sleep(for: delay)
            }
        }
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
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
