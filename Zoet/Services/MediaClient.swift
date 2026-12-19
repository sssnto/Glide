import Foundation
import Observation
import VideoToolbox

/// Do not forward passwords/tokens to a different host or downgrade HTTPS on redirects.
class OriginRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let original = task.originalRequest?.url, let next = request.url, ServerURL.sameOrigin(original, next) else { completionHandler(nil); return }
        var authorized = request
        authorized.setValue(task.originalRequest?.value(forHTTPHeaderField: "Authorization"), forHTTPHeaderField: "Authorization")
        completionHandler(authorized)
    }
}

/// A SUP track can be tens of MB. Bound both the announced size and the actual
/// body before queueing chunks. URLSession serializes delegate callbacks.
private final class PGSTransfer: OriginRedirectDelegate, URLSessionDataDelegate, @unchecked Sendable {
    private let chunks: AsyncThrowingStream<Data, Error>.Continuation
    private var received = 0
    private init(_ chunks: AsyncThrowingStream<Data, Error>.Continuation) { self.chunks = chunks }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            chunks.finish(throwing: URLError(.badServerResponse)); completionHandler(.cancel); return
        }
        guard response.expectedContentLength <= PGSSubtitle.maximumBytes else {
            chunks.finish(throwing: PGSSubtitle.Failure.limit); completionHandler(.cancel); return
        }
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard data.count <= PGSSubtitle.maximumBytes - received else {
            chunks.finish(throwing: PGSSubtitle.Failure.limit); dataTask.cancel(); return
        }
        received += data.count
        chunks.yield(data)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        chunks.finish(throwing: error)
    }

    static func load(_ request: URLRequest, configuration: URLSessionConfiguration,
                     progress: @escaping MediaClient.PGSProgress) async throws -> PGSSubtitle {
        let (chunks, continuation) = AsyncThrowingStream<Data, Error>.makeStream()
        let session = URLSession(configuration: configuration, delegate: PGSTransfer(continuation), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: request)
        var decoder = PGSSubtitle.Decoder()
        var nextUpdate = ContinuousClock.now, published = 0
        try Task.checkCancellation()
        task.resume()
        for try await chunk in chunks {
            try Task.checkCancellation()
            try decoder.append(chunk)
            let now = ContinuousClock.now
            guard now >= nextUpdate || (published == 0 && decoder.readyCount > 0) else { continue }
            let total = task.countOfBytesExpectedToReceive
            await progress(decoder.received, total > 0 ? Int(total) : nil,
                           decoder.readyCount > published ? decoder.preview : nil)
            published = decoder.readyCount
            nextUpdate = now + .milliseconds(400)
        }
        try Task.checkCancellation()
        return try decoder.finish()
    }
}

final class MediaClient: Sendable {
    static let shared = MediaClient()
    static let tmdbKeychainID = UUID(uuidString: "00000000-0000-0000-0000-00000000746D")!
#if DEBUG
    @MainActor static var qaNegotiationReport: [String: Any] = [:]
    @MainActor static var qaSignInReport: [String: Any] = [:]
    @MainActor static var qaASSReports: [Int: [String: Any]] = [:]
    @MainActor static var qaASSCheckpoints: [Int: Double] = [:]
#endif
    // Metadata, prefetch and playback can issue their first request concurrently.
    let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config, delegate: OriginRedirectDelegate(), delegateQueue: nil)
    }()
    // Extracting an embedded stream can take longer than a metadata request.
    // Keep the longer limits isolated from PlaybackInfo, video and downloads.
    private let extractionSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 120
        return URLSession(configuration: config, delegate: OriginRedirectDelegate(), delegateQueue: nil)
    }()
    let deviceID: String = {
        if let id = UserDefaults.standard.string(forKey: "deviceID") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "deviceID")
        return id
    }()
    func authorization(_ token: String? = nil, server: MediaServer? = nil) -> String {
        MediaServerAPI.authorization(kind: server?.kind ?? .jellyfin, deviceID: deviceID,
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.7.0",
            token: token, userID: server?.userID)
    }
    func request(_ url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil, timeout: TimeInterval? = nil, playbackLookup: Bool = false) async throws -> Data {
        var request = URLRequest(url: url)
        if let timeout { request.timeoutInterval = timeout }
        request.httpMethod = method
        request.httpBody = body
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw MediaError.message("没有收到有效的服务器响应。") }
        if playbackLookup, [502, 503, 504].contains(response.statusCode) {
            throw PlaybackNegotiation.Unavailable(status: response.statusCode, retryAfter: response.value(forHTTPHeaderField: "Retry-After"))
        }
        switch response.statusCode {
        case 200..<300: return data
        case 401, 403: throw MediaError.message("账号、密码或访问权限不正确；登录失效时请在来源管理中重新登录。")
        case 300..<400: throw MediaError.message("服务器重定向到了其他地址。请直接填写最终服务器地址。")
        case 404: throw MediaError.message("找不到资源，请检查服务器地址和路径。")
        default: throw MediaError.message("服务器请求失败（HTTP \(response.statusCode)）。")
        }
    }
    private func subtitleData(_ url: URL, authorization: String, maximumBytes: Int = SubtitleDocument.maximumBytes,
                              offlineDownload: Bool = false, extracting: Bool = false) async throws -> Data {
        try Task.checkCancellation()
        var request = URLRequest(url: url)
        if offlineDownload {
            let allows = await !PlaybackPreferences.downloadWiFiOnly
            request.allowsCellularAccess = allows; request.allowsExpensiveNetworkAccess = allows
        }
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        let client = extracting && !offlineDownload ? extractionSession : session
        let (bytes, response) = try await client.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw MediaError.message("服务器字幕提取失败，请选择其他字幕后重试。")
        }
        guard response.expectedContentLength <= Int64(maximumBytes) else { throw MediaError.message("服务器字幕超过 \(maximumBytes / 1024 / 1024) MB。") }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < maximumBytes else { throw MediaError.message("服务器字幕超过 \(maximumBytes / 1024 / 1024) MB。") }
            data.append(byte)
        }
        return data
    }
    enum ServerSubtitleContent: Sendable {
        case text([SubtitleCue])
        case ass(ASSSubtitle)
        case bitmap(PGSSubtitle)
    }

    typealias PGSProgress = @MainActor @Sendable (Int, Int?, PGSSubtitle?) -> Void
    func serverSubtitleContent(_ request: ServerSubtitleRequest, video: Video, server: MediaServer,
                               progress: @escaping PGSProgress) async throws -> ServerSubtitleContent {
        try Task.checkCancellation()
        let stream = request.stream, codec = stream.Codec?.lowercased() ?? ""
        if CatalogSubtitlePolicy.pgsCodecs.contains(codec) {
            return .bitmap(try await serverBitmapSubtitle(video: video, server: server, sourceID: request.sourceID,
                                                          stream: stream, progress: progress))
        }
        if ["ass", "ssa"].contains(codec) {
            return .ass(try await serverASSSubtitle(video: video, server: server, sourceID: request.sourceID, stream: stream, attachments: request.attachments))
        }
        let cues = try await serverSubtitle(video: video, server: server, sourceID: request.sourceID, stream: stream)
        guard !cues.isEmpty else { throw MediaError.message("没有可显示的字幕。") }
        return .text(cues)
    }

    func serverSubtitle(video: Video, server: MediaServer, sourceID: String, stream: CatalogItem.Stream, offlineDownload: Bool = false) async throws -> [SubtitleCue] {
        guard server.kind.isCatalogSource, let item = video.remoteID, let token = Credentials.read(server.id),
              stream.Type == "Subtitle", CatalogSubtitlePolicy.textCodecs.contains(stream.Codec?.lowercased() ?? "") else {
            throw MediaError.message("此字幕需要服务器处理。")
        }
        let endpoint = ServerURL.endpoint(server.address, "Videos/\(item)/\(sourceID)/Subtitles/\(stream.Index)/Stream.srt")
        let bytes = try await subtitleData(endpoint, authorization: authorization(token, server: server),
                                           offlineDownload: offlineDownload, extracting: server.kind == .jellyfin && stream.IsExternal != true)
        let cues = try await SubtitleSource.document(bytes, assText: ["ass", "ssa"].contains(stream.Codec?.lowercased() ?? "")).cues
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--glide-ass-investigation") {
            let raw = String(data: bytes, encoding: .utf8) ?? ""
            let report: [String: Any] = ["sourceCodec": PlaybackDiagnostic.token(stream.Codec) ?? "unknown", "rawContainsOverrides": ASSPlainText.hasOverrides(raw),
                "cleanCueCount": cues.count, "cleanOverrideCueCount": cues.filter { ASSPlainText.hasOverrides($0.text) }.count,
                "cleanChineseCueCount": cues.filter { $0.text.unicodeScalars.contains { (0x4e00...0x9fff).contains($0.value) } }.count,
                "cleanMultilineCueCount": cues.filter { $0.text.contains("\n") }.count]
            let checkpoint = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
                .first(where: { ASSPlainText.hasOverrides($0) }).flatMap { SubtitleCue.parse($0).first?.start }
            await MainActor.run {
                Self.qaASSReports[stream.Index] = report
                if let checkpoint { Self.qaASSCheckpoints[stream.Index] = checkpoint }
            }
        }
#endif
        return cues
    }
    func serverASSSubtitle(video: Video, server: MediaServer, sourceID: String, stream: CatalogItem.Stream, attachments: [CatalogItem.Attachment]? = nil, offlineDownload: Bool = false) async throws -> ASSSubtitle {
        guard server.kind.isCatalogSource, let item = video.remoteID, let token = Credentials.read(server.id),
              stream.Type == "Subtitle", ["ass", "ssa"].contains(stream.Codec?.lowercased() ?? "") else { throw MediaError.message("无法读取原始 ASS 字幕。") }
        let auth = authorization(token, server: server)
        let endpoint = ServerURL.endpoint(server.address, "Videos/\(item)/\(sourceID)/Subtitles/\(stream.Index)/Stream.ass", query: ["CopyTimestamps": "true"])
        let data = try await subtitleData(endpoint, authorization: auth, offlineDownload: offlineDownload,
                                          extracting: server.kind == .jellyfin && stream.IsExternal != true)
        let work = Task.detached(priority: .userInitiated) { try ASSDocument.parse(data) }
        let document = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
        var fonts = [Data](), total = 0, failedFonts = 0
        let available: [CatalogItem.Attachment]
        if let attachments { available = attachments }
        else {
            do {
                available = try await catalogDetail(server: server, id: item, timeout: offlineDownload ? nil : 5)
                    .MediaSources?.first(where: { $0.Id == sourceID })?.MediaAttachments ?? []
            } catch {
                try Task.checkCancellation()
                if offlineDownload { throw error }
                available = []; failedFonts += 1
            }
        }
        let fontAttachments = available.filter(\.isFont)
        for attachment in fontAttachments.prefix(32) {
            try Task.checkCancellation()
            do {
                let url = ServerURL.endpoint(server.address, "Videos/\(item)/\(sourceID)/Attachments/\(attachment.Index)")
                let remaining = ASSFontStore.maximumTotal - total
                guard remaining > 0 else { failedFonts += 1; break }
                let bytes = try await subtitleData(url, authorization: auth, maximumBytes: min(remaining, ASSFontStore.maximumBytes), offlineDownload: offlineDownload)
                guard total + bytes.count <= ASSFontStore.maximumTotal, ASSFontStore.valid(bytes) else { failedFonts += 1; continue }
                total += bytes.count; fonts.append(bytes)
            } catch is CancellationError { throw CancellationError() }
            catch { failedFonts += 1 }
        }
        let warning = failedFonts > 0 || fontAttachments.count > 32 ? "部分原字体附件未能读取，相关文字暂用替代字体。可在字幕控制中导入原字体。" : nil
        return ASSSubtitle(document: document, fonts: fonts, fontWarning: warning)
    }
    private func serverBitmapSubtitle(video: Video, server: MediaServer, sourceID: String, stream: CatalogItem.Stream,
                                      progress: @escaping PGSProgress) async throws -> PGSSubtitle {
        guard server.kind == .jellyfin, let item = video.remoteID, let token = Credentials.read(server.id),
              stream.Type == "Subtitle", CatalogSubtitlePolicy.pgsCodecs.contains(stream.Codec?.lowercased() ?? "") else {
            throw MediaError.message("此图形字幕需要服务器处理。")
        }
        // The API format is pgssub; the returned binary is a SUP stream. It is
        // not a text conversion and must retain the original presentation times.
        let endpoint = ServerURL.endpoint(server.address, "Videos/\(item)/\(sourceID)/Subtitles/\(stream.Index)/Stream.pgssub", query: ["CopyTimestamps": "true"])
        var request = URLRequest(url: endpoint)
        request.setValue(authorization(token, server: server), forHTTPHeaderField: "Authorization")
        let configuration = stream.IsExternal == true ? session.configuration : extractionSession.configuration
        return try await PGSTransfer.load(request, configuration: configuration, progress: progress)
    }
    func offlineBitmapData(video: Video, server: MediaServer, sourceID: String, stream: CatalogItem.Stream) async throws -> Data {
        guard server.kind == .jellyfin, let item = video.remoteID, let token = Credentials.read(server.id),
              CatalogSubtitlePolicy.pgsCodecs.contains(stream.Codec?.lowercased() ?? "") else { throw MediaError.message("此来源未提供可提取的离线 PGS 字幕。") }
        let endpoint = ServerURL.endpoint(server.address, "Videos/\(item)/\(sourceID)/Subtitles/\(stream.Index)/Stream.pgssub", query: ["CopyTimestamps": "true"])
        let data = try await subtitleData(endpoint, authorization: authorization(token, server: server), maximumBytes: PGSSubtitle.maximumBytes, offlineDownload: true)
        let work = Task.detached { try PGSSubtitle.parse(data) }
        _ = try await work.value
        return data
    }
    func signIn(server: MediaServer, password: String) async throws -> (String, String) {
        struct User: Decodable { let Id: String }
        struct Result: Decodable { let AccessToken: String; let User: User }
        let data = try await request(ServerURL.endpoint(server.address, "Users/AuthenticateByName"), method: "POST", headers: ["Authorization": authorization(server: server), "Content-Type": "application/json"], body: JSONSerialization.data(withJSONObject: ["Username": server.username, "Pw": password]))
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--glide-login-investigation") {
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let token = object?["AccessToken"] as? String
            let userID = (object?["User"] as? [String: Any])?["Id"] as? String
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
            let report: [String: Any] = [
                "jsonObject": object != nil, "responseBytes": data.count,
                "tokenPresent": token != nil, "tokenLength": token?.count ?? -1,
                "tokenBlank": token?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true,
                "tokenHasControls": token?.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) ?? false,
                "userIDPresent": userID != nil, "userIDLength": userID?.count ?? -1,
                "userIDAllowed": userID?.unicodeScalars.allSatisfy(allowed.contains) ?? false,
                "userIDASCIIAllowed": userID?.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 } ?? false,
                "userIDHexadecimal": userID?.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) } ?? false,
                "userIDWhitespace": userID?.unicodeScalars.contains(where: CharacterSet.whitespacesAndNewlines.contains) ?? false,
                "userIDPathSeparators": userID?.contains(where: { "/\\".contains($0) }) ?? false,
                "userIDBraces": userID?.contains(where: { "{}".contains($0) }) ?? false,
                "userIDEquals": userID?.contains("=") ?? false,
                "userIDDot": userID?.contains(".") ?? false
            ]
            await MainActor.run { Self.qaSignInReport = report }
        }
#endif
        let result = try JSONDecoder().decode(Result.self, from: data)
        try MediaServerAPI.validateSession(token: result.AccessToken, userID: result.User.Id)
        return (result.AccessToken, result.User.Id)
    }
    private struct Item: Codable {
            var LockData: Bool?
            var IsLocked: Bool?
            var Id: String; var Name: String; var ProductionYear: Int?; var RunTimeTicks: Int64?; var SeriesName: String?; var SeriesId: String?; var IndexNumber: Int?; var ParentIndexNumber: Int?; var DateCreated: String?
            var IsFolder: Bool?; var MediaType: String?; var `Type`: String?; var CollectionType: String?; var ImageTags: [String: String]?
            var Genres: [String]?
            var MediaSources: [SizeSource]?
            struct SizeSource: Codable { var Size: Int64? }
            var UserData: Progress?
            struct Progress: Codable { var PlaybackPositionTicks: Int64?; var Played: Bool? }
        }
    private struct Result: Codable { var Items: [Item]; var TotalRecordCount: Int }
    func browse(server: MediaServer, parentID: String?, start: Int = 0,
                sort: FolderSort = .nameAscending, foldersOnly: Bool = false) async throws -> LibraryPage {
        guard let token = Credentials.read(server.id), let user = server.userID else { throw MediaError.message("请重新登录 \(server.kind.title)。") }
        let url: URL
        if let parentID {
            var query = DirectoryQuery.items(userID: user, parentID: parentID, start: start, sort: sort)
            if server.kind == .jellyfin { query["Fields"] = "ParentId,Settings" }
            if foldersOnly { query["IsFolder"] = "true" }
            url = ServerURL.endpoint(server.address, "Items", query: query)
        } else {
            // UserViews is the current endpoint (including Jellyfin 12); no global video query.
            url = ServerURL.endpoint(server.address, MediaServerAPI.viewsPath(kind: server.kind, userID: user), query: ["UserId": user, "IncludeExternalContent": "false"])
        }
        let data: Data
        do { data = try await request(url, headers: ["Authorization": authorization(token, server: server)]) }
        catch {
            // Older Jellyfin versions only expose the legacy user views route.
            if parentID == nil, server.kind == .jellyfin, case MediaError.message(let message) = error, message.hasPrefix("找不到资源") {
                data = try await request(ServerURL.endpoint(server.address, "Users/\(user)/Views"), headers: ["Authorization": authorization(token, server: server)])
            } else { throw error }
        }
        let result = try JSONDecoder().decode(Result.self, from: data)
        let folders = result.Items.filter { item in
            if parentID == nil { return item.CollectionType != "music" && item.CollectionType != "books" }
            return item.IsFolder == true || ["Folder", "CollectionFolder", "Series", "Season", "BoxSet"].contains(item.Type ?? "")
        }.map { item in
            MediaFolder(id: item.Id, name: item.Name, isLibrary: parentID == nil,
                        collectionType: item.CollectionType, primaryImageTag: item.ImageTags?["Primary"],
                        isLocked: item.LockData == true || item.IsLocked == true, addedAt: MediaTimestamp.parse(item.DateCreated))
        }
        let folderIDs = Set(folders.map(\.id))
        let videos = parentID == nil ? [] : result.Items.filter { item in
            !folderIDs.contains(item.Id) && (item.MediaType == "Video" || ["Movie", "Episode", "Video", "MusicVideo"].contains(item.Type ?? ""))
        }.map { video($0, server: server) }
        return LibraryPage(folders: folders, videos: videos, total: result.TotalRecordCount, nextIndex: start + result.Items.count)
    }
    private func video(_ item: Item, server: MediaServer) -> Video {
        Video(id: server.id.uuidString + item.Id, title: item.Name, subtitle: [item.SeriesName, item.ProductionYear.map(String.init), server.name].compactMap { $0 }.joined(separator: " · "), sourceID: server.id, remoteID: item.Id, artwork: ServerURL.endpoint(server.address, "Items/\(item.Id)/Images/Primary", query: ["maxWidth": "700", "quality": "85"]), duration: Double(item.RunTimeTicks ?? 0) / 10_000_000, resume: Double(item.UserData?.PlaybackPositionTicks ?? 0) / 10_000_000, mediaType: item.Type, addedAt: MediaTimestamp.parse(item.DateCreated), seriesID: item.SeriesId, seriesTitle: item.SeriesName, seasonNumber: item.ParentIndexNumber, episodeNumber: item.IndexNumber, isWatched: item.UserData?.Played, productionYear: item.ProductionYear, genres: item.Genres, fileSize: MediaFileSize.valid(item.MediaSources?.first?.Size))
    }
    func playbackVideos(server: MediaServer, parentID: String, start: Int, search: String = "", options: BrowseOptions = BrowseOptions()) async throws -> VideoPage {
        guard let token = Credentials.read(server.id), let user = server.userID else { throw MediaError.message("请重新登录 \(server.kind.title)。") }
        let url = ServerURL.endpoint(server.address, "Items", query: DirectoryQuery.playback(userID: user, parentID: parentID, start: start, search: search, options: options))
        let data = try await request(url, headers: ["Authorization": authorization(token, server: server)])
        let result = try JSONDecoder().decode(Result.self, from: data)
        let videos = result.Items.filter { $0.IsFolder != true && ($0.MediaType == "Video" || ["Movie", "Episode", "Video", "MusicVideo"].contains($0.Type ?? "")) }.map { video($0, server: server) }
        return VideoPage(videos: videos, total: result.TotalRecordCount, nextIndex: start + result.Items.count)
    }
    func folderPreview(server: MediaServer, folderID: String, refresh: Bool = false) async throws -> [FolderPreviewCandidate] {
        guard let user = server.userID else { throw MediaError.message("请重新登录 \(server.kind.title)。") }
        let page = try await cached(Result.self, server: server, path: "Items", query: DirectoryQuery.folderPreview(userID: user, parentID: folderID), refresh: refresh)
        return page.Items.prefix(20).map { FolderPreviewCandidate(id: $0.Id, tag: $0.ImageTags?["Primary"]) }
    }
    func webDAV(server: MediaServer, directory: URL? = nil, password: String? = nil) async throws -> [DAVEntry] {
        let url = directory ?? server.address
        guard ServerURL.sameOrigin(server.address, url) else { throw MediaError.message("目录地址与服务器不匹配。") }
        let auth = basic(server: server, password: password)
        let body = Data("<?xml version=\"1.0\"?><d:propfind xmlns:d=\"DAV:\"><d:prop><d:displayname/><d:resourcetype/><d:creationdate/><d:getlastmodified/><d:getcontentlength/></d:prop></d:propfind>".utf8)
        let data = try await request(url, method: "PROPFIND", headers: ["Authorization": auth, "Depth": "1", "Content-Type": "application/xml; charset=utf-8"], body: body)
        return SidecarArtworkMatcher.attachArtwork(to: try DAVParser(base: url).parse(data))
    }
    func basic(server: MediaServer, password: String? = nil) -> String {
        "Basic " + Data("\(server.username):\(password ?? Credentials.read(server.id) ?? "")".utf8).base64EncodedString()
    }
    /// Ask the catalog to re-read a changed file without replacing scraped metadata or artwork.
    func refreshAfterFileChange(server: MediaServer, itemID: String) async throws {
        guard server.kind.isCatalogSource, let token = Credentials.read(server.id) else { throw MediaError.message("请重新登录媒体服务器。") }
        let url = ServerURL.endpoint(server.address, "Items/\(itemID)/Refresh", query: [
            "Recursive": "false", "MetadataRefreshMode": "Default", "ImageRefreshMode": "Default",
            "ReplaceAllMetadata": "false", "ReplaceAllImages": "false"
        ])
        _ = try await request(url, method: "POST", headers: ["Authorization": authorization(token, server: server), "Content-Type": "application/json"], body: Data("{}".utf8))
    }
    func mediaSegments(server: MediaServer, itemID: String) async throws -> [SkipSegment] {
        guard server.kind == .jellyfin, let token = Credentials.read(server.id) else { return [] }
        let data = try await request(ServerURL.endpoint(server.address, "MediaSegments/\(itemID)"), headers: ["Authorization": authorization(token, server: server)])
        guard data.count <= 2_000_000 else { throw MediaError.message("服务器片段数据过大。") }
        return Array(try JSONDecoder().decode(JellyfinSegmentResponse.self, from: data).segments(itemID: itemID).prefix(200))
    }
    func playback(video: Video, server: MediaServer?, quality: PlaybackQuality = .automatic, tracks: TrackSelection = TrackSelection(), directOnly: Bool = false,
                  negotiation: PlaybackNegotiation? = nil) async throws -> PlaybackResource {
        if video.url?.scheme == "zoet-photo" { return try await PhotosMediaService.playback(video) }
        if video.streamLinkID != nil { return try await StreamLinkStore.playback(video) }
        guard let server else {
            guard let url = video.url else { throw MediaError.message("找不到播放地址。") }
            return PlaybackResource(url: url, delivery: url.isFileURL ? .local : .direct)
        }
        if server.kind == .local { return try LocalMediaStore.playback(video, server: server) }
        if server.kind == .smb { return try await SMBSourceProvider.playback(video: video, server: server) }
        if server.kind == .webDAV {
            guard let url = video.url, WebDAVPlaybackPolicy.accepts(file: url, root: server.address) else { throw MediaError.message("文件地址不在当前 WebDAV 目录内。") }
            if DirectoryScope.isSTRM(url) {
                let data = try await request(url, headers: ["Authorization": basic(server: server)], playbackLookup: true)
                guard !data.isEmpty, data.count <= 65_536 else { throw MediaError.message("STRM 文件为空或超过 64 KB。") }
                let payload = try StreamLinkPayload.strm(data)
                return PlaybackResource(url: payload.url, headers: payload.headers, delivery: .direct, sourcePath: url.absoluteString)
            }
            return PlaybackResource(url: url, headers: ["Authorization": basic(server: server)], webDAV: true)
        }
        guard let token = Credentials.read(server.id), let item = video.remoteID, let user = server.userID else { throw MediaError.message("登录已失效，请重新添加服务器。") }
        var tracks = tracks
        if server.kind.isCatalogSource, tracks.needsSourceBinding {
            // Both servers apply stream indices only to the selected source.
            // Explicit subtitle-off (-1) also needs this identity binding.
            await negotiation?.notify(.stage(.source))
            let detail = try await catalogDetail(server: server, id: item, timeout: negotiation == nil ? nil : 5)
            guard let source = detail.MediaSources?.first else { throw MediaError.message("服务器未提供可选择的媒体版本。") }
            tracks.mediaSourceID = source.Id
        }
        if quality == .original && tracks.requiresServerSelection { throw MediaError.message("当前声音或字幕需要 \(server.kind.title) 处理。") }
        var body = MediaServerAPI.playbackBody(kind: server.kind, userID: user, quality: quality, directVideoCodecs: Self.hardwareVideoCodecs)
        tracks.apply(to: &body)
        if server.kind == .emby, tracks.subtitleIndex.map({ $0 >= 0 }) == true, var profile = body["DeviceProfile"] as? [String: Any] {
            profile["SubtitleProfiles"] = ["srt", "ass", "ssa", "subrip", "pgssub", "dvdsub", "vtt"].map { ["Format": $0, "Method": "Encode"] }
            body["DeviceProfile"] = profile
        }
        struct Source: Decodable { var Id: String; var SupportsDirectPlay: Bool?; var SupportsDirectStream: Bool?; var Container: String?; var TranscodingUrl: String?; var MediaStreams: [CatalogItem.Stream]?; var Path: String?; var Bitrate: Int?; var DefaultAudioStreamIndex: Int?; var DefaultSubtitleStreamIndex: Int?; var MediaAttachments: [CatalogItem.Attachment]? }
        struct Info: Decodable { var MediaSources: [Source]?; var PlaySessionId: String?; var ErrorCode: String? }
        let lookup = ServerURL.endpoint(server.address, "Items/\(item)/PlaybackInfo")
        let payload = try JSONSerialization.data(withJSONObject: body)
        let headers = ["Authorization": authorization(token, server: server), "Content-Type": "application/json"]
        let data: Data
        if let negotiation {
            data = try await negotiation.fetch {
                try await self.request(lookup, method: "POST", headers: headers, body: payload, playbackLookup: true)
            }
        } else {
            data = try await request(lookup, method: "POST", headers: headers, body: payload)
        }
        let info = try JSONDecoder().decode(Info.self, from: data)
        guard info.ErrorCode == nil, let source = info.MediaSources?.first(where: { tracks.mediaSourceID == nil || $0.Id == tracks.mediaSourceID }) else {
            if quality == .compatible { throw OriginalTransportError.noPlayableSource }
            throw MediaError.message("\(server.kind.title) 没有可播放的版本，请检查用户播放权限和转码设置。")
        }
        let playSessionID = info.PlaySessionId ?? (server.kind == .emby ? UUID().uuidString.replacingOccurrences(of: "-", with: "") : nil)
        let stream = source.MediaStreams?.first { $0.Type == "Video" }
        let videoTrackCount = source.MediaStreams?.filter { $0.Type == "Video" }.count
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--glide-jellyfin-investigation") {
            let safeKeys = Set(["videocodec", "audiocodec", "allowvideostreamcopy", "allowaudiostreamcopy", "segmentcontainer", "transcodereasons", "subtitlemethod", "subtitlestreamindex", "h264-rangetype", "hevc-rangetype", "h264-profile", "hevc-profile", "h264-videobitdepth", "hevc-videobitdepth"])
            let query = URLComponents(string: source.TranscodingUrl ?? "")?.queryItems ?? []
            var safe: [String: Any] = ["supportsDirectPlay": source.SupportsDirectPlay ?? false, "supportsDirectStream": source.SupportsDirectStream ?? false, "container": PlaybackDiagnostic.token(source.Container) ?? "unknown"]
            safe["serverDefaultSubtitleIndex"] = source.DefaultSubtitleStreamIndex ?? -1
            safe["explicitSubtitleIndex"] = tracks.subtitleIndex ?? -2
            for item in query where safeKeys.contains(item.name.lowercased()) {
                if let value = item.value, value.count < 256,
                   value.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || " ,.|_-".unicodeScalars.contains($0) }) { safe[item.name.lowercased()] = value }
            }
            let snapshot = safe
            await MainActor.run { Self.qaNegotiationReport = snapshot }
        }
#endif
        let sourceBitrate = [source.Bitrate, stream?.BitRate].compactMap { $0 }.first { $0 > 0 }
        let uncertainDirect = PlaybackDelivery.suspectHEVCMP4(stream?.Codec, tag: stream?.CodecTag, container: source.Container)
        let negotiatedURL = source.TranscodingUrl.flatMap { MediaServerAPI.streamURL(path: $0, server: server) }
        let sourceIsHDR = NativeColorPolicy.isHDR(range: stream?.VideoRangeType, transfer: stream?.ColorTransfer)
        let forcedOnly = await PlaybackPreferences.forcedOnly
        let selectedSubtitleIndex = CatalogSubtitlePolicy.selectedIndex(explicit: tracks.subtitleIndex, url: negotiatedURL,
            serverDefault: source.DefaultSubtitleStreamIndex, streams: source.MediaStreams ?? [], forcedOnly: forcedOnly)
        if !directOnly, server.kind == .jellyfin, quality == .automatic, tracks.subtitleIndex == nil, sourceIsHDR, let url = negotiatedURL,
           let alternative = CatalogSubtitlePolicy.alternativeForDefaultBurn(url: url, streams: source.MediaStreams ?? [], forcedOnly: forcedOnly) {
            // Only an implicit bitmap default may change. Keep the language and
            // forced status; explicit choices and subtitle-off remain intact.
            var selected = tracks; selected.mediaSourceID = source.Id; selected.subtitleIndex = alternative
            var resolved = try await playback(video: video, server: server, quality: quality, tracks: selected, negotiation: negotiation)
            resolved.resolvedTracks = selected; resolved.preferredTextSubtitle = true
            return resolved
        }
        if server.kind == .jellyfin, let index = selectedSubtitleIndex,
           let subtitle = source.MediaStreams?.first(where: { $0.Index == index && CatalogSubtitlePolicy.supportsClientRendering($0) }) {
            // A warmup resource is used as-is by the controller. Do not cache
            // a video-only resource when the default needs client delivery.
            if directOnly { throw MediaError.message("默认字幕将在开始播放时读取。") }
            // Negotiate video without a burned-in track. Only the final, adopted
            // resource starts extraction, independently of the video watchdog.
#if DEBUG
            let subtitleNegotiation = await MainActor.run { Self.qaNegotiationReport }
#endif
            var withoutSubtitles = tracks; withoutSubtitles.mediaSourceID = source.Id; withoutSubtitles.subtitleIndex = -1
            var resolved = try await playback(video: video, server: server, quality: quality, tracks: withoutSubtitles, negotiation: negotiation)
            var selected = tracks; selected.mediaSourceID = source.Id; selected.subtitleIndex = index
            resolved.resolvedTracks = selected
            let fallback = CatalogSubtitlePolicy.textFallback(for: subtitle, among: source.MediaStreams ?? [],
                                                               explicit: tracks.subtitleIndex, forcedOnly: forcedOnly)
            resolved.serverSubtitleRequest = ServerSubtitleRequest(sourceID: source.Id, stream: subtitle,
                                                                     attachments: source.MediaAttachments, fallback: fallback)
            // A second negotiation with subtitles disabled may omit tracks or
            // their language/forced flags. Use the original source inventory.
            if let streams = source.MediaStreams {
                resolved.serverSubtitleStreams = streams.filter { $0.Type == "Subtitle" }
            }
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--glide-jellyfin-investigation") {
                await MainActor.run { Self.qaNegotiationReport["subtitleExtractionNegotiation"] = subtitleNegotiation }
            }
#endif
            return resolved
        }
        if !directOnly, quality == .automatic, uncertainDirect, source.SupportsDirectPlay == true,
           !tracks.requiresServerSelection, negotiatedURL == nil {
            // Jellyfin omits TranscodingUrl when it considers the source directly
            // playable. hev1 may still produce audio without video in AVPlayer.
            // Negotiate HLS explicitly; compatible validates video-copy delivery
            // and binds the retry to this exact version and track selection.
            var selected = tracks; selected.mediaSourceID = source.Id
            var resolved = try await playback(video: video, server: server, quality: .compatible, tracks: selected, negotiation: negotiation)
            resolved.resolvedTracks = resolved.resolvedTracks ?? selected
            return resolved
        }
        if quality == .original || (quality == .automatic && source.SupportsDirectPlay == true && !tracks.requiresServerSelection && !uncertainDirect) {
            let url = MediaServerAPI.directURL(server: server, itemID: item, sourceID: source.Id, sessionID: playSessionID, deviceID: deviceID, token: token)
            return PlaybackResource(url: url, sessionID: playSessionID, mediaSourceID: source.Id, videoStream: stream, sourceBitrate: sourceBitrate, supportsDirectStream: source.SupportsDirectStream, sourcePath: source.Path,
                sourceContainer: source.Container, sourceVideoTrackCount: videoTrackCount,
                serverSubtitleStreams: source.MediaStreams?.filter { $0.Type == "Subtitle" } ?? [],
                serverAudioStreams: source.MediaStreams?.filter { $0.Type == "Audio" } ?? [],
                serverAudioIndex: tracks.audioIndex ?? source.DefaultAudioStreamIndex)
        }
        // Warmup may negotiate capabilities, but must never request an HLS URL
        // or extract subtitles for a video not yet selected.
        if directOnly { throw MediaError.message("此视频不适合预备原画播放。") }
        guard let negotiatedURL else {
            if quality == .compatible { throw OriginalTransportError.noCopyURL }
            throw MediaError.message("此格式需要 \(server.kind.title) 转码；请在服务器上启用转码权限。")
        }
        let url = MediaServerAPI.subtitleOffURL(negotiatedURL, kind: server.kind, tracks: tracks)
        // Some Jellyfin versions report SupportsDirectStream=false for HLS
        // video-copy jobs. Validate the actual negotiated URL below instead.
        let nativeURL: URL
        if quality == .compatible {
            nativeURL = try OriginalTransportPolicy.videoCopyURL(url, sourceCodec: stream?.Codec,
                burnsSubtitles: server.kind == .emby && tracks.subtitleIndex.map { $0 >= 0 } == true)
        } else {
            nativeURL = quality == .automatic
                ? (OriginalTransportPolicy.preferredHDRCopyURL(url, sourceCodec: stream?.Codec, hdr: sourceIsHDR, bitrate: sourceBitrate)
                    ?? NativeColorPolicy.preferHEVCForHDR(url, sourceCodec: stream?.Codec, sourceIsHDR: sourceIsHDR)) : url
        }
        let bounded = server.kind == .jellyfin && quality == .automatic && nativeURL.pathExtension.lowercased() == "m3u8"
            && JellyfinPlaybackPolicy.needsBoundedStartup(codec: stream?.Codec, tag: stream?.CodecTag,
                width: stream?.Width, height: stream?.Height, hdr: sourceIsHDR,
                directPlay: source.SupportsDirectPlay, directStream: source.SupportsDirectStream)
        let outputQuality: PlaybackQuality = bounded ? .hd1080 : quality
        let portrait = server.kind == .jellyfin && (stream?.Width ?? 0) > 0 && (stream?.Height ?? 0) > (stream?.Width ?? 0)
        let outputURL = JellyfinPlaybackPolicy.transcodeURL(nativeURL, quality: outputQuality, portrait: portrait)
        let streamURL = NativeColorPolicy.constrainAVC(outputURL, sourceIsHDR: sourceIsHDR)
        if quality == .compatible && PlaybackDelivery.negotiated(url: streamURL, quality: quality) != .remux && PlaybackDelivery.negotiated(url: streamURL, quality: quality) != .audioConversion {
            throw OriginalTransportError.videoCopyNotConfirmed
        }
        var resource = PlaybackResource(url: streamURL, sessionID: playSessionID, mediaSourceID: source.Id, isTranscoding: true,
                                        delivery: PlaybackDelivery.negotiated(url: streamURL, quality: outputQuality), videoStream: stream, sourceBitrate: sourceBitrate, supportsDirectStream: source.SupportsDirectStream, sourcePath: source.Path)
        resource.boundedStartup = bounded
        resource.sourceContainer = source.Container
        resource.sourceVideoTrackCount = videoTrackCount
        resource.serverSubtitleStreams = source.MediaStreams?.filter { $0.Type == "Subtitle" } ?? []
        resource.serverAudioStreams = source.MediaStreams?.filter { $0.Type == "Audio" } ?? []
        resource.serverAudioIndex = URLComponents(url: nativeURL, resolvingAgainstBaseURL: false)?.queryItems?
            .last(where: { $0.name.lowercased() == "audiostreamindex" })?.value.flatMap(Int.init)
            ?? tracks.audioIndex ?? source.DefaultAudioStreamIndex
        if streamURL.lastPathComponent.lowercased() == "master.m3u8" {
            do {
                let readMaster: @Sendable () async throws -> Data = {
                    try await self.request(streamURL, headers: ["Authorization": self.authorization(token, server: server)])
                }
                let master: Data
                if let negotiation {
                    await negotiation.notify(.stage(.master))
                    master = try await PlaybackNegotiation.bounded(.seconds(3), request: readMaster)
                } else {
                    master = try await readMaster()
                }
#if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--glide-jellyfin-investigation") {
                    let declarations = Self.qaMasterDeclarations(master)
                    await MainActor.run { Self.qaNegotiationReport["masterDeclarations"] = declarations }
                }
#endif
                try Task.checkCancellation()
                if quality == .automatic || quality == .compatible {
                    resource.prefersFirstHDRVariant = Self.hardwareVideoCodecs.split(separator: ",").contains("hevc")
                        && NativeHLSPlaylist.prefersFirstHDRVariant(master: streamURL, data: master, sourceCodec: stream?.Codec, sourceIsHDR: sourceIsHDR)
                }
                if let media = NativeHLSPlaylist.mediaURL(master: streamURL, data: master, sourceIsHDR: sourceIsHDR) {
                    resource.url = media; resource.usesMediaPlaylist = true
                }
            } catch {
                if Task.isCancelled {
                    Task { try? await self.stopTranscoding(server: server, resource: resource) }
                    throw CancellationError()
                }
                // Keep AVPlayer's normal HLS handling when the server cannot
                // provide an eligible self-contained media playlist.
                await negotiation?.notify(.masterFallback)
            }
        }
        return resource
    }
#if DEBUG
    private static func qaMasterDeclarations(_ data: Data) -> [[String: String]] {
        guard data.count < 262_144, let text = String(data: data, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: "(?:^|,)(CODECS|VIDEO-RANGE|RESOLUTION|FRAME-RATE)=(\"[^\"]*\"|[^,]*)") else { return [] }
        return text.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("#EXT-X-STREAM-INF:") }.prefix(8).map { line in
            let attributes = String(line.dropFirst("#EXT-X-STREAM-INF:".count))
            var values: [String: String] = [:]
            for match in regex.matches(in: attributes, range: NSRange(attributes.startIndex..., in: attributes)) {
                guard let key = Range(match.range(at: 1), in: attributes), let value = Range(match.range(at: 2), in: attributes) else { continue }
                let clean = String(attributes[value]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if clean.count < 128, clean.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || " ,._-".unicodeScalars.contains($0) }) { values[String(attributes[key])] = clean }
            }
            return values
        }
    }
#endif
    func report(_ event: String, video: Video, server: MediaServer, resource: PlaybackResource, position: Double, paused: Bool) async throws {
        try await report(event, video: video, server: server, context: PlaybackReportContext(resource), position: position, paused: paused)
    }

    func report(_ event: String, video: Video, server: MediaServer, context resource: PlaybackReportContext, position: Double, paused: Bool) async throws {
        guard server.kind.isCatalogSource, let item = video.remoteID, let token = Credentials.read(server.id) else { return }
        var body: [String: Any] = ["ItemId": item, "PositionTicks": Int64(max(0, position.isFinite ? position : 0) * 10_000_000), "IsPaused": paused, "CanSeek": true, "PlayMethod": MediaServerAPI.reportMethod(kind: server.kind, negotiatedMethod: resource.sessionReportMethod)]
        if server.kind == .emby {
            body["QueueableMediaTypes"] = ["Video"]
            body["EventName"] = paused ? "Pause" : "TimeUpdate"
        }
        body["PlaySessionId"] = resource.sessionID
        body["MediaSourceId"] = resource.mediaSourceID
        _ = try await request(ServerURL.endpoint(server.address, "Sessions/Playing" + (event.isEmpty ? "" : "/" + event)), method: "POST", headers: ["Authorization": authorization(token, server: server), "Content-Type": "application/json"], body: JSONSerialization.data(withJSONObject: body),
                              timeout: event == "Progress" ? 6 : nil)
        if event == "Stopped" { try await stopTranscoding(server: server, context: resource) }
    }
    func stopTranscoding(server: MediaServer, resource: PlaybackResource) async throws {
        try await stopTranscoding(server: server, context: PlaybackReportContext(resource))
    }
    private func stopTranscoding(server: MediaServer, context resource: PlaybackReportContext) async throws {
        guard server.kind.isCatalogSource, resource.isTranscoding, let sessionID = resource.sessionID,
              let token = Credentials.read(server.id) else { return }
        _ = try await request(ServerURL.endpoint(server.address, "Videos/ActiveEncodings", query: ["DeviceId": deviceID, "PlaySessionId": sessionID]), method: "DELETE", headers: ["Authorization": authorization(token, server: server)])
    }
}


extension MediaClient {
    func catalogDetail(server: MediaServer, id: String, refresh: Bool = false, timeout: TimeInterval? = nil) async throws -> CatalogItem {
        guard let user = server.userID, let token = Credentials.read(server.id) else { throw MediaError.message("请重新登录 \(server.kind.title)。") }
        let data = try await MediaCache.shared.data(scope: MediaCache.scope(server), key: "detail:" + id, ttl: 900, refresh: refresh) {
            let raw: Data
            do { raw = try await self.request(ServerURL.endpoint(server.address, "Users/\(user)/Items/\(id)"), headers: ["Authorization": self.authorization(token, server: server)], timeout: timeout) }
            catch {
                guard case MediaError.message(let message) = error, message.hasPrefix("找不到资源") else { throw error }
                raw = try await self.request(ServerURL.endpoint(server.address, "Items/\(id)", query: ["UserId": user]), headers: ["Authorization": self.authorization(token, server: server)], timeout: timeout)
            }
            return try JSONEncoder().encode(JSONDecoder().decode(CatalogItem.self, from: raw))
        }
        return try JSONDecoder().decode(CatalogItem.self, from: data)
    }
    func catalogPage(server: MediaServer, parentID: String, type: String, start: Int, order: CatalogOrder = CatalogOrder(), search: String = "", refresh: Bool = false) async throws -> PersonMediaPage {
        guard let user = server.userID else { throw MediaError.message("请重新登录 \(server.kind.title)。") }
        var query = order.query
        query.merge(["UserId": user, "ParentId": parentID, "IncludeItemTypes": type, "Recursive": "true", "Fields": "Overview,Genres,MediaSources", "EnableUserData": "true", "StartIndex": String(start), "Limit": "60"]) { _, value in value }
        if !search.isEmpty { query["SearchTerm"] = search }
        return try await cached(PersonMediaPage.self, server: server, path: "Items", query: query, refresh: refresh)
    }
    func catalogItems(server: MediaServer, parentID: String, type: String, refresh: Bool = false) async throws -> [CatalogItem] {
        guard Credentials.read(server.id) != nil, let user = server.userID else { throw MediaError.message("请重新登录 \(server.kind.title)。") }
        struct Page: Codable { var Items: [CatalogItem]; var TotalRecordCount: Int }
        var items: [CatalogItem] = [], start = 0
        while true {
            try Task.checkCancellation()
            let query = ["UserId": user, "ParentId": parentID, "IncludeItemTypes": type,
                         "Recursive": ["Movie", "Series", "Episode"].contains(type) ? "true" : "false",
                         "Fields": "Overview,Genres,MediaSources", "EnableUserData": "true",
                         "SortBy": type == "Season" || type == "Episode" ? "ParentIndexNumber,IndexNumber,SortName" : "SortName",
                         "SortOrder": "Ascending", "StartIndex": String(start), "Limit": "100"]
            let page = try await cached(Page.self, server: server, path: "Items", query: query, refresh: refresh)
            let known = Set(items.map(\.id))
            let added = page.Items.filter { !known.contains($0.id) }
            items += added; start += page.Items.count
            if start >= page.TotalRecordCount { break }
            guard !added.isEmpty else { throw MediaError.message("媒体列表分页没有进展，请刷新重试。") }
        }
        return type == "Season" || type == "Episode" ? CatalogItem.episodeOrder(items) : items
    }
}


extension MediaClient {
    func personMedia(server: MediaServer, personID: String, start: Int, refresh: Bool = false) async throws -> PersonMediaPage {
        guard Credentials.read(server.id) != nil, let user = server.userID else { throw MediaError.message("请重新登录 \(server.kind.title)。") }
        let query = try PersonMediaQuery.items(userID: user, personID: personID, start: start)
        return try await cached(PersonMediaPage.self, server: server, path: "Items", query: query, refresh: refresh)
    }
}


extension MediaClient {
    static var hardwareVideoCodecs: String {
        var codecs = ["h264"]
        if VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) { codecs.append("hevc") }
        if VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) { codecs.append("av1") }
        return codecs.joined(separator: ",")
    }
}


extension MediaClient {
    func facetMedia(server: MediaServer, facet: CatalogFacet, start: Int, refresh: Bool = false) async throws -> PersonMediaPage {
        guard let user = server.userID else { throw MediaError.message("请重新登录 \(server.kind.title)。") }
        return try await cached(PersonMediaPage.self, server: server, path: "Items", query: facet.query(user: user, start: start), refresh: refresh)
    }
    func similarMedia(server: MediaServer, item: CatalogItem, refresh: Bool = false) async throws -> [CatalogItem] {
        guard let user = server.userID else { throw MediaError.message("请重新登录 \(server.kind.title)。") }
        let target = item.Type == "Episode" ? item.SeriesId ?? item.id : item.id
        let page = try await cached(PersonMediaPage.self, server: server, path: "Items/\(target)/Similar",
                                    query: ["UserId": user, "Limit": "12", "Fields": "Overview,Genres,Tags"], refresh: refresh)
        var seen = Set([target, item.id]); var results: [CatalogItem] = []
        for candidate in page.Items {
            try Task.checkCancellation()
            let id = candidate.Type == "Episode" ? candidate.SeriesId : candidate.id
            guard let id, seen.insert(id).inserted else { continue }
            if candidate.Type == "Episode" {
                results.append(try await catalogDetail(server: server, id: id, refresh: refresh))
            } else if ["Movie", "Series", "Video", "MusicVideo"].contains(candidate.Type ?? "") { results.append(candidate) }
        }
        return results
    }
}


extension MediaClient {
    func freshProgress(video: Video, server: MediaServer) async throws -> CatalogItem.Progress? {
        guard let user = server.userID, let id = video.remoteID, let token = Credentials.read(server.id) else { return nil }
        struct ProgressOnly: Decodable { var UserData: CatalogItem.Progress? }
        let data = try await request(ServerURL.endpoint(server.address, "Users/\(user)/Items/\(id)"), headers: ["Authorization": authorization(token, server: server)], timeout: 4)
        return try JSONDecoder().decode(ProgressOnly.self, from: data).UserData
    }
}


extension MediaClient {
    func setWatched(_ watched: Bool, video: Video, server: MediaServer) async throws {
        guard let user = server.userID, let id = video.remoteID, let token = Credentials.read(server.id) else { throw MediaError.message("请重新登录此来源。") }
        _ = try await request(ServerURL.endpoint(server.address, "Users/\(user)/PlayedItems/\(id)"), method: watched ? "POST" : "DELETE", headers: ["Authorization": authorization(token, server: server)])
        await MediaCache.shared.clear(server: server, preservingRotationCovers: true)
    }
}

@MainActor
@Observable
final class FilePosterMetadataStore {
    static let shared = FilePosterMetadataStore()

    struct CachedWorkMetadata: Codable, Equatable, Sendable, Identifiable {
        var title: String
        var overview: String?
        var year: Int?
        var rating: Double?
        var posterURL: URL?
        var genres: [String]
        var tmdbID: Int?
        var id: String { tmdbID.map(String.init) ?? (title + (year.map { ":\($0)" } ?? "")) }
    }

    private(set) var entries: [String: CachedWorkMetadata] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []
    @ObservationIgnored private var attempted: Set<String> = []
    @ObservationIgnored private let tmdbSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config)
    }()

    private var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FileMetadataCache/posters-v1.json")
    }

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: CachedWorkMetadata].self, from: data) {
            entries = decoded
        }
    }

    var hasTMDBKey: Bool {
        !(Credentials.read(MediaClient.tmdbKeychainID)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    func metadata(for workID: String) -> CachedWorkMetadata? {
        entries[workID]
    }

    func save(_ metadata: CachedWorkMetadata, for workID: String) {
        entries[workID] = metadata
        attempted.insert(workID)
        persist()
    }

    func clear(workID: String) {
        entries.removeValue(forKey: workID)
        attempted.remove(workID)
        persist()
    }

    func loadIfNeeded(work: FileCinemaWork, server: MediaServer?, forceTMDB: Bool = false) async {
        if !forceTMDB {
            if entries[work.id] != nil { return }
            if attempted.contains(work.id) || inFlight.contains(work.id) { return }
        }
        guard inFlight.insert(work.id).inserted else { return }
        defer {
            inFlight.remove(work.id)
            attempted.insert(work.id)
        }

        // 1. Offline NFO lookup (local or WebDAV) before any optional TMDB query.
        var nfoMeta: CachedWorkMetadata?
        if let nfo = await readNFO(for: work.artworkVideo, server: server) {
            nfoMeta = CachedWorkMetadata(
                title: nfo.title ?? work.title,
                overview: nfo.plot,
                year: nfo.year ?? work.year,
                rating: nfo.rating,
                posterURL: nfo.posterURL,
                genres: nfo.genres,
                tmdbID: nfo.tmdbID.flatMap(Int.init)
            )
            if let nfoMeta {
                entries[work.id] = nfoMeta
                persist()
            }
        }

        // 2. Optional user-configured TMDB enrichment when key is saved in Keychain.
        let needsEnrichment = nfoMeta == nil || nfoMeta?.posterURL == nil || (nfoMeta?.overview?.isEmpty ?? true)
        guard (forceTMDB || needsEnrichment), hasTMDBKey else { return }
        if let matches = try? await searchTMDB(query: nfoMeta?.title ?? work.title, kind: work.kind, year: nfoMeta?.year ?? work.year),
           let best = matches.first {
            let merged = CachedWorkMetadata(
                title: nfoMeta?.title ?? best.title,
                overview: (nfoMeta?.overview?.isEmpty == false ? nfoMeta?.overview : best.overview),
                year: nfoMeta?.year ?? best.year ?? work.year,
                rating: nfoMeta?.rating ?? best.rating,
                posterURL: nfoMeta?.posterURL ?? best.posterURL,
                genres: (nfoMeta?.genres.isEmpty == false ? (nfoMeta?.genres ?? []) : best.genres),
                tmdbID: nfoMeta?.tmdbID ?? best.tmdbID
            )
            entries[work.id] = merged
            persist()
        }
    }

    func searchTMDB(query: String, kind: FileCinemaWork.Kind, year: Int? = nil) async throws -> [CachedWorkMetadata] {
        guard let rawKey = Credentials.read(MediaClient.tmdbKeychainID)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawKey.isEmpty else {
            throw MediaError.message("尚未配置 TMDB API Key，请前往「设置」中填入后再尝试匹配。")
        }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return [] }

        let endpoint = kind == .series ? "https://api.themoviedb.org/3/search/tv" : "https://api.themoviedb.org/3/search/movie"
        guard var components = URLComponents(string: endpoint) else { throw MediaError.message("TMDB 查询地址无效。") }
        var items = [
            URLQueryItem(name: "query", value: trimmedQuery),
            URLQueryItem(name: "language", value: "zh-CN"),
            URLQueryItem(name: "include_adult", value: "false")
        ]
        if let year {
            items.append(URLQueryItem(name: kind == .series ? "first_air_date_year" : "year", value: String(year)))
        }
        let isBearer = rawKey.hasPrefix("eyJ")
        if !isBearer {
            items.append(URLQueryItem(name: "api_key", value: rawKey))
        }
        components.queryItems = items
        guard let url = components.url else { throw MediaError.message("无法构建 TMDB 查询请求。") }

        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if isBearer {
            req.setValue("Bearer \(rawKey)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await tmdbSession.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw MediaError.message("TMDB 未返回有效响应。") }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { throw MediaError.message("TMDB API Key 无效或已过期，请在设置中重新检查。") }
            throw MediaError.message("TMDB 查询失败（HTTP \(http.statusCode)）。")
        }

        struct TMDBResponse: Decodable {
            struct Item: Decodable {
                var id: Int
                var title: String?
                var name: String?
                var overview: String?
                var release_date: String?
                var first_air_date: String?
                var vote_average: Double?
                var poster_path: String?
            }
            var results: [Item]
        }

        let decoded = try JSONDecoder().decode(TMDBResponse.self, from: data)
        return decoded.results.prefix(10).compactMap { item in
            let title = (item.title ?? item.name)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !title.isEmpty else { return nil }
            let dateString = item.release_date ?? item.first_air_date
            let parsedYear = dateString.flatMap { Int($0.prefix(4)) }
            let rating = item.vote_average.flatMap { $0 > 0 ? $0 : nil }
            let posterURL = item.poster_path.flatMap { path -> URL? in
                guard path.hasPrefix("/") else { return nil }
                return URL(string: "https://image.tmdb.org/t/p/w500" + path)
            }
            let overview = item.overview?.trimmingCharacters(in: .whitespacesAndNewlines)
            return CachedWorkMetadata(
                title: title,
                overview: overview?.isEmpty == true ? nil : overview,
                year: parsedYear,
                rating: rating,
                posterURL: posterURL,
                genres: [],
                tmdbID: item.id
            )
        }
    }

    private func readNFO(for video: Video, server: MediaServer?) async -> NFOMetadata? {
        guard let server else { return nil }
        if server.kind == .local {
            guard let (fileURL, access) = try? LocalMediaStore.fileURL(for: video, server: server) else { return nil }
            defer { withExtendedLifetime(access) {} }
            let dir = fileURL.deletingLastPathComponent()
            let stem = fileURL.deletingPathExtension().lastPathComponent
            let candidates = [stem + ".nfo", "movie.nfo", "tvshow.nfo"]
            for name in candidates {
                let candidate = dir.appendingPathComponent(name)
                guard DirectoryScope.contains(root: access.root, child: candidate),
                      FileManager.default.isReadableFile(atPath: candidate.path),
                      let size = try? candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size > 0, size <= 512_000,
                      let data = try? Data(contentsOf: candidate),
                      let parsed = NFOMetadata.parse(data) else { continue }
                return parsed
            }
            return nil
        }
        if server.kind == .webDAV, let url = video.url {
            let nfoURL = url.deletingPathExtension().appendingPathExtension("nfo")
            guard WebDAVPlaybackPolicy.accepts(file: nfoURL, root: server.address),
                  let data = try? await MediaClient.shared.request(nfoURL, headers: ["Authorization": MediaClient.shared.basic(server: server)], timeout: 6) else {
                return nil
            }
            return NFOMetadata.parse(data)
        }
        return nil
    }

    private func persist() {
        let target = fileURL
        let snapshot = entries
        Task.detached(priority: .utility) {
            let manager = FileManager.default
            try? manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: target, options: .atomic)
            }
        }
    }
}
