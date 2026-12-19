import Foundation
import CoreGraphics

enum PlaybackEngineID: String, Codable, Sendable { case avPlayer, vlc }

/// Generic URLs stay native. Network compatibility requires a verified source.
enum PlaybackEngineSelection {
    static func resolve(preferred: PlaybackEngineID, localFile: Bool, hasHeaders: Bool, smb: Bool = false, webDAV: Bool = false) -> PlaybackEngineID {
        if smb && !hasHeaders { return .vlc }
        if webDAV && !localFile { return preferred }
        return localFile && !hasHeaders ? preferred : .avPlayer
    }
}

enum PlaybackEngineCapability: String, Hashable, Sendable {
    case pictureInPicture, externalPlayback, timelinePreview, tracks, preloading, aspectFill
}

struct PlaybackEngineDescriptor: Equatable, Sendable {
    var id: PlaybackEngineID
    var title: String
    var capabilities: Set<PlaybackEngineCapability>
    static let native = Self(id: .avPlayer, title: "AVPlayer · 系统播放器",
        capabilities: [.pictureInPicture, .externalPlayback, .timelinePreview, .tracks, .preloading, .aspectFill])
}

struct PlaybackTrack: Identifiable, Equatable, Hashable, Sendable {
    enum Kind: String, Sendable { case audio, subtitle }
    var id: String
    var kind: Kind
    var displayName: String
    var language: String?
    var forced: Bool
}

enum EnginePlaybackPhase: Sendable { case idle, preparing, playing, paused, waiting, failed }

struct PlaybackEngineSnapshot {
    var hasItem = false
    var ready = false
    var phase: EnginePlaybackPhase = .idle
    var time: Double = 0
    var duration: Double = 0
    var buffered: [BufferedRange] = []
    // AVPlayer may report loaded ranges before the duration becomes finite.
    var initialLoadedEnd: Double?
    var loadedMediaEnd: Double { max(initialLoadedEnd ?? 0, buffered.last?.end ?? 0) }
    var frameReady = false
    var externalPlayback = false
    var width: Int?
    var height: Int?
    var bitrate: Int?
    var indicatedBitrate: Int?
    var droppedVideoFrames: Int?
    var nativeStalls: Int?
    var waitingReason: String?
    var bufferEmpty: Bool?
    var rebufferCount: Int?
    var lastResumeBufferedAhead: Double?
    var rebufferElapsedSeconds: Double?
    var lastRebufferSeconds: Double?
    var bufferFull: Bool?
    var likelyToKeepUp: Bool?
    var nativeTimeControlStatus: String?
    var accessLogBytesTransferred: Int64?
    var accessLogTransferSeconds: Double?
}

/// A decoder clock may run for seconds before there is a picture. Keep the
/// requested position authoritative until this attempt has a usable output.
struct PlaybackStartup: Equatable {
    enum Action: Equatable { case wait, realign, present }
    private(set) var presented = false
    private var realigned = false

    static func startPosition(requested: Double, explicit: Bool, duration: Double) -> Double {
        guard requested.isFinite, requested > 0 else { return 0 }
        return explicit || WatchProgress.canResume(position: requested, duration: duration) ? requested : 0
    }

    mutating func observe(_ snapshot: PlaybackEngineSnapshot, target: Double, seeking: Bool,
                          native: Bool, pictureInPicture: Bool) -> Action {
        guard !presented, !seeking, snapshot.hasItem, snapshot.ready else { return .wait }
        let separateOutput = snapshot.externalPlayback || pictureInPicture
        guard snapshot.frameReady || (separateOutput && snapshot.phase == .playing) else { return .wait }
        // A late inline frame can still arrive before the watchdog expires.
        // Correct once, allowing for frame rounding and inexact stream seeks.
        if native, !separateOutput, !realigned, snapshot.time.isFinite, snapshot.time - target > 0.5 {
            realigned = true
            return .realign
        }
        presented = true
        return .present
    }

    func restartPosition(requested: Double, pending: Double?, clock: Double) -> Double {
        if let pending { return pending }
        guard presented, clock.isFinite, clock > 0 else { return requested }
        return clock
    }
}

/// An old async load, seek, or thumbnail must never publish into a newer item.
struct PlaybackEngineLifetime {
    struct Seek: Equatable { let load: UUID; let request: UUID }
    private(set) var load = UUID()
    private var seek: Seek?
    mutating func begin() -> UUID { load = UUID(); seek = nil; return load }
    func accepts(_ token: UUID) -> Bool { token == load }
    mutating func beginSeek() -> Seek {
        let token = Seek(load: load, request: UUID()); seek = token; return token
    }
    mutating func finishSeek(_ token: Seek) -> Bool {
        guard token == seek, token.load == load else { return false }
        seek = nil; return true
    }
    mutating func cancelSeek() { seek = nil }
}

enum MediaContainer: String, Codable, Sendable {
    case mp4, quickTime, matroska, avi, transportStream, unknown
    var title: String {
        switch self {
        case .mp4: "MP4 / ISO Base Media"
        case .quickTime: "QuickTime / MOV"
        case .matroska: "Matroska / WebM"
        case .avi: "AVI"
        case .transportStream: "MPEG-TS"
        case .unknown: "未识别"
        }
    }
    /// A bounded signature hint, independent of the extension; never a decode guarantee.
    static func identify(_ data: Data) -> Self {
        let b = Array(data.prefix(4096))
        if b.starts(with: [0x1a, 0x45, 0xdf, 0xa3]) { return .matroska }
        if b.count >= 12, String(bytes: b[0..<4], encoding: .ascii) == "RIFF",
           String(bytes: b[8..<12], encoding: .ascii) == "AVI " { return .avi }
        if b.count >= 12, String(bytes: b[4..<8], encoding: .ascii) == "ftyp" {
            return String(bytes: b[8..<12], encoding: .ascii) == "qt  " ? .quickTime : .mp4
        }
        if b.count >= 8, ["moov", "mdat", "wide"].contains(String(bytes: b[4..<8], encoding: .ascii) ?? "") { return .quickTime }
        if b.count > 376, b[0] == 0x47, b[188] == 0x47, b[376] == 0x47 { return .transportStream }
        return .unknown
    }
}

struct LocalMediaInspection: Codable, Equatable, Sendable {
    var container: MediaContainer = .unknown
    var playable: Bool?
    var videoTracks: Int?
    var audioTracks: Int?
    var subtitleTracks: Int?
    var videoCodec: String?
    var audioCodecs: [String] = []
    var hasNoVideo: Bool { playable == true && videoTracks == 0 }
    var summary: String { playable.map { $0 ? "系统允许尝试播放" : "系统判定不可播放" } ?? "未能完成系统检查" }
    var failureMessage: String? {
        if hasNoVideo { return "此文件没有视频轨道。当前版本用于视频观看，请选择含画面的视频文件。" }
        if playable == false { return "当前播放器无法播放此文件。文件可能损坏，或封装、编码不受系统支持。可尝试兼容的 MP4／MOV 文件，或通过 Jellyfin 转码观看。" }
        return nil
    }
}

struct MediaSpecBadge: Identifiable, Equatable, Sendable {
    enum Category: String, Sendable { case resolution, dynamicRange, audio, transport }
    let id: String
    let title: String
    let category: Category
    let highlighted: Bool
}

enum MediaSpecAnalyzer {
    static func analyze(
        width: Int?,
        height: Int?,
        videoRangeType: String? = nil,
        colorTransfer: String? = nil,
        videoCodec: String? = nil,
        dvProfile: Int? = nil,
        audioChannels: Int? = nil,
        audioCodec: String? = nil,
        audioTitle: String? = nil,
        engine: PlaybackEngineID,
        deliveryRaw: String? = nil,
        isOffline: Bool = false,
        isTranscoding: Bool = false
    ) -> [MediaSpecBadge] {
        var badges: [MediaSpecBadge] = []

        // 1. Resolution
        let w = width ?? 0, h = height ?? 0
        if w >= 3800 || h >= 2000 {
            badges.append(MediaSpecBadge(id: "res.4k", title: "4K", category: .resolution, highlighted: true))
        } else if w >= 2500 || h >= 1400 {
            badges.append(MediaSpecBadge(id: "res.2k", title: "2K", category: .resolution, highlighted: false))
        } else if w >= 1900 || h >= 1060 {
            badges.append(MediaSpecBadge(id: "res.1080p", title: "1080p", category: .resolution, highlighted: false))
        } else if w >= 1260 || h >= 700 {
            badges.append(MediaSpecBadge(id: "res.720p", title: "720p", category: .resolution, highlighted: false))
        }

        // 2. Dynamic range
        let range = (videoRangeType ?? "").lowercased()
        let transfer = (colorTransfer ?? "").lowercased()
        let vCodec = (videoCodec ?? "").lowercased()
        if dvProfile != nil || range.contains("dovi") || range.contains("dolby") || vCodec.contains("dvhe") || vCodec.contains("dvh1") || vCodec.contains("dovi") {
            badges.append(MediaSpecBadge(id: "dr.dv", title: "Dolby Vision", category: .dynamicRange, highlighted: true))
        } else if range.contains("hdr10+") || range.contains("hdr10plus") {
            badges.append(MediaSpecBadge(id: "dr.hdr10plus", title: "HDR10+", category: .dynamicRange, highlighted: true))
        } else if range.contains("hdr10") || transfer.contains("smpte2084") || transfer.contains("st2084") || transfer.contains("pq") {
            badges.append(MediaSpecBadge(id: "dr.hdr10", title: "HDR10", category: .dynamicRange, highlighted: true))
        } else if range.contains("hlg") || transfer.contains("arib") || transfer.contains("hlg") {
            badges.append(MediaSpecBadge(id: "dr.hlg", title: "HLG", category: .dynamicRange, highlighted: true))
        } else if range.contains("hdr") || transfer.contains("hdr") {
            badges.append(MediaSpecBadge(id: "dr.hdr", title: "HDR", category: .dynamicRange, highlighted: true))
        }

        // 3. Audio
        let aCodec = (audioCodec ?? "").lowercased()
        let aTitle = (audioTitle ?? "").lowercased()
        let inferredChannels = audioChannels ?? (aTitle.contains("7.1") ? 8 : aTitle.contains("5.1") ? 6 : nil)
        if aTitle.contains("atmos") || aCodec.contains("atmos") {
            badges.append(MediaSpecBadge(id: "audio.atmos", title: "Atmos", category: .audio, highlighted: true))
        } else if let ch = inferredChannels, ch >= 8 {
            badges.append(MediaSpecBadge(id: "audio.71", title: "7.1", category: .audio, highlighted: false))
        } else if let ch = inferredChannels, ch >= 6 {
            badges.append(MediaSpecBadge(id: "audio.51", title: "5.1", category: .audio, highlighted: false))
        } else if aCodec.contains("truehd") || aTitle.contains("truehd") {
            badges.append(MediaSpecBadge(id: "audio.truehd", title: "TrueHD", category: .audio, highlighted: false))
        } else if aCodec.contains("dts") || aTitle.contains("dts") {
            badges.append(MediaSpecBadge(id: "audio.dts", title: "DTS", category: .audio, highlighted: false))
        } else if aCodec.contains("flac") || aTitle.contains("flac") {
            badges.append(MediaSpecBadge(id: "audio.flac", title: "FLAC", category: .audio, highlighted: false))
        }

        // 4. Transport
        if engine == .vlc {
            badges.append(MediaSpecBadge(id: "tx.vlc", title: "兼容 VLC", category: .transport, highlighted: false))
        } else if isOffline {
            badges.append(MediaSpecBadge(id: "tx.offline", title: "离线原片", category: .transport, highlighted: false))
        } else if isTranscoding || deliveryRaw == "videoConversion" {
            badges.append(MediaSpecBadge(id: "tx.transcode", title: "转码", category: .transport, highlighted: false))
        } else if deliveryRaw == "remux" || deliveryRaw == "audioConversion" {
            badges.append(MediaSpecBadge(id: "tx.compatOriginal", title: "原画兼容", category: .transport, highlighted: false))
        } else if deliveryRaw == "direct" || deliveryRaw == "local" {
            badges.append(MediaSpecBadge(id: "tx.direct", title: "原画直放", category: .transport, highlighted: false))
        }

        return badges
    }
}

enum AudioEnhancementMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case standard
    case dialogueBoost
    case lateNight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "标准原声"
        case .dialogueBoost: "人声对白增强"
        case .lateNight: "深夜防震耳"
        }
    }

    var subtitle: String {
        switch self {
        case .standard: "保持原始动态范围与频响"
        case .dialogueBoost: "突出中频台词清晰度，减弱低频环境轰鸣"
        case .lateNight: "动态范围压缩（DRC），压低爆炸峰值、托起轻声对白"
        }
    }
}

/// Real-time, allocation-free Float32 PCM processor for dialogue enhancement and late-night DRC.
struct AudioEnhancementDSP: Sendable {
    private struct ChannelState: Sendable {
        var prevIn: Float = 0
        var prevOut: Float = 0
        var envelope: Float = 0
    }

    private var ch0 = ChannelState()
    private var ch1 = ChannelState()
    private var ch2 = ChannelState()
    private var ch3 = ChannelState()
    private var ch4 = ChannelState()
    private var ch5 = ChannelState()
    private var ch6 = ChannelState()
    private var ch7 = ChannelState()

    private(set) var sampleRate: Float
    private var hpAlpha: Float
    private var attackCoeff: Float
    private var releaseCoeff: Float

    init(sampleRate: Float = 48_000) {
        let sr = sampleRate.isFinite ? min(192_000, max(8_000, sampleRate)) : 48_000
        self.sampleRate = sr
        let dt = 1.0 / sr
        let rc = 1.0 / (2.0 * Float.pi * 110.0)
        self.hpAlpha = rc / (rc + dt)
        self.attackCoeff = exp(-1.0 / (0.005 * sr))
        self.releaseCoeff = exp(-1.0 / (0.180 * sr))
    }

    mutating func reset(sampleRate: Float? = nil) {
        if let sampleRate {
            self = Self(sampleRate: sampleRate)
            return
        }
        ch0 = ChannelState(); ch1 = ChannelState(); ch2 = ChannelState(); ch3 = ChannelState()
        ch4 = ChannelState(); ch5 = ChannelState(); ch6 = ChannelState(); ch7 = ChannelState()
    }

    private func channelState(at index: Int) -> ChannelState {
        switch index & 7 {
        case 0: ch0
        case 1: ch1
        case 2: ch2
        case 3: ch3
        case 4: ch4
        case 5: ch5
        case 6: ch6
        default: ch7
        }
    }

    private mutating func setChannelState(_ state: ChannelState, at index: Int) {
        switch index & 7 {
        case 0: ch0 = state
        case 1: ch1 = state
        case 2: ch2 = state
        case 3: ch3 = state
        case 4: ch4 = state
        case 5: ch5 = state
        case 6: ch6 = state
        default: ch7 = state
        }
    }

    mutating func process(samples: inout [Float], channelIndex: Int = 0, mode: AudioEnhancementMode) {
        guard mode != .standard, !samples.isEmpty else { return }
        samples.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            process(pointer: base, count: buffer.count, stride: 1, channelIndex: channelIndex, mode: mode)
        }
    }

    mutating func process(pointer: UnsafeMutablePointer<Float>, count: Int, stride: Int = 1, channelIndex: Int, mode: AudioEnhancementMode) {
        guard mode != .standard, count > 0, stride > 0 else { return }
        var state = channelState(at: channelIndex)
        let alpha = hpAlpha
        let attack = attackCoeff
        let release = releaseCoeff

        for i in 0..<count {
            let offset = i * stride
            let raw = pointer[offset]
            let x: Float = raw.isFinite ? raw : 0

            // 1st-order high-pass (~110 Hz) to attenuate low-frequency rumble
            let hp = alpha * (state.prevOut + x - state.prevIn)
            state.prevIn = x
            state.prevOut = hp.isFinite ? hp : 0

            let y: Float
            switch mode {
            case .standard:
                y = x
            case .dialogueBoost:
                // Emphasize vocal range while trimming sub-bass rumble, soft-clipped for zero harsh clipping
                let shaped = (0.85 * state.prevOut + 0.15 * x) * 1.35
                y = 0.98 * tanh(shaped / 0.98)
            case .lateNight:
                // DRC: fast attack / smooth release envelope follower lifts quiet dialogue and squashes peaks
                let shaped = 0.72 * state.prevOut + 0.28 * x
                let level = abs(shaped)
                if level > state.envelope {
                    state.envelope = attack * state.envelope + (1.0 - attack) * level
                } else {
                    state.envelope = release * state.envelope + (1.0 - release) * level
                }
                let env = state.envelope
                let gain: Float
                if env < 0.0005 {
                    gain = 1.0
                } else if env <= 0.18 {
                    // Gently lift quiet dialogue up to 1.85x without amplifying silence
                    let t = min(1.0, (env - 0.0005) / 0.015)
                    gain = 1.0 + 0.85 * t
                } else {
                    // Compress peaks above 0.18 with ~6:1 ratio
                    let threshold: Float = 0.18
                    let compressed = threshold + (env - threshold) / 6.0
                    gain = min(1.85, (compressed / max(env, 1e-6)) * 1.65)
                }
                let driven = shaped * gain
                y = 0.98 * tanh(driven / 0.98)
            }
            pointer[offset] = y.isFinite ? min(0.98, max(-0.98, y)) : 0
        }
        setChannelState(state, at: channelIndex)
    }
}

enum VideoAspectOverride: String, CaseIterable, Codable, Identifiable, Sendable {
    case fit
    case fill
    case ratio16x9
    case ratio21x9
    case ratio4x3

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fit: "适应原比例"
        case .fill: "填满屏幕"
        case .ratio16x9: "16:9"
        case .ratio21x9: "21:9 宽银幕"
        case .ratio4x3: "4:3"
        }
    }

    var numericRatio: CGFloat? {
        switch self {
        case .fit, .fill: nil
        case .ratio16x9: 16.0 / 9.0
        case .ratio21x9: 21.0 / 9.0
        case .ratio4x3: 4.0 / 3.0
        }
    }

    /// Computes a centered inscribed viewport rectangle for explicit ratio overrides.
    /// Returns `nil` for `.fit` / `.fill` so native full-container gravity is used.
    func targetFrame(in container: CGSize) -> CGRect? {
        guard let ratio = numericRatio,
              container.width.isFinite, container.height.isFinite,
              container.width > 0, container.height > 0 else { return nil }
        let containerRatio = container.width / container.height
        let width: CGFloat
        let height: CGFloat
        if containerRatio > ratio {
            height = container.height
            width = height * ratio
        } else {
            width = container.width
            height = width / ratio
        }
        return CGRect(
            x: (container.width - width) / 2,
            y: (container.height - height) / 2,
            width: width,
            height: height
        )
    }
}

struct PictureAdjustment: Equatable, Codable, Sendable {
    var brightness: Double = 0
    var contrast: Double = 1.0
    var saturation: Double = 1.0

    static let identity = Self()

    var isIdentity: Bool {
        abs(brightness) < 0.005 && abs(contrast - 1.0) < 0.005 && abs(saturation - 1.0) < 0.005
    }

    var clamped: Self {
        Self(
            brightness: brightness.isFinite ? min(0.30, max(-0.30, brightness)) : 0,
            contrast: contrast.isFinite ? min(1.30, max(0.70, contrast)) : 1.0,
            saturation: saturation.isFinite ? min(1.50, max(0.50, saturation)) : 1.0
        )
    }
}
