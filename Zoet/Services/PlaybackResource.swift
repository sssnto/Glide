import Foundation

/// In-memory only. Never Codable, URL userinfo, or diagnostics.
struct SMBPlaybackAccess {
    let username: String
    let password: String
    let options: SMBOptions
}

/// Metadata only. The player can open the video even if Jellyfin never returns the subtitle.
struct ServerSubtitleRequest: Sendable {
    let sourceID: String
    let stream: CatalogItem.Stream
    var attachments: [CatalogItem.Attachment]?
    var fallback: CatalogItem.Stream?
}

struct PlaybackResource {
    var url: URL
    var headers: [String: String] = [:]
    var sessionID: String?
    var mediaSourceID: String?
    var isTranscoding = false
    var delivery: PlaybackDelivery = .direct
    var videoStream: CatalogItem.Stream?
    var sourceBitrate: Int?
    var supportsDirectStream: Bool?
    var usesMediaPlaylist = false
    var boundedStartup = false
    var prefersFirstHDRVariant = false
    var sourcePath: String?
    var localAccess: LocalFileAccess?
    var smb: SMBPlaybackAccess?
    /// Set only by MediaClient after checking the selected WebDAV source scope.
    var webDAV = false
    var sourceContainer: String?
    var sourceVideoTrackCount: Int?
    var resolvedTracks: TrackSelection?
    var preferredTextSubtitle = false
    var serverSubtitleRequest: ServerSubtitleRequest?
    var serverSubtitleStreams: [CatalogItem.Stream] = []
    var serverAudioStreams: [CatalogItem.Stream] = []
    var serverAudioIndex: Int?
    var prefersSegmentedTransport: Bool {
        OriginalTransportPolicy.prefersSegments(local: url.isFileURL, delivery: delivery,
            width: videoStream?.Width, height: videoStream?.Height, bitrate: sourceBitrate ?? videoStream?.BitRate)
    }
    var sessionReportMethod: String { delivery == .direct || delivery == .local ? "DirectPlay" : delivery == .remux || delivery == .audioConversion ? "DirectStream" : "Transcode" }
}

/// Retained by the active playback resource, including after its source is deselected.
final class LocalFileAccess: @unchecked Sendable {
    let root: URL
    private let scoped: Bool
    init(root: URL) { self.root = root; scoped = root.startAccessingSecurityScopedResource() }
    deinit { if scoped { root.stopAccessingSecurityScopedResource() } }
}

/// Pending reports must not keep subtitle bitmaps, artwork, headers or stream URLs alive.
struct PlaybackReportContext: Sendable {
    let sessionID: String?
    let mediaSourceID: String?
    let isTranscoding: Bool
    let sessionReportMethod: String

    init(_ resource: PlaybackResource) {
        sessionID = resource.sessionID
        mediaSourceID = resource.mediaSourceID
        isTranscoding = resource.isTranscoding
        sessionReportMethod = resource.sessionReportMethod
    }
}
