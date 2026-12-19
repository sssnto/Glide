import Foundation
import Observation
import UIKit

struct PGSSubtitleFrame {
    struct Layer { var rect: PGSSubtitle.Rect; var image: CGImage }
    var width: Int; var height: Int; var layers: [Layer]
}

/// One active video owns all async subtitle work. Tokens also guard manual choices
/// made while discovery or restoration is still running.
@MainActor @Observable final class SubtitleSession {
    let lane: SubtitleLane
    init(lane: SubtitleLane = .primary) { self.lane = lane }
    private(set) var cues: [SubtitleCue] = []
    private(set) var ass: ASSSubtitle?
    @ObservationIgnored private var rawCues: [SubtitleCue] = []
    @ObservationIgnored private var rawASS: ASSSubtitle?
    private(set) var scriptMode: SubtitleScriptMode = PlaybackPreferences.subtitleScriptMode
    var hasASS: Bool { ass != nil }
    var overlayCues: [SubtitleCue] { hasASS || bitmapFrame != nil ? [] : cues }
    func reloadASSFonts() {
        guard rawASS != nil || ass != nil else { return }
        if rawASS != nil { renderCurrentScript() }
        else if let old = ass { ass = ASSSubtitle(document: old.document, fonts: old.fonts, fontWarning: old.fontWarning) }
    }
    func applyScriptMode(_ mode: SubtitleScriptMode) {
        guard scriptMode != mode else { return }
        scriptMode = mode
        if !rawCues.isEmpty || rawASS != nil {
            renderCurrentScript()
        }
    }
    private func setContent(cues newCues: [SubtitleCue], ass newASS: ASSSubtitle?) {
        rawCues = newCues
        rawASS = newASS
        renderCurrentScript()
    }
    private func clearContent() {
        rawCues = []
        rawASS = nil
        cues = []
        ass = nil
    }
    private func renderCurrentScript() {
        let mode = scriptMode
        if let raw = rawASS {
            let renderedASS: ASSSubtitle
            if mode == .original {
                renderedASS = ASSSubtitle(document: raw.document, fonts: raw.fonts, fontWarning: raw.fontWarning)
            } else if let text = String(data: raw.document.data, encoding: .utf8) {
                let convertedText = SubtitleScriptConverter.convertASSDialogue(text, mode: mode)
                let convertedCues = SubtitleScriptConverter.convertCues(raw.document.cues, mode: mode)
                let document = ASSDocument(data: Data(convertedText.utf8), cues: convertedCues)
                renderedASS = ASSSubtitle(document: document, fonts: raw.fonts, fontWarning: raw.fontWarning)
            } else {
                let convertedCues = SubtitleScriptConverter.convertCues(raw.document.cues, mode: mode)
                let document = ASSDocument(data: raw.document.data, cues: convertedCues)
                renderedASS = ASSSubtitle(document: document, fonts: raw.fonts, fontWarning: raw.fontWarning)
            }
            ass = renderedASS
            cues = SubtitleScriptConverter.convertCues(rawCues.isEmpty ? raw.cues : rawCues, mode: mode)
        } else {
            ass = nil
            cues = SubtitleScriptConverter.convertCues(rawCues, mode: mode)
        }
    }
    private(set) var candidates: [SidecarSubtitle] = []
    private(set) var choice: SubtitleChoice?
    private(set) var delay = 0.0
    private(set) var discovering = false
    private(set) var reading = false
    private(set) var hasMemory = false
    private(set) var importedCopy: ImportedSubtitleCopy?
    private(set) var serverName: String?
    private(set) var serverTrack: SubtitleServerTrack?
    @ObservationIgnored private(set) var bitmap: PGSSubtitle?
    @ObservationIgnored private var previewBitmap: PGSSubtitle?
    private var previewDelay = 0.0
    private var showingPreview = false
    private(set) var bitmapFrame: PGSSubtitleFrame?
    @ObservationIgnored private var bitmapTask: Task<Void, Never>?
    private var bitmapIndex: Int?
    private var bitmapGeneration = UUID()
    var hasBitmap: Bool { bitmap != nil }
    private func clearBitmap() {
        rawASS = nil
        ass = nil
        bitmapGeneration = UUID(); bitmapTask?.cancel(); bitmapTask = nil
        bitmap = nil; previewBitmap = nil; showingPreview = false; bitmapIndex = nil; bitmapFrame = nil
    }
    // Only a rendered preview covers the old track. Keep the old track intact
    // for seeks outside the downloaded range, cancellation or network failure.
    func previewServerBitmap(_ preview: PGSSubtitle, token: UUID, manual: Bool, at time: Double) {
        guard token == intent, reading, !hasASS else { return }
        previewDelay = manual ? 0 : delay
        previewBitmap = preview
        updateBitmap(at: time)
    }
    func discardServerPreview() {
        previewBitmap = nil
        guard showingPreview else { return }
        bitmapTask?.cancel(); bitmapTask = nil; showingPreview = false; bitmapIndex = nil; bitmapFrame = nil
    }
    func updateBitmap(at time: Double) {
        let previewIndex = previewBitmap?.index(at: time, delay: previewDelay)
        let usePreview = previewIndex != nil
        let index = previewIndex ?? bitmap?.index(at: time, delay: delay)
        guard index != bitmapIndex || showingPreview != usePreview else { return }
        showingPreview = usePreview
        bitmapTask?.cancel(); bitmapTask = nil; bitmapIndex = index; bitmapFrame = nil
        guard let index, let track = usePreview ? previewBitmap : bitmap else { return }
        let cue = track.cues[index], token = bitmapGeneration
        bitmapTask = Task { [weak self] in
            do {
                let work = Task.detached(priority: .userInitiated) { try PGSSubtitle.rasterize(cue) }
                let rasters = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled, let self, bitmapGeneration == token, bitmapIndex == index else { return }
                let layers = rasters.compactMap { raster -> PGSSubtitleFrame.Layer? in
                    guard let provider = CGDataProvider(data: raster.rgba as CFData),
                          let image = CGImage(width: raster.rect.width, height: raster.rect.height, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: raster.rect.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
                    return PGSSubtitleFrame.Layer(rect: raster.rect, image: image)
                }
                guard layers.count == rasters.count else { throw PGSSubtitle.Failure.invalid }
                bitmapFrame = PGSSubtitleFrame(width: cue.width, height: cue.height, layers: layers)
            } catch {
                guard !Task.isCancelled, let self, bitmapGeneration == token, bitmapIndex == index else { return }
                message = error.localizedDescription
            }
        }
    }
    var message: String?
    var canDiscover: Bool { SubtitleSource.supportsDiscovery(server) }
    var activeName: String? {
        if let serverName { return serverName }
        return switch choice { case .sidecar(let name, _), .imported(_, let name, _): name; default: nil }
    }
    func waitUntilPrepared() async { await discoveryTask?.value }
    func installOffline(_ asset: OfflineSubtitleAsset, filename: String, videoID: String) async throws {
        let token = generation
        await discoveryTask?.value
        guard !Task.isCancelled, token == generation, video?.id == videoID else { return }
        // Honor subsequent local-only choices, including an explicit off selection.
        guard choice == nil else { return }
        if asset.disabled { selectEmbedded(nil, engine: .avPlayer); return }
        guard let file = asset.file else { return }
        let data = try OfflineCompanions.read(file, filename: filename, limit: file.hasSuffix(".sup") ? PGSSubtitle.maximumBytes : SubtitleDocument.maximumBytes)
        if file.hasSuffix(".sup") {
            let work = Task.detached { try PGSSubtitle.parse(data) }
            let bitmap = try await work.value
            guard !Task.isCancelled, token == generation, video?.id == videoID else { return }
            clearBitmap(); clearContent(); self.bitmap = bitmap; serverName = asset.name; delay = asset.delay; onSelection?(); return
        }
        let document = try await SubtitleSource.document(data)
        let fonts = try asset.fonts.map { try OfflineCompanions.read($0, filename: filename, limit: ASSFontStore.maximumBytes) }
        guard !Task.isCancelled, token == generation, video?.id == videoID else { return }
        clearBitmap()
        var loadedASS = document.ass
        if loadedASS != nil { loadedASS?.fonts = fonts }
        setContent(cues: document.cues, ass: loadedASS)
        serverName = asset.name; delay = asset.delay
        // The pack owns this asset. Keep choice in-memory rather than a second mutable copy.
        onSelection?()
    }
    /// The controller has already awaited discovery before negotiating the video.
    /// A late server response must never replace a more recent local choice.
    func beginServerSelection(_ track: SubtitleServerTrack, manual: Bool) -> UUID? {
        if !manual {
            guard !reading else { return nil }
            switch choice {
            case nil: break
            case .server(let saved) where saved.mediaSourceID == track.mediaSourceID && saved.index == track.index: break
            default: return nil
            }
        }
        selectionTask?.cancel(); intent = UUID(); reading = true; message = nil
        return intent
    }

    func finishServerSelection(_ content: MediaClient.ServerSubtitleContent, track: SubtitleServerTrack, token: UUID, manual: Bool) -> Bool {
        guard token == intent, !Task.isCancelled else { return false }
        clearBitmap()
        switch content {
        case .text(let values): setContent(cues: values, ass: nil)
        case .ass(let value): setContent(cues: value.cues, ass: value); message = value.fontWarning
        case .bitmap(let value): bitmap = value; setContent(cues: [], ass: nil)
        }
        reading = false; serverTrack = track; serverName = track.name
        // Automatically delivered tracks must not create a preference or reset a saved delay.
        if manual {
            choice = .server(track); delay = 0
            persist()
        }
        onSelection?()
        return true
    }

    func failServerSelection(_ message: String, token: UUID) -> Bool {
        guard token == intent else { return false }
        discardServerPreview()
        reading = false; self.message = message
        // A remembered track is not active until its content has actually arrived.
        if cues.isEmpty && !hasASS && !hasBitmap { serverTrack = nil; serverName = nil }
        return true
    }
    func selectServer(_ track: SubtitleServerTrack) {
        clearBitmap(); selectionTask?.cancel(); intent = UUID(); reading = false; clearContent(); delay = 0; message = nil
        choice = .server(track); serverTrack = track; serverName = track.name
        persist(); onSelection?()
    }
    func ignoreServerSelectionForLocalPlayback() {
        guard case .server = choice else { return }
        choice = nil; serverTrack = nil; clearBitmap(); serverName = nil; clearContent()
        message = "服务器字幕保留在在线来源中，离线播放可选择文件内的字幕。"
        onSelection?()
    }
    @ObservationIgnored var onSelection: (() -> Void)?
    @ObservationIgnored private var pendingImport: SubtitleImportLease?
    @ObservationIgnored private var discoveryTask: Task<Void, Never>?
    @ObservationIgnored private var selectionTask: Task<Void, Never>?
    private var video: Video?
    private var server: MediaServer?
    private var key: String?
    private var revision: SubtitleRevision?
    private var revisionReady = false
    private var generation = UUID()
    private var intent = UUID()

    func prepare(video: Video, server: MediaServer?, sharedCatalog: Task<SubtitleCatalog, Error>? = nil,
                 openingTracks: TrackSelection? = nil) {
        cancel()
        self.video = video; self.server = server
        scriptMode = PlaybackPreferences.subtitleScriptMode
        clearContent(); candidates = []; choice = nil; importedCopy = nil; clearBitmap(); serverName = nil; serverTrack = nil; delay = 0; hasMemory = false; message = nil; revision = nil; revisionReady = false
        do { key = try lane.memoryKey(SubtitleSource.key(video: video, server: server)) }
        catch { key = nil; message = error.localizedDescription; return }
        let token = generation, initialIntent = intent
        discovering = canDiscover
        discoveryTask = Task { [weak self] in
            guard let self, let key, !Task.isCancelled, token == generation else { return }
            defer { if token == generation { discovering = false } }
            do {
                let saved = try SubtitleSource.store.load()
                let memory = saved.value[key]
                hasMemory = memory != nil
                importedCopy = memory?.importedCopy ?? memory?.choice.importedCopy
                if saved.recovered { message = "字幕记忆已从备份恢复。" }
                let catalog: SubtitleCatalog
                if let sharedCatalog { catalog = try await sharedCatalog.value }
                else { catalog = try await SubtitleSource.catalog(video: video, server: server) }
                guard !Task.isCancelled, token == generation else { return }
                candidates = catalog.candidates; revision = catalog.revision; revisionReady = true
                guard intent == initialIntent else { persist(); return }
                // A selection made in the details screen takes precedence over
                // a remembered Off or another track. Retain delay only for a match.
                if let index = openingTracks?.subtitleIndex {
                    if index == -1 { choice = .off; onSelection?(); return }
                    guard case .server(let saved) = memory?.choice, saved.index == index,
                          saved.mediaSourceID == openingTracks?.mediaSourceID else { return }
                }
                if let memory {
                    guard memory.revision == revision else {
                        message = "视频文件已变化，已停止恢复旧字幕，请重新选择。"; return
                    }
                    delay = memory.safeDelay
                    try await restore(memory.choice, video: video, server: server, token: token, intent: initialIntent)
                } else if lane == .primary, let candidate = SidecarSubtitleMatch.automatic(candidates, language: PlaybackPreferences.subtitleLanguage, forcedOnly: PlaybackPreferences.forcedOnly) {
                    try await load(candidate, video: video, server: server!, expectedDigest: nil, token: token, intent: initialIntent)
                } else if lane == .primary, candidates.count > 1 { message = "找到多个同名字幕，请在字幕菜单中选择。" }
            } catch {
                guard !Task.isCancelled, token == generation else { return }
                if intent == initialIntent { message = "字幕未能恢复或匹配：" + error.localizedDescription }
                else { message = "当前字幕选择尚未保存：无法校验视频文件信息。" }
            }
        }
    }

    private func restore(_ saved: SubtitleChoice, video: Video, server: MediaServer?, token: UUID, intent: UUID) async throws {
        switch saved {
        case .sidecar(let name, let digest):
            guard let candidate = candidates.first(where: { $0.name == name }), let server else {
                throw MediaError.message("记住的字幕已移动或删除，请重新选择。")
            }
            try await load(candidate, video: video, server: server, expectedDigest: digest, token: token, intent: intent)
        case .imported(let file, _, let expected):
            let url = try SubtitleSource.store.importedURL(file)
            let data = try await Task.detached { try SubtitleSource.readFile(url) }.value
            let document = try await SubtitleSource.document(data)
            guard token == generation, intent == self.intent, !Task.isCancelled else { return }
            guard document.digest == expected else { throw MediaError.message("保存的字幕副本已变化，请重新导入。") }
            clearBitmap(); serverName = nil; serverTrack = nil; setContent(cues: document.cues, ass: document.ass); choice = saved; importedCopy = saved.importedCopy; onSelection?()
        case .server(let track):
            guard token == generation, intent == self.intent, !Task.isCancelled else { return }
            choice = saved; serverTrack = track; serverName = track.name; onSelection?()
        case .off, .embedded:
            guard token == generation, intent == self.intent, !Task.isCancelled else { return }
            choice = saved; onSelection?()
        }
    }

    private func load(_ candidate: SidecarSubtitle, video: Video, server: MediaServer, expectedDigest: String?, token: UUID, intent: UUID) async throws {
        let data = try await SubtitleSource.read(candidate, video: video, server: server)
        let document = try await SubtitleSource.document(data)
        guard token == generation, intent == self.intent, !Task.isCancelled else { return }
        guard expectedDigest == nil || document.digest == expectedDigest else { throw MediaError.message("记住的字幕内容已变化，请重新选择以使用新版字幕。") }
        clearBitmap(); serverName = nil; serverTrack = nil; setContent(cues: document.cues, ass: document.ass); choice = .sidecar(name: candidate.name, digest: document.digest)
        message = "已使用 \(candidate.name)，将记住本视频的选择。"
        persist(); onSelection?()
    }
    func choose(_ candidate: SidecarSubtitle) {
        guard let video, let server, candidates.contains(candidate) else { return }
        selectionTask?.cancel(); intent = UUID(); reading = true; message = nil
        let token = generation, requested = intent
        selectionTask = Task { [weak self] in
            guard let self else { return }
            do { try await load(candidate, video: video, server: server, expectedDigest: nil, token: token, intent: requested) }
            catch { if !Task.isCancelled, token == generation, requested == intent { message = error.localizedDescription } }
            if token == generation, requested == intent { reading = false }
        }
    }
    func importFile(_ file: URL) {
        guard video != nil, ["srt", "vtt", "ass", "ssa"].contains(file.pathExtension.lowercased()) else { message = "请选择 SRT／VTT／ASS／SSA 字幕文件。"; return }
        selectionTask?.cancel(); intent = UUID(); reading = true; message = nil
        let token = generation, requested = intent
        selectionTask = Task { [weak self] in
            guard let self else { return }
            do {
                let data = try await Task.detached {
                    let access = LocalFileAccess(root: file); defer { withExtendedLifetime(access) {} }
                    return try SubtitleSource.readFile(file)
                }.value
                let document = try await SubtitleSource.document(data)
                guard token == generation, requested == intent, !Task.isCancelled else { return }
                let name = try SubtitleSource.store.makeImportedCopy(data, extension: file.pathExtension)
                pendingImport = SubtitleImportLease(file: try SubtitleSource.store.importedURL(name))
                choice = .imported(file: name, name: file.lastPathComponent, digest: document.digest)
                clearBitmap(); serverName = nil; serverTrack = nil
                importedCopy = choice?.importedCopy
                setContent(cues: document.cues, ass: document.ass); delay = 0
                message = "已保存字幕副本，将记住本视频的选择。"
                persist(); onSelection?()
            } catch { if !Task.isCancelled, token == generation, requested == intent { message = "字幕导入未完成：" + error.localizedDescription } }
            if token == generation, requested == intent { reading = false }
        }
    }
    func importDownloadedData(_ data: Data, filename: String) async throws {
        guard video != nil else { throw MediaError.message("当前没有正在播放的视频。") }
        let ext = (filename as NSString).pathExtension.lowercased()
        let normalizedExt = ["srt", "vtt", "ass", "ssa"].contains(ext) ? ext : "srt"
        let normalizedData = Self.normalizeUTF8(data)
        guard normalizedData.count <= SubtitleDocument.maximumBytes else {
            throw MediaError.message("字幕文件超过大小限制，请选择更小的 SRT／VTT／ASS／SSA 文件。")
        }
        selectionTask?.cancel(); intent = UUID(); reading = true; message = nil
        let token = generation, requested = intent
        defer { if token == generation, requested == intent { reading = false } }
        let document = try await SubtitleSource.document(normalizedData)
        guard token == generation, requested == intent, !Task.isCancelled else { return }
        let storedName = try SubtitleSource.store.makeImportedCopy(normalizedData, extension: normalizedExt)
        pendingImport = SubtitleImportLease(file: try SubtitleSource.store.importedURL(storedName))
        let trimmedName = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = trimmedName.isEmpty ? "在线字幕.\(normalizedExt)" : trimmedName
        choice = .imported(file: storedName, name: displayName, digest: document.digest)
        clearBitmap(); serverName = nil; serverTrack = nil
        importedCopy = choice?.importedCopy
        setContent(cues: document.cues, ass: document.ass); delay = 0
        message = "已下载并加载 \(displayName)，将记住本视频的选择。"
        persist(); onSelection?()
    }
    private static func normalizeUTF8(_ data: Data) -> Data {
        if String(data: data, encoding: .utf8) != nil { return data }
        if let text = String(data: data, encoding: .utf16) { return Data(text.utf8) }
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let text = String(data: data, encoding: gb18030) { return Data(text.utf8) }
        if let text = String(data: data, encoding: .utf16LittleEndian) ?? String(data: data, encoding: .utf16BigEndian) {
            return Data(text.utf8)
        }
        return data
    }
    func selectEmbedded(_ option: PlaybackTrack?, engine: PlaybackEngineID) {
        selectionTask?.cancel(); intent = UUID(); reading = false; clearContent(); clearBitmap(); serverName = nil; serverTrack = nil; message = nil
        if let option { choice = .embedded(SubtitleEmbeddedTrack(engine: engine, id: option.id, name: option.displayName, language: option.language, forced: option.forced)) }
        else { choice = .off }
        persist(); onSelection?()
    }
    func useImportedCopy() {
        guard let importedCopy, let video else { return }
        selectionTask?.cancel(); intent = UUID(); reading = true; message = nil
        let token = generation, requested = intent, server = server
        selectionTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await restore(importedCopy.choice, video: video, server: server, token: token, intent: requested)
                if token == generation, requested == intent, !Task.isCancelled { persist() }
            } catch { if !Task.isCancelled, token == generation, requested == intent { message = "保存的字幕副本无法读取，请重新导入。" } }
            if token == generation, requested == intent { reading = false }
        }
    }
    func setDelay(_ value: Double) {
        guard !cues.isEmpty || hasBitmap || hasASS else { return }
        delay = value.isFinite ? min(30, max(-30, value)) : 0
        persist()
    }
    func forget() {
        guard let key else { return }
        do {
            try SubtitleSource.store.set(nil, for: key)
            selectionTask?.cancel(); intent = UUID(); reading = false
            clearContent(); choice = nil; importedCopy = nil; clearBitmap(); serverName = nil; serverTrack = nil; delay = 0; hasMemory = false; pendingImport = nil
            message = "已清除此视频的字幕记忆，下次打开重新匹配。"; onSelection?()
        } catch { message = "字幕记忆未能清除：" + error.localizedDescription }
    }
    private func persist() {
        guard revisionReady, let video, let key, let choice else { return }
        do {
            try SubtitleSource.store.set(SubtitleMemory(sourceID: video.sourceID, videoID: video.id, revision: revision, choice: choice, delay: delay, importedCopy: importedCopy), for: key)
            hasMemory = true; pendingImport = nil
        } catch { message = "当前字幕可继续使用，但无法保存记忆：" + error.localizedDescription }
    }
    func cancel() {
        clearBitmap()
        generation = UUID(); intent = UUID(); pendingImport = nil
        discoveryTask?.cancel(); discoveryTask = nil; selectionTask?.cancel(); selectionTask = nil
        discovering = false; reading = false
    }
}
