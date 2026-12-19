import SwiftUI
import AVKit
import UIKit
import UniformTypeIdentifiers

struct PlayerView: View {
    var library: LibraryStore
    @State var queue: PlaybackQueue
    var scopeName = "离线演示"
    var cinematic = false
    var initialTracks = TrackSelection()
    var initialResumeAt: Double?
    var loadFullQueue: (() async throws -> [Video])? = nil
    var initialMoment: MediaMoment? = nil
    var momentStore = MomentStore.shared
    var channelMode = false
    var onFirstFrame: ((Video) -> Void)? = nil
    var onQueueFinished: (() -> Void)? = nil
    var returnLabel = "返回片库"
    var clip: MediaClip? = nil
    var clipPosition = ""
    var clipCanGoBack = false
    var clipCanGoForward = false
    var onClipMove: ((Int) -> Void)? = nil
    var onClipCompleted: (() -> Void)? = nil
    var onClipProgress: ((Double) -> Void)? = nil
    var onFullVideo: ((Double) -> Void)? = nil
    var onExit: (() -> Void)? = nil
    @State private var notifiedStarts = Set<String>()
    private var isCinema: Bool { cinematic || ["Movie", "Episode"].contains(current.mediaType ?? "") }
    private var recordsProgress: Bool {
        if clip != nil { return false }
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--glide-unified-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-clip-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-duo-fixture") { return false }
        if ProcessInfo.processInfo.arguments.contains("--glide-ui-audit") || ProcessInfo.processInfo.arguments.contains("--glide-discovery-probe") || ProcessInfo.processInfo.arguments.contains("--glide-map-probe") || ProcessInfo.processInfo.arguments.contains("--glide-map-fixture") { return false }
#endif
        if let server = library.servers.first(where: { $0.id == current.sourceID }), server.kind.isFileSource {
            return server.remembersPlayback == true
        }
        return isCinema
    }
    private var isEpisode: Bool { current.mediaType == "Episode" }
    @AppStorage("playbackMode") private var preferredMode: PlaybackMode = .sequential
    @AppStorage("playerGestureMode") private var gestureModeRaw = PlayerGestureMode.automatic.rawValue
    @AppStorage("subtitleScriptMode") private var subtitleScriptModeRaw = SubtitleScriptMode.original.rawValue
    private var subtitleScriptMode: SubtitleScriptMode {
        SubtitleScriptMode(rawValue: subtitleScriptModeRaw) ?? .original
    }
    private var usesCinemaGestures: Bool {
        (PlayerGestureMode(rawValue: gestureModeRaw) ?? .automatic)
            .usesCinemaGestures(isCinema: isCinema, channelMode: channelMode, isClip: clip != nil)
    }
    private var currentServer: MediaServer? {
        library.servers.first { $0.id == current.sourceID }
    }
    private var dualAngleCandidates: [Video] {
        guard clip == nil else { return [] }
        let server = currentServer
        return queue.ordered.filter { candidate in
            candidate.id != current.id && DualAnglePair([current, candidate], server: server) != nil
        }
    }
    private var currentVideoMomentOffsets: [Double] {
        let start = playback.timelineStart
        let length = playback.timelineLength
        guard length > 0 else { return [] }
        return momentStore.moments.compactMap { moment in
            guard moment.video.id == current.id else { return nil }
            let offset = moment.position - start
            guard offset.isFinite, offset >= 0, offset <= length else { return nil }
            return offset
        }
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var playback = PlaybackController()
    @State private var interaction = VideoInteractionState()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var interfaceOrientation = UIInterfaceOrientation.unknown
#if DEBUG
    @State private var duoSession = UUID()
    @State private var duoDisplaySize = CGSize.zero
    @State private var duoConfigured = false
    @State private var zoomProbeTask: Task<Void, Never>?
    private func recordDuoEvidence() { DuoPlaybackEvidence.save(playback, session: duoSession, size: duoDisplaySize, expanded: supportsControlPanel, interaction: interaction) }
#endif
    @State private var controlPanelRequested = false
    private var supportsControlPanel: Bool { horizontalSizeClass == .regular && verticalSizeClass == .regular }
    private var expandedPlayer: Bool { supportsControlPanel && controlPanelRequested }
    @State private var controls = true
    @State private var quickMenuHolding = false
    @State private var locked = false
    @State private var filled = false
    @State private var aspectOverride: VideoAspectOverride = .fit
    @State private var colorAdjustExpanded = false
    @State private var hud: String?
    @State private var hudTask: Task<Void, Never>?
    @State private var hideTask: Task<Void, Never>?
    @State private var suppressTapUntil = Date.distantPast
    @State private var speedBoost = TemporarySpeedBoost()
    @State private var sleepTimer = PlaybackSleepTimer()
    @State private var sleepTimerTick = Date()
    @State private var settingsOpen = false
    private enum SettingsAction { case diagnostic, videoInfo, subtitleImport, subtitleControls, onlineSubtitle, transcript, loop, navigation, moment, clip, rotation, dualAnglePicker, controlPanel }
    private struct RotationPlaybackContext {
        let video: Video
        let filename: String?
        let position: Double
        let wasPlaying: Bool
        let tracks: TrackSelection
        let rate: Float
        let audioID: String?
        let subtitleID: String?
    }
    @State private var rotationOpen = false
    @State private var rotationTurn = VideoQuarterTurn.original
    @State private var rotationSave = PlayerRotationSave()
    @State private var rotationActiveTarget: PlayerRotationTarget?
    @State private var rotationTask:Task<Void,Never>?
    @State private var rotationContext: RotationPlaybackContext?
    @State private var rotationClosedPlayback = false
    @State private var rotationSaved = false
    @State private var rotationRefreshNotice: String?
    @State private var rotationResumeTask: Task<Void, Never>?
    @State private var rotationTrackResume: RotationPlaybackContext?
    @State private var pendingSettingsAction: SettingsAction?
    @State private var navigationSelection: VideoNavigationPresentation?
    @State private var navigationWasPlaying = false
    @State private var navigationTarget: Double?
    @State private var clipDraft: MediaClip?
    @State private var clipWasPlaying = false
    @State private var clipPreparing = false
    @State private var clipError: String?
    @State private var diagnosticOpen = false
    @State private var videoInfoOpen = false
    @State private var skipSettingsOpen = false
    @State private var pathCopied = false
    @State private var episodesOpen = false
    @State private var videoDetail: CatalogItem?
    @State private var importingSubtitle = false
    private var subtitles: SubtitleSession { playback.subtitles }
    @State private var bottomControlsHeight: CGFloat = 0
    @State private var topControlsHeight: CGFloat = 44
    @State private var subtitleControlsOpen = false
    @State private var onlineSubtitleOpen = false
    @State private var transcriptOpen = false
    @State private var loopOpen = false
    @State private var dualAnglePickerOpen = false
    @State private var dualAnglePair: DualAnglePair?
    @State private var pendingDualAnglePair: DualAnglePair?
    @State private var dualAngleWasPlaying = false
    @State private var subtitlePresentationTask: Task<Void, Never>?
    @State private var subtitleImportLane = SubtitleLane.primary
    @State private var subtitleImportReturnsToControls = false
    @State private var pendingSubtitleLane: SubtitleLane?
    @State private var subtitleImportVideoID: String?
    @AppStorage("externalSubtitleBottom") private var subtitleBottom = 12.0
    @State private var initialOrientation: UIInterfaceOrientation?
    @State private var manuallyRotated = false
    @State private var expansion = QueueExpansion()
    @State private var queueOpen = false
    @State private var scrub = TimelineScrub()
    private var current: Video { queue.current! } // Presented only after collecting a nonempty queue.
    private var queueLoading: Bool { expansion.pending }
    private var queueLoadError: Bool { expansion.phase == .failed }
    private var warmupPlan: AdjacentPlaybackPlan {
        .make(queue: queue, enabled: clip == nil && scenePhase == .active && playback.rate == 1 &&
              !playback.externalPlaybackActive && !playback.pictureInPicture.keepsPlaybackInBackground &&
              playback.error == nil && !rotationSave.busy,
              stable: playback.frameReady && playback.isPlaying && !playback.loading && !playback.isSeeking)
    }
    private var selectedMediaSource: CatalogItem.Source? {
        if let id = playback.resource?.mediaSourceID ?? playback.tracks.mediaSourceID { return videoDetail?.MediaSources?.first { $0.Id == id } }
        return videoDetail?.MediaSources?.first
    }
    private var duoAccessibilityContext: String {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--glide-v3-soak") {
            return ";opens=\(playback.openAttemptCount);pressure=\(library.pressureEvents);"
        }
        if ProcessInfo.processInfo.arguments.contains("--glide-no-frame"), case .native(let player) = playback.presentation {
            let timedOut = playback.diagnostic.events.contains("video_frame_timeout")
            return ";opens=\(playback.openAttemptCount);firstMS=\(playback.debugFrameMS);muted=\(player.isMuted);timeout=\(timedOut);"
        }
        if ProcessInfo.processInfo.arguments.contains("--glide-v3-timing") {
            return ";opens=\(playback.openAttemptCount);firstMS=\(playback.debugFrameMS);previews=\(playback.debugPreviewFrames);rate=\(playback.rate);phase=\(expansion.phase);retried=\(playback.diagnostic.events.contains("playback_info_retry"));warm=\(playback.diagnostic.events.contains("warmup_hit"));"
        }
        if ProcessInfo.processInfo.arguments.contains("--glide-webdav-presentation-fixture") {
            return ";opens=\(playback.openAttemptCount);layer=\(ObjectIdentifier(interaction.videoLayer));time=\(Int(playback.time));"
        }
        if ProcessInfo.processInfo.arguments.contains("--glide-duo-fixture") {
            return ";session=\(duoSession.uuidString);layer=\(ObjectIdentifier(interaction.videoLayer));opens=\(playback.openAttemptCount);time=\(Int(playback.time));rate=\(playback.rate);audio=\(playback.selectedAudio?.id ?? "none");requested=\(playback.isPlaybackRequested);manual=\(manuallyRotated);orientation=\(interfaceOrientation.rawValue);wide=\(supportsControlPanel);panel=\(expandedPlayer);controls=\(controls);pip=\(playback.pictureInPicture.active);pipStarting=\(playback.pictureInPicture.starting);pipPossible=\(playback.pictureInPicture.possible);pipSupported=\(playback.pictureInPicture.supported);"
        }
#endif
        return ""
    }
    private var filePath: String? {
        if let url = playback.resource?.url, url.isFileURL { return MediaFilePath.display(url.absoluteString) }
        if let path = MediaFilePath.display(playback.resource?.sourcePath) { return path }
        if let path = MediaFilePath.display(selectedMediaSource?.Path) { return path }
        // WebDAV has a file URL; a Jellyfin /stream URL is not the source path.
        if current.remoteID == nil { return MediaFilePath.display((playback.resource?.url ?? current.url)?.absoluteString) }
        return nil
    }
    private var adaptivePlayer: some View {
        AdaptivePlayerLayout(expanded: expandedPlayer) {
            GeometryReader { geometry in
                playerCanvas(geometry, landscape: geometry.size.width > geometry.size.height)
            }
        } controls: {
            if expandedPlayer { expandedControlPanel }
        }
        .onChange(of: playback.pictureInPicture.keepsPlaybackInBackground) { _, keepPlaying in
            if !keepPlaying, scenePhase == .background, playback.pauseForBackgroundIfNeeded() { controls = true }
        }
        .onChange(of: playback.pictureInPicture.message) { _, message in if let message { showHUD(message) } }
    }
    private var playerSession: some View {
        let plan = warmupPlan
        return NavigationStack {
            VStack(spacing: 0) {
                adaptivePlayer.frame(maxWidth: .infinity, maxHeight: .infinity).disabled(rotationSave.busy && !rotationSave.isServerJob)
                rotationPanel
            }.toolbar(.hidden, for: .navigationBar).background(Color.black)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
            interfaceOrientation = ScreenRotation.activeScene?.interfaceOrientation ?? .unknown
        }
#if DEBUG
        .onGeometryChange(for: CGSize.self) { $0.size } action: { value in duoDisplaySize = value; recordDuoEvidence() }
        .onChange(of: ProcessInfo.processInfo.arguments.contains("--glide-duo-fixture") ? Int(playback.time) : 0) { _, _ in recordDuoEvidence() }
        .onChange(of: playback.isPlaybackRequested) { _, _ in recordDuoEvidence() }
        .onChange(of: playback.rate) { _, _ in recordDuoEvidence() }
        .onChange(of: playback.selectedAudio) { _, _ in recordDuoEvidence() }
        .onChange(of: controls) { _, value in DuoPlaybackEvidence.event("controls=\(value)", session: duoSession) }
        .onChange(of: settingsOpen) { _, value in DuoPlaybackEvidence.event("settings=\(value)", session: duoSession) }
#endif
        .onChange(of: expandedPlayer) { _, _ in controls = true; hideTask?.cancel(); scheduleHide() }
        .preferredColorScheme(.dark)
        .statusBarHidden(!controls)
        .persistentSystemOverlays(controls ? .visible : .hidden)
        .onAppear {
#if DEBUG
            DuoPlaybackEvidence.event("appear", session: duoSession)
#endif
            initialOrientation = ScreenRotation.activeScene?.interfaceOrientation
            interfaceOrientation = initialOrientation ?? .unknown
            UIApplication.shared.isIdleTimerDisabled = true
            playback.clip = clip
            playback.tracks = initialTracks
            playback.pendingMomentReference = initialMoment?.reference
            var autoplay = true
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--glide-webdav-presentation-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-jellyfin-rotation-fixture") { autoplay=false }
            if clip != nil, ProcessInfo.processInfo.arguments.contains("--glide-clip-start-paused") { autoplay = false }
            if ProcessInfo.processInfo.arguments.contains("--glide-dual-subtitle-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-format-fixtures") || ProcessInfo.processInfo.arguments.contains("--glide-subtitle-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-subtitle-smb-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-smb-fixture") {
                autoplay = !UserDefaults.standard.bool(forKey: "glideQAStartPaused")
            }
#endif
            playback.open(current, library: library, resumeAt: initialResumeAt, autoplay: autoplay, recordsProgress: recordsProgress)
            requestExpansion()
            scheduleHide()
        }
        .onDisappear {
            if rotationSave.isServerJob { rotationTask?.cancel();rotationContext=nil }
            rotationResumeTask?.cancel()
#if DEBUG
            DuoPlaybackEvidence.event("disappear", session: duoSession)
            zoomProbeTask?.cancel()
#endif
            scrub.reset()
            endSpeedBoost(showNotice: false)
            if clip != nil { onClipProgress?(playback.time) }
            playback.pictureInPicture.stop(); playback.close(); hudTask?.cancel(); hideTask?.cancel(); subtitlePresentationTask?.cancel()
            UIApplication.shared.isIdleTimerDisabled = false
            if manuallyRotated, let initialOrientation { ScreenRotation.request(ScreenRotation.mask(for: initialOrientation)) { _ in } }
        }
        .task(id: expansion.phase) {
            if expansion.phase == .loading { await expandQueue() }
        }
        .task(id: sleepTimer.deadline) {
            guard sleepTimer.deadline != nil else { return }
            while !Task.isCancelled, sleepTimer.deadline != nil {
                let now = Date()
                sleepTimerTick = now
                if sleepTimer.pollExpired(at: now) {
                    playback.pause()
                    controls = true
                    hideTask?.cancel()
                    showHUD("睡眠定时已到，已暂停播放")
                    break
                }
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
            }
        }
        .task(id: plan) {
            switch plan {
            case .cancel: playback.cancelWarmup()
            case .suspend: playback.suspendWarmup()
            case let .prepare(_, _, delay):
                do { try await Task.sleep(for: delay) } catch { return }
                guard !Task.isCancelled, plan == warmupPlan else { return }
                playback.prepareAdjacent(queue.neighbours, library: library)
            }
        }
    }

    private var playerWithSheets: some View {
        playerSession
        .fileImporter(isPresented: $importingSubtitle, allowedContentTypes: subtitleFileTypes, allowsMultipleSelection: false,
                      onCompletion: handleSubtitleImport, onCancellation: finishSubtitleImport)
        .onChange(of: current.id) { _, _ in
            if rotationSave.isServerJob { rotationTask?.cancel();rotationContext=nil }
            scrub.reset(); endSpeedBoost(showNotice: false); subtitlePresentationTask?.cancel()
            rotationOpen = false; rotationTurn = .original; rotationActiveTarget=nil;rotationSave = PlayerRotationSave()
        }
        .sheet(item: $navigationSelection, onDismiss: finishNavigation) { selection in
            VideoNavigationView(library: library, selection: selection, store: momentStore) { navigationTarget = $0 }
        }
        .sheet(isPresented: $diagnosticOpen, onDismiss: { scheduleHide() }) {
            NavigationStack { DiagnosticView(diagnostic: playback.diagnostic).toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { diagnosticOpen = false } } } }
        }
        .sheet(isPresented: $videoInfoOpen, onDismiss: { scheduleHide() }) { videoInfoPanel }
        .interactiveDismissDisabled(rotationSave.busy && !rotationSave.isServerJob)
        .alert("视频方向已保存", isPresented: Binding(get: { rotationRefreshNotice != nil }, set: { if !$0 { rotationRefreshNotice = nil } })) {
            Button("好") { rotationRefreshNotice = nil }
        } message: { Text(rotationRefreshNotice ?? "") }
        .sheet(isPresented: $settingsOpen, onDismiss: {
            controls = true
            suppressTapUntil = Date().addingTimeInterval(0.6)
            skipSettingsOpen = false
            let action = pendingSettingsAction; pendingSettingsAction = nil
            switch action {
            case .navigation: presentNavigation()
            case .moment: presentNavigation(createMoment: true)
            case .clip: presentClip()
            case .rotation: presentRotation()
            case .diagnostic: diagnosticOpen = true
            case .videoInfo: videoInfoOpen = true
            case .subtitleImport: beginSubtitleImport()
            case .subtitleControls: subtitleControlsOpen = true
            case .onlineSubtitle: onlineSubtitleOpen = true
            case .transcript: transcriptOpen = true
            case .loop: loopOpen = true
            case .dualAnglePicker: presentDualAnglePicker()
            case .controlPanel: controlPanelRequested.toggle(); scheduleHide()
            case nil: scheduleHide()
            }
        }) { settingsPanel }
        .sheet(isPresented: $subtitleControlsOpen, onDismiss: {
            if let lane = pendingSubtitleLane { pendingSubtitleLane = nil; beginSubtitleImport(lane, returnToControls: true) }
            else { scheduleHide() }
        }) {
            SubtitleControlsView(playback: playback) { lane in pendingSubtitleLane = lane }
        }
        .sheet(isPresented: $onlineSubtitleOpen, onDismiss: { scheduleHide() }) {
            NavigationStack {
                OnlineSubtitleSearchView(playback: playback, video: current) { filename in
                    showHUD("已加载字幕 · " + filename)
                }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { onlineSubtitleOpen = false } } }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $transcriptOpen, onDismiss: { scheduleHide() }) {
            NavigationStack {
                SubtitleTranscriptView(playback: playback)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { transcriptOpen = false } } }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $loopOpen, onDismiss: { scheduleHide() }) {
            NavigationStack {
                PlaybackLoopView(playback: playback)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { loopOpen = false } } }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $dualAnglePickerOpen, onDismiss: finishDualAnglePicker) {
            dualAnglePickerSheet
        }
        .fullScreenCover(item: $dualAnglePair, onDismiss: {
            dualAngleWasPlaying = false
            controls = true
            scheduleHide()
        }) { pair in
            DualAnglePlayer(pair: pair)
        }
        .sheet(isPresented: $queueOpen, onDismiss: { scheduleHideAfterInteraction() }) {
            PlayerQueueSheet(queue: queue, library: library, expansion: expansion, allowsShuffle: canShuffle,
                             onRetry: requestExpansion, onMode: changeMode) { id in
                queueOpen = false
                selectVideo(id)
            }
            .presentationDetents(queue.ordered.count > 12 ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $episodesOpen, onDismiss: { scheduleHide() }) {
            EpisodePickerView(videos: queue.source.filter { $0.mediaType == "Episode" }, currentID: current.id,
                              loading: queueLoading, failed: queueLoadError,
                              onRetry: { requestExpansion() }, onSelect: selectVideo)
        }
        .task(id: videoInfoOpen ? current.id : "") {
            pathCopied = false
            guard current.offlineOnly != true, videoInfoOpen, let server = library.servers.first(where: { $0.id == current.sourceID }),
                  server.kind.isCatalogSource, let id = current.remoteID else { videoDetail = nil; return }
            videoDetail = nil
            let detail = try? await MediaClient.shared.catalogDetail(server: server, id: id)
            guard !Task.isCancelled, current.remoteID == id else { return }
            videoDetail = detail
        }
    }

    var body: some View {
        playerWithSheets
        .onChange(of: settingsOpen) { _, open in
            if open {
                controls = true; hideTask?.cancel()
                playback.refreshAudioRoute()
            } else { scheduleHide() }
        }
        .onChange(of: episodesOpen) { _, open in if open { hideTask?.cancel() } else { scheduleHide() } }
        .onChange(of: scenePhase) { _, phase in handleScenePhase(phase) }
        .onChange(of: playback.generation) { _, _ in scrub.reset() }
        .onChange(of: locked) { _, locked in if locked { scrub.reset(); endSpeedBoost(showNotice: false) } }
        .onChange(of: playback.error) { _, error in if error != nil { scrub.reset(); endSpeedBoost(showNotice: false) } }
        .onChange(of: playback.isPlaying) { _, playing in if playing { scheduleHide() } else if !playback.loading { controls = true } }
        .sheet(item: $clipDraft, onDismiss: {
            if clipWasPlaying { playback.play() }; clipWasPlaying = false; scheduleHide()
        }) { draft in ClipEditorView(library: library, clip: draft) }
        .alert("无法收藏片段", isPresented: Binding(get: { clipError != nil }, set: { if !$0 { clipError = nil } })) {
            Button("好") { clipError = nil }
        } message: { Text(clipError ?? "") }
        .onChange(of: subtitleScriptModeRaw) { _, raw in
            let mode = SubtitleScriptMode(rawValue: raw) ?? .original
            playback.subtitles.applyScriptMode(mode)
            playback.secondarySubtitles.applyScriptMode(mode)
        }
        .onChange(of: clip == nil ? 0 : Int(playback.time / 2)) { _, _ in if clip != nil { onClipProgress?(playback.time) } }
        .onChange(of: playback.clipCompletedCount) { _, _ in
            guard clip != nil else { return }
            if sleepTimer.consumeEndOfItem() {
                controls = true
                hideTask?.cancel()
                showHUD("已按睡眠定时在播完本片后暂停")
                return
            }
            onClipCompleted?()
        }
        .onChange(of: playback.completedCount) { _, _ in
            guard scenePhase == .active, playback.lastCompletedID == current.id, !playback.isPlaybackRequested else { return }
            advance(1, automatic: true)
        }
        .onChange(of: playback.isPlaybackRequested) { _, playing in
            if playing { expansion.cancelAdvance() }
        }
        .onChange(of: playback.frameReady) { _, ready in
            if ready { expansion.frameDisplayed() }
            if ready,let context=rotationTrackResume,context.video.id==current.id {
                if let id=context.audioID,let option=playback.audioOptions.first(where:{ $0.id==id }) { playback.selectAudio(option) }
                playback.selectSubtitle(context.subtitleID.flatMap { id in playback.subtitleOptions.first { $0.id==id } })
                rotationTrackResume=nil
            }
#if DEBUG
            if ready, ProcessInfo.processInfo.arguments.contains("--glide-zoom-inapp-probe"), !duoConfigured {
                duoConfigured = true
                zoomProbeTask = Task { await VideoZoomPlaybackQA.run(playback: playback, interaction: interaction) }
            }
            if ready, ProcessInfo.processInfo.arguments.contains("--glide-duo-continuity"), !duoConfigured {
                duoConfigured = true
                playback.setRate(1.5)
                if let audio = playback.audioOptions.last { playback.selectAudio(audio) }
                if ProcessInfo.processInfo.arguments.contains("--glide-duo-paused") { playback.pause() }
                recordDuoEvidence()
            }
#endif
#if DEBUG
            if (ProcessInfo.processInfo.arguments.contains("--glide-discovery-probe") || ProcessInfo.processInfo.arguments.contains("--glide-map-probe") || ProcessInfo.processInfo.arguments.contains("--glide-map-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-duo-fixture")), case .native(let player) = playback.presentation { player.isMuted = true }
#endif
            if ready, let onFirstFrame, notifiedStarts.insert(current.id).inserted { onFirstFrame(current) }
        }
        .onChange(of: playback.playbackNotice) { _, notice in
            if notice != nil { controls = true; scheduleHide() }
        }
        .onChange(of: playback.error) { _, error in if error != nil { controls = true; hideTask?.cancel() } }
        .onChange(of: voiceOverEnabled) { _, enabled in
            if enabled { hideTask?.cancel(); controls = true } else { scheduleHide() }
        }
    }
    private var subtitleFileTypes: [UTType] {
        [.plainText] + ["srt", "vtt", "ass", "ssa"].map { UTType(filenameExtension: $0) ?? .plainText }
    }
    private func handleSubtitleImport(_ result: Result<[URL], Error>) {
        if case .success(let urls) = result, let url = urls.first {
            if subtitleImportVideoID == current.id {
                let destination = subtitleImportLane == .primary ? subtitles : playback.secondarySubtitles
                destination.importFile(url)
            } else { subtitles.message = "视频已切换，请为当前视频重新选择字幕。" }
        }
        finishSubtitleImport()
    }
    private func playerCanvas(_ geometry: GeometryProxy, landscape: Bool) -> some View {
            ZStack {
                Color.black.ignoresSafeArea()
                VideoSurface(presentation: playback.presentation, onLayer: { playback.attachLayer($0) }, identity: current.id, title: current.title,
                    frameReady: playback.frameReady, locked: locked || rotationSave.busy, filled: filled,
                    onSwipe: { if canSwipe { move($0) } },
                    onToggle: { playback.toggle(); scheduleHideAfterInteraction() }, onSeek: {
                        // SpatialTapGesture can also complete when a long press is released.
                        suppressTapUntil = Date().addingTimeInterval(0.5)
                        playback.seek(playback.time + $0); scheduleHideAfterInteraction()
                    },
                    onScrub: scrubCanvas, onHUD: { showHUD($0) }, subtitleSession: subtitles, secondarySubtitleSession: playback.secondarySubtitles,
                    subtitleClock: { playback.subtitleRenderTime }, subtitleVideoMatrix: playback.subtitleVideoMatrix, subtitleSourceSize: playback.subtitleVideoSize, interactionState: interaction, evidenceContext: duoAccessibilityContext, quarterTurn: rotationTurn,
                    swipePreview: swipePreview, cinemaGestures: usesCinemaGestures, canHoldSpeed: playback.frameReady && playback.isPlaying,
                    onHoldSpeed: handleHoldSpeed, onDoubleTapInteraction: { suppressTapUntil = Date().addingTimeInterval(0.35) },
                    aspectOverride: aspectOverride)
                    .ignoresSafeArea(.container, edges: expandedPlayer ? [] : .all)
                if !playback.frameReady && playback.error == nil {
                    if current.offlineOnly != true, let server = library.servers.first(where: { $0.id == current.sourceID }), server.kind.isCatalogSource, let id = current.remoteID {
                        CatalogArtwork(item: CatalogItem(Id: id, Name: current.title, Type: current.mediaType), server: server, contentMode: .fit).opacity(0.45).allowsHitTesting(false)
                    } else { VideoArtwork(video: current, contentMode: .fit).opacity(0.45).allowsHitTesting(false) }
                }
                if controls {
                    LinearGradient(stops: [.init(color: .black.opacity(0.64), location: 0), .init(color: .clear, location: 0.26), .init(color: .clear, location: 0.48), .init(color: .black.opacity(0.78), location: 0.82), .init(color: .black.opacity(0.98), location: 1)], startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false)
                }
                PlayerPGSOverlay(session: subtitles, filled: filled).ignoresSafeArea(.container, edges: expandedPlayer ? [] : .all)
                PlayerSubtitleOverlay(playback: playback, cues: subtitles.overlayCues, delay: subtitles.delay,
                                      bottomInset: max(geometry.size.height * subtitleBottom / 100, controls && !locked && !expandedPlayer ? bottomControlsHeight + 24 : 0), secondaryCues: playback.secondarySubtitles.overlayCues, secondaryDelay: playback.secondarySubtitles.delay)
                if controls && !expandedPlayer {
                    let insets = PlayerChromeInsets.read(geometry, headerHeight: max(44, topControlsHeight))
                    VStack {
                        if locked { HStack { Spacer(); RoundControl(symbol: "lock.fill", label: "解锁触控") { locked = false; scheduleHideAfterInteraction() } } }
                        else { topBar(compact: landscape).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topControlsHeight = $0 } }
                        Spacer()
                        if !locked { bottomControls(compact: landscape).frame(maxWidth: landscape ? 900 : 640) }
                    }.padding(.horizontal, landscape ? 28 : 20)
                        .padding(.leading, insets.leading).padding(.trailing, insets.trailing)
                        .padding(.top, max(landscape ? 4 : 12, insets.top)).padding(.bottom, 8)
                    .transition(.opacity).disabled(rotationSave.busy)
                }
                PlayerSkipControls(playback: playback, locked: locked || scrub.owner != nil, controls: controls && !expandedPlayer, landscape: landscape) {
                    suppressTapUntil = Date().addingTimeInterval(0.5)
                    scheduleHideAfterInteraction()
                }
                if playback.loading && !playback.frameReady && playback.error == nil {
                    PlayerLoadingIndicator(playback: playback, allowSwitch: !locked && !rotationSave.busy) { quality in
                        suppressTapUntil = Date().addingTimeInterval(0.5)
                        playback.switchStartupQuality(to: quality)
                    }.id(current.id)
                }
                if let hud, scrub.owner == nil {
                    let symbol = hudSymbol(for: hud)
                    let accent: Color = (hud.contains("时刻") || hud.contains("亮度") || hud.contains("HDR")) ? ZoetTheme.champagne : ZoetTheme.mint
                    HStack(spacing: 10) {
                        Image(systemName: symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(accent)
                        Text(hud)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 13)
                    .zoetCinemaGlassPill(prominent: true)
                    .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
                if let error = playback.error {
                    VStack(spacing: 18) {
                        Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(ZoetTheme.accent)
                        Text("暂时无法播放").font(.title3.bold())
                        Text(error).accessibilityIdentifier("player.error").font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        if playback.showsOriginalTransport {
                            Button(playback.originalTransportTitle) { playback.tryOriginalTransport() }
                                .buttonStyle(.bordered).disabled(!playback.canTryOriginalTransport)
                                .accessibilityIdentifier("player.transport.afterFailure")
                        }
                        if playback.canSwitchEngine {
                            Button(playback.engineDescriptor.id == .avPlayer ? "尝试兼容播放" : "返回系统播放") {
                                suppressTapUntil = Date().addingTimeInterval(0.5)
                                controls = true
                                playback.switchEngine(to: playback.engineDescriptor.id == .avPlayer ? .vlc : .avPlayer)
                            }.buttonStyle(.bordered).accessibilityIdentifier("player.switchAfterFailure")
                        }
                        HStack {
                            Button("返回片库") { exitPlayer() }
                            Spacer()
                            Button("播放诊断") { diagnosticOpen = true }
                            Button("重试") { playback.retry() }.buttonStyle(.borderedProminent).tint(ZoetTheme.accent).foregroundStyle(ZoetTheme.onAccent)
                        }
                    }.padding(26).frame(maxWidth: 370).background(ZoetTheme.panel, in: RoundedRectangle(cornerRadius: 24)).padding(24)
                }
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.82), value: hud)
            .overlayPreferenceValue(TimelineAnchor.self) { anchor in
                TimelinePreview(scrub: scrub, anchor: anchor, turn: rotationTurn,
                                sourceSize: playback.subtitleVideoSize, provider: playback.previewFrame)
            }
            .accessibilityHidden(clipDraft != nil || clipPreparing)
            .onPreferenceChange(PlayerControlsHeightKey.self) { value in
                if abs(bottomControlsHeight - value) > 0.5 { bottomControlsHeight = value }
            }
            .simultaneousGesture(SpatialTapGesture().onEnded { touch in
                // Keep the tap above the video renderer, including after the
                // controls fade away. Buttons retain their own touch targets.
                guard scrub.owner == nil, !expandedPlayer, !settingsOpen, !rotationOpen, !subtitleControlsOpen, !onlineSubtitleOpen, !transcriptOpen, !loopOpen, !dualAnglePickerOpen, dualAnglePair == nil, !diagnosticOpen, !videoInfoOpen,
                      !episodesOpen, !queueOpen, navigationSelection == nil, clipDraft == nil, Date() >= suppressTapUntil else { return }
                if !locked, playback.activeSkip != nil {
                    let inset = PlayerSkipControls.bottomInset(controls: controls, landscape: landscape)
                    // Ignore the skip controls' band regardless of gesture callback order.
                    if touch.location.y >= geometry.size.height - inset - 64,
                       touch.location.y <= geometry.size.height - inset + 16 { return }
                }
                let headerEnd = max(4, PlayerChromeInsets.read(geometry, headerHeight: max(44, topControlsHeight)).top) + max(44, topControlsHeight) + 16
                let footerHeight = max(bottomControlsHeight + 16, landscape ? 150 : 230)
                if controls && (touch.location.y < headerEnd || touch.location.y > geometry.size.height - footerHeight) { return }
                toggleControls()
            })
    }
    private var expandedControlPanel: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if locked {
                    HStack { Text("已锁定触控").font(.headline); Spacer(); RoundControl(symbol: "lock.fill", label: "解锁触控") { locked = false } }
                } else {
                    topBar(compact: true)
                    Button("全屏观看", systemImage: "arrow.up.left.and.arrow.down.right") {
                        controlPanelRequested = false
                    }.frame(minHeight: 44).accessibilityIdentifier("player.layout.fullscreen")
                    Text(clip?.moment.name ?? current.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    bottomControls(compact: true)
                    if queue.ordered.count > 1 {
                        Divider()
                        Text(isEpisode ? "选集" : "播放队列").font(.subheadline.weight(.semibold))
                        ForEach(queue.ordered) { video in
                            Button {
                                selectVideo(video.id)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: video.id == current.id ? "speaker.wave.2.fill" : "play.circle")
                                    Text(video.title).font(.subheadline).lineLimit(2)
                                    Spacer(minLength: 0)
                                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("player.panel.item." + video.id)
                                .accessibilityAddTraits(video.id == current.id ? .isSelected : [])
                        }
                    }
                }
            }.padding(16)
        }.background(ZoetTheme.panel).environment(\.colorScheme, .dark).disabled(rotationSave.busy).accessibilityIdentifier("player.controlPanel")
    }
    private var canSwipe: Bool { clip != nil || channelMode || !isCinema || isEpisode || !usesCinemaGestures }
    private func swipePreview(_ delta: Int) -> String? {
        guard canSwipe else { return nil }
        if clip != nil {
            if delta > 0 { return clipCanGoForward ? "下一个片段" : nil }
            return clipCanGoBack ? "上一个片段" : nil
        }
        let target = queue.index + delta
        guard queue.ordered.indices.contains(target) else { return nil }
        let item = RecommendationMediaIdentity(queue.ordered[target])
        return item.episode ?? item.title
    }
    private var canShuffle: Bool { clip == nil && !isCinema && !channelMode && showsQueueTransport }
    private var canOpenQueue: Bool { clip == nil && showsQueueTransport && !expandedPlayer }
    private func openQueue() {
        guard canOpenQueue, !locked, !rotationSave.busy else { return }
        quickMenuHolding = false
        hideTask?.cancel()
        queueOpen = true
    }

    private func topBar(compact: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                if compact || clip != nil {
                    exitAndTitle.frame(minWidth: 125, idealWidth: 125, maxWidth: .infinity)
                } else {
                    RoundControl(symbol: "chevron.down", label: returnLabel) { exitPlayer() }
                }
                if canOpenQueue { queueButton(compact: compact) }
                Spacer(minLength: 0)
                headerActions
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if compact || clip != nil { exitAndTitle }
                    else { RoundControl(symbol: "chevron.down", label: returnLabel) { exitPlayer() } }
                    if canOpenQueue { queueButton(compact: true) }
                }
                headerActions.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func queueButton(compact: Bool) -> some View {
        Button {
            ZoetHaptics.tap()
            openQueue()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "list.bullet").font(.body.weight(.semibold)).foregroundStyle(ZoetTheme.mint)
                if !compact && !dynamicTypeSize.isAccessibilitySize {
                    Text("\(queue.index + 1) / \(queue.ordered.count)")
                        .lineLimit(1).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
            .padding(.horizontal, 12).frame(minWidth: 44, minHeight: 44)
            .zoetCinemaGlassPill()
        }
        .foregroundStyle(.white).zoetPressable(scale: 0.95)
        .accessibilityIdentifier("player.queue").accessibilityLabel("播放队列").accessibilityValue(playerIdentityDetail)
    }

    private var exitAndTitle: some View {
        HStack(spacing: 10) {
            RoundControl(symbol: "chevron.down", label: returnLabel) { exitPlayer() }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(RecommendationMediaIdentity(current).title)
                        .font(ZoetTheme.Typography.itemTitle)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        .layoutPriority(1)
                        .accessibilityIdentifier("player.identity.title")
                    if !playerIdentityDetail.isEmpty {
                        Text(playerIdentityDetail)
                            .font(.caption2).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1).truncationMode(.tail)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                            .accessibilityIdentifier("player.queuePosition")
                    }
                }
                if clip == nil && !playback.mediaSpecBadges.isEmpty && !dynamicTypeSize.isAccessibilitySize {
                    PlayerSpecBadgesRow(badges: playback.mediaSpecBadges, compact: true)
                } else if playerIdentityDetail.isEmpty {
                    Text(playerIdentityDetail)
                        .font(.caption2).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                        .accessibilityIdentifier("player.queuePosition")
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    private var headerActions: some View {
        HStack(spacing: 0) {
            if playback.engineDescriptor.capabilities.contains(.pictureInPicture) {
                RoundControl(symbol: playback.pictureInPicture.active ? "pip.exit" : "pip.enter", label: playback.pictureInPicture.active ? "收起画中画" : "画中画播放", bare: true) {
                    playback.pictureInPicture.toggle(); scheduleHideAfterInteraction()
                }
                .disabled(!playback.pictureInPicture.possible || playback.pictureInPicture.starting || rotationTurn != .original)
                .accessibilityIdentifier("player.quick.pip")
                .accessibilityHint("切换到其他 App 后继续观看；在 Duo 上可将画中画固定到屏幕顶部。")
            }
            RoundControl(symbol: "rectangle.split.3x3", label: "画面与时刻", bare: true) { presentNavigation() }
                .disabled(playback.navigationPosition == nil)
                .accessibilityIdentifier("player.navigation")
            Menu { sleepTimerMenuItems } label: {
                HStack(spacing: 4) {
                    Image(systemName: sleepTimer.isActive ? "moon.zzz.fill" : "moon.zzz")
                        .font(.body.weight(.semibold))
                    if let badge = sleepTimer.badgeTitle(at: sleepTimerTick) {
                        Text(badge).font(.caption2.weight(.semibold)).monospacedDigit().lineLimit(1)
                    }
                }
                .foregroundStyle(sleepTimer.isActive ? ZoetTheme.mint : .white)
                .padding(.horizontal, sleepTimer.isActive ? 8 : 0)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("睡眠定时")
            .accessibilityValue(sleepTimer.badgeTitle(at: sleepTimerTick) ?? "关闭")
            .accessibilityIdentifier("player.quick.sleepTimer")
            .simultaneousGesture(TapGesture().onEnded { holdControlsForQuickMenu() })
            RoundControl(symbol: "lock.open", label: "锁定触控", bare: true) { locked = true; showHUD("已锁定触控"); scheduleHideAfterInteraction() }
            RoundControl(symbol: "ellipsis", label: "播放设置", bare: true) {
                quickMenuHolding = false; hideTask?.cancel(); settingsOpen = true
            }
        }
        .padding(.horizontal, 4)
        .zoetCinemaGlassPill()
        .shadow(color: .black.opacity(0.32), radius: 12, y: 4)
    }
    private func exitPlayer() {
        guard !rotationSave.busy || rotationSave.isServerJob else { return }
#if DEBUG
        DuoPlaybackEvidence.event("exit-request", session: duoSession)
#endif
        if let onExit { onExit() } else { dismiss() }
    }
    private func scrubCanvas(_ event: CanvasScrubEvent) {
        switch event {
        case .cancelled:
            if scrub.finish(.canvas) != nil { scheduleHideAfterInteraction() }
        case .changed(let fraction), .ended(let fraction):
            guard !locked, !rotationSave.busy, scenePhase == .active, playback.frameReady,
                  playback.error == nil, playback.current?.id == current.id else { scrub.finish(.canvas); return }
            if scrub.owner == nil {
                guard scrub.begin(.canvas, position: playback.time - playback.timelineStart,
                                  duration: playback.timelineLength) else { return }
                quickMenuHolding = false
                hideTask?.cancel()
                hudTask?.cancel()
                hud = nil
                controls = true
            }
            scrub.translate(fraction)
            if case .ended = event, let target = scrub.finish(.canvas) {
                suppressTapUntil = Date().addingTimeInterval(0.25)
                playback.seek(playback.timelineStart + target)
                scheduleHideAfterInteraction()
            }
        }
    }
    private func handleScenePhase(_ phase: ScenePhase) {
        if phase != .active { scrub.reset(); endSpeedBoost(showNotice: false) }
        if phase == .background, playback.pauseForBackgroundIfNeeded() { controls = true }
#if DEBUG
        DuoPlaybackEvidence.event("scene=\(phase);time=\(playback.time);pip=\(playback.pictureInPicture.active);starting=\(playback.pictureInPicture.starting);requested=\(playback.isPlaybackRequested)", session: duoSession)
#endif
    }
    private func handleHoldSpeed(_ active: Bool) {
        if active {
            guard playback.frameReady, playback.isPlaying else { return }
            if let boosted = speedBoost.begin(currentRate: playback.rate) {
                suppressTapUntil = Date().addingTimeInterval(0.4)
                playback.setRate(boosted)
                showHUD(String(format: "%.1f× 倍速快进中", boosted), persistent: true)
            }
        } else {
            suppressTapUntil = Date().addingTimeInterval(0.35)
            endSpeedBoost(showNotice: true)
        }
    }
    private func endSpeedBoost(showNotice: Bool) {
        guard let restored = speedBoost.end() else { return }
        playback.setRate(restored)
        if showNotice {
            showHUD("恢复 \(restored.formatted())×")
        } else {
            hudTask?.cancel()
            hud = nil
        }
        scheduleHideAfterInteraction()
    }
    private func quickBookmarkMoment() {
        let capturedTime = playback.navigationPosition ?? playback.time
        guard let resource = playback.resource, capturedTime.isFinite,
              playback.duration.isFinite, playback.duration > 0 else { return }
        let duration = playback.duration
        let clampedPosition = min(max(0, capturedTime), max(0, duration - 0.1))
        let videoSnapshot = current
        let activeCue = SubtitleCue.visible(subtitles.cues, time: capturedTime, delay: subtitles.delay)?
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = activeCue.isEmpty ? "时刻 " + clampedPosition.mediaTime : String(activeCue.prefix(32))
        quickMenuHolding = false
        scheduleHideAfterInteraction()
        Task { @MainActor in
            do {
                let reference = try await MomentResolver.reference(video: videoSnapshot, library: library, resource: resource)
                let storedVideo = try MomentResolver.storedVideo(videoSnapshot, library: library)
                let moment = MediaMoment(video: storedVideo, reference: reference, position: clampedPosition, duration: duration, name: name)
                try momentStore.save(moment)
                showHUD("已标记时刻 · " + clampedPosition.mediaTime)
            } catch {
                showHUD("标记时刻失败：" + error.localizedDescription)
            }
        }
    }
    private func presentNavigationFromMenu() {
        quickMenuHolding = false; hideTask?.cancel(); subtitlePresentationTask?.cancel()
        let videoID = current.id
        subtitlePresentationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, current.id == videoID else { return }
            presentNavigation()
        }
    }
    private func presentDualAnglePicker() {
        guard !dualAngleCandidates.isEmpty else { scheduleHide(); return }
        quickMenuHolding = false; hideTask?.cancel(); playback.cancelWarmup()
        dualAngleWasPlaying = playback.isPlaybackRequested
        playback.pause()
        dualAnglePickerOpen = true
    }
    private func finishDualAnglePicker() {
        if let pair = pendingDualAnglePair {
            pendingDualAnglePair = nil
            dualAnglePair = pair
            return
        }
        if dualAngleWasPlaying { playback.play() }
        dualAngleWasPlaying = false
        scheduleHide()
    }
    private var dualAnglePickerSheet: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "video.fill").foregroundStyle(ZoetTheme.mint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前主视角").font(.caption).foregroundStyle(.secondary)
                            Text(current.title).font(.subheadline.weight(.medium)).lineLimit(2)
                        }
                    }
                }
                Section("选择第二机位") {
                    ForEach(dualAngleCandidates) { candidate in
                        Button {
                            if let pair = DualAnglePair([current, candidate], server: currentServer) {
                                pendingDualAnglePair = pair
                                dualAnglePickerOpen = false
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "rectangle.split.2x1").foregroundStyle(ZoetTheme.accent)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(candidate.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                                    if candidate.duration > 0 {
                                        Text(candidate.duration.mediaTime).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("player.dualAngle.pick." + candidate.id)
                    }
                }
            }
            .navigationTitle("双视角同屏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dualAnglePickerOpen = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
    private func presentClip() {
        guard let position = playback.navigationPosition, let resource = playback.resource else { return }
        clipWasPlaying = playback.isPlaybackRequested; playback.pause(); hideTask?.cancel(); clipPreparing = true
        Task { @MainActor in
            defer { clipPreparing = false }
            do {
                let reference = try await MomentResolver.reference(video: current, library: library, resource: resource)
                let video = try MomentResolver.storedVideo(current, library: library)
                guard !Task.isCancelled, playback.current?.id == video.id else { return }
                let start = min(position, max(0, playback.duration - 0.5))
                clipDraft = MediaClip(moment: MediaMoment(video: video, reference: reference, position: start, duration: playback.duration, name: ""), end: min(playback.duration, start + 15))
            } catch { clipError = error.localizedDescription; if clipWasPlaying { playback.play() }; clipWasPlaying = false }
        }
    }
    private func presentNavigation(createMoment: Bool = false) {
        guard let position = playback.navigationPosition, let resource = playback.resource else { return }
        quickMenuHolding = false; hideTask?.cancel(); playback.cancelWarmup()
        navigationWasPlaying = playback.isPlaying; navigationTarget = nil
        playback.pause()
        navigationSelection = VideoNavigationPresentation(video: current, resource: resource, duration: playback.duration, position: position, createMoment: createMoment)
    }
    private func finishNavigation() {
        if let target = navigationTarget { playback.seek(target); playback.play() }
        else if navigationWasPlaying { playback.play() }
        navigationTarget = nil; navigationWasPlaying = false; scheduleHide()
    }
    @ViewBuilder private var rotationPanel: some View {
        if rotationOpen, let target = rotationActiveTarget {
            PlayerRotationControls(target: target, turn: $rotationTurn, save: rotationSave,
                apply: { saveRotation(target) }, restore: { saveRotation(target, restoring: true) }, close: {
                    rotationOpen = false; scheduleHide()
                },leave:exitPlayer)
        }
    }
    private var rotationTarget: PlayerRotationTarget? {
        guard clip == nil, !playback.externalPlaybackActive, !playback.pictureInPicture.active else { return nil }
        let server=library.servers.first { $0.id == current.sourceID }
        if let target=WebDAVRotationTarget(video:current,server:server,playingURL:playback.resource?.url) { return .webDAV(target) }
        if let target=JellyfinRotationTarget(video:current,server:server,resourceURL:playback.resource?.url,mediaSourceID:playback.resource?.mediaSourceID) { return .jellyfin(target) }
        return nil
    }
    private func presentRotation() {
        guard let target=rotationTarget else { return }
        rotationActiveTarget=target
        quickMenuHolding = false; hideTask?.cancel(); playback.cancelWarmup()
        controls = true; rotationOpen = true
    }
    private func saveRotation(_ target: PlayerRotationTarget, restoring: Bool = false) {
        guard !rotationSave.busy else { return }
        rotationContext = RotationPlaybackContext(video: current, filename: target.fileName, position: playback.time,
            wasPlaying: playback.isPlaybackRequested, tracks: playback.tracks, rate: playback.rate,audioID:playback.selectedAudio?.id,subtitleID:playback.selectedSubtitle?.id)
        rotationClosedPlayback = false; rotationSaved = false
        playback.pause()
        let turn = rotationTurn
        rotationTask=Task { @MainActor in
            let willReplace = {
                guard !rotationClosedPlayback else { return }
                playback.pictureInPicture.stop(); playback.close(); rotationClosedPlayback = true
            }
            rotationSaved = restoring
                ? await rotationSave.restore(target, willReplace: willReplace)
                : await rotationSave.save(target, turn: turn, willReplace: willReplace)
            guard !Task.isCancelled else { return };finishRotation()
        }
    }
    private func finishRotation() {
        guard let context = rotationContext else { return }
        let closed = rotationClosedPlayback, saved = rotationSaved
        rotationContext = nil; rotationClosedPlayback = false; rotationSaved = false
        rotationResumeTask?.cancel()
        rotationResumeTask = Task { @MainActor in
            if closed, let server = library.servers.first(where: { $0.id == context.video.sourceID }) {
                await MediaCache.shared.clear(server: server, preservingRotationCovers: true)
                if saved {
                    library.refreshArtworkAfterFileChange()
                    if let id = context.video.remoteID { await library.rotationQueue.refreshItems(server, ids: [id]) }
                }
                if saved, server.kind.isCatalogSource, let id = context.video.remoteID {
                    do { try await MediaClient.shared.refreshAfterFileChange(server: server, itemID: id) }
                    catch { rotationRefreshNotice = "原文件已保存。媒体服务器未接受刷新请求，请在服务器中手动刷新此视频的资料；已有离线副本需重新下载。" }
                }
            }
            guard !Task.isCancelled, current.id == context.video.id else { return }
            if rotationSave.isServerJob,rotationSave.serverHasPending {
                controls=true;return
            }
            if closed {
                if saved { rotationTurn = .original }
                rotationTrackResume=context
                playback.clip = clip; playback.tracks = context.tracks; playback.setRate(context.rate)
                playback.open(context.video, library: library, resumeAt: context.position, autoplay: context.wasPlaying, recordsProgress: recordsProgress)
            } else if context.wasPlaying { playback.play() }
            controls = true; scheduleHide()
        }
    }
    private var settingsPanel: some View {
        NavigationStack {
            Form {
                if supportsControlPanel || rotationTarget != nil || !dualAngleCandidates.isEmpty {
                    Section("画面与机位") {
                        if supportsControlPanel {
                            Button(controlPanelRequested ? "全屏观看" : "打开控制面板", systemImage: controlPanelRequested ? "arrow.up.left.and.arrow.down.right" : "rectangle.trailinghalf.inset.filled") {
                                pendingSettingsAction = .controlPanel; settingsOpen = false
                            }.accessibilityIdentifier("player.layout.toggle")
                        }
                        if rotationTarget != nil {
                            Button("视频方向与保存", systemImage: "rotate.right") { presentRotation(); settingsOpen = false }
                                .accessibilityIdentifier("player.rotation")
                        }
                        if !dualAngleCandidates.isEmpty {
                            Button("双视角同屏（选第二机位）…", systemImage: "rectangle.split.2x1") {
                                pendingSettingsAction = .dualAnglePicker; settingsOpen = false
                            }.accessibilityIdentifier("player.dualAngle.open")
                        }
                    }
                }
                Section("高光与导航") {
                    Button("内容地图与章节", systemImage: "rectangle.split.3x3") { pendingSettingsAction = .navigation; settingsOpen = false }
                        .disabled(playback.navigationPosition == nil).accessibilityIdentifier("player.map.open")
                    Button("收藏精彩片段", systemImage: "scissors") { pendingSettingsAction = .clip; settingsOpen = false }
                        .disabled(playback.navigationPosition == nil || clipPreparing).accessibilityIdentifier("player.clip.create")
                    Button("收藏当前时刻", systemImage: "bookmark") { pendingSettingsAction = .moment; settingsOpen = false }
                        .disabled(playback.navigationPosition == nil).accessibilityIdentifier("player.moment.create")
                    NavigationLink { PlaybackLoopView(playback: playback) } label: { Label("单句重播与 A–B 循环", systemImage: "repeat") }.disabled(clip != nil).accessibilityIdentifier("player.loop.open")
                    HStack(spacing: 12) {
                        Button { pendingSettingsAction = .videoInfo; settingsOpen = false } label: {
                            Label("视频信息", systemImage: "info.circle")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        Divider()
                        Button { pendingSettingsAction = .diagnostic; settingsOpen = false } label: {
                            Label("播放诊断", systemImage: "waveform.path.ecg")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.accessibilityIdentifier("player.diagnostic")
                        Divider()
                        Button { skipSettingsOpen = true } label: {
                            Label("片头片尾", systemImage: "forward.end.alt")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.accessibilityIdentifier("player.skip.settings")
                    }.font(.footnote.weight(.medium))
                }
                if playback.canPlayOnline || playback.showsOriginalTransport || playback.originalTransportActive {
                    Section("在线播放") {
                        if playback.canPlayOnline {
                            Button("在线播放", systemImage: "network") { playback.playOnline(); settingsOpen = false }
                                .accessibilityIdentifier("player.online")
                            Text("保留离线文件，使用服务器播放。").font(.caption).foregroundStyle(.secondary)
                        }
                        if playback.showsOriginalTransport {
                            Button(playback.originalTransportTitle, systemImage: "arrow.triangle.2.circlepath") { playback.tryOriginalTransport(); settingsOpen = false }
                                .accessibilityIdentifier("player.transport.original")
                                .disabled(!playback.canTryOriginalTransport)
                            Text(playback.originalTransportDetail).font(.caption).foregroundStyle(.secondary)
                        } else if playback.originalTransportActive {
                            Label("原画兼容已开启", systemImage: "checkmark.circle")
                                .foregroundStyle(ZoetTheme.accent)
                                .accessibilityIdentifier("player.transport.active")
                        }
                    }
                }
                Section("播放调整") {
                    Menu { speedMenuItems } label: {
                        PlayerSettingsLabel(title: "播放速度", symbol: "speedometer", value: "\(playback.rate.formatted())×")
                    }.accessibilityIdentifier("player.speed.menu")
                    Menu { audioMenuItems } label: {
                        PlayerSettingsLabel(title: "音轨", symbol: "waveform", value: playback.audioMenuValue)
                    }.accessibilityIdentifier("player.audio.menu").disabled(!playback.hasAudioOptions)
                    Menu { subtitleMenuItems } label: {
                        PlayerSettingsLabel(title: "字幕", symbol: "captions.bubble", value: subtitleMenuValue)
                    }.accessibilityIdentifier("player.subtitle.menu")
                    Menu { sleepTimerMenuItems } label: {
                        PlayerSettingsLabel(title: "睡眠定时", symbol: "moon.zzz", value: sleepTimer.badgeTitle(at: sleepTimerTick) ?? "关闭")
                    }.accessibilityIdentifier("player.sleepTimer")
                    if playback.engineDescriptor.capabilities.contains(.aspectFill) {
                        Button {
                            filled.toggle()
                            aspectOverride = filled ? .fill : .fit
                        } label: {
                            PlayerSettingsLabel(title: filled ? "完整显示画面" : "填满屏幕", symbol: "arrow.up.left.and.arrow.down.right", value: filled ? "已填满" : "适应")
                        }
                    }
                    if !isCinema && !channelMode {
                        Menu {
                            ForEach(PlaybackMode.allCases) { mode in
                                Button { changeMode(mode) } label: {
                                    Label(mode.title + (queue.mode == mode ? " ✓" : ""), systemImage: mode.symbol)
                                }
                            }
                        } label: {
                            PlayerSettingsLabel(title: "播放顺序", symbol: queue.mode.symbol, value: queue.mode.title)
                        }
                    }
                }
                Section {
                    Menu {
                        ForEach(AudioEnhancementMode.allCases) { mode in
                            Button {
                                playback.setAudioEnhancement(mode)
                                showHUD(mode == .standard ? "已恢复标准原声" : "已开启" + mode.title)
                            } label: {
                                Text(mode.title + (playback.audioEnhancement == mode ? " ✓" : ""))
                            }
                        }
                    } label: {
                        PlayerSettingsLabel(title: "声音增强", symbol: "ear.and.waveform", value: playback.audioEnhancement.title)
                    }.accessibilityIdentifier("player.audioEnhancement")
                    if playback.audioEnhancement != .standard {
                        Text(playback.audioEnhancement.subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                    if playback.engineDescriptor.id == .avPlayer {
                        Toggle("空间音频（AirPods 环绕）", isOn: Binding(
                            get: { playback.spatialAudioEnabled },
                            set: { playback.setSpatialAudio($0) }
                        ))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("音频输出") {
                            Text("\(playback.currentAudioRouteName) · \(playback.currentAudioLatencyMs) ms")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                        if playback.engineDescriptor.id == .vlc {
                            HStack(spacing: 8) {
                                Stepper(
                                    String(format: "音频延迟：%+.2f 秒", playback.audioDelaySeconds),
                                    value: Binding(
                                        get: { playback.audioDelaySeconds },
                                        set: { playback.setAudioDelay($0) }
                                    ),
                                    in: -2.0...2.0,
                                    step: 0.05
                                ).monospacedDigit()
                                if abs(playback.audioDelaySeconds) >= 0.01 {
                                    Button("归零") { playback.setAudioDelay(0) }
                                        .font(.caption.weight(.semibold))
                                        .buttonStyle(.bordered)
                                }
                            }
                            Text("延迟微调会按当前输出设备名称自动记忆。").font(.caption).foregroundStyle(.secondary)
                        } else if playback.canSwitchEngine {
                            Text("系统播放会自动补偿蓝牙延迟；如需手动偏移音轨，可切换至兼容播放。").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Menu {
                        ForEach(VideoAspectOverride.allCases) { mode in
                            Button {
                                aspectOverride = mode
                                filled = (mode == .fill)
                                showHUD("画面比例：" + mode.title)
                            } label: {
                                Text(mode.title + (aspectOverride == mode ? " ✓" : ""))
                            }
                        }
                    } label: {
                        PlayerSettingsLabel(title: "画面比例", symbol: "aspectratio", value: aspectOverride.title)
                    }.accessibilityIdentifier("player.aspectRatio")
                    DisclosureGroup("画面色彩微调", isExpanded: $colorAdjustExpanded) {
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text("亮度").font(.caption)
                                    Spacer()
                                    Text(String(format: "%+.0f%%", playback.pictureAdjustment.brightness * 100))
                                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                }
                                Slider(value: Binding(
                                    get: { playback.pictureAdjustment.brightness },
                                    set: { var adj = playback.pictureAdjustment; adj.brightness = $0; playback.setPictureAdjustment(adj) }
                                ), in: -0.30...0.30, step: 0.02)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text("对比度").font(.caption)
                                    Spacer()
                                    Text(String(format: "%.0f%%", playback.pictureAdjustment.contrast * 100))
                                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                }
                                Slider(value: Binding(
                                    get: { playback.pictureAdjustment.contrast },
                                    set: { var adj = playback.pictureAdjustment; adj.contrast = $0; playback.setPictureAdjustment(adj) }
                                ), in: 0.70...1.30, step: 0.02)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text("饱和度").font(.caption)
                                    Spacer()
                                    Text(String(format: "%.0f%%", playback.pictureAdjustment.saturation * 100))
                                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                }
                                Slider(value: Binding(
                                    get: { playback.pictureAdjustment.saturation },
                                    set: { var adj = playback.pictureAdjustment; adj.saturation = $0; playback.setPictureAdjustment(adj) }
                                ), in: 0.50...1.50, step: 0.05)
                            }
                            Button("恢复默认色彩") {
                                playback.setPictureAdjustment(.identity)
                                showHUD("已恢复默认色彩（HDR 直通）")
                            }
                            .disabled(playback.pictureAdjustment.isIdentity)
                            .font(.subheadline)
                            Text("默认直通以保留原生 HDR / 杜比视界显示；调节色彩时将按需启用滤镜。").font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
                    }
                } header: { Text("音画增强") }
                if playback.canSwitchEngine {
                    Section {
                        Button("系统播放" + (playback.engineDescriptor.id == .avPlayer ? " ✓" : "")) { playback.switchEngine(to: .avPlayer) }
                            .accessibilityIdentifier("player.engine.native")
                        Button("兼容播放" + (playback.engineDescriptor.id == .vlc ? " ✓" : "")) { playback.switchEngine(to: .vlc) }
                            .accessibilityIdentifier("player.engine.compatibility")
                    } header: { Text(playback.resource?.webDAV == true ? "WebDAV 播放器" : "本地播放器") } footer: {
                        Text(playback.resource?.webDAV == true ? "切换后保留当前位置与播放状态，仅对当前视频生效。" : "切换后保留当前位置，选择会用于接下来的本地视频。")
                    }
                }
                if playback.engineDescriptor.capabilities.contains(.pictureInPicture) || playback.engineDescriptor.capabilities.contains(.externalPlayback) {
                    Section("播放设备") {
                        if playback.engineDescriptor.capabilities.contains(.pictureInPicture) {
                            Button(playback.pictureInPicture.active ? "收起画中画" : "画中画播放", systemImage: "pip") { playback.pictureInPicture.toggle(); if playback.pictureInPicture.possible { settingsOpen = false } }
                                .disabled(!playback.pictureInPicture.possible || playback.pictureInPicture.starting || rotationTurn != .original)
                                .accessibilityIdentifier("player.pip")
                            Text("切换到其他 App 后继续观看。在 Duo 上，可将系统画中画固定到顶部，让另一 App 使用下方空间。")
                                .font(.caption).foregroundStyle(.secondary)
                            if !playback.pictureInPicture.supported { Text("当前设备不支持系统画中画。").font(.caption).foregroundStyle(.secondary) }
                            if let message = playback.pictureInPicture.message { Text(message).font(.caption).foregroundStyle(.secondary) }
                        }
                        if playback.engineDescriptor.capabilities.contains(.externalPlayback) {
                            HStack {
                                Label("AirPlay 播放设备", systemImage: "airplay.video")
                                Spacer()
                                AirPlayControl().frame(width: 44, height: 44).disabled(rotationTurn != .original)
                            }
                        }
                    }
                }
                Section("外部字幕") {
                    Button("字幕控制与双字幕…") { pendingSettingsAction = .subtitleControls; settingsOpen = false }.accessibilityIdentifier("player.settings.subtitleControls")
                    Button("导入 SRT／VTT／ASS／SSA 字幕", systemImage: "doc.badge.plus") { pendingSettingsAction = .subtitleImport; settingsOpen = false }
                    if subtitles.discovering { ProgressView("正在匹配同目录字幕…") }
                    if subtitles.reading { ProgressView("正在读取字幕…") }
                    if let name = subtitles.activeName { Text(name).font(.caption).textSelection(.enabled).accessibilityIdentifier("player.subtitle.filename") }
                    if !subtitles.cues.isEmpty || subtitles.hasASS {
                        Stepper("字幕延迟：\(subtitles.delay, specifier: "%.1f") 秒", value: Binding(get: { subtitles.delay }, set: { subtitles.setDelay($0) }), in: -30...30, step: 0.5)
                            .accessibilityIdentifier("player.subtitle.delay")
                        if !subtitles.hasASS { Stepper("字幕底部距离：\(Int(subtitleBottom))%", value: $subtitleBottom, in: 5...35, step: 2) }
                        Button("关闭全部字幕") { playback.closeExternalSubtitles() }
                        Text("外部字幕显示在本机画面中，画中画与 AirPlay 不包含此字幕。").font(.caption).foregroundStyle(.secondary)
                    }
                    if subtitles.hasMemory { Button("清除此视频的字幕记忆") { subtitles.forget() }.accessibilityIdentifier("player.subtitle.forget") }
                    if let message = subtitles.message { Text(message).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("player.subtitle.message") }
                }
                Section("收藏与同步") {
                    Button(library.favorites.contains(current.id) ? "取消收藏" : "收藏视频", systemImage: library.favorites.contains(current.id) ? "heart.fill" : "heart") { library.toggleFavorite(current); settingsOpen = false }
                    if playback.syncError != nil { Button("重试同步进度") { playback.save(); playback.report("Progress") } }
                }
            }
            .font(ZoetTheme.Typography.body)
            .buttonStyle(.plain)
            .tint(ZoetTheme.accent)
            .accessibilityIdentifier("player.settings.list")
            .navigationDestination(isPresented: $skipSettingsOpen) {
                PlaybackSkipSettings(session: playback.skips, duration: playback.duration, position: playback.time)
            }
            .navigationTitle("播放设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button("完成") { settingsOpen = false }.accessibilityIdentifier("player.settings.done")
            } }
        }
        .presentationDetents(skipSettingsOpen ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
    private var subtitleSelectionTitle: String {
        if let index = playback.serverSubtitlePendingIndex {
            return "正在读取字幕 #\(index)" + (playback.pendingPGSStatus.map { " · " + $0 } ?? "…")
        }
        if !playback.secondarySubtitles.cues.isEmpty { return subtitles.cues.isEmpty ? "第二字幕" : "双字幕" }
        if let stream = playback.selectedServerSubtitle { return TrackDisplay.summary(stream) + " · #\(stream.Index)" }
        if let name = subtitles.activeName ?? playback.selectedSubtitle?.displayName { return name }
        if let index = playback.failedServerSubtitleIndex { return "字幕 #\(index) 读取失败" }
        return "关闭"
    }
    private var subtitleMenuValue: String {
        playback.serverSubtitleOptions.isEmpty ? subtitleSelectionTitle : subtitleSelectionTitle + " · \(playback.serverSubtitleOptions.count) 条可选"
    }
    @ViewBuilder private var speedMenuItems: some View {
        ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
            Button("\(rate.formatted())×" + (playback.rate == Float(rate) ? " ✓" : "")) { playback.setRate(Float(rate)); scheduleHideAfterInteraction() }
        }
    }
    @ViewBuilder private var sleepTimerMenuItems: some View {
        ForEach(SleepTimerOption.presets) { option in
            Button(option.title + (sleepTimer.option == option ? " ✓" : "")) {
                setSleepTimer(option)
            }
        }
    }
    private func setSleepTimer(_ option: SleepTimerOption) {
        let now = Date()
        sleepTimer.configure(option, now: now)
        sleepTimerTick = now
        switch option {
        case .off: showHUD("已关闭睡眠定时")
        case .endOfCurrent: showHUD("将在播完当前视频后暂停")
        case .minutes(let minutes): showHUD("睡眠定时：\(minutes) 分钟后暂停")
        }
        scheduleHideAfterInteraction()
    }
    @ViewBuilder private var audioMenuItems: some View {
        if !playback.serverAudioOptions.isEmpty {
            Section("服务器音轨 · \(playback.serverAudioOptions.count)") {
                ForEach(playback.serverAudioOptions) { stream in
                    Button(stream.label + " · #\(stream.Index)" + (playback.selectedServerAudioIndex == stream.Index ? " ✓" : "")) {
                        playback.chooseServerAudio(stream); scheduleHideAfterInteraction()
                    }.disabled(playback.pictureInPicture.active).accessibilityIdentifier("player.audio.server.\(stream.Index)")
                }
            }
            if playback.pictureInPicture.active { Text("请先关闭画中画，再切换音轨") }
        } else {
            ForEach(playback.audioOptions) { option in
                Button(option.displayName + (playback.selectedAudio == option ? " ✓" : "")) { playback.selectAudio(option); scheduleHideAfterInteraction() }
                    .accessibilityIdentifier("player.audio." + option.id)
            }
            if playback.audioOptions.isEmpty { Text("当前流没有可选音轨") }
        }
    }
    private func serverSubtitleLabel(_ stream: CatalogItem.Stream) -> String {
        let index = stream.Index
        let name = TrackDisplay.summary(stream) + " · #\(index)"
        if playback.serverSubtitlePendingIndex == index {
            return (playback.pendingPGSStatus ?? "读取中") + " · " + name
        }
        if playback.failedServerSubtitleIndex == index { return "重试 · " + name }
        return name + (playback.selectedServerSubtitleIndex == index ? " ✓" : "")
    }
    @ViewBuilder private var subtitleMenuItems: some View {
        Button("关闭字幕" + (playback.subtitlesAreOff ? " ✓" : "")) { playback.closeExternalSubtitles(); scheduleHideAfterInteraction() }
            .accessibilityIdentifier("player.subtitle.off")
        if !playback.serverSubtitleOptions.isEmpty {
            Section("服务器字幕 · \(playback.serverSubtitleOptions.count)") {
                ForEach(playback.serverSubtitleOptions) { stream in
                    Button(serverSubtitleLabel(stream)) {
                        playback.chooseServerSubtitle(stream)
                        if playback.serverSubtitlePendingIndex == stream.Index {
                            showHUD("正在读取 " + TrackDisplay.summary(stream))
                        }
                        scheduleHideAfterInteraction()
                    }.disabled(playback.pictureInPicture.active || playback.serverSubtitlePendingIndex == stream.Index)
                        .accessibilityIdentifier("player.subtitle.server.\(stream.Index)")
                }
            }
        } else {
            ForEach(playback.subtitleOptions) { option in
                Button(option.displayName + (playback.selectedSubtitle == option && !subtitles.hasASS && subtitles.cues.isEmpty ? " ✓" : "")) { playback.chooseEmbeddedSubtitle(option); scheduleHideAfterInteraction() }
                    .accessibilityIdentifier("player.subtitle." + option.id)
            }
            if playback.subtitleOptions.isEmpty { Text("当前流没有内嵌字幕") }
        }
        if playback.serverSubtitlePendingIndex != nil, playback.pendingPGSStatus == nil { Text("正在读取所选字幕…") }
        if let message = subtitles.message { Text(message) }
        if let saved = subtitles.importedCopy {
            Button("已导入：" + saved.name + (subtitles.choice == saved.choice ? " ✓" : "")) { subtitles.useImportedCopy(); scheduleHideAfterInteraction() }
                .accessibilityIdentifier("player.subtitle.imported")
        }
        if !subtitles.candidates.isEmpty {
            Section("同目录字幕") {
                ForEach(subtitles.candidates) { candidate in
                    Button(candidate.name + (subtitles.activeName == candidate.name ? " ✓" : "")) { subtitles.choose(candidate); scheduleHideAfterInteraction() }
                        .accessibilityIdentifier("player.subtitle.sidecar." + candidate.name)
                }
            }
        }
        if subtitles.discovering { Text("正在匹配同目录字幕…") }
        if subtitles.hasMemory || playback.secondarySubtitles.hasMemory { Button("清除此视频的字幕记忆") { playback.forgetSubtitles(); scheduleHideAfterInteraction() }.accessibilityIdentifier("player.subtitle.forget") }
        Divider()
        Menu("简繁转换 · \(subtitleScriptMode.shortTitle)") {
            ForEach(SubtitleScriptMode.allCases) { mode in
                Button(mode.title + (subtitleScriptMode == mode ? " ✓" : "")) {
                    changeSubtitleScriptMode(mode)
                }
            }
        }.accessibilityIdentifier("player.subtitle.scriptMode")
        Button("在线搜索字幕…") { presentOnlineSubtitleSearch() }
            .accessibilityIdentifier("player.subtitle.onlineSearch")
        Button("字幕全文与单句重播…") { presentTranscript() }
            .accessibilityIdentifier("player.subtitle.transcript")
        if clip == nil {
            Button("单句重播与 A–B 循环…") { presentLoop() }
                .accessibilityIdentifier("player.subtitle.loop")
        }
        Button("字幕控制与双字幕…") { presentSubtitleControls() }
            .accessibilityIdentifier("player.subtitle.controls")
        Button("导入 SRT／VTT／ASS／SSA 字幕") {
            quickMenuHolding = false; hideTask?.cancel()
            if settingsOpen { pendingSettingsAction = .subtitleImport; settingsOpen = false }
            else { beginSubtitleImport() }
        }
    }
    private func changeSubtitleScriptMode(_ mode: SubtitleScriptMode) {
        subtitleScriptModeRaw = mode.rawValue
        PlaybackPreferences.subtitleScriptMode = mode
        playback.subtitles.applyScriptMode(mode)
        playback.secondarySubtitles.applyScriptMode(mode)
        showHUD("字幕简繁：" + mode.title)
        scheduleHideAfterInteraction()
    }
    private func presentOnlineSubtitleSearch() {
        quickMenuHolding = false; hideTask?.cancel(); subtitlePresentationTask?.cancel()
        if settingsOpen { pendingSettingsAction = .onlineSubtitle; settingsOpen = false; return }
        let videoID = current.id
        subtitlePresentationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, current.id == videoID else { return }
            onlineSubtitleOpen = true
        }
    }
    private func presentTranscript() {
        quickMenuHolding = false; hideTask?.cancel(); subtitlePresentationTask?.cancel()
        if settingsOpen { pendingSettingsAction = .transcript; settingsOpen = false; return }
        let videoID = current.id
        subtitlePresentationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, current.id == videoID else { return }
            transcriptOpen = true
        }
    }
    private func presentLoop() {
        guard clip == nil else { return }
        quickMenuHolding = false; hideTask?.cancel(); subtitlePresentationTask?.cancel()
        if settingsOpen { pendingSettingsAction = .loop; settingsOpen = false; return }
        let videoID = current.id
        subtitlePresentationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, current.id == videoID else { return }
            loopOpen = true
        }
    }
    private func presentSubtitleControls() {
        quickMenuHolding = false; hideTask?.cancel(); subtitlePresentationTask?.cancel()
        if settingsOpen { pendingSettingsAction = .subtitleControls; settingsOpen = false; return }
        let videoID = current.id
        subtitlePresentationTask = Task { @MainActor in
            // Let the native menu dismiss before presenting another controller.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, current.id == videoID else { return }
            subtitleControlsOpen = true
        }
    }
    private func finishSubtitleImport() {
        subtitleImportVideoID = nil; controls = true
        if subtitleImportReturnsToControls { presentSubtitleControls() } else { settingsOpen = true }
        subtitleImportReturnsToControls = false
    }
    private func beginSubtitleImport(_ lane: SubtitleLane = .primary, returnToControls: Bool = false) { subtitleImportReturnsToControls = returnToControls; subtitleImportLane = lane; subtitleImportVideoID = current.id; importingSubtitle = true }
    private var sourceVideoStream: CatalogItem.Stream? {
        playback.resource?.videoStream ?? selectedMediaSource?.MediaStreams?.first { $0.Type == "Video" }
    }
    private var videoInfoPanel: some View {
        NavigationStack {
            Form {
                Section("媒体") {
                    Text(current.title).font(ZoetTheme.Typography.itemTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    LabeledContent("时长", value: playback.duration.mediaTime)
                    if let source = library.servers.first(where: { $0.id == current.sourceID }) {
                        LabeledContent("来源", value: source.name)
                    }
                    if let type = current.mediaType {
                        LabeledContent("类型", value: type == "Movie" ? "电影" : type == "Episode" ? "剧集" : type == "MusicVideo" ? "音乐视频" : "视频")
                    }
                    if isEpisode, !episodePosition.isEmpty { LabeledContent("集数", value: episodePosition) }
                    if let year = videoDetail?.ProductionYear { LabeledContent("年份", value: String(year)) }
                    if let rating = videoDetail?.OfficialRating { LabeledContent("分级", value: rating) }
                    if let rating = videoDetail?.CommunityRating { LabeledContent("评分", value: String(format: "%.1f / 10", rating)) }
                    if let genres = videoDetail?.Genres, !genres.isEmpty { LabeledContent("分类", value: genres.joined(separator: "、")) }
                }
                Section("视频规格") {
                    if let codec = sourceVideoStream?.Codec ?? playback.diagnostic.videoCodec ?? playback.localInspection?.videoCodec {
                        LabeledContent("视频编码", value: codec.uppercased())
                    }
                    if let width = sourceVideoStream?.Width ?? playback.diagnostic.width,
                       let height = sourceVideoStream?.Height ?? playback.diagnostic.height {
                        LabeledContent("原始尺寸", value: "\(width) × \(height)")
                    }
                    if let frameRate = sourceVideoStream?.AverageFrameRate ?? sourceVideoStream?.RealFrameRate ?? playback.diagnostic.sourceFrameRate, frameRate > 0 {
                        LabeledContent("帧率", value: frameRate.formatted(.number.precision(.fractionLength(0...3))) + " fps")
                    }
                    if let profile = sourceVideoStream?.Profile ?? playback.diagnostic.profile { LabeledContent("编码规格", value: profile) }
                    if let range = sourceVideoStream?.VideoRangeType ?? playback.diagnostic.videoRangeType { LabeledContent("动态范围", value: range) }
                    if let bits = sourceVideoStream?.BitDepth ?? playback.diagnostic.bitDepth { LabeledContent("位深", value: "\(bits) bit") }
                    if let bitrate = playback.diagnostic.sourceBitrate ?? sourceVideoStream?.BitRate, bitrate > 0 {
                        LabeledContent(playback.diagnostic.sourceBitrate == nil ? "视频码率" : "来源总码率", value: MediaInfoFormatting.bitrate(Double(bitrate)))
                    }
                }
                PlayerPlaybackStatusSection(playback: playback)
                if let source = selectedMediaSource {
                    let streams = source.MediaStreams ?? []
                    if streams.contains(where: { $0.Type == "Audio" }) {
                        Section("声音") { ForEach(streams.filter { $0.Type == "Audio" }) { stream in PlayerStreamInfoRow(stream: stream) } }
                    }
                    if streams.contains(where: { $0.Type == "Subtitle" }) {
                        Section("字幕") { ForEach(streams.filter { $0.Type == "Subtitle" }) { stream in PlayerStreamInfoRow(stream: stream) } }
                    }
                }
                Section("文件") {
                    if let container = selectedMediaSource?.Container {
                        LabeledContent("封装", value: container.uppercased()).accessibilityIdentifier("player.info.container")
                    } else if let report = playback.localInspection {
                        LabeledContent("封装", value: report.container.title).accessibilityIdentifier("player.info.container")
                    }
                    if let size = selectedMediaSource?.Size { LabeledContent("大小", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
                    if let path = filePath {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(playback.resource?.url.isFileURL == true ? "本机文件路径" : "文件路径")
                                Spacer()
                                Button(pathCopied ? "已复制" : "复制路径", systemImage: pathCopied ? "checkmark" : "doc.on.doc") {
                                    UIPasteboard.general.string = path; pathCopied = true
                                }
                                .font(.caption)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("player.info.copyPath")
                            }
                            Text(path)
                                .font(ZoetTheme.Typography.technical)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("player.info.path")
                        }
                    } else { LabeledContent("文件路径", value: "服务器未提供") }
                }
                if let report = playback.localInspection {
                    Section("本机格式检查") {
                        if !report.audioCodecs.isEmpty { LabeledContent("音频编码", value: report.audioCodecs.joined(separator: " / ")) }
                        if let count = report.videoTracks { LabeledContent("视频轨道", value: String(count)) }
                        if let count = report.audioTracks { LabeledContent("音频轨道", value: String(count)) }
                        if let count = report.subtitleTracks { LabeledContent("字幕轨道", value: String(count)) }
                        Text(playback.engineDescriptor.id == .avPlayer ? report.summary : "以实际播放结果为准")
                            .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("player.info.formatCheck")
                    }
                }
            }
            .font(ZoetTheme.Typography.secondary)
            .environment(\.defaultMinListRowHeight, 32)
            .accessibilityIdentifier("player.info.list")
            .navigationTitle("视频信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { videoInfoOpen = false } } }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
    private func bottomControls(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 0 : 5) {
            Group {
                if let clip {
                    Text("片段 " + clip.moment.position.mediaTime + "–" + clip.end.mediaTime).font(.caption).monospacedDigit().foregroundStyle(.white.opacity(0.75)).accessibilityIdentifier("clip.range")
                }
                if !compact && clip == nil {
                    PlayerNowPlaying(video: current, episodeDetail: isEpisode ? playerIdentityDetail : nil,
                                     next: queue.canGoForward ? queue.ordered[queue.index + 1] : nil,
                                     openQueue: openQueue,
                                     badges: playback.mediaSpecBadges)
                }
                if queueLoadError {
                    Button(action: requestExpansion) {
                        Label(isEpisode ? "剧集列表加载失败，重试" : "剩余视频加载失败，重试", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.medium)).foregroundStyle(.orange)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(.black.opacity(0.60), in: .capsule)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("player.retryQueue")
                }
                PlayerLoopStatus(playback: playback)
            }
            .opacity(scrub.owner == nil ? 1 : 0)
            .allowsHitTesting(scrub.owner == nil)
            PlayerTimeline(playback: playback, scrub: scrub,
                           onScrubStart: { quickMenuHolding = false; hideTask?.cancel() }, onScrubEnd: scheduleHideAfterInteraction,
                           moments: currentVideoMomentOffsets)
            if compact && !dynamicTypeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        transportControls(compact: true)
                        playbackActions(compact: true)
                    }
                    VStack(spacing: 0) {
                        transportControls(compact: true).frame(maxWidth: .infinity)
                        playbackActions(compact: true)
                    }
                }
            } else {
                transportControls(compact: compact).frame(maxWidth: .infinity)
                if dynamicTypeSize.isAccessibilitySize {
                    ScrollView(.horizontal, showsIndicators: false) {
                        playbackActions(compact: compact).fixedSize(horizontal: true, vertical: false)
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        playbackActions(compact: false)
                        ScrollView(.horizontal, showsIndicators: false) {
                            playbackActions(compact: false).fixedSize(horizontal: true, vertical: false)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .clipShape(Capsule())
                    }
                }
            }
            if let notice = playback.playbackNotice { Text(notice).font(.caption2).foregroundStyle(ZoetTheme.accent).lineLimit(2) }
            if let warning = playback.syncError { Text(warning).font(.caption2).foregroundStyle(.orange).lineLimit(2) }
        }.background {
            GeometryReader { proxy in Color.clear.preference(key: PlayerControlsHeightKey.self, value: proxy.size.height) }
                .allowsHitTesting(false)
        }
    }
    private func requestExpansion() {
        guard clip == nil, current.offlineOnly != true, !channelMode,
              loadFullQueue != nil || (isEpisode && queue.source.count == 1) else { return }
        expansion.request(frameReady: playback.frameReady)
    }
    private func expandQueue() async {
        do {
            let complete: [Video]
            if let loadFullQueue { complete = try await loadFullQueue() }
            else {
                guard let server = library.servers.first(where: { $0.id == current.sourceID }),
                      server.kind.isCatalogSource, let id = current.remoteID else {
                    throw MediaError.message("无法读取此剧集的选集列表。")
                }
                var seriesID = current.seriesID
                if seriesID == nil { seriesID = try await MediaClient.shared.catalogDetail(server: server, id: id).SeriesId }
                guard let seriesID else { throw MediaError.message("服务器没有提供此剧集所属节目的信息。") }
                let episodes = try await MediaClient.shared.catalogItems(server: server, parentID: seriesID, type: "Episode")
                complete = episodes.map { $0.video(server: server) }
            }
            try Task.checkCancellation()
            if isEpisode { library.rememberEpisodes(complete) }
            let regular = isEpisode ? complete.filter { current.seasonNumber == 0 ? $0.seasonNumber == 0 : $0.seasonNumber != 0 } : complete
            queue.replaceVideos(regular)
            library.remember(complete)
            if expansion.finish(currentID: current.id), !playback.isPlaybackRequested {
                advance(1, automatic: true)
            }
        } catch {
            if !Task.isCancelled { expansion.fail() }
        }
    }
    private var playerIdentityDetail:String {
        if clip != nil { return clipPosition }
        var values:[String]=[]
        if let episode=RecommendationMediaIdentity(current).episode { values.append(episode) }
        if queue.ordered.count>1 { values.append("\(queue.index+1) / \(queue.ordered.count)") }
        else if values.isEmpty,current.duration>0 { values.append(current.duration.mediaTime) }
        if queueLoading { values.append(isEpisode ? "正在加载剧集":"正在补全目录") }
        return values.joined(separator:" · ")
    }
    private var showsQueueTransport:Bool {
        clip != nil ? (clipCanGoBack || clipCanGoForward) : (queue.source.count>1 || isEpisode || channelMode || loadFullQueue != nil)
    }
    private func transportControls(compact: Bool) -> some View {
        let interval = PlaybackPreferences.seekInterval
        let seconds = [5.0, 10, 15, 30].contains(interval) ? ".\(Int(interval))" : ""
        return HStack(spacing: compact ? 4 : 12) {
            if showsQueueTransport { RoundControl(symbol: "backward.end.fill", label: clip != nil ? "上一个片段" : !channelMode && isEpisode ? "上一集" : "上一个视频", bare: true) { ZoetHaptics.tap(); move(-1) }
                .disabled(clip != nil ? !clipCanGoBack : !queue.canGoBack).opacity((clip != nil ? clipCanGoBack : queue.canGoBack) ? 1 : 0.3) }
            RoundControl(symbol: "gobackward" + seconds, label: "快退 \(Int(PlaybackPreferences.seekInterval)) 秒", bare: true) { ZoetHaptics.tap(); playback.seek(playback.time - PlaybackPreferences.seekInterval); scheduleHideAfterInteraction() }
            RoundControl(symbol: playback.isPlaybackRequested ? "pause.fill" : "play.fill", label: playback.isPlaybackRequested ? "暂停" : "播放", prominent: true, compact: compact) { ZoetHaptics.tap(); playback.toggle(); scheduleHideAfterInteraction() }
                .accessibilityIdentifier(clip != nil ? "clip.toggle" : "player.toggle")
            RoundControl(symbol: "goforward" + seconds, label: "快进 \(Int(PlaybackPreferences.seekInterval)) 秒", bare: true) { ZoetHaptics.tap(); playback.seek(playback.time + PlaybackPreferences.seekInterval); scheduleHideAfterInteraction() }
            if showsQueueTransport { RoundControl(symbol: "forward.end.fill", label: clip != nil ? "下一个片段" : !channelMode && isEpisode ? "下一集" : "下一个视频", bare: true) { ZoetHaptics.tap(); move(1) }
                .disabled(clip != nil ? !clipCanGoForward : !queue.canGoForward).opacity((clip != nil ? clipCanGoForward : queue.canGoForward) ? 1 : 0.3) }
        }
    }
    private func playbackActions(compact: Bool) -> some View {
        HStack(spacing: compact ? 4 : 8) {
            if clip != nil, onFullVideo != nil {
                Button { playback.pause(); onFullVideo?(playback.time) } label: {
                    PlayerQuickActionLabel(title: "观看完整视频", symbol: "play.rectangle")
                }.accessibilityIdentifier("clip.fullVideo")
            } else if isEpisode {
                Button { quickMenuHolding = false; hideTask?.cancel(); episodesOpen = true } label: {
                    PlayerQuickActionLabel(title: "选集", symbol: "list.bullet.rectangle")
                }.accessibilityIdentifier("player.episodes")
            } else if canShuffle {
                Button { changeMode(queue.mode == .sequential ? .random : .sequential) } label: {
                    PlayerQuickActionLabel(title: queue.mode == .random ? "随机" : "顺序", symbol: queue.mode.symbol)
                }.accessibilityLabel(queue.mode.title).accessibilityIdentifier("player.mode")
            }
            if clip == nil {
                Menu {
                    Button("秒记当前时刻（不中断播放）", systemImage: "bolt.fill") {
                        quickBookmarkMoment()
                    }
                    .disabled(playback.navigationPosition == nil)
                    .accessibilityIdentifier("player.quick.moment")
                    Button("截取精彩片段…", systemImage: "scissors") {
                        presentClip()
                    }
                    .disabled(playback.navigationPosition == nil || clipPreparing)
                    .accessibilityIdentifier("player.quick.clip")
                    Button("画面地图与章节…", systemImage: "rectangle.split.3x3") {
                        presentNavigationFromMenu()
                    }
                    .disabled(playback.navigationPosition == nil)
                    .accessibilityIdentifier("player.quick.map")
                } label: {
                    PlayerQuickActionLabel(title: "高光",
                                           symbol: currentVideoMomentOffsets.isEmpty ? "bookmark" : "bookmark.fill",
                                           active: !currentVideoMomentOffsets.isEmpty)
                }
                .accessibilityLabel("高光")
                .accessibilityIdentifier("player.quick.highlight")
                .simultaneousGesture(TapGesture().onEnded { holdControlsForQuickMenu() })
            }
            Menu { speedMenuItems } label: {
                PlayerQuickActionLabel(title: "\(playback.rate.formatted())×", symbol: "speedometer")
            }.accessibilityLabel("播放速度").accessibilityIdentifier("player.quick.speed")
                .simultaneousGesture(TapGesture().onEnded { holdControlsForQuickMenu() })
            if playback.hasAudioOptions {
                Menu { audioMenuItems } label: {
                    PlayerQuickActionLabel(title: playback.serverAudioOptions.count > 1 ? "音轨 · \(playback.serverAudioOptions.count)" : "音轨", symbol: "waveform")
                }.accessibilityLabel("音轨").accessibilityValue(playback.audioMenuValue)
                    .accessibilityIdentifier("player.quick.audio")
                    .simultaneousGesture(TapGesture().onEnded { holdControlsForQuickMenu() })
            }
            Menu { subtitleMenuItems } label: {
                let pending = playback.serverSubtitlePendingIndex != nil
                let failed = playback.failedServerSubtitleIndex != nil
                let status = pending ? playback.diagnostic.pgsRead?.compactStatus ?? "字幕…" : "字幕"
                PlayerQuickActionLabel(title: status,
                    symbol: pending ? "hourglass" : (failed ? "exclamationmark.bubble" : "captions.bubble"),
                    active: !playback.subtitlesAreOff && (!failed || playback.selectedServerSubtitleIndex != nil))
            }.accessibilityLabel("字幕").accessibilityValue(subtitleMenuValue)
                .accessibilityIdentifier("player.quick.subtitle")
                .simultaneousGesture(TapGesture().onEnded { holdControlsForQuickMenu() })
            Button {
                manuallyRotated = true
                ScreenRotation.toggle(onError: { showHUD($0) })
                scheduleHideAfterInteraction()
            } label: {
                PlayerQuickActionLabel(title: interfaceOrientation.isLandscape ? "竖屏" : "横屏", symbol: "rotate.right")
            }.accessibilityLabel(interfaceOrientation.isLandscape ? "切换竖屏" : "切换横屏").accessibilityIdentifier("player.rotate")
        }
        .buttonStyle(.plain)
        .padding(.vertical, compact ? 1 : 5)
        .padding(.horizontal, compact ? 4 : 8)
        .zoetCinemaGlassPill()
        .shadow(color: .black.opacity(0.32), radius: 12, y: 4)
        .foregroundStyle(.white)
    }
    private func hudSymbol(for text: String) -> String {
        if text.contains("亮度") { return "sun.max.fill" }
        if text.contains("音量") { return "speaker.wave.2.fill" }
        if text.contains("倍速") || text.contains("恢复") { return "forward.fill" }
        if text.contains("快进") { return "goforward" }
        if text.contains("快退") { return "gobackward" }
        if text.contains("时刻") { return "bookmark.fill" }
        if text.contains("睡眠") || text.contains("定时") { return "moon.zzz.fill" }
        if text.contains("防震耳") || text.contains("人声") || text.contains("原声") { return "waveform" }
        if text.contains("锁定") { return "lock.fill" }
        if text.contains("字幕") { return "captions.bubble.fill" }
        if text.contains("比例") || text.contains("色彩") { return "aspectratio.fill" }
        return "sparkles"
    }
    private func changeMode(_ mode: PlaybackMode) {
        guard !channelMode else { return }
        expansion.cancelAdvance()
        queue.setMode(mode); preferredMode = mode
        showHUD(mode.title); scheduleHideAfterInteraction()
    }
    private func move(_ delta: Int) { quickMenuHolding = false; advance(delta, automatic: false) }
    private var episodePosition: String {
        [current.seasonNumber.map { $0 == 0 ? "特别篇" : "第 \($0) 季" }, current.episodeNumber.map { "第 \($0) 集" }]
            .compactMap { $0 }.joined(separator: " · ")
    }
    private func selectVideo(_ id: String) {
        guard !locked, !rotationSave.busy, id != current.id, queue.select(id) else { return }
        expansion.cancelAdvance()
        playCurrent(automatic: false)
    }
    private func advance(_ delta: Int, automatic: Bool) {
        guard !rotationSave.busy else { return }
        guard automatic || !locked else { return }
        if automatic, sleepTimer.consumeEndOfItem() {
            controls = true
            hideTask?.cancel()
            showHUD("已按睡眠定时在播完本片后暂停")
            return
        }
        if clip != nil { if automatic { onClipCompleted?() } else { onClipMove?(delta) }; return }
        if !automatic { expansion.cancelAdvance() }
        guard queue.move(delta) else {
            if automatic && channelMode { onQueueFinished?() }
            if delta > 0 && queueLoadError {
                controls = true
                showHUD("队列加载失败，请重试")
                return
            }
            if delta > 0 && queueLoading {
                if automatic { expansion.reachedEnd(of: current.id) }
                showHUD(isEpisode ? "正在加载下一集…" : "正在加载下一部…")
                return
            }
            if automatic { controls = true }
            showHUD(delta > 0 ? (channelMode ? "频道本次已播完" : isEpisode ? "已经是最后一集" : isCinema ? "已播放完毕" : "本目录已刷完") : (channelMode ? "已经是频道第一条" : isEpisode ? "已经是第一集" : "已经是第一部"))
            return
        }
        playCurrent(automatic: automatic)
    }
    private func playCurrent(automatic: Bool) {
        // Stream indices and source IDs belong to one file, never reuse them for another episode.
        playback.tracks = TrackSelection()
        playback.open(current, library: library, recordsProgress: recordsProgress)
        if !automatic { UISelectionFeedbackGenerator().selectionChanged() }
        hudTask?.cancel()
        hud = nil
        if !controls { showHUD((isEpisode && !episodePosition.isEmpty ? episodePosition : "\(queue.index + 1) / \(queue.ordered.count)") + " · \(current.title)") }
        scheduleHide()
    }
    private func showHUD(_ text: String, persistent: Bool = false) {
        hudTask?.cancel(); hud = text
        guard !persistent else { return }
        hudTask = Task { try? await Task.sleep(for: .seconds(1.2)); if !Task.isCancelled { hud = nil } }
    }
    private func toggleControls() {
        if quickMenuHolding {
            // Dismissing an iPad menu can also deliver its outside tap to the canvas.
            // Keep the shortcuts available for the next choice.
            quickMenuHolding = false
            controls = true
            scheduleHide()
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) { controls.toggle() }
        scheduleHide()
    }
    private func holdControlsForQuickMenu() {
        // Native Menu has no dismissal callback. Keep its owner visible until
        // a selection or the next explicit player interaction, even if the
        // network resumes playback while the menu is still on screen.
        quickMenuHolding = true
        hideTask?.cancel()
    }
    private func scheduleHideAfterInteraction() {
        quickMenuHolding = false
        scheduleHide()
    }
    private func scheduleHide() {
        hideTask?.cancel()
        guard !expandedPlayer, !voiceOverEnabled, !quickMenuHolding, controls, scrub.owner == nil, !settingsOpen, !rotationOpen, !subtitleControlsOpen, !onlineSubtitleOpen, !transcriptOpen, !loopOpen, !dualAnglePickerOpen, dualAnglePair == nil, !diagnosticOpen, !episodesOpen, !queueOpen, !videoInfoOpen, navigationSelection == nil, clipDraft == nil, !clipPreparing else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(PlaybackPreferences.controlsDelay))
            guard !Task.isCancelled, !voiceOverEnabled, !quickMenuHolding, scrub.owner == nil, !settingsOpen, !rotationOpen, !subtitleControlsOpen, !onlineSubtitleOpen, !transcriptOpen, !loopOpen, !dualAnglePickerOpen, dualAnglePair == nil, !diagnosticOpen, !episodesOpen, !queueOpen, !videoInfoOpen, navigationSelection == nil, clipDraft == nil, !clipPreparing, playback.error == nil, playback.isPlaying else { return }
            withAnimation { controls = false }
        }
    }
}

/// Observe the playback clock here so the player menus do not rebuild every tick.
private struct PlayerSkipControls: View {
    var playback: PlaybackController
    var locked: Bool
    var controls: Bool
    var landscape: Bool
    var onInteraction: () -> Void
    static func bottomInset(controls: Bool, landscape: Bool) -> CGFloat { controls ? (landscape ? 152 : 210) : 28 }
    var body: some View {
        if !locked, playback.frameReady, playback.error == nil, let segment = playback.activeSkip {
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    HStack(spacing: 4) {
                        Button {
                            onInteraction(); playback.skip(segment)
                        } label: {
                            Label(segment.kind.title, systemImage: "forward.end").frame(minHeight: 44)
                        }
                            .accessibilityIdentifier("player.skip.action")
                            .disabled(playback.isSeeking)
                        Button {
                            onInteraction(); playback.skips.consume(segment)
                        } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                            .accessibilityLabel("本次不跳过").accessibilityIdentifier("player.skip.dismiss")
                    }.font(.subheadline.weight(.medium)).padding(.leading, 14)
                        .background(.black.opacity(0.8), in: Capsule()).foregroundStyle(.white)
                }
            }.padding(.horizontal, 24).padding(.bottom, Self.bottomInset(controls: controls, landscape: landscape))
        }
    }
}

private struct PlayerQuickActionLabel: View {
    var title: String
    var symbol: String
    var active = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.body.weight(.medium))
            if verticalSizeClass != .compact || dynamicTypeSize.isAccessibilitySize {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 4)
        .accessibilityLabel(title)
        .foregroundStyle(active ? ZoetTheme.mint : .white.opacity(0.92))
        .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? 76 : 44, maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct PlayerSettingsLabel: View {
    var title: String
    var symbol: String
    var value: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.subheadline).foregroundStyle(ZoetTheme.accent).frame(width: 24)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).foregroundStyle(.primary)
                    Text(value).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(title).foregroundStyle(.primary).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 10)
                Text(value).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: 170, alignment: .trailing)
            }
            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
        }.frame(minHeight: 44)
    }
}

struct PlayerPGSOverlay: View {
    var session: SubtitleSession
    var filled = false
    var body: some View {
        if let frame = session.bitmapFrame {
            GeometryReader { geometry in
                let sx = geometry.size.width / CGFloat(frame.width), sy = geometry.size.height / CGFloat(frame.height)
                let scale = filled ? max(sx, sy) : min(sx, sy)
                let originX = (geometry.size.width - CGFloat(frame.width) * scale) / 2
                let originY = (geometry.size.height - CGFloat(frame.height) * scale) / 2
                ZStack(alignment: .topLeading) {
                    ForEach(frame.layers.indices, id: \.self) { index in
                        let layer = frame.layers[index]
                        Image(decorative: layer.image, scale: 1).resizable()
                            .frame(width: CGFloat(layer.rect.width) * scale, height: CGFloat(layer.rect.height) * scale)
                            .offset(x: originX + CGFloat(layer.rect.x) * scale, y: originY + CGFloat(layer.rect.y) * scale)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
            }.allowsHitTesting(false).accessibilityLabel("PGS 图形字幕").accessibilityIdentifier("player.subtitle.bitmap")
        }
    }
}

struct PlayerSubtitleOverlay: View {
    var playback: PlaybackController
    var cues: [SubtitleCue]
    var delay: Double
    var bottomInset: CGFloat
    var secondaryCues: [SubtitleCue] = []
    var secondaryDelay: Double = 0
    @AppStorage("externalSubtitleAppearance.v1") private var appearanceData = Data()
    @AppStorage("subtitleScale") private var legacyScale = 100.0
    @AppStorage("externalSubtitleSecondaryScale") private var legacySecondaryScale = 85.0
    var body: some View {
        let primary = SubtitleCue.visible(cues, time: playback.time, delay: delay)
        let secondary = SubtitleCue.visible(secondaryCues, time: playback.time, delay: secondaryDelay)
        if primary != nil || secondary != nil {
            VStack {
                Spacer()
                SubtitleCaptionStack(primary: primary, secondary: secondary, appearance: .restore(appearanceData, legacyScale: legacyScale, legacySecondaryScale: legacySecondaryScale))
                .padding(.horizontal, 24).padding(.bottom, bottomInset)
            }.allowsHitTesting(false)
        }
    }
}

private struct PlayerLoopStatus: View {
    var playback: PlaybackController
    var body: some View {
        if let loop = playback.loop {
            HStack(spacing: 8) {
                Label(loop.mode == .once ? "单句重播" : "A–B \(loop.start.mediaTime)–\(loop.end.mediaTime)", systemImage: "repeat")
                    .accessibilityIdentifier("player.loop.status")
                Spacer()
                Button("退出") { playback.clearLoop() }.frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("player.loop.clear")
            }.font(.caption).foregroundStyle(ZoetTheme.accent)
        }
    }
}

private struct PlayerPlaybackStatusSection: View {
    var playback: PlaybackController
    var body: some View {
        Section("当前播放") {
            LabeledContent("内核", value: playback.engineDescriptor.title)
            LabeledContent("传输", value: playback.resource?.delivery.title ?? "连接中")
            if let width = playback.diagnostic.outputWidth, let height = playback.diagnostic.outputHeight {
                LabeledContent("播放尺寸", value: "\(width) × \(height)")
            }
            if let codec = playback.diagnostic.outputVideoCodec { LabeledContent("输出编码", value: codec.uppercased()) }
            if let transfer = playback.diagnostic.outputColorTransfer { LabeledContent("输出色彩传递", value: transfer) }
            if playback.resource?.url.isFileURL == false {
                if let bitrate = playback.diagnostic.observedBitrate {
                    LabeledContent("测得下载速率", value: String(format: "%.1f Mb/s", Double(bitrate) / 1_000_000))
                }
                if let ahead = playback.diagnostic.bufferedAheadSeconds {
                    LabeledContent("已缓冲", value: String(format: "%.1f 秒", ahead))
                        .accessibilityIdentifier("player.info.bufferedAhead")
                }
            }
        }
    }
}

private struct PlayerStreamInfoRow: View {
    var stream: CatalogItem.Stream
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(stream.label).font(.footnote.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                if let codec = stream.Codec { Text(codec.uppercased()) }
                if let language = stream.Language { Text(Locale.current.localizedString(forLanguageCode: language) ?? language) }
                if stream.IsDefault == true { Text("默认").foregroundStyle(ZoetTheme.accent) }
                if stream.IsForced == true { Text("强制字幕") }
                if let bitrate = stream.BitRate, bitrate > 0 { Text("\(bitrate / 1_000) kb/s").monospacedDigit() }
            }
            .font(.caption2).foregroundStyle(.secondary)
        }.padding(.vertical, 3)
    }
}

private struct PlayerControlsHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
