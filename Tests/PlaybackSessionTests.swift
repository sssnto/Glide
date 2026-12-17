import Foundation
import Testing
@testable import GlideCore

struct PlaybackSessionTests {
    private func video(_ id: String, remote: Bool = false, offlineOnly: Bool = false) -> Video {
        Video(id: id, title: id, subtitle: "", url: remote ? URL(string: "https://example.org/file") : URL(fileURLWithPath: "/tmp/demo.mp4"), offlineOnly: offlineOnly)
    }

    @Test func expansionStartsAfterFirstFrameAndConsumesOneCompletion() {
        var state = QueueExpansion()
        state.request(frameReady: false)
        #expect(state.phase == .waitingForFrame)
        state.frameDisplayed()
        #expect(state.phase == .loading)
        state.reachedEnd(of: "a")
        state.frameDisplayed()
        state.request(frameReady: false)
        #expect(state.phase == .loading)
        let first = state.finish(currentID: "a")
        let second = state.finish(currentID: "a")
        #expect(first && !second)
        state.request(frameReady: true)
        #expect(state.phase == .finished)
    }

    @Test func userSelectionReplayOrRetryDoesNotSkipAnotherVideo() {
        for action in ["different", "replayed", "retry"] {
            var state = QueueExpansion()
            state.request(frameReady: true)
            state.reachedEnd(of: "a")
            if action == "replayed" { state.cancelAdvance() }
            if action == "retry" {
                state.fail()
                #expect(!state.pending)
                state.request(frameReady: true)
                #expect(state.phase == .loading)
            }
            let advance = state.finish(currentID: action == "different" ? "b" : "a")
            #expect(!advance)
        }
    }

    @Test func adjacentPlanHonorsReadinessAndSource() {
        var queue = PlaybackQueue(videos: [video("a"), video("b"), video("c")], mode: .sequential)
        #expect(AdjacentPlaybackPlan.make(queue: queue, enabled: true, stable: false) == .suspend)
        #expect(AdjacentPlaybackPlan.make(queue: queue, enabled: false, stable: true) == .cancel)
        #expect(AdjacentPlaybackPlan.make(queue: queue, enabled: true, stable: true) ==
                .prepare(current: "a", ids: ["b", "c"], delay: .milliseconds(60)))
        queue.replaceVideos([video("a"), video("b", remote: true), video("c", offlineOnly: true)])
        #expect(AdjacentPlaybackPlan.make(queue: queue, enabled: true, stable: true) ==
                .prepare(current: "a", ids: ["b"], delay: .milliseconds(350)))
        queue.select("c")
        #expect(AdjacentPlaybackPlan.make(queue: queue, enabled: true, stable: true) == .cancel)
    }

    @Test func selectionAndShuffleUpdateTheActualPrefetchOrder() {
        var queue = PlaybackQueue(videos: ["a", "b", "c", "d"].map { video($0) }, mode: .sequential, startID: "d")
        queue.select("b")
        #expect(queue.neighbours.map(\.id) == ["a", "c"])
        let moved = queue.move(Int.max)
        #expect(!moved)
        #expect(queue.current?.id == "b")
        queue.setMode(.random, shuffle: { $0.reversed() })
        #expect(queue.neighbours.map(\.id) == ["d", "c"])
        queue.move(1)
        #expect(queue.current?.id == "d")
        queue.move(-1)
        #expect(queue.current?.id == "b")
    }

    @Test func opaqueIdentifiersCannotCollide() {
        let first = PlaybackQueue(videos: [video("a"), video("b,c"), video("d")], mode: .sequential)
        let second = PlaybackQueue(videos: [video("a"), video("b"), video("c,d")], mode: .sequential)
        #expect(AdjacentPlaybackPlan.make(queue: first, enabled: true, stable: true) !=
                AdjacentPlaybackPlan.make(queue: second, enabled: true, stable: true))
    }

    @Test func diagonalDragsAndDirectionReversals() {
        var swipe = PlaybackSwipe(itemID: "a")
        #expect(swipe.update(x: 80, y: -85, velocityY: -1200, currentID: "a") == nil)
        #expect(swipe.update(x: 10, y: -75, velocityY: 0, currentID: "a") == .move(1))
        #expect(swipe.update(x: 10, y: -12, velocityY: 0, currentID: "a") == nil)
        #expect(swipe.update(x: 70, y: 3, velocityY: 0, currentID: "a") == nil)
        #expect(swipe.update(x: 10, y: 120, velocityY: 0, currentID: "b") == nil)
    }

    @Test func quickFlickRequiresIntentAndConsistentVelocity() {
        var swipe = PlaybackSwipe(itemID: "a")
        #expect(swipe.update(x: 2, y: 24, velocityY: 1600, currentID: "a") == nil)
        #expect(swipe.update(x: 2, y: 45, velocityY: -1100, currentID: "a") == nil)
        #expect(swipe.update(x: 2, y: 45, velocityY: 1100, currentID: "a") == .move(-1))
        #expect(swipe.update(x: 4, y: -40, velocityY: -900, currentID: "a") == .move(1))
    }

    @Test func horizontalScrubLocksAxisAndReportsReversals() {
        var swipe = PlaybackSwipe(itemID: "a")
        #expect(swipe.update(x: 10, y: 0, velocityY: 0, currentID: "a") == nil)
        #expect(swipe.update(x: 90, y: 10, velocityY: 0, currentID: "a") == .scrub(90))
        #expect(swipe.update(x: 12, y: 180, velocityY: 1000, currentID: "a") == .scrub(12))
        #expect(swipe.update(x: -90, y: 0, velocityY: 0, currentID: "a") == .scrub(-90))
        #expect(swipe.update(x: 0, y: 0, velocityY: 0, currentID: "a") == .scrub(0))
        #expect(swipe.update(x: 80, y: 0, velocityY: 0, currentID: "b") == nil)
    }

    @Test func scrubbingUsesTheVisibleRangeAndOneFixedOrigin() throws {
        let range = try #require(ScrubRange(position: 15, duration: 60))
        #expect(range.translated(by: 0.5) == range.clamp(45))
        #expect(range.translated(by: -0.25) == 0)
        #expect(range.translated(by: 0) == 15)
        #expect(range.translated(by: -2) == 0)
        #expect(range.translated(by: 2) == 60)
        #expect(range.translated(by: .nan) == 15)
        #expect(ScrubRange(position: .nan, duration: 2) == nil)
        #expect(ScrubRange(position: 3, duration: .infinity) == nil)
        #expect(ScrubRange(position: 4, duration: 0) == nil)
    }
}
