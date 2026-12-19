import Foundation
import Testing
@testable import ZoetCore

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

    @Test func playerGestureModeRoutesBySceneAndOverride() {
        #expect(PlayerGestureMode.allCases == [.automatic, .cinema, .feed])
        #expect(PlayerGestureMode.automatic.id == "automatic")
        #expect(PlayerGestureMode.cinema.title.contains("影院"))
        #expect(PlayerGestureMode.feed.title.contains("刷片"))

        #expect(PlayerGestureMode.automatic.usesCinemaGestures(isCinema: true, channelMode: false, isClip: false))
        #expect(!PlayerGestureMode.automatic.usesCinemaGestures(isCinema: false, channelMode: false, isClip: false))
        #expect(!PlayerGestureMode.automatic.usesCinemaGestures(isCinema: true, channelMode: true, isClip: false))
        #expect(!PlayerGestureMode.automatic.usesCinemaGestures(isCinema: true, channelMode: false, isClip: true))

        #expect(PlayerGestureMode.cinema.usesCinemaGestures(isCinema: false, channelMode: true, isClip: true))
        #expect(!PlayerGestureMode.feed.usesCinemaGestures(isCinema: true, channelMode: false, isClip: false))
    }

    @Test func doubleTapZoneClassifiesLeftCenterRightAndNonFinite() {
        #expect(DoubleTapZone.classify(x: 0, width: 100) == .backward)
        #expect(DoubleTapZone.classify(x: 29.9, width: 100) == .backward)
        #expect(DoubleTapZone.classify(x: 30, width: 100) == .toggle)
        #expect(DoubleTapZone.classify(x: 50, width: 100) == .toggle)
        #expect(DoubleTapZone.classify(x: 70, width: 100) == .toggle)
        #expect(DoubleTapZone.classify(x: 70.1, width: 100) == .forward)
        #expect(DoubleTapZone.classify(x: 120, width: 100) == .forward)
        #expect(DoubleTapZone.classify(x: -5, width: 100) == .backward)
        #expect(DoubleTapZone.classify(x: 10, width: 0) == .toggle)
        #expect(DoubleTapZone.classify(x: 10, width: -100) == .toggle)
        #expect(DoubleTapZone.classify(x: .nan, width: 100) == .toggle)
        #expect(DoubleTapZone.classify(x: 10, width: .infinity) == .toggle)
    }

    @Test func verticalLevelGestureClampsDirectionAndNonFinite() {
        #expect(VerticalLevelGesture.target(x: 199, width: 400) == .brightness)
        #expect(VerticalLevelGesture.target(x: 200, width: 400) == .volume)
        #expect(VerticalLevelGesture.target(x: .nan, width: 400) == .volume)

        let clampedLow = VerticalLevelGesture(target: .brightness, origin: -0.4)
        #expect(clampedLow.origin == 0)
        let clampedHigh = VerticalLevelGesture(target: .volume, origin: 1.8)
        #expect(clampedHigh.origin == 1)
        let nonFiniteOrigin = VerticalLevelGesture(target: .brightness, origin: .nan)
        #expect(nonFiniteOrigin.origin == 0)

        let gesture = VerticalLevelGesture(target: .brightness, origin: 0.5)
        // Small viewport uses 160pt floor: dragging up by 80pt increases by +0.5 -> 1.0
        #expect(gesture.updatedLevel(translationY: -80, height: 200) == 1.0)
        // Dragging down by 80pt decreases by -0.5 -> 0.0
        #expect(gesture.updatedLevel(translationY: 80, height: 200) == 0.0)
        // Overshoot clamps cleanly to 0...1
        #expect(gesture.updatedLevel(translationY: -400, height: 200) == 1.0)
        #expect(gesture.updatedLevel(translationY: 400, height: 200) == 0.0)
        // Taller viewport scales by height * 0.72 (1000 * 0.72 = 720)
        #expect(abs(gesture.updatedLevel(translationY: -180, height: 1000) - 0.75) < 0.0001)
        // Non-finite or invalid dimensions preserve origin
        #expect(gesture.updatedLevel(translationY: .nan, height: 500) == 0.5)
        #expect(gesture.updatedLevel(translationY: .infinity, height: 500) == 0.5)
        #expect(gesture.updatedLevel(translationY: -40, height: 0) == 0.5)
        #expect(gesture.updatedLevel(translationY: -40, height: -200) == 0.5)
        #expect(gesture.updatedLevel(translationY: -40, height: .nan) == 0.5)
    }

    @Test func temporarySpeedBoostBeginEndIdempotency() {
        var boost = TemporarySpeedBoost()
        #expect(!boost.isActive)
        #expect(boost.end() == nil)
        #expect(boost.begin(currentRate: 0) == nil)
        #expect(boost.begin(currentRate: -1) == nil)
        #expect(boost.begin(currentRate: .nan) == nil)
        #expect(boost.begin(currentRate: .infinity) == nil)
        #expect(!boost.isActive)

        #expect(boost.begin(currentRate: 1.0) == 2.0)
        #expect(boost.isActive)
        #expect(boost.savedRate == 1.0)
        // Calling begin while already active is idempotent and does not overwrite savedRate
        #expect(boost.begin(currentRate: 2.0) == nil)
        #expect(boost.savedRate == 1.0)
        #expect(boost.end() == 1.0)
        #expect(!boost.isActive)
        #expect(boost.end() == nil)

        // Already faster than targetRate keeps higher rate and restores accurately
        #expect(boost.begin(currentRate: 2.5, targetRate: 2.0) == 2.5)
        #expect(boost.end() == 2.5)
    }

    @Test func sleepTimerCountdownExpiresOnceAndReconfiguresCleanly() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var timer = PlaybackSleepTimer()
        #expect(!timer.isActive)
        #expect(timer.badgeTitle(at: start) == nil)
        let expiredInitially = timer.pollExpired(at: start)
        #expect(!expiredInitially)
        let consumedInitially = timer.consumeEndOfItem()
        #expect(!consumedInitially)

        timer.configure(.minutes(15), now: start)
        #expect(timer.isActive)
        #expect(!timer.pausesAtItemEnd)
        #expect(timer.remainingSeconds(at: start) == 900)
        #expect(timer.badgeTitle(at: start.addingTimeInterval(28)) == "定时 14:32")
        let expiredBefore = timer.pollExpired(at: start.addingTimeInterval(899))
        #expect(!expiredBefore)
        let expiredAtDeadline = timer.pollExpired(at: start.addingTimeInterval(900))
        #expect(expiredAtDeadline)
        // Polling again after expiration is idempotent and timer is reset
        #expect(!timer.isActive)
        let expiredAfter = timer.pollExpired(at: start.addingTimeInterval(901))
        #expect(!expiredAfter)

        // Reconfigure and cancel
        timer.configure(.minutes(30), now: start)
        #expect(timer.remainingSeconds(at: start) == 1800)
        timer.configure(.off, now: start)
        #expect(!timer.isActive)
        #expect(timer.deadline == nil)

        // Non-positive minutes stay off
        timer.configure(.minutes(0), now: start)
        #expect(!timer.isActive)
        timer.configure(.minutes(-5), now: start)
        #expect(!timer.isActive)
    }

    @Test func sleepTimerEndOfCurrentInterceptsOnceAndResets() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var timer = PlaybackSleepTimer()
        timer.configure(.endOfCurrent, now: start)
        #expect(timer.isActive)
        #expect(timer.pausesAtItemEnd)
        #expect(timer.deadline == nil)
        #expect(timer.badgeTitle(at: start) == "播完即停")
        let expired = timer.pollExpired(at: start.addingTimeInterval(9999))
        #expect(!expired)
        let consumedFirst = timer.consumeEndOfItem()
        #expect(consumedFirst)
        #expect(!timer.isActive)
        let consumedSecond = timer.consumeEndOfItem()
        #expect(!consumedSecond)
    }
}
