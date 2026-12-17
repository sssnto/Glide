import AVFoundation
import Observation
import UIKit

/// The two decoders have independent I/O but only this session can move them.
/// No single-video queue, resume, progress reporting or automatic next item.
@Observable @MainActor
final class DualAngleSession {
    enum Phase: String { case preparing, aligning, buffering, playing, paused, ended, failed }
    enum Camera: String { case a = "A", b = "B" }

    @MainActor final class Lane {
        let camera: Camera
        let engine = NativePlaybackEngine()
        var previews = PlaybackPreviewFrames()
        var player: AVPlayer { engine.player }
        var resource: PlaybackResource?
        var loading: Task<Void, Never>?
        var loaded = false
        var primed = false

        init(_ camera: Camera) {
            self.camera = camera
            player.allowsExternalPlayback = false
            // This session owns the buffer barrier and schedules both clocks.
            player.automaticallyWaitsToMinimizeStalling = false
        }

        func suspend() {
            player.isMuted = true
            player.pause()
            player.cancelPendingPrerolls()
            engine.cancelPendingSeeks()
            primed = false
        }

        func release(server: MediaServer?) {
            loading?.cancel()
            loading = nil
            suspend()
            engine.stop()
            previews = PlaybackPreviewFrames()
            loaded = false
            if let resource, resource.isTranscoding, let server {
                Task { try? await MediaClient.shared.stopTranscoding(server: server, resource: resource) }
            }
            resource = nil
        }
    }

    let a = Lane(.a)
    let b = Lane(.b)
    private var lanes: [Lane] { [a, b] }
    private(set) var phase = Phase.preparing
    private(set) var timeline: DualAngleTimeline?
    private(set) var position = 0.0
    private(set) var wantsPlay = true
    private(set) var audio = Camera.a
    private(set) var failure: String?
    private(set) var compatible = false
    private var pair: DualAnglePair?
    private let owner = UUID()
    @ObservationIgnored private var run = UUID()
    @ObservationIgnored private var alignment = UUID()
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var stageStart = ContinuousClock.now
    @ObservationIgnored private var lastProgress = ContinuousClock.now
    @ObservationIgnored private var corrections = 0
    @ObservationIgnored private var dragging = false

    func open(_ pair: DualAnglePair, compatible: Bool = false) {
        let resume = position, offset = timeline?.offset ?? 0
        close()
        self.pair = pair
        self.compatible = compatible
        failure = nil
        timeline = nil
        wantsPlay = true
        phase = .preparing
        stageStart = .now
        corrections = 0
        let token = run
        monitor = Task { [weak self] in
            guard let owner = self?.owner else { return }
            do {
                try await PlaybackAudioSession.activate(owner: owner)
                guard let self, self.run == token, !Task.isCancelled else { return }
                self.prepare(self.a, video: pair.a, server: pair.server, token: token)
                self.prepare(self.b, video: pair.b, server: pair.server, token: token)
            } catch {
                if self?.run == token { self?.fail("无法启用音频，请稍后重试。") }
                return
            }
            while !Task.isCancelled {
                guard let self, self.run == token else { return }
                self.tick(resume: resume, offset: offset)
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    private func prepare(_ lane: Lane, video: Video, server: MediaServer?, token: UUID) {
        let quality: PlaybackQuality = compatible ? .hd720 : .automatic
        lane.loading = Task { [weak self] in
            do {
                let resource: PlaybackResource
                if quality == .automatic, DownloadStore.shared.canReuse(videoID: video.id, sourceID: nil),
                   let url = DownloadStore.shared.localURL(videoID: video.id) {
                    resource = PlaybackResource(url: url, delivery: .local)
                } else {
                    resource = try await MediaClient.shared.playback(video: video, server: server, quality: quality,
                                                                      negotiation: PlaybackNegotiation { _ in })
                }
                guard let self, self.run == token, !Task.isCancelled else {
                    if let server, resource.isTranscoding {
                        Task { try? await MediaClient.shared.stopTranscoding(server: server, resource: resource) }
                    }
                    return
                }
                lane.resource = resource
                let options = PlaybackEngineOptions(allowsCellular: PlaybackPreferences.cellularPlayback,
                    subtitleScale: PlaybackPreferences.subtitleScale, forwardBuffer: 3,
                    peakBitrate: quality == .hd720 ? 3_000_000 : 0, muted: true)
                try await lane.engine.load(resource, preload: nil, options: options)
                guard self.run == token, !Task.isCancelled else { return }
                lane.loaded = true
            } catch {
                guard let self, self.run == token, !Task.isCancelled else { return }
                self.fail((error as? URLError)?.code == .timedOut ? "请求超时，请检查网络与媒体服务器。" : "无法读取视频，请检查连接、权限或视频格式。", lane)
            }
        }
    }

    private func tick(resume: Double, offset: Double) {
        guard !dragging else { return }
        if let lane = lanes.first(where: { $0.player.currentItem?.status == .failed }) {
            fail("无法解码或读取视频。", lane)
            return
        }
        let elapsed = stageStart.duration(to: .now)
        switch phase {
        case .preparing:
            if let waiting = lanes.first(where: { !$0.loaded || $0.player.currentItem?.status != .readyToPlay }) {
                if elapsed > .seconds(24) { fail("准备超时，请检查连接或重试。", waiting) }
                return
            }
            func length(_ lane: Lane, fallback: Double) -> Double {
                let value = lane.player.currentItem?.duration.seconds ?? 0
                return value.isFinite && value > 0 ? value : fallback
            }
            guard let pair, var range = DualAngleTimeline(a: length(a, fallback: pair.a.duration),
                                                          b: length(b, fallback: pair.b.duration)) else {
                if elapsed > .seconds(24) { fail("无法获取两段视频的时长，请选择有固定时长的视频。") }
                return
            }
            _ = range.adjust(to: offset, at: 0)
            timeline = range
            align(to: resume)
        case .aligning, .buffering:
            if elapsed > .seconds(16) {
                fail("等待画面超时，请检查网络或更换片源。", lanes.first { !$0.primed || !$0.engine.snapshot.frameReady })
            } else if lanes.allSatisfy({ $0.primed && $0.engine.snapshot.frameReady }) {
                startTogether()
            }
        case .playing:
            guard let timeline, elapsed > .milliseconds(160) else { return }
            let playing = lanes.allSatisfy { $0.player.timeControlStatus == .playing }
            switch timeline.sample(a: a.player.currentTime().seconds, b: b.player.currentTime().seconds,
                                   bothPlaying: playing, previous: position) {
            case .ended: finish()
            case .realign(let target): recover(at: target)
            case .progress(let time):
                if time > position + 0.01 {
                    lastProgress = .now
                    if elapsed > .seconds(2) { corrections = 0 }
                }
                if lastProgress.duration(to: .now) > .seconds(2) { recover(at: time) }
                else { position = time }
            }
        case .paused, .ended, .failed: break
        }
    }

    private func recover(at time: Double) {
        corrections += 1
        guard corrections <= 4 else { fail("两个视角无法保持同步，请检查连接或降低画质。"); return }
        align(to: time, buffering: true)
    }

    private func halt() {
        alignment = UUID()
        for lane in lanes { lane.suspend() }
    }

    private func align(to target: Double, buffering: Bool = false) {
        guard let timeline, failure == nil else { return }
        halt()
        stageStart = .now
        phase = buffering ? .buffering : .aligning
        position = timeline.clamp(target)
        if position >= timeline.duration { wantsPlay = false }
        // At the exact duration AVPlayer may expose no frame to preroll.
        let times = timeline.times(at: min(position, max(0, timeline.duration - 0.04)))
        let end = timeline.times(at: timeline.duration)
        let token = alignment
        for lane in lanes {
            let limit = lane === a ? end.a : end.b
            let length = lane === a ? timeline.lengthA : timeline.lengthB
            let desired = limit < length - 0.001 ? limit : nil
            let existing = lane.player.currentItem?.forwardPlaybackEndTime.seconds
            if desired != existing.flatMap({ $0.isFinite ? $0 : nil }) {
                lane.engine.setPlaybackEnd(desired)
            }
            positionLane(lane, at: lane === a ? times.a : times.b, token: token)
        }
    }

    private func positionLane(_ lane: Lane, at target: Double, token: UUID, retry: Bool = false) {
        lane.engine.seek(to: target, tolerance: retry ? 1.0 / 30 : 0) { [weak self, weak lane] finished, _ in
            guard let self, let lane, self.alignment == token else { return }
            // A segmented item may interrupt the first seek while changing
            // rendition. Retry only the unfinished lane, keeping both muted.
            guard finished, lane.player.status == .readyToPlay else {
                guard !retry else { self.fail("无法定位到这个时间点。", lane); return }
                Task { @MainActor [weak self, weak lane] in
                    try? await Task.sleep(for: .milliseconds(160))
                    guard let self, let lane, self.alignment == token else { return }
                    self.positionLane(lane, at: target, token: token, retry: true)
                }
                return
            }
            if !self.wantsPlay { lane.primed = true; return }
            lane.player.preroll(atRate: 1) { [weak self, weak lane] ready in
                Task { @MainActor in
                    guard let self, let lane, self.alignment == token else { return }
                    if ready { lane.primed = true }
                    else { self.fail("无法缓冲这个视角。", lane) }
                }
            }
        }
    }

    private func startTogether() {
        guard let timeline else { return }
        if position >= timeline.duration { finish(); return }
        guard wantsPlay else { phase = .paused; return }
        let times = timeline.times(at: position)
        let host = CMClockGetTime(CMClockGetHostTimeClock()) + CMTime(value: 60, timescale: 1000)
        phase = .playing
        stageStart = .now
        lastProgress = stageStart
        for lane in lanes {
            lane.player.isMuted = lane.camera != audio
            lane.player.setRate(1, time: CMTime(seconds: lane === a ? times.a : times.b, preferredTimescale: 600),
                                atHostTime: host)
        }
    }

    func pause() {
        wantsPlay = false
        if phase == .playing {
            if let timeline {
                position = timeline.clamp(min(a.player.currentTime().seconds - timeline.startA,
                                              b.player.currentTime().seconds - timeline.startB))
            }
            halt()
            phase = .paused
        }
    }

    func toggle() {
        guard let timeline, failure == nil, !dragging else { return }
        if wantsPlay { pause() }
        else {
            wantsPlay = true
            corrections = 0
            align(to: position >= timeline.duration - 0.025 ? 0 : position)
        }
    }

    func preview(_ camera: Camera, at position: Double) async -> UIImage? {
        guard let pair, let timeline, dragging else { return nil }
        let token = run
        let times = timeline.times(at: min(position, max(0, timeline.duration - 0.05)))
        let lane = camera == .a ? a : b
        guard let resource = lane.resource else { return nil }
        let image = await lane.previews.frame(at: camera == .a ? times.a : times.b,
                                              video: camera == .a ? pair.a : pair.b, server: pair.server,
                                              resource: resource, engine: lane.engine)
        return run == token && dragging && !Task.isCancelled ? image : nil
    }

    func beginScrub() {
        guard timeline != nil, failure == nil else { return }
        dragging = true
        halt()
    }

    func seek(to seconds: Double) {
        dragging = false
        corrections = 0
        align(to: seconds)
    }

    func calibrate(_ offset: Double) {
        guard var range = timeline else { return }
        let target = range.adjust(to: offset, at: position)
        timeline = range
        seek(to: target)
    }

    func listen(to camera: Camera) {
        audio = camera
        for lane in lanes { lane.player.isMuted = phase != .playing || lane.camera != audio || dragging }
    }

    private func finish() {
        halt()
        position = timeline?.duration ?? position
        wantsPlay = false
        phase = .ended
    }

    private func fail(_ message: String, _ lane: Lane? = nil) {
        failure = (lane.map { "视角 \($0.camera.rawValue) " } ?? "") + message
        phase = .failed
        close()
    }

    func close() {
        run = UUID()
        alignment = UUID()
        monitor?.cancel()
        monitor = nil
        dragging = false
        wantsPlay = false
        for lane in lanes { lane.release(server: pair?.server) }
        PlaybackAudioSession.release(owner: owner)
    }
}
