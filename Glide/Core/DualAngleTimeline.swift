import Foundation

struct DualAnglePair: Identifiable {
    let id = UUID()
    let a: Video
    let b: Video
    let server: MediaServer?

    static func accepts(_ video: Video, server: MediaServer?) -> Bool {
        guard video.sourceID == server?.id, video.streamLinkID == nil, video.offlineOnly != true else { return false }
        switch server?.kind {
        case .jellyfin, .emby:
            return video.mediaType != "Movie" && video.mediaType != "Episode" && video.remoteID?.isEmpty == false
        case .local: return video.localRelativePath != nil || video.url != nil
        case .webDAV, nil: return video.url != nil
        case .smb: return false
        }
    }

    init?(_ videos: [Video], server: MediaServer?) {
        guard videos.count == 2, videos[0].id != videos[1].id,
              videos.allSatisfy({ Self.accepts($0, server: server) }) else { return nil }
        a = videos[0]
        b = videos[1]
        self.server = server
    }
}

/// The slider covers only the overlap. Offset always means B time minus A
/// time, independent of which camera appears on the left or supplies audio.
struct DualAngleTimeline: Equatable {
    let lengthA: Double
    let lengthB: Double
    private(set) var offset: Double = 0
    var startA: Double { max(0, -offset) }
    var startB: Double { max(0, offset) }
    var duration: Double { min(lengthA - startA, lengthB - startB) }

    init?(a: Double, b: Double) {
        guard a.isFinite, b.isFinite, a > 0, b > 0 else { return nil }
        lengthA = a
        lengthB = b
    }

    func clamp(_ position: Double) -> Double {
        position.isFinite ? min(duration, max(0, position)) : 0
    }

    func times(at position: Double) -> (a: Double, b: Double) {
        let t = clamp(position)
        return (startA + t, startB + t)
    }

    /// Retain A's visible frame if it still belongs to the new overlap.
    mutating func adjust(to seconds: Double, at position: Double) -> Double {
        let anchor = times(at: position).a
        let minimum = min(0.1, lengthA, lengthB)
        if seconds.isFinite {
            offset = min(lengthB - minimum, max(minimum - lengthA, (seconds * 10).rounded() / 10))
        }
        return clamp(anchor - startA)
    }

    enum Sample: Equatable {
        case progress(Double)
        case realign(Double)
        case ended
    }

    func sample(a: Double, b: Double, bothPlaying: Bool, previous: Double) -> Sample {
        guard a.isFinite, b.isFinite else { return .realign(clamp(previous)) }
        let first = a - startA, second = b - startB
        let common = min(first, second)
        if common >= duration - 0.025 { return .ended }
        if !bothPlaying || abs(first - second) > 0.080 {
            return .realign(clamp(common))
        }
        return .progress(clamp(common))
    }
}
