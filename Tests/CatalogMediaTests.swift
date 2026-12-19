import Foundation
import Testing
@testable import ZoetCore

@Test func libraryTypesAndLegacyPaths() throws {
    #expect(LibraryExperience(collectionType: "movies") == .movies)
    #expect(LibraryExperience(collectionType: "tvshows") == .shows)
    #expect(LibraryExperience(collectionType: "homevideos") == .home)
    #expect(LibraryExperience(collectionType: nil) == .home)
    let old = try JSONDecoder().decode(MediaFolder.self, from: Data(#"{"id":"old","name":"Old","isLibrary":true}"#.utf8))
    #expect(old.collectionType == nil)
}
@Test func episodeOrderUsesNumbersAndKeepsSpecials() {
    let items = [CatalogItem(Id: "10", Name: "A", Type: "Episode", IndexNumber: 10, ParentIndexNumber: 1),
                 CatalogItem(Id: "2", Name: "Z", Type: "Episode", IndexNumber: 2, ParentIndexNumber: 1),
                 CatalogItem(Id: "special", Name: "Special", Type: "Episode", IndexNumber: 1, ParentIndexNumber: 0),
                 CatalogItem(Id: "s2", Name: "Next", Type: "Episode", IndexNumber: 1, ParentIndexNumber: 2)]
    #expect(CatalogItem.episodeOrder(items).map(\.id) == ["special", "2", "10", "s2"])
}

@Test func episodePlaybackMetadataSurvivesPersistenceAndOldRecordsStillDecode() throws {
    let server = MediaServer(name: "Fixture", kind: .jellyfin, address: URL(string: "https://example.com")!, username: "demo")
    let item = CatalogItem(Id: "episode", Name: "Premiere", Type: "Episode", IndexNumber: 1,
                           ParentIndexNumber: 2, SeriesName: "A show", SeriesId: "series")
    let video = try JSONDecoder().decode(Video.self, from: JSONEncoder().encode(item.video(server: server)))
    #expect(video.mediaType == "Episode")
    #expect(video.seriesID == "series" && video.seriesTitle == "A show")
    #expect(video.seasonNumber == 2 && video.episodeNumber == 1)
    let old = try JSONDecoder().decode(Video.self, from: Data(#"{"id":"old","title":"Episode","subtitle":"","duration":12,"resume":0,"mediaType":"Episode"}"#.utf8))
    #expect(old.seasonNumber == nil && old.episodeNumber == nil && old.seriesID == nil)
}
@Test func absentMetadataAndIndexedTracksDecode() throws {
    let data = Data(#"{"Id":"film","Name":"Untitled","Type":"Movie","MediaSources":[{"Id":"source","MediaStreams":[{"Index":3,"Type":"Audio","Language":"eng","Codec":"aac"},{"Index":8,"Type":"Subtitle","DisplayTitle":"简体中文"}]}]}"#.utf8)
    let item = try JSONDecoder().decode(CatalogItem.self, from: data)
    #expect(item.Overview == nil)
    #expect(item.MediaSources?.first?.MediaStreams?.last?.Index == 8)
    #expect(item.MediaSources?.first?.MediaStreams?.first?.label == "eng · aac")
}

@Test func sourcePathsDecodePerVersionAndDisplayWithoutURLCredentials() throws {
    let item = try JSONDecoder().decode(CatalogItem.self, from: Data(#"{"Id":"film","Name":"Film","MediaSources":[{"Id":"original","Path":"/media/家庭视频/春节.mp4"},{"Id":"edition","Path":"D:\\Movies\\Film.mkv"}]}"#.utf8))
    #expect(item.MediaSources?.first?.Path == "/media/家庭视频/春节.mp4")
    #expect(item.MediaSources?.last?.Path == #"D:\Movies\Film.mkv"#)
    #expect(MediaFilePath.display(" /media/家庭视频/春节.mp4 ") == "/media/家庭视频/春节.mp4")
    #expect(MediaFilePath.display("https://user:password@nas.test:8443/videos/%E5%AE%B6%E5%BA%AD.mp4?api_key=secret#token") == "https://nas.test:8443/videos/家庭.mp4")
    #expect(MediaFilePath.display("file:///var/mobile/OfflineMedia/Film%20A.mp4") == "/var/mobile/OfflineMedia/Film A.mp4")
    #expect(MediaFilePath.display(nil) == nil)
    #expect(MediaFilePath.display(" \n ") == nil)
    #expect(MediaFilePath.display("https:///missing-host") == nil)
    #expect(MediaFilePath.display(#"D:\Movies\Film.mkv"#) == #"D:\Movies\Film.mkv"#)
}
@Test func selectedTracksAreSentWithoutConfusingOffWithDefault() {
    var body = JellyfinPlaybackPolicy.body(userID: "user", quality: .automatic)
    TrackSelection(mediaSourceID: "edition", audioIndex: 3, subtitleIndex: -1).apply(to: &body)
    #expect(body["MediaSourceId"] as? String == "edition")
    #expect(body["AudioStreamIndex"] as? Int == 3)
    #expect(body["SubtitleStreamIndex"] as? Int == -1)
    #expect(body["EnableDirectPlay"] as? Bool == false)
    #expect(body["EnableTranscoding"] as? Bool == true)
    var defaults = JellyfinPlaybackPolicy.body(userID: "user", quality: .original)
    TrackSelection().apply(to: &defaults)
    #expect(defaults["SubtitleStreamIndex"] == nil)
    #expect(defaults["EnableDirectPlay"] as? Bool == true)
    #expect(TrackSelection(subtitleIndex: -1).requiresServerSelection == false)
    var withoutSubtitles = JellyfinPlaybackPolicy.body(userID: "user", quality: .automatic)
    TrackSelection(subtitleIndex: -1).apply(to: &withoutSubtitles)
    #expect(withoutSubtitles["EnableDirectPlay"] as? Bool == true)
}


@Test func catalogFacetsPreserveKindAndEncodeFilters() throws {
    let item = try JSONDecoder().decode(CatalogItem.self, from: Data(#"{"Id":"film","Name":"Movie","Tags":["精彩 & 推荐","精彩 & 推荐"," "],"Genres":["Adventure"]}"#.utf8))
    let facets = CatalogFacet.facets(item)
    #expect(facets.count == 2)
    let tag = facets.first { $0.kind == .tag }!
    let query = tag.query(user: "u", start: 60)
    #expect(query["Tags"] == "精彩 & 推荐")
    #expect(query["UserId"] == "u")
    #expect(query["StartIndex"] == "60")
    #expect(query["ParentId"] == nil)
    #expect(query["IncludeItemTypes"]?.contains("Episode") == false)
    #expect(facets[0].query(user: "u", start: 0)["Genres"] == "Adventure")
}

@Test func strmExtensionRecognizedAsPlayableFile() {
    let strm = URL(string: "https://nas.test/dav/Movie.2024.strm")!
    let mp4 = URL(string: "https://nas.test/dav/Movie.2024.mp4")!
    let txt = URL(string: "https://nas.test/dav/readme.txt")!
    #expect(DirectoryScope.isVideo(strm))
    #expect(DirectoryScope.isSTRM(strm))
    #expect(DirectoryScope.isVideo(mp4))
    #expect(!DirectoryScope.isSTRM(mp4))
    #expect(!DirectoryScope.isVideo(txt))
}

@Test func filenameMetadataParsesMoviesShowsAnimeAndSTRM() {
    let movie = MediaFilenameMetadata.parse(filename: "Interstellar.2014.2160p.UHD.BluRay.REMUX.DV.HDR10.mkv")
    #expect(movie.cleanTitle == "Interstellar")
    #expect(movie.year == 2014)
    #expect(!movie.isEpisode)
    #expect(movie.badges == ["4K", "DV", "HDR", "REMUX"])

    let show = MediaFilenameMetadata.parse(filename: "Breaking.Bad.S02E05.1080p.WEB-DL.strm")
    #expect(show.cleanTitle == "Breaking Bad")
    #expect(show.season == 2 && show.episode == 5 && show.isEpisode)
    #expect(show.badges == ["1080P", "STRM"])

    let chinese = MediaFilenameMetadata.parse(filename: "三体.第03集.4K.HDR.mp4")
    #expect(chinese.cleanTitle == "三体")
    #expect(chinese.season == 1 && chinese.episode == 3)
    #expect(chinese.badges == ["4K", "HDR"])

    let anime = MediaFilenameMetadata.parse(filename: "[Lilith-Raws] Sousou no Frieren - 05 [Baha][1080p].mkv")
    #expect(anime.cleanTitle == "Sousou no Frieren")
    #expect(anime.season == 1 && anime.episode == 5)
    #expect(anime.badges == ["1080P"])

    let fallback = MediaFilenameMetadata.parse(filename: "S01E02.mkv", parentFolder: "Dune.Prophecy.2024.Season 1")
    #expect(fallback.cleanTitle == "Dune Prophecy")
    #expect(fallback.year == 2024)
    #expect(fallback.season == 1 && fallback.episode == 2)
}

@Test func nfoMetadataParsesKodiAndJellyfinXML() {
    let xml = """
    <?xml version="1.0" encoding="utf-8"?>
    <movie>
        <title>星际穿越</title>
        <originaltitle>Interstellar</originaltitle>
        <year>2014</year>
        <rating>8.7</rating>
        <plot>一队探险家穿越虫洞寻找人类新家园。</plot>
        <genre>科幻</genre>
        <genre>冒险</genre>
        <uniqueid type="tmdb">157336</uniqueid>
        <thumb aspect="poster">https://image.tmdb.org/t/p/w500/poster.jpg</thumb>
    </movie>
    """
    let parsed = NFOMetadata.parse(Data(xml.utf8))
    #expect(parsed?.title == "星际穿越")
    #expect(parsed?.originalTitle == "Interstellar")
    #expect(parsed?.year == 2014)
    #expect(parsed?.rating == 8.7)
    #expect(parsed?.plot == "一队探险家穿越虫洞寻找人类新家园。")
    #expect(parsed?.genres == ["科幻", "冒险"])
    #expect(parsed?.tmdbID == "157336")
    #expect(parsed?.posterURL == URL(string: "https://image.tmdb.org/t/p/w500/poster.jpg"))
    #expect(NFOMetadata.parse(Data("<unknown><title>Bad</title></unknown>".utf8)) == nil)
}

@Test func sidecarMatcherAttachesPostersAndFindsNFO() {
    let base = URL(string: "https://nas.test/dav/Movies/")!
    let entries = [
        DAVEntry(url: base.appendingPathComponent("Dune.2021.strm"), name: "Dune.2021.strm", isDirectory: false),
        DAVEntry(url: base.appendingPathComponent("Dune.2021-poster.jpg"), name: "Dune.2021-poster.jpg", isDirectory: false),
        DAVEntry(url: base.appendingPathComponent("Dune.2021.nfo"), name: "Dune.2021.nfo", isDirectory: false),
        DAVEntry(url: base.appendingPathComponent("Other.mp4"), name: "Other.mp4", isDirectory: false),
        DAVEntry(url: base.appendingPathComponent("poster.png"), name: "poster.png", isDirectory: false)
    ]
    let attached = SidecarArtworkMatcher.attachArtwork(to: entries)
    #expect(attached[0].artwork == base.appendingPathComponent("Dune.2021-poster.jpg"))
    #expect(attached[3].artwork == base.appendingPathComponent("poster.png"))
    #expect(SidecarArtworkMatcher.nfoURL(for: entries[0].url, in: entries) == base.appendingPathComponent("Dune.2021.nfo"))
}

@Test func fileCinemaWorkGroupsSeriesEpisodesAndMovieVersions() {
    let source = UUID()
    let videos = [
        Video(id: "e2", title: "Andor.S01E02.2160p.strm", subtitle: "", sourceID: source, url: URL(string: "https://nas.test/Andor/Andor.S01E02.2160p.strm"), fileSize: 100),
        Video(id: "e1", title: "Andor.S01E01.1080p.strm", subtitle: "", sourceID: source, url: URL(string: "https://nas.test/Andor/Andor.S01E01.1080p.strm"), artwork: URL(string: "https://nas.test/Andor/poster.jpg"), fileSize: 100),
        Video(id: "m1", title: "Dune.2021.1080p.mkv", subtitle: "", sourceID: source, url: URL(string: "https://nas.test/Dune.2021.1080p.mkv"), fileSize: 5_000_000_000),
        Video(id: "m2", title: "Dune.2021.2160p.REMUX.mkv", subtitle: "", sourceID: source, url: URL(string: "https://nas.test/Dune.2021.2160p.REMUX.mkv"), fileSize: 40_000_000_000)
    ]
    let works = FileCinemaWork.group(videos)
    #expect(works.count == 2)
    #expect(works[0].kind == .series && works[0].title == "Andor")
    #expect(works[0].videos.map(\.id) == ["e1", "e2"])
    #expect(works[0].artworkVideo.id == "e1")
    #expect(works[0].badges.contains("4K") && works[0].badges.contains("STRM"))
    #expect(works[1].kind == .movie && works[1].title == "Dune" && works[1].year == 2021)
    #expect(works[1].videos.map(\.id) == ["m2", "m1"])
}

@Test func mediaServerNewOptionalFieldsDecodeBackwardCompatibly() throws {
    let legacy = Data(#"{"id":"00000000-0000-0000-0000-000000000001","name":"NAS","kind":"webDAV","address":"https://nas.test/dav/","username":"u"}"#.utf8)
    let decoded = try JSONDecoder().decode(MediaServer.self, from: legacy)
    #expect(decoded.fileLibraryStyle == nil)
    #expect(decoded.effectiveFileStyle == .personal)
    #expect(decoded.isPrivacyLocked == nil)
}

// MARK: - Phase 3: iCloud Sync, Encrypted Backup & Deep Links

@Test func cloudSyncEmptyLocalInheritsRemoteWithoutOverwriting() {
    let serverID = UUID()
    let remoteServer = MediaServer(
        id: serverID, name: "Home NAS", kind: .jellyfin,
        address: URL(string: "https://nas.example.com:8096")!, username: "alex", userID: "u1"
    )
    let remote = CloudSyncEnvelope(
        remoteServers: [remoteServer],
        favorites: ["v1", "v2"],
        positions: ["v1": 124.5],
        positionTimestamps: ["v1": 1_700_000_000],
        streamLinks: [SyncedStreamLink(id: UUID(), name: "Live", url: URL(string: "https://cdn.example.com/a.m3u8")!, createdAt: Date(timeIntervalSince1970: 1_700_000_000))],
        updatedAt: 1_700_000_100
    )

    let merged = CloudSyncEnvelope.merge(local: CloudSyncEnvelope(), remote: remote)
    #expect(merged.remoteServers.map(\.id) == [serverID])
    #expect(merged.favorites == ["v1", "v2"])
    #expect(merged.positions["v1"] == 124.5)
    #expect(merged.streamLinks.count == 1)
}

@Test func cloudSyncMergeRespectsTombstonesPositionsAndStripsLocalServers() throws {
    let keptID = UUID()
    let deletedID = UUID()
    let localOnlyID = UUID()

    let keptServer = MediaServer(id: keptID, name: "Emby", kind: .emby, address: URL(string: "https://emby.test")!, username: "u")
    let deletedServer = MediaServer(id: deletedID, name: "Old NAS", kind: .webDAV, address: URL(string: "https://old.test/dav/")!, username: "u")
    let localServer = MediaServer(id: localOnlyID, name: "Local Folder", kind: .local, address: URL(fileURLWithPath: "/tmp/local"), username: "", localBookmark: Data([1, 2, 3]))

    let local = CloudSyncEnvelope(
        remoteServers: [keptServer, localServer],
        deletedServerIDs: [deletedID: 200],
        favorites: ["fav-a"],
        removedFavorites: ["fav-removed": 150],
        positions: ["vid-1": 45, "vid-2": 90, "vid-fallback": 30],
        positionTimestamps: ["vid-1": 100, "vid-2": 300],
        bookmarks: [
            DirectoryBookmark(sourceID: keptID, name: "Movies", jellyPath: [MediaFolder(id: "m", name: "Movies")], davPath: []),
            DirectoryBookmark(sourceID: localOnlyID, name: "Sandbox", jellyPath: [], davPath: [], localPath: "sub")
        ],
        updatedAt: 200
    )
    let remote = CloudSyncEnvelope(
        remoteServers: [keptServer, deletedServer],
        favorites: ["fav-b", "fav-removed"],
        positions: ["vid-1": 120, "vid-2": 10, "vid-fallback": 75],
        positionTimestamps: ["vid-1": 250, "vid-2": 120],
        updatedAt: 140
    )

    let merged = CloudSyncEnvelope.merge(local: local, remote: remote)
    #expect(merged.remoteServers.map(\.id) == [keptID])
    #expect(!merged.remoteServers.contains(where: { $0.kind == .local }))
    #expect(merged.bookmarks.map(\.name) == ["Movies"])
    #expect(merged.favorites == ["fav-a", "fav-b"])
    #expect(merged.positions["vid-1"] == 120)
    #expect(merged.positions["vid-2"] == 90)
    #expect(merged.positions["vid-fallback"] == 75)

    let shards = try merged.encodedShards()
    #expect(shards.count == CloudSyncEnvelope.Shard.allCases.count)
    for (_, data) in shards {
        #expect(data.count < CloudSyncEnvelope.maxShardBytes)
    }
    let decoded = CloudSyncEnvelope.decodeShards(shards)
    #expect(decoded.remoteServers.map(\.id) == [keptID])
    #expect(decoded.favorites == ["fav-a", "fav-b"])
    #expect(decoded.positions["vid-1"] == 120)
}

@Test func backupArchiveAESGCMRoundTripAndValidation() throws {
    let server = MediaServer(id: UUID(), name: "Jellyfin", kind: .jellyfin, address: URL(string: "https://jf.example.com")!, username: "alice")
    let envelope = CloudSyncEnvelope(
        remoteServers: [server],
        favorites: ["m1"],
        positions: ["m1": 512],
        updatedAt: 1_700_000_000
    )
    let payload = ZoetBackupArchive.Payload(
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        appVersion: "3.3.0",
        syncEnvelope: envelope,
        credentials: [server.id.uuidString: "super-secret-token"]
    )

    #expect(throws: Error.self) {
        _ = try ZoetBackupArchive.encrypt(payload, password: "")
    }
    #expect(throws: Error.self) {
        _ = try ZoetBackupArchive.encrypt(payload, password: "123")
    }

    let encrypted = try ZoetBackupArchive.encrypt(payload, password: "zoet-pass-2026")
    #expect(encrypted.prefix(8) == ZoetBackupArchive.magic)

    let decrypted = try ZoetBackupArchive.decrypt(encrypted, password: "zoet-pass-2026")
    #expect(decrypted == payload)

    #expect(throws: Error.self) {
        _ = try ZoetBackupArchive.decrypt(encrypted, password: "wrong-password")
    }

    var tampered = encrypted
    tampered[tampered.count - 1] ^= 0xFF
    #expect(throws: Error.self) {
        _ = try ZoetBackupArchive.decrypt(tampered, password: "zoet-pass-2026")
    }
}

@Test func deepLinkParserAndExternalMediaLookup() {
    let playLink = ZoetDeepLink.parse(URL(string: "zoet://play?url=https%3A%2F%2Fcdn.example.com%2Fmovie.mp4&title=%E6%B5%8B%E8%AF%95%E5%BD%B1%E7%89%87")!)
    #expect(playLink == .play(url: URL(string: "https://cdn.example.com/movie.mp4")!, title: "测试影片"))

    let callbackLink = ZoetDeepLink.parse(URL(string: "zoet://x-callback-url/play?url=http%3A%2F%2F192.168.1.10%3A5244%2Fd%2Fa.mkv")!)
    #expect(callbackLink == .play(url: URL(string: "http://192.168.1.10:5244/d/a.mkv")!, title: nil))

    #expect(ZoetDeepLink.parse(URL(string: "zoet://play?url=file%3A%2F%2F%2Fetc%2Fpasswd")!) == nil)
    #expect(ZoetDeepLink.parse(URL(string: "zoet://play?url=javascript%3Aalert(1)")!) == nil)
    #expect(ZoetDeepLink.parse(URL(string: "https://example.com/play")!) == nil)

    #expect(ZoetDeepLink.parse(URL(string: "glide://resume")!) == .resume)
    #expect(ZoetDeepLink.parse(URL(string: "zoet://channel?name=%E4%B8%8B%E9%A5%AD%E5%8F%B0")!) == .channel(name: "下饭台"))
    #expect(ZoetDeepLink.parse(URL(string: "zoet://tab/offline")!) == .tab(.tasks))
    #expect(ZoetDeepLink.parse(URL(string: "zoet://tab/highlights")!) == .tab(.personal))

    #expect(ExternalMediaLookup.doubanURL(title: "沙丘 2")?.absoluteString.hasPrefix("https://m.douban.com/search/?query=") == true)
    #expect(ExternalMediaLookup.traktURL(title: "Dune")?.absoluteString == "https://trakt.tv/search?query=Dune")
    #expect(ExternalMediaLookup.imdbURL(title: "Dune")?.absoluteString == "https://www.imdb.com/find/?q=Dune")
    #expect(ExternalMediaLookup.doubanURL(title: "   ") == nil)
}
