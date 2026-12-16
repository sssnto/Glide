import Foundation
import Testing
@testable import GlideCore

struct PlaybackConnectivityTests {
    @Test func retriesOnlyBriefTransientFailures() {
        func delay(_ error: Error) -> Duration? { PlaybackNegotiation.delay(for: error, elapsed: .seconds(1)) }
        for code in [URLError.Code.timedOut, .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed] {
            #expect(delay(URLError(code)) == .milliseconds(650))
        }
        for code in [URLError.Code.userAuthenticationRequired, .cancelled, .serverCertificateUntrusted, .badURL] {
            #expect(delay(URLError(code)) == nil)
        }
        #expect(PlaybackNegotiation.delay(for: URLError(.timedOut), elapsed: .seconds(5)) == nil)
        for status in [502, 503, 504] {
            #expect(delay(PlaybackNegotiation.Unavailable(status: status, retryAfter: "1")) == .seconds(1))
        }
        for status in [400, 401, 403, 404, 429, 500] {
            #expect(delay(PlaybackNegotiation.Unavailable(status: status, retryAfter: nil)) == nil)
        }
        for header in ["120", "-1", "Wed, 21 Oct 2037 07:28:00 GMT"] {
            #expect(delay(PlaybackNegotiation.Unavailable(status: 503, retryAfter: header)) == nil)
        }
    }

    actor Lookup {
        var requests = 0
        var notices = 0
        func record(_ event: PlaybackNegotiation.Event) {
            if case .stage(.retry) = event { notices += 1 }
        }
        func request(succeedOnRetry: Bool) throws -> Data {
            requests += 1
            if requests == 2 && succeedOnRetry { return Data([1]) }
            throw URLError(.networkConnectionLost)
        }
    }

    @Test func oneRetryIsTheLimitEvenWhenTheServerStaysDown() async {
        for succeed in [true, false] {
            let lookup = Lookup()
            let negotiation = PlaybackNegotiation { await lookup.record($0) }
            let data = try? await negotiation.fetch {
                try await lookup.request(succeedOnRetry: succeed)
            }
            #expect(data == (succeed ? Data([1]) : nil))
            #expect(await lookup.requests == 2)
            #expect(await lookup.notices == 1)
        }
    }

    @Test func cancellationBeforeRetryDoesNotSendAnotherRequest() async {
        let lookup = Lookup()
        let task = Task {
            let negotiation = PlaybackNegotiation { event in
                await lookup.record(event)
                if case .stage(.retry) = event { withUnsafeCurrentTask { $0?.cancel() } }
            }
            return try await negotiation.fetch { try await lookup.request(succeedOnRetry: true) }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await lookup.requests == 1)
    }

    @Test func deadlineCancelsSlowRequestAndPreservesTimeoutCode() async {
        do {
            _ = try await PlaybackNegotiation.bounded(.milliseconds(30)) {
                try await Task.sleep(for: .seconds(10))
                return Data()
            }
            Issue.record("A stalled response must time out")
        } catch {
            #expect((error as? URLError)?.code == .timedOut)
        }
    }

    @Test func recursiveSelectionsShareOneRetry() async throws {
        let lookup = Lookup()
        let negotiation = PlaybackNegotiation { await lookup.record($0) }
        _ = try await negotiation.fetch { try await lookup.request(succeedOnRetry: true) }
        await #expect(throws: URLError.self) {
            try await negotiation.fetch { try await lookup.request(succeedOnRetry: false) }
        }
        #expect(await lookup.requests == 3)
        #expect(await lookup.notices == 1)
    }

    @Test func cancellationDuringLookupDoesNotReconnect() async {
        let lookup = Lookup()
        let negotiation = PlaybackNegotiation { await lookup.record($0) }
        let task = Task {
            try await negotiation.fetch {
                try await Task.sleep(for: .seconds(20))
                return Data()
            }
        }
        try? await Task.sleep(for: .milliseconds(30))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await lookup.notices == 0)
    }

    @MainActor @Test func progressBurstIsCoalescedWithoutLosingTerminalEvents() async {
        let queue = PlaybackReportQueue(), first = UUID(), second = UUID()
        var sent: [String] = []
        queue.enqueue(session: first, kind: .start) { sent.append("start1") }
        for i in 0..<10_000 {
            queue.enqueue(session: first, kind: .progress) { sent.append("old-\(i)") }
        }
        #expect(queue.pendingCount == 2)
        queue.enqueue(session: first, kind: .stop) { sent.append("stop1") }
        queue.enqueue(session: second, kind: .start) { sent.append("start2") }
        queue.enqueue(session: second, kind: .progress) { sent.append("playing") }
        queue.enqueue(session: second, kind: .progress) { sent.append("paused") }
        await queue.drain()
        #expect(sent == ["start1", "stop1", "start2", "paused"])
        #expect(queue.pendingCount == 0)
        queue.enqueue(session: second, kind: .stop) { sent.append("stop2") }
        await queue.drain()
        #expect(sent.last == "stop2")
    }

    @MainActor @Test func inFlightReportCompletesBeforeNewPosition() async {
        let queue = PlaybackReportQueue(), session = UUID()
        var sent: [Int] = []
        queue.enqueue(session: session, kind: .progress) {
            queue.enqueue(session: session, kind: .progress) { sent.append(2) }
            await Task.yield()
            queue.enqueue(session: session, kind: .progress) { sent.append(3) }
            sent.append(1)
        }
        await queue.drain()
        #expect(sent == [1, 3])
    }
}
