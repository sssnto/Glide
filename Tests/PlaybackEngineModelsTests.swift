import XCTest
@testable import ZoetCore

final class PlaybackEngineModelsTests: XCTestCase {
    func testCompatibilityPreferenceNeverEscapesTheLocalFileBoundary() {
        XCTAssertEqual(PlaybackEngineSelection.resolve(preferred: .vlc, localFile: true, hasHeaders: false), .vlc)
        for preferred in [PlaybackEngineID.avPlayer, .vlc] {
            XCTAssertEqual(PlaybackEngineSelection.resolve(preferred: preferred, localFile: false, hasHeaders: false), .avPlayer)
            XCTAssertEqual(PlaybackEngineSelection.resolve(preferred: preferred, localFile: false, hasHeaders: true), .avPlayer)
            XCTAssertEqual(PlaybackEngineSelection.resolve(preferred: preferred, localFile: true, hasHeaders: true), .avPlayer)
        }
        XCTAssertEqual(PlaybackEngineSelection.resolve(preferred: .avPlayer, localFile: true, hasHeaders: false), .avPlayer)
    }
    func testOnlyLatestLoadAndSeekCanPublish() {
        var lifetime = PlaybackEngineLifetime()
        let oldLoad = lifetime.load, oldSeek = lifetime.beginSeek()
        let newLoad = lifetime.begin()
        XCTAssertFalse(lifetime.accepts(oldLoad))
        XCTAssertTrue(lifetime.accepts(newLoad))
        XCTAssertFalse(lifetime.finishSeek(oldSeek))
        let superseded = lifetime.beginSeek(), latest = lifetime.beginSeek()
        XCTAssertFalse(lifetime.finishSeek(superseded))
        XCTAssertTrue(lifetime.finishSeek(latest))
        XCTAssertFalse(lifetime.finishSeek(latest), "Completion can publish only once")
        let cancelled = lifetime.beginSeek(); lifetime.cancelSeek()
        XCTAssertFalse(lifetime.finishSeek(cancelled))
    }

    func testContainerHintsUseBytesAndTolerateTruncation() {
        XCTAssertEqual(MediaContainer.identify(Data([0x1a, 0x45, 0xdf, 0xa3])), .matroska)
        XCTAssertEqual(MediaContainer.identify(Data([0, 0, 0, 24] + Array("ftypisom".utf8))), .mp4)
        XCTAssertEqual(MediaContainer.identify(Data([0, 0, 0, 24] + Array("ftypqt  ".utf8))), .quickTime)
        XCTAssertEqual(MediaContainer.identify(Data("RIFF1234AVI ".utf8)), .avi)
        XCTAssertEqual(MediaContainer.identify(Data("RIFF1234WAVE".utf8)), .unknown)
        var transport = Data(repeating: 0, count: 377)
        for index in [0, 188, 376] { transport[index] = 0x47 }
        XCTAssertEqual(MediaContainer.identify(transport), .transportStream)
        for count in 0..<12 {
            XCTAssertEqual(MediaContainer.identify(Data(repeating: 0, count: count)), .unknown)
        }
        XCTAssertEqual(MediaContainer.identify(Data("a file named movie.mp4".utf8)), .unknown)
    }

    func testMissingMetadataDoesNotAssertUnsupportedOrNoVideo() {
        let unknown = LocalMediaInspection(container: .matroska)
        XCTAssertFalse(unknown.hasNoVideo)
        XCTAssertNil(unknown.failureMessage)
        XCTAssertEqual(unknown.summary, "未能完成系统检查")
        let audio = LocalMediaInspection(container: .mp4, playable: true, videoTracks: 0, audioTracks: 1)
        XCTAssertTrue(audio.hasNoVideo)
        XCTAssertTrue(audio.failureMessage?.contains("没有视频轨道") == true)
        let corrupt = LocalMediaInspection(container: .mp4, playable: false)
        XCTAssertFalse(corrupt.hasNoVideo)
        XCTAssertNotNil(corrupt.failureMessage)
        let valid = LocalMediaInspection(container: .mp4, playable: true, videoTracks: 1)
        XCTAssertNil(valid.failureMessage, "Metadata eligibility is not a frame guarantee")
    }

    func testMediaSpecAnalyzerProducesAccurateBadgesAcrossPlaybackPaths() {
        let dv4k = MediaSpecAnalyzer.analyze(
            width: 3840, height: 2160,
            videoRangeType: "DOVI", colorTransfer: "SMPTE2084", videoCodec: "hevc", dvProfile: 5,
            audioChannels: 8, audioCodec: "eac3", audioTitle: "English Dolby Digital+ Atmos 5.1",
            engine: .avPlayer, deliveryRaw: "direct", isOffline: false, isTranscoding: false
        )
        XCTAssertEqual(dv4k.map(\.title), ["4K", "Dolby Vision", "Atmos", "原画直放"])
        XCTAssertTrue(dv4k.first { $0.title == "4K" }?.highlighted == true)
        XCTAssertTrue(dv4k.first { $0.title == "Dolby Vision" }?.highlighted == true)
        XCTAssertTrue(dv4k.first { $0.title == "Atmos" }?.highlighted == true)

        let hdrTranscode = MediaSpecAnalyzer.analyze(
            width: 1920, height: 1080,
            videoRangeType: "HDR10", colorTransfer: "SMPTE2084", videoCodec: "hevc",
            audioChannels: 6, audioCodec: "aac", audioTitle: "Chinese 5.1",
            engine: .avPlayer, deliveryRaw: "videoConversion", isOffline: false, isTranscoding: true
        )
        XCTAssertEqual(hdrTranscode.map(\.title), ["1080p", "HDR10", "5.1", "转码"])

        let localVLC = MediaSpecAnalyzer.analyze(
            width: 2560, height: 1440,
            videoRangeType: nil, colorTransfer: "ARIB_STD_B67", videoCodec: "hevc",
            audioChannels: nil, audioCodec: "truehd", audioTitle: "TrueHD 7.1",
            engine: .vlc, deliveryRaw: "local", isOffline: false, isTranscoding: false
        )
        XCTAssertEqual(localVLC.map(\.title), ["2K", "HLG", "7.1", "兼容 VLC"])

        let offlineDirect = MediaSpecAnalyzer.analyze(
            width: 1280, height: 720,
            engine: .avPlayer, deliveryRaw: "local", isOffline: true, isTranscoding: false
        )
        XCTAssertEqual(offlineDirect.map(\.title), ["720p", "离线原片"])
    }

    func testAudioEnhancementDSPLiftsDialogueSquashesPeaksAndGuardsNonFinite() {
        // Silence stays silent
        var dsp = AudioEnhancementDSP(sampleRate: 48_000)
        var silence = [Float](repeating: 0, count: 256)
        dsp.process(samples: &silence, channelIndex: 0, mode: .lateNight)
        XCTAssertTrue(silence.allSatisfy { $0 == 0 })

        // Quiet mid-frequency voice (~1 kHz sine at 0.04 amplitude) gets lifted in both modes
        func makeTone(amplitude: Float, frequency: Float, count: Int = 2048) -> [Float] {
            (0..<count).map { i in amplitude * sin(2 * Float.pi * frequency * Float(i) / 48_000) }
        }
        func rms(_ samples: [Float]) -> Float {
            let tail = samples.suffix(samples.count / 2)
            let sum = tail.reduce(Float(0)) { $0 + $1 * $1 }
            return sqrt(sum / Float(tail.count))
        }

        let quietVoice = makeTone(amplitude: 0.04, frequency: 1000)
        var boostSamples = quietVoice
        var boostDSP = AudioEnhancementDSP(sampleRate: 48_000)
        boostDSP.process(samples: &boostSamples, channelIndex: 0, mode: .dialogueBoost)
        XCTAssertGreaterThan(rms(boostSamples), rms(quietVoice) * 1.15)
        XCTAssertTrue(boostSamples.allSatisfy { $0.isFinite && abs($0) <= 1.0 })

        var nightQuiet = quietVoice
        var nightDSP = AudioEnhancementDSP(sampleRate: 48_000)
        nightDSP.process(samples: &nightQuiet, channelIndex: 0, mode: .lateNight)
        XCTAssertGreaterThan(rms(nightQuiet), rms(quietVoice) * 1.25)
        XCTAssertTrue(nightQuiet.allSatisfy { $0.isFinite && abs($0) <= 1.0 })

        // Explosive peak impulse (2.5 amplitude) is strictly bounded in [-1, 1] and attenuated relative to raw peak
        var explosion = makeTone(amplitude: 2.5, frequency: 400, count: 4096)
        nightDSP.process(samples: &explosion, channelIndex: 0, mode: .lateNight)
        XCTAssertTrue(explosion.allSatisfy { $0.isFinite && $0 >= -1.0 && $0 <= 1.0 })
        XCTAssertLessThan(rms(explosion), 0.75)

        // NaN and Infinity samples never poison output
        var corrupt: [Float] = [.nan, .infinity, -.infinity, 0.2, -0.2]
        var corruptDSP = AudioEnhancementDSP(sampleRate: 48_000)
        corruptDSP.process(samples: &corrupt, channelIndex: 0, mode: .lateNight)
        XCTAssertTrue(corrupt.allSatisfy { $0.isFinite && $0 >= -1.0 && $0 <= 1.0 })
    }

    func testVideoAspectOverrideGeometryForPhoneLandscapeAndIPad() throws {
        XCTAssertNil(VideoAspectOverride.fit.targetFrame(in: CGSize(width: 852, height: 393)))
        XCTAssertNil(VideoAspectOverride.fill.targetFrame(in: CGSize(width: 852, height: 393)))
        XCTAssertNil(VideoAspectOverride.ratio16x9.targetFrame(in: .zero))

        // iPhone landscape (852 x 393, wider than 16:9, narrower than 21:9)
        let phone = CGSize(width: 852, height: 393)
        let phone16x9 = try XCTUnwrap(VideoAspectOverride.ratio16x9.targetFrame(in: phone))
        XCTAssertEqual(phone16x9.height, 393, accuracy: 0.01)
        XCTAssertEqual(phone16x9.width / phone16x9.height, 16.0 / 9.0, accuracy: 0.001)
        XCTAssertEqual(phone16x9.midX, phone.width / 2, accuracy: 0.01)

        let phone21x9 = try XCTUnwrap(VideoAspectOverride.ratio21x9.targetFrame(in: phone))
        XCTAssertEqual(phone21x9.width, 852, accuracy: 0.01)
        XCTAssertEqual(phone21x9.width / phone21x9.height, 21.0 / 9.0, accuracy: 0.001)
        XCTAssertEqual(phone21x9.midY, phone.height / 2, accuracy: 0.01)

        // iPad 4:3 screen (1024 x 768)
        let ipad = CGSize(width: 1024, height: 768)
        let ipad16x9 = try XCTUnwrap(VideoAspectOverride.ratio16x9.targetFrame(in: ipad))
        XCTAssertEqual(ipad16x9.width, 1024, accuracy: 0.01)
        XCTAssertEqual(ipad16x9.height, 576, accuracy: 0.01)
        XCTAssertEqual(ipad16x9.origin.y, 96, accuracy: 0.01)

        let ipad4x3 = try XCTUnwrap(VideoAspectOverride.ratio4x3.targetFrame(in: ipad))
        XCTAssertEqual(ipad4x3, CGRect(x: 0, y: 0, width: 1024, height: 768))
    }

    func testPictureAdjustmentIdentityPassthroughGuard() {
        XCTAssertTrue(PictureAdjustment.identity.isIdentity)
        XCTAssertTrue(PictureAdjustment(brightness: 0.001, contrast: 1.002, saturation: 0.998).isIdentity)
        XCTAssertFalse(PictureAdjustment(brightness: 0.05, contrast: 1.0, saturation: 1.0).isIdentity)
        XCTAssertFalse(PictureAdjustment(brightness: 0, contrast: 1.1, saturation: 1.0).isIdentity)
        XCTAssertFalse(PictureAdjustment(brightness: 0, contrast: 1.0, saturation: 0.8).isIdentity)

        let clamped = PictureAdjustment(brightness: 2.0, contrast: -1.0, saturation: .nan).clamped
        XCTAssertEqual(clamped.brightness, 0.30, accuracy: 0.0001)
        XCTAssertEqual(clamped.contrast, 0.70, accuracy: 0.0001)
        XCTAssertEqual(clamped.saturation, 1.0, accuracy: 0.0001)
    }
}
