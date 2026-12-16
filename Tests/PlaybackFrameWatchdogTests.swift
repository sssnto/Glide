import Foundation
import Testing
@testable import GlideCore

@Suite struct PlaybackFrameWatchdogTests {
    private func expect(_ tracker: inout PlaybackFrameWatchdog, at seconds: Double, requested: Bool = true,
                        playing: Bool = true, frame: Bool = false, external: Bool = false, pip: Bool = false,
                        recovers: Bool, sourceLocation: SourceLocation = #_sourceLocation) {
        let actual = tracker.shouldRecover(at: Date(timeIntervalSince1970: 1_800_000_000 + seconds),
            requested: requested, playing: playing, frameReady: frame, externalPlayback: external, pictureInPicture: pip)
        #expect(actual == recovers, sourceLocation: sourceLocation)
    }

    @Test func inlineBlackScreenStillRecoversAfterSixSeconds() {
        var tracker = PlaybackFrameWatchdog()
        for time in [0.0, 1, 5, 6] { expect(&tracker, at: time, recovers: false) }
        expect(&tracker, at: 7, recovers: true)
    }
    @Test func pipMayStopInlineFramesWithoutInterruptingPlayback() {
        var tracker = PlaybackFrameWatchdog()
        for time in [0.0, 1, 6, 7, 30, 120] { expect(&tracker, at: time, pip: true, recovers: false) }
    }
    @Test func pipEntryAndExitResetTheInlineFailureDeadline() {
        var tracker = PlaybackFrameWatchdog()
        expect(&tracker, at: 0, recovers: false)
        expect(&tracker, at: 5, recovers: false)
        expect(&tracker, at: 6, pip: true, recovers: false)
        expect(&tracker, at: 120, pip: true, recovers: false)
        expect(&tracker, at: 121, recovers: false)
        expect(&tracker, at: 127, recovers: false)
        expect(&tracker, at: 128, recovers: true)
    }
    @Test func restoredInlineFrameClearsOldFailure() {
        var tracker = PlaybackFrameWatchdog()
        expect(&tracker, at: 0, recovers: false)
        expect(&tracker, at: 5, frame: true, recovers: false)
        expect(&tracker, at: 10, recovers: false)
        expect(&tracker, at: 16, recovers: false)
        expect(&tracker, at: 17, recovers: true)
    }
    @Test func pausedAndBufferingVideoMustNotAccumulateFrameFailure() {
        var tracker = PlaybackFrameWatchdog()
        expect(&tracker, at: 0, recovers: false)
        expect(&tracker, at: 5, requested: false, recovers: false)
        expect(&tracker, at: 100, requested: false, recovers: false)
        expect(&tracker, at: 101, playing: false, recovers: false)
        expect(&tracker, at: 120, playing: false, recovers: false)
        expect(&tracker, at: 121, recovers: false)
        expect(&tracker, at: 128, recovers: true)
    }
    @Test func externalPlaybackIsNotJudgedByTheInlineLayer() {
        var tracker = PlaybackFrameWatchdog()
        for time in [0.0, 7, 120] { expect(&tracker, at: time, external: true, recovers: false) }
    }
}

@Suite struct PlaybackStartupTests {
    private func playing(_ time: Double, frame: Bool = false) -> PlaybackEngineSnapshot {
        PlaybackEngineSnapshot(hasItem: true, ready: true, phase: .playing, time: time, duration: 203, frameReady: frame)
    }

    @Test func completedHistoryRestartsAtZeroButExplicitSeeksAreKept() {
        #expect(PlaybackStartup.startPosition(requested: 201, explicit: false, duration: 203) == 0)
        #expect(PlaybackStartup.startPosition(requested: 201, explicit: true, duration: 203) == 201)
        #expect(PlaybackStartup.startPosition(requested: 43, explicit: false, duration: 203) == 43)
        #expect(PlaybackStartup.startPosition(requested: .infinity, explicit: true, duration: 203) == 0)
    }

    @Test(arguments: [0.0, 43.5])
    func audioOnlyClockCannotMoveRecoveryPastTheRequestedPosition(resume: Double) {
        var startup = PlaybackStartup()
        for seconds in [0.0, 0.25, 6, 7.376, 11] {
            let snapshot = playing(resume + seconds)
            let action = startup.observe(snapshot, target: resume, seeking: false, native: true, pictureInPicture: false)
            #expect(action == .wait)
            #expect(!startup.presented)
            #expect(startup.restartPosition(requested: resume, pending: nil, clock: snapshot.time) == resume)
        }
    }

    @Test func manualSeekWinsBeforeAndAfterFirstFrame() {
        var startup = PlaybackStartup()
        let snapshot = playing(6, frame: true)
        #expect(startup.restartPosition(requested: 0, pending: 32, clock: 6) == 32)
        let waiting = startup.observe(snapshot, target: 32, seeking: true, native: true, pictureInPicture: false)
        #expect(waiting == .wait)
        #expect(startup.restartPosition(requested: 32, pending: nil, clock: 38) == 32)
        let showing = startup.observe(playing(32.1, frame: true), target: 32, seeking: false, native: true, pictureInPicture: false)
        #expect(showing == .present)
        #expect(startup.restartPosition(requested: 32, pending: nil, clock: 45) == 45)
        #expect(startup.restartPosition(requested: 45, pending: 0, clock: 45) == 0)
        #expect(startup.restartPosition(requested: 45, pending: nil, clock: .nan) == 45)
    }

    @Test func lateNativeFrameIsRealignedOnlyOnce() {
        var startup = PlaybackStartup()
        let late = playing(6, frame: true)
        let first = startup.observe(late, target: 0, seeking: false, native: true, pictureInPicture: false)
        #expect(first == .realign)
        #expect(!startup.presented)
        let retry = startup.observe(playing(0.7, frame: true), target: 0, seeking: false, native: true, pictureInPicture: false)
        #expect(retry == .present)
        #expect(startup.presented)
        let repeated = startup.observe(late, target: 0, seeking: false, native: true, pictureInPicture: false)
        #expect(repeated == .wait)
    }

    @Test(arguments: [true, false])
    func independentVideoOutputsDoNotWaitForTheInlineLayer(pip: Bool) {
        var startup = PlaybackStartup()
        var output = playing(9)
        output.externalPlayback = !pip
        output.phase = .waiting
        let waiting = startup.observe(output, target: 0, seeking: false, native: true, pictureInPicture: pip)
        #expect(waiting == .wait)
        output.phase = .playing
        let ready = startup.observe(output, target: 0, seeking: false, native: true, pictureInPicture: pip)
        #expect(ready == .present)
    }

    @Test func pausedFirstFrameAndCompatibilityEngineStayUsable() {
        var startup = PlaybackStartup()
        var paused = playing(0, frame: true)
        paused.phase = .paused
        let ready = startup.observe(paused, target: 0, seeking: false, native: true, pictureInPicture: false)
        #expect(ready == .present)
        startup = PlaybackStartup()
        let compatible = startup.observe(playing(1, frame: true), target: 0, seeking: false, native: false, pictureInPicture: false)
        #expect(compatible == .present)
    }
}

@Suite struct HLSStartupWatchdogTests {
    private func check(_ monitor: inout HLSStartupWatchdog, _ time: Double, bytes: Int64? = nil,
                       end: Double? = nil, active: Bool = true, playing: Bool = false, frame: Bool = false,
                       last: Bool = false, expected: HLSStartupWatchdog.Timeout? = nil,
                       sourceLocation: SourceLocation = #_sourceLocation) {
        let snapshot = PlaybackEngineSnapshot(hasItem: true, phase: playing ? .playing : .preparing,
                                              initialLoadedEnd: end, frameReady: frame, accessLogBytesTransferred: bytes)
        let result = monitor.sample(at: time, active: active, snapshot: snapshot, lastAttempt: last)
        #expect(result == expected, sourceLocation: sourceLocation)
    }

    @Test func emptyStreamRecoversEarlyButLastTierGetsMoreTime() {
        var monitor = HLSStartupWatchdog()
        check(&monitor, 0)
        check(&monitor, 7.9, bytes: 0)
        check(&monitor, 8, expected: .empty)
        monitor = HLSStartupWatchdog()
        check(&monitor, 0, last: true)
        check(&monitor, 24, last: true)
        check(&monitor, 25, last: true, expected: .empty)
    }

    @Test func bytesAndLoadedRangesExtendWaitingEvenBeforeDurationIsKnown() {
        var monitor = HLSStartupWatchdog()
        check(&monitor, 0)
        check(&monitor, 7, bytes: 1024)
        check(&monitor, 20, bytes: 2048)
        check(&monitor, 28, end: 1.5)
        check(&monitor, 42, end: 1.5)
        check(&monitor, 43, end: 1.5, expected: .stalled)
    }

    @Test func tinyOngoingTransfersCannotWaitForever() {
        var monitor = HLSStartupWatchdog()
        for tick in 0..<45 { check(&monitor, Double(tick), bytes: Int64(tick + 1)) }
        check(&monitor, 45, bytes: 46, expected: .deadline)
    }

    @Test func pauseSeekOutputChangesAndFrameWatchdogResetTheDeadline() {
        var monitor = HLSStartupWatchdog()
        check(&monitor, 0)
        check(&monitor, 7, active: false)
        check(&monitor, 100)
        check(&monitor, 106, playing: true)
        check(&monitor, 140)
        check(&monitor, 146, frame: true)
        check(&monitor, 180)
        check(&monitor, 187)
        check(&monitor, 188, expected: .empty)
    }
}
