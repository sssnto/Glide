import Foundation

@MainActor enum PlaybackPreferences {
    static var localEngine: PlaybackEngineID {
        get { PlaybackEngineID(rawValue: UserDefaults.standard.string(forKey: "localPlaybackEngine") ?? "") ?? .avPlayer }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "localPlaybackEngine") }
    }
    static let tmdbKeyCredentialID = UUID(uuidString: "00000000-0000-0000-0000-00000000746D")!
    static let assrtTokenCredentialID = UUID(uuidString: "00000000-0000-0000-0000-000000006173")!
    static var gestureMode: PlayerGestureMode {
        get { PlayerGestureMode(rawValue: UserDefaults.standard.string(forKey: "playerGestureMode") ?? "") ?? .automatic }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "playerGestureMode") }
    }
    static var subtitleScriptMode: SubtitleScriptMode {
        get { SubtitleScriptMode(rawValue: UserDefaults.standard.string(forKey: "subtitleScriptMode") ?? "") ?? .original }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "subtitleScriptMode") }
    }
    static var audioEnhancementMode: AudioEnhancementMode {
        get { AudioEnhancementMode(rawValue: UserDefaults.standard.string(forKey: "audioEnhancementMode") ?? "") ?? .standard }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "audioEnhancementMode") }
    }
    static var spatialAudioEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "spatialAudioEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "spatialAudioEnabled") }
    }
    static func audioDelaySeconds(forRoute route: String) -> Double {
        let key = route.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty,
              let map = UserDefaults.standard.dictionary(forKey: "audioDelayByRoute") as? [String: Double],
              let value = map[key], value.isFinite else { return 0 }
        return min(2.0, max(-2.0, (value * 20).rounded() / 20))
    }
    static func setAudioDelaySeconds(_ seconds: Double, forRoute route: String) {
        let key = route.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        let clamped = seconds.isFinite ? min(2.0, max(-2.0, (seconds * 20).rounded() / 20)) : 0
        var map = UserDefaults.standard.dictionary(forKey: "audioDelayByRoute") as? [String: Double] ?? [:]
        if abs(clamped) < 0.001 { map.removeValue(forKey: key) }
        else { map[key] = clamped }
        UserDefaults.standard.set(map, forKey: "audioDelayByRoute")
    }
    static var audioLanguage: String { UserDefaults.standard.string(forKey: "preferredAudioLanguage") ?? "" }
    static var subtitleLanguage: String { UserDefaults.standard.string(forKey: "preferredSubtitleLanguage") ?? "" }
    static var subtitlesOff: Bool { subtitleLanguage == "off" }
    static var forcedOnly: Bool { UserDefaults.standard.bool(forKey: "forcedSubtitlesOnly") }
    static var subtitleScale: Double { let n = UserDefaults.standard.double(forKey: "subtitleScale"); return n > 0 ? n : 100 }
    static var cellularPlayback: Bool { UserDefaults.standard.object(forKey: "cellularPlayback") as? Bool ?? true }
    static var downloadWiFiOnly: Bool { UserDefaults.standard.object(forKey: "downloadWiFiOnly") as? Bool ?? true }
    static var downloadLimit: Int64 { let gb = UserDefaults.standard.integer(forKey: "downloadLimitGB"); return Int64(max(1, gb == 0 ? 20 : gb)) * 1_073_741_824 }
    static var seekInterval: Double { let value = UserDefaults.standard.double(forKey: "seekInterval"); return value > 0 ? value : 10 }
    static var controlsDelay: Double { let value = UserDefaults.standard.double(forKey: "controlsDelay"); return value > 0 ? value : 3 }
    static var appVersion: String { "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))" }
}
