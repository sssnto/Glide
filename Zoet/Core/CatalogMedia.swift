import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

enum LibraryExperience {
    case movies, shows, home
    init(collectionType: String?) {
        switch collectionType?.lowercased() {
        case "movies": self = .movies
        case "tvshows": self = .shows
        default: self = .home
        }
    }
}

/// Jellyfin metadata is optional: untagged titles remain browsable and playable.
struct CatalogItem: Codable, Identifiable, Equatable, Sendable {
    var Id: String
    var Name: String
    var `Type`: String?
    var Overview: String?
    var ProductionYear: Int?
    var OfficialRating: String?
    var CommunityRating: Double?
    var Genres: [String]?
    var Tags: [String]?
    var RunTimeTicks: Int64?
    var IndexNumber: Int?
    var ParentIndexNumber: Int?
    var SeriesName: String?
    var SeriesId: String?
    var ImageTags: [String: String]?
    var SeriesPrimaryImageTag: String?
    var People: [Person]?
    var MediaSources: [Source]?
    var UserData: Progress?
    var ProviderIds: [String: String]? = nil
    var id: String { Id }
    var fileSize: Int64? { MediaFileSize.valid(MediaSources?.first?.Size) }
    struct Person: Codable, Equatable, Sendable {
        var Name: String
        var `Type`: String?
        var Role: String?
        var Id: String?
        var PrimaryImageTag: String?
        var personID: String? { Id.flatMap { $0.isEmpty ? nil : $0 } }
        var credit: String {
            if let Role, !Role.isEmpty { return Role }
            switch Type {
            case "Director": return "导演"
            case "Actor": return "演员"
            case "Writer": return "编剧"
            case "Producer": return "制片人"
            case "Composer": return "作曲"
            default: return Type ?? "演职人员"
            }
        }
    }
    struct Progress: Codable, Equatable, Sendable { var PlaybackPositionTicks: Int64?; var LastPlayedDate: String?; var Played: Bool? }
    struct Source: Codable, Identifiable, Equatable, Sendable {
        var Id: String; var Name: String?; var Container: String?; var Size: Int64?; var MediaStreams: [Stream]?
        var Path: String?
        var MediaAttachments: [Attachment]?
        var id: String { Id }
    }
    struct Attachment: Codable, Equatable, Sendable {
        var Index: Int; var FileName: String?; var MimeType: String?; var Codec: String?
        var isFont: Bool {
            let ext = ((FileName ?? "") as NSString).pathExtension.lowercased()
            return ["ttf", "otf", "ttc", "woff", "woff2"].contains(ext) || ["ttf", "otf"].contains(Codec?.lowercased() ?? "") || (MimeType?.lowercased().contains("font") == true)
        }
    }
    struct Stream: Codable, Identifiable, Equatable, Sendable {
        var Index: Int; var `Type`: String; var DisplayTitle: String?; var Language: String?; var Codec: String?; var IsDefault: Bool?; var IsForced: Bool?; var Width: Int?; var Height: Int?; var BitDepth: Int?; var Profile: String?; var Level: Double?; var CodecTag: String?
        var IsExternal: Bool?
        var VideoRangeType: String?; var DvProfile: Int?
        var ColorTransfer: String?; var ColorPrimaries: String?; var ColorSpace: String?
        var BitRate: Int?; var RealFrameRate: Double?; var AverageFrameRate: Double?
        var id: Int { Index }
        var label: String { DisplayTitle ?? [Language, Codec].compactMap { $0 }.joined(separator: " · ").nonempty ?? "轨道 \(Index)" }
    }
    var episodeLabel: String {
        [ParentIndexNumber.map { "第 \($0) 季" }, IndexNumber.map { "第 \($0) 集" }].compactMap { $0 }.joined(separator: " · ")
    }
    var facts: String {
        [ProductionYear.map(String.init), OfficialRating, CommunityRating.map { "★ " + String(format: "%.1f", $0) },
         RunTimeTicks.flatMap { $0 <= 0 ? nil : $0 < 600_000_000 ? "\($0 / 10_000_000) 秒" : "\($0 / 600_000_000) 分钟" }].compactMap { $0 }.joined(separator: " · ")
    }
    func video(server: MediaServer) -> Video {
        Video(id: server.id.uuidString + Id, title: Name,
              subtitle: [SeriesName, episodeLabel.nonempty, facts.nonempty].compactMap { $0 }.joined(separator: " · "),
              sourceID: server.id, remoteID: Id,
              artwork: ServerURL.endpoint(server.address, "Items/\(Id)/Images/Primary", query: ["maxWidth": "700"]),
              duration: Double(RunTimeTicks ?? 0) / 10_000_000,
              resume: Double(UserData?.PlaybackPositionTicks ?? 0) / 10_000_000,
              mediaType: Type, seriesID: SeriesId, seriesTitle: SeriesName,
              seasonNumber: ParentIndexNumber, episodeNumber: IndexNumber, isWatched: UserData?.Played,
              productionYear: ProductionYear, genres: Genres, fileSize: fileSize)
    }
    static func episodeOrder(_ items: [CatalogItem]) -> [CatalogItem] {
        items.sorted {
            let a = ($0.ParentIndexNumber ?? 0, $0.IndexNumber ?? Int.max)
            let b = ($1.ParentIndexNumber ?? 0, $1.IndexNumber ?? Int.max)
            if a != b { return a < b }
            let order = $0.Name.localizedStandardCompare($1.Name)
            return order == .orderedSame ? $0.Id < $1.Id : order == .orderedAscending
        }
    }
}
private extension String { var nonempty: String? { isEmpty ? nil : self } }

struct TrackSelection: Equatable {
    var mediaSourceID: String?
    var audioIndex: Int?
    /// nil: server default; -1: explicitly off.
    var subtitleIndex: Int?
    var needsSourceBinding: Bool { mediaSourceID == nil && (audioIndex != nil || subtitleIndex != nil) }
    var requiresServerSelection: Bool { audioIndex != nil || (subtitleIndex != nil && subtitleIndex != -1) }
    func apply(to body: inout [String: Any]) {
        body["MediaSourceId"] = mediaSourceID
        body["AudioStreamIndex"] = audioIndex
        body["SubtitleStreamIndex"] = subtitleIndex
        if requiresServerSelection {
            body["EnableDirectPlay"] = false
            body["EnableDirectStream"] = false
        }
    }
}


struct PersonMediaPage: Codable {
    var Items: [CatalogItem]
    var TotalRecordCount: Int
}
enum PersonMediaQuery {
    static func items(userID: String, personID: String, start: Int) throws -> [String: String] {
        guard !personID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw MediaError.message("服务器未提供人员标识，暂时无法查询相关媒体。") }
        return ["UserId": userID, "PersonIds": personID, "Recursive": "true",
                "IncludeItemTypes": "Movie,Series,Video,MusicVideo", "Fields": "Overview,Genres",
                "EnableUserData": "true", "SortBy": "SortName", "SortOrder": "Ascending",
                "StartIndex": String(max(0, start)), "Limit": "60"]
    }
}


struct CatalogFacet: Hashable, Identifiable {
    enum Kind: String { case tag = "Tags", genre = "Genres" }
    var kind: Kind
    var name: String
    var id: String { kind.rawValue + ":" + name }
    static func facets(_ item: CatalogItem) -> [CatalogFacet] {
        var seen = Set<String>()
        return [(Kind.genre, item.Genres ?? []), (Kind.tag, item.Tags ?? [])].flatMap { kind, names in
            names.compactMap { value in
                let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
                let facet = CatalogFacet(kind: kind, name: name)
                return !name.isEmpty && seen.insert(facet.id).inserted ? facet : nil
            }
        }
    }
    func query(user: String, start: Int) -> [String: String] {
        [kind.rawValue: name, "UserId": user, "Recursive": "true", "IncludeItemTypes": "Movie,Series,Video,MusicVideo",
         "Fields": "Overview,Genres,Tags", "SortBy": "SortName", "SortOrder": "Ascending", "StartIndex": String(start), "Limit": "60"]
    }
}

// MARK: - File-Source Cinema Metadata, NFO & Grouping

struct MediaFilenameMetadata: Equatable, Sendable {
    var cleanTitle: String
    var year: Int?
    var season: Int?
    var episode: Int?
    var badges: [String]
    var isEpisode: Bool { episode != nil }

    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "mkv", "avi", "ts", "webm", "strm"]

    static func parse(filename: String, parentFolder: String? = nil) -> Self {
        let trimmedName = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = (trimmedName as NSString).pathExtension.lowercased()
        let isSTRM = ext == "strm"
        let stem: String
        if videoExtensions.contains(ext), !ext.isEmpty {
            stem = (trimmedName as NSString).deletingPathExtension
        } else {
            stem = trimmedName
        }

        // 1. Technical badges
        var badges: [String] = []
        let has4K = firstMatch(#"(?i)(?:^|[\s._\-\[\(])(2160p|4k|uhd)(?:$|[\s._\-\]\)])"#, in: stem) != nil
        if has4K { badges.append("4K") }
        else if firstMatch(#"(?i)(?:^|[\s._\-\[\(])1080p(?:$|[\s._\-\]\)])"#, in: stem) != nil { badges.append("1080P") }
        if firstMatch(#"(?i)(?:^|[\s._\-\[\(])(dv|dovi|dolby[\s._-]?vision)(?:$|[\s._\-\]\)])"#, in: stem) != nil { badges.append("DV") }
        if firstMatch(#"(?i)(?:^|[\s._\-\[\(])(hdr|hdr10\+?)(?:$|[\s._\-\]\)])"#, in: stem) != nil { badges.append("HDR") }
        if firstMatch(#"(?i)(?:^|[\s._\-\[\(])remux(?:$|[\s._\-\]\)])"#, in: stem) != nil { badges.append("REMUX") }
        if isSTRM { badges.append("STRM") }

        // 2. Season & Episode detection
        var season: Int?
        var episode: Int?
        var episodeCut: Int?

        if let m = firstMatch(#"(?i)(?:^|[\s._\-\[\(])S(\d{1,2})\s*[._\-]?\s*E(\d{1,4})(?:$|[^0-9])"#, in: stem),
           let s = intGroup(m, 1, in: stem), let e = intGroup(m, 2, in: stem) {
            season = s; episode = e; episodeCut = m.range.location
        } else if let m = firstMatch(#"(?i)(?:^|[\s._\-\[\(])(\d{1,2})x(\d{1,3})(?:$|[^0-9])"#, in: stem),
                  let s = intGroup(m, 1, in: stem), let e = intGroup(m, 2, in: stem) {
            season = s; episode = e; episodeCut = m.range.location
        } else if let m = firstMatch(#"第\s*(\d{1,4})\s*[集话話]"#, in: stem),
                  let e = intGroup(m, 1, in: stem) {
            episode = e; episodeCut = m.range.location
        } else if let m = firstMatch(#"(?i)(?:^|[\s._\-\[\(])(?:EP|E)(\d{1,4})(?:$|[\s._\-\]\)vV])"#, in: stem),
                  let e = intGroup(m, 1, in: stem) {
            episode = e; episodeCut = m.range.location
        } else if let m = firstMatch(#"\s-\s(\d{2,3})(?:\s|\[|\(|v\d|$)"#, in: stem),
                  let e = intGroup(m, 1, in: stem) {
            episode = e; episodeCut = m.range.location
        }

        if episode != nil && season == nil {
            season = extractSeason(from: stem) ?? parentFolder.flatMap(extractSeason(from:)) ?? 1
        }

        // 3. Year detection (prefer last match that doesn't sit at index 0)
        let yearMatches = allMatches(#"(?:^|[\s._\-\(\[])((?:19|20)\d{2})(?:$|[\s._\-\)\]])"#, in: stem)
        var year: Int?
        var yearCut: Int?
        if let chosen = yearMatches.last(where: { $0.range(at: 1).location > 0 }),
           let parsed = intGroup(chosen, 1, in: stem) {
            year = parsed
            yearCut = chosen.range.location
        }

        // 4. Clean title extraction
        var cut = (stem as NSString).length
        if let episodeCut, episodeCut < cut { cut = episodeCut }
        if let yearCut, yearCut < cut { cut = yearCut }
        if let tech = firstMatch(#"(?i)(?:^|[\s._\-\[\(])(2160p|1080p|720p|480p|4k|uhd|bluray|blu-ray|bdrip|web-dl|webdl|webrip|hdtv|remux|x264|x265|h\.?264|h\.?265|hevc|av1|aac|ac3|dts|atmos|dv|dovi|hdr|hdr10|10bit)(?:$|[\s._\-\]\)])"#, in: stem),
           tech.range.location < cut {
            cut = tech.range.location
        }

        let rawPrefix = (stem as NSString).substring(to: max(0, cut))
        var title = cleanTitleText(rawPrefix, stripSeason: episode != nil)

        if title.isEmpty, let parentFolder {
            let parentMeta = cleanFolderTitle(parentFolder)
            title = parentMeta.title
            if year == nil { year = parentMeta.year }
        }
        if title.isEmpty {
            title = cleanTitleText(stem, stripSeason: false)
        }
        if title.isEmpty {
            title = stem.isEmpty ? trimmedName : stem
        }

        return Self(cleanTitle: title, year: year, season: season, episode: episode, badges: badges)
    }

    private static func extractSeason(from text: String) -> Int? {
        if let m = firstMatch(#"(?i)(?:Season|S)\s*0*(\d{1,2})(?:$|[^0-9])"#, in: text),
           let s = intGroup(m, 1, in: text) {
            return s
        }
        if let m = firstMatch(#"第\s*(\d{1,2})\s*季"#, in: text),
           let s = intGroup(m, 1, in: text) {
            return s
        }
        return nil
    }

    private static func cleanFolderTitle(_ folder: String) -> (title: String, year: Int?) {
        var text = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        var foundYear: Int?
        if let m = allMatches(#"(?:^|[\s._\-\(\[])((?:19|20)\d{2})(?:$|[\s._\-\)\]])"#, in: text).last(where: { $0.range(at: 1).location > 0 }),
           let parsed = intGroup(m, 1, in: text) {
            foundYear = parsed
            text = (text as NSString).substring(to: m.range.location)
        }
        let cleaned = cleanTitleText(text, stripSeason: true)
        return (cleaned, foundYear)
    }

    private static func cleanTitleText(_ raw: String, stripSeason: Bool) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip leading fansub tags like [SubGroup] or 【字幕组】 when remaining text is non-empty.
        while let m = firstMatch(#"^(\[[^\]]+\]|【[^】]+】)\s*"#, in: text), m.range.location == 0 {
            let remainder = (text as NSString).substring(from: m.range.location + m.range.length)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if remainder.isEmpty { break }
            text = remainder
        }
        if stripSeason {
            text = replacing(#"(?i)(?:^|[\s._\-])(?:Season\s*\d{1,2}|S0*\d{1,2}|第\s*\d{1,2}\s*季)\s*$"#, in: text, with: "")
        }
        text = text.replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        text = replacing(#"[\s\-\(\[\{【]+$"#, in: text, with: "")
        text = replacing(#"\s{2,}"#, in: text, with: " ")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    private static func allMatches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    private static func intGroup(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> Int? {
        let range = match.range(at: index)
        guard range.location != NSNotFound else { return nil }
        return Int((text as NSString).substring(with: range))
    }

    private static func replacing(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: template)
    }
}

struct NFOMetadata: Codable, Equatable, Sendable {
    var title: String?
    var originalTitle: String?
    var year: Int?
    var rating: Double?
    var plot: String?
    var genres: [String]
    var tmdbID: String?
    var posterURL: URL?
    var season: Int?
    var episode: Int?

    static func parse(_ data: Data) -> Self? {
        guard !data.isEmpty, data.count <= 512_000 else { return nil }
        let delegate = NFOParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        guard parser.parse() else { return nil }
        return delegate.build()
    }
}

private final class NFOParserDelegate: NSObject, XMLParserDelegate {
    private var rootElement: String?
    private var stack: [String] = []
    private var text = ""
    private var uniqueIDType: String?
    private var thumbAspect: String?

    private var title: String?
    private var originalTitle: String?
    private var year: Int?
    private var rating: Double?
    private var plot: String?
    private var outline: String?
    private var genres: [String] = []
    private var tmdbID: String?
    private var posterURL: URL?
    private var fallbackThumbURL: URL?
    private var season: Int?
    private var episode: Int?

    private static let supportedRoots: Set<String> = ["movie", "tvshow", "episodedetails"]

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        let lower = elementName.lowercased()
        if rootElement == nil { rootElement = lower }
        stack.append(lower)
        text = ""
        uniqueIDType = lower == "uniqueid" ? attributeDict["type"]?.lowercased() : nil
        thumbAspect = lower == "thumb" ? attributeDict["aspect"]?.lowercased() : nil
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let lower = elementName.lowercased()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let depth = stack.count
        let parent = depth >= 2 ? stack[depth - 2] : nil

        if !value.isEmpty {
            switch lower {
            case "title" where depth == 2:
                if title == nil { title = value }
            case "originaltitle" where depth == 2:
                if originalTitle == nil { originalTitle = value }
            case "year" where depth == 2:
                if year == nil, let y = Int(value), (1880...2100).contains(y) { year = y }
            case "premiered" where depth == 2:
                if year == nil, let y = Int(value.prefix(4)), (1880...2100).contains(y) { year = y }
            case "rating" where depth == 2:
                if rating == nil, let r = Double(value), r.isFinite, r > 0, r <= 10 { rating = r }
            case "value" where parent == "rating":
                if rating == nil, let r = Double(value), r.isFinite, r > 0, r <= 10 { rating = r }
            case "plot" where depth == 2:
                if plot == nil { plot = value }
            case "outline" where depth == 2:
                if outline == nil { outline = value }
            case "genre" where depth == 2:
                if !genres.contains(value) { genres.append(value) }
            case "tmdbid" where depth == 2:
                if tmdbID == nil { tmdbID = value }
            case "uniqueid" where uniqueIDType == "tmdb":
                if tmdbID == nil { tmdbID = value }
            case "season" where depth == 2:
                if season == nil { season = Int(value) }
            case "episode" where depth == 2:
                if episode == nil { episode = Int(value) }
            case "thumb" where depth == 2:
                if let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil {
                    if thumbAspect == "poster" {
                        if posterURL == nil { posterURL = url }
                    } else if fallbackThumbURL == nil {
                        fallbackThumbURL = url
                    }
                }
            default: break
            }
        }
        if !stack.isEmpty { stack.removeLast() }
        text = ""
        uniqueIDType = nil
        thumbAspect = nil
    }

    func build() -> NFOMetadata? {
        guard let rootElement, Self.supportedRoots.contains(rootElement) else { return nil }
        let resolvedPlot = plot ?? outline
        let resolvedPoster = posterURL ?? fallbackThumbURL
        guard title != nil || originalTitle != nil || year != nil || rating != nil || resolvedPlot != nil || !genres.isEmpty || tmdbID != nil || resolvedPoster != nil || season != nil || episode != nil else {
            return nil
        }
        return NFOMetadata(
            title: title,
            originalTitle: originalTitle,
            year: year,
            rating: rating,
            plot: resolvedPlot,
            genres: genres,
            tmdbID: tmdbID,
            posterURL: resolvedPoster,
            season: season,
            episode: episode
        )
    }
}

enum SidecarArtworkMatcher {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp"]
    private static let directoryPosterStems = ["poster", "cover", "folder"]

    static func attachArtwork(to entries: [DAVEntry]) -> [DAVEntry] {
        var imagesByStem: [String: URL] = [:]
        for entry in entries where !entry.isDirectory {
            let ext = entry.url.pathExtension.lowercased()
            guard imageExtensions.contains(ext) else { continue }
            let stem = entry.url.deletingPathExtension().lastPathComponent.lowercased()
            if imagesByStem[stem] == nil { imagesByStem[stem] = entry.url }
        }
        guard !imagesByStem.isEmpty else { return entries }
        let fallbackPoster = directoryPosterStems.compactMap { imagesByStem[$0] }.first
        return entries.map { entry in
            guard !entry.isDirectory, DirectoryScope.isVideo(entry.url), entry.artwork == nil else { return entry }
            var updated = entry
            let stem = entry.url.deletingPathExtension().lastPathComponent.lowercased()
            updated.artwork = imagesByStem[stem + "-poster"]
                ?? imagesByStem[stem]
                ?? imagesByStem[stem + "-thumb"]
                ?? fallbackPoster
            return updated
        }
    }

    static func nfoURL(for videoURL: URL, in entries: [DAVEntry]) -> URL? {
        var nfosByStem: [String: URL] = [:]
        for entry in entries where !entry.isDirectory && entry.url.pathExtension.lowercased() == "nfo" {
            let stem = entry.url.deletingPathExtension().lastPathComponent.lowercased()
            if nfosByStem[stem] == nil { nfosByStem[stem] = entry.url }
        }
        let stem = videoURL.deletingPathExtension().lastPathComponent.lowercased()
        return nfosByStem[stem] ?? nfosByStem["movie"] ?? nfosByStem["tvshow"]
    }

    static func localPosterCandidates(for stem: String) -> [String] {
        let base = [stem + "-poster", stem, stem + "-thumb", "poster", "folder", "cover"]
        var names: [String] = []
        for item in base {
            for ext in ["jpg", "jpeg", "png", "webp"] {
                names.append(item + "." + ext)
            }
        }
        return names
    }
}

struct FileCinemaWork: Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case movie, series }
    var id: String
    var kind: Kind
    var title: String
    var year: Int?
    var badges: [String]
    var videos: [Video]
    var artworkVideo: Video

    static func metadata(for video: Video) -> MediaFilenameMetadata {
        let filename = video.url?.lastPathComponent ?? video.title
        let parentFolder = parentFolderName(for: video)
        return MediaFilenameMetadata.parse(filename: filename, parentFolder: parentFolder)
    }

    static func group(_ videos: [Video]) -> [FileCinemaWork] {
        struct Bucket {
            var id: String
            var kind: Kind
            var title: String
            var year: Int?
            var items: [(video: Video, meta: MediaFilenameMetadata)]
        }
        var order: [String] = []
        var buckets: [String: Bucket] = [:]

        for video in videos {
            let meta = metadata(for: video)
            let isSeries = meta.isEpisode || video.episodeNumber != nil || (video.seriesTitle?.isEmpty == false)
            let kind: Kind = isSeries ? .series : .movie
            let displayTitle = (isSeries ? video.seriesTitle : nil)?.nonempty ?? meta.cleanTitle
            let resolvedYear = video.productionYear ?? meta.year
            let sourceKey = video.sourceID?.uuidString ?? "local"
            let normalizedTitle = displayTitle.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
                .joined(separator: "-")
            let stableName = normalizedTitle.isEmpty ? displayTitle.lowercased() : normalizedTitle
            let key: String
            if kind == .series {
                key = "\(sourceKey):series:\(stableName)"
            } else {
                key = "\(sourceKey):movie:\(stableName)" + (resolvedYear.map { ":\($0)" } ?? "")
            }

            if buckets[key] == nil {
                order.append(key)
                buckets[key] = Bucket(id: key, kind: kind, title: displayTitle, year: resolvedYear, items: [])
            }
            buckets[key]?.items.append((video, meta))
            if buckets[key]?.year == nil, let resolvedYear {
                buckets[key]?.year = resolvedYear
            }
        }

        let badgePriority = ["4K", "DV", "HDR", "REMUX", "1080P", "STRM"]
        return order.compactMap { key -> FileCinemaWork? in
            guard let bucket = buckets[key], !bucket.items.isEmpty else { return nil }
            let sortedItems: [(video: Video, meta: MediaFilenameMetadata)]
            if bucket.kind == .series {
                sortedItems = bucket.items.sorted { lhs, rhs in
                    let ls = lhs.video.seasonNumber ?? lhs.meta.season ?? 1
                    let rs = rhs.video.seasonNumber ?? rhs.meta.season ?? 1
                    if ls != rs { return ls < rs }
                    let le = lhs.video.episodeNumber ?? lhs.meta.episode ?? Int.max
                    let re = rhs.video.episodeNumber ?? rhs.meta.episode ?? Int.max
                    if le != re { return le < re }
                    return lhs.video.title.localizedStandardCompare(rhs.video.title) == .orderedAscending
                }
            } else {
                sortedItems = bucket.items.sorted { lhs, rhs in
                    if let precedes = MediaFileSize.precedes(lhs.video.fileSize, rhs.video.fileSize, descending: true) {
                        return precedes
                    }
                    return lhs.video.title.localizedStandardCompare(rhs.video.title) == .orderedAscending
                }
            }
            let videos = sortedItems.map(\.video)
            let badgeSet = Set(sortedItems.flatMap(\.meta.badges))
            let badges = badgePriority.filter { badgeSet.contains($0) }
            let artworkVideo = videos.first(where: { $0.artwork != nil }) ?? videos[0]
            return FileCinemaWork(
                id: bucket.id,
                kind: bucket.kind,
                title: bucket.title,
                year: bucket.year,
                badges: badges,
                videos: videos,
                artworkVideo: artworkVideo
            )
        }
    }

    private static func parentFolderName(for video: Video) -> String? {
        if let relative = video.localRelativePath, !relative.isEmpty {
            let parts = relative.split(separator: "/").map(String.init)
            if parts.count >= 2 { return parts[parts.count - 2] }
        }
        guard let url = video.url else { return nil }
        let parent = url.deletingLastPathComponent().lastPathComponent
        guard !parent.isEmpty, parent != "/", parent != "." else { return nil }
        return parent
    }
}
