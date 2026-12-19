import SwiftUI

enum ZoetAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { switch self { case .system: "跟随系统"; case .light: "浅色"; case .dark: "深色" } }
    var colorScheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

enum ZoetTheme {
    // Keep artwork controls legible in both appearances. Fall back to system
    // surfaces for increased contrast, including when running on iOS 17.
    private static func adaptive(_ day: UInt32, _ night: UInt32, contrast: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            if traits.accessibilityContrast == .high { return contrast.resolvedColor(with: traits) }
            let hex = traits.userInterfaceStyle == .dark ? night : day
            return UIColor(red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    static let ink = Color(red: 0.03, green: 0.04, blue: 0.07)
    static let mint = Color(red: 0.37, green: 0.92, blue: 0.83)
    static let text = Color.primary
    static let background = adaptive(0xF4F5F8, 0x07090E, contrast: .systemGroupedBackground)
    static let panel = adaptive(0xFFFFFF, 0x11151E, contrast: .secondarySystemGroupedBackground)
    static let elevated = adaptive(0xEEF1F6, 0x181E2B, contrast: .tertiarySystemGroupedBackground)
    static let surface = panel
    static let raised = Color(uiColor: .tertiarySystemGroupedBackground)
    static let subtle = Color(uiColor: .tertiaryLabel)
    static let muted = Color.secondary
    static let separator = Color(uiColor: .separator)
    static let outline = Color(uiColor: .separator).opacity(0.45)
    static let accent = adaptive(0x0D7A6D, 0x5EEAD4, contrast: .label)
    static let champagne = adaptive(0xB7791F, 0xF6C97B, contrast: .label)
    static let warning = adaptive(0x934608, 0xFFBF73, contrast: .label)
    static let onAccent = adaptive(0xFFFFFF, 0x062322, contrast: .systemBackground)
    static var glassBorder: LinearGradient {
        LinearGradient(
            colors: [Color.white.opacity(0.18), Color.white.opacity(0.04)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    enum Typography {
        static let heroTitle: Font = .system(size: 30, weight: .heavy, design: .rounded)
        static let pageTitle: Font = .system(.title2, design: .default, weight: .bold)
        static let sectionTitle: Font = .system(.title3, design: .rounded, weight: .bold)
        static let itemTitle: Font = .system(.subheadline, design: .default, weight: .semibold)
        static let body: Font = .system(.subheadline)
        static let secondary: Font = .system(.footnote)
        static let caption: Font = .system(.caption)
        static let eyebrow: Font = .system(.caption2, design: .default, weight: .semibold)
        static let technical: Font = .system(.caption, design: .monospaced)
    }

    enum Layout {
        static let pagePadding: CGFloat = 16
        static let sectionSpacing: CGFloat = 24
        static let itemSpacing: CGFloat = 12
        static let cardRadius: CGFloat = 16
        static let smallRadius: CGFloat = 10
        static let touchTarget: CGFloat = 44
    }
}

enum ZoetHaptics {
    @MainActor static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7)
    }
    @MainActor static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
    @MainActor static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

struct ZoetPressableStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    var brighten: Bool = false
    init(scale: CGFloat = 0.97, brighten: Bool = false) {
        self.scale = scale
        self.brighten = brighten
    }
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .brightness(configuration.isPressed ? (brighten ? 0.04 : -0.02) : 0)
            .animation(.spring(response: 0.24, dampingFraction: 0.76), value: configuration.isPressed)
    }
}

struct ZoetSettingsIcon: View {
    let symbol: String
    var tint: Color = ZoetTheme.accent
    init(_ symbol: String, tint: Color = ZoetTheme.accent) {
        self.symbol = symbol
        self.tint = tint
    }
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 30, height: 30)
            .background(
                LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: .rect(cornerRadius: 8, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(tint.opacity(0.28), lineWidth: 0.8)
            }
    }
}

private struct ZoetGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let radius: CGFloat
    let elevated: Bool
    let shadow: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(elevated ? ZoetTheme.elevated : ZoetTheme.panel, in: shape)
            .overlay {
                if scheme == .dark {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.14), Color.white.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                } else {
                    shape.strokeBorder(Color.black.opacity(0.06), lineWidth: 0.8)
                }
            }
            .shadow(
                color: shadow ? Color.black.opacity(scheme == .dark ? 0.24 : 0.06) : .clear,
                radius: shadow ? 14 : 0,
                y: shadow ? 6 : 0
            )
    }
}

private struct ZoetCinemaGlassPillModifier: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        content
            .background {
                if prominent {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [ZoetTheme.mint, ZoetTheme.mint.opacity(0.84)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                } else {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay { Capsule().fill(Color.black.opacity(0.22)) }
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        prominent ? Color.white.opacity(0.42) : Color.white.opacity(0.16),
                        lineWidth: 0.9
                    )
            }
            .shadow(
                color: prominent ? ZoetTheme.mint.opacity(0.26) : Color.black.opacity(0.22),
                radius: prominent ? 12 : 8,
                y: prominent ? 5 : 3
            )
    }
}

extension View {
    func zoetPressable(scale: CGFloat = 0.97, brighten: Bool = false) -> some View {
        buttonStyle(ZoetPressableStyle(scale: scale, brighten: brighten))
    }
    func zoetGlassCard(radius: CGFloat = 18, elevated: Bool = false, shadow: Bool = true) -> some View {
        modifier(ZoetGlassCardModifier(radius: radius, elevated: elevated, shadow: shadow))
    }
    func zoetCinemaGlassPill(prominent: Bool = false) -> some View {
        modifier(ZoetCinemaGlassPillModifier(prominent: prominent))
    }
}

enum MediaInfoFormatting {
    static func bitrate(_ bitsPerSecond: Double) -> String {
        guard bitsPerSecond.isFinite, bitsPerSecond >= 0 else { return "未知" }
        let unit = bitsPerSecond >= 1_000_000 ? "Mb/s" : bitsPerSecond >= 1_000 ? "kb/s" : "b/s"
        let divisor = bitsPerSecond >= 1_000_000 ? 1_000_000.0 : bitsPerSecond >= 1_000 ? 1_000.0 : 1.0
        return (bitsPerSecond / divisor).formatted(.number.precision(.fractionLength(0...1))) + " " + unit
    }
}

struct MediaInfoChip: View {
    var title: String
    var symbol: String?
    var emphasized: Bool

    init(_ title: String, symbol: String? = nil, emphasized: Bool = false) {
        self.title = title; self.symbol = symbol; self.emphasized = emphasized
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
        }
        .font(ZoetTheme.Typography.caption.weight(emphasized ? .semibold : .medium))
        .foregroundStyle(emphasized ? ZoetTheme.accent : ZoetTheme.muted)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(emphasized ? ZoetTheme.accent.opacity(0.13) : ZoetTheme.elevated, in: shape)
        .overlay {
            shape.strokeBorder(emphasized ? ZoetTheme.accent.opacity(0.28) : ZoetTheme.outline.opacity(0.6), lineWidth: 0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

struct LandscapeArt: View {
    var index = 0
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color(red: 1, green: 0.9, blue: 0.63).opacity(0.85))
                    .frame(width: size.width * 0.19, height: size.width * 0.19)
                    .blur(radius: index == 2 ? 1 : 0)
                    .position(x: size.width * 0.7, y: size.height * 0.27)
                ForEach(0..<4) { layer in
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: size.height))
                        for step in 0...100 {
                            let x = CGFloat(step) / 100
                            let wave = sin(x * 6 + Double(layer) * 1.5) * 0.12 + sin(x * 13 + Double(layer)) * 0.035
                            path.addLine(to: CGPoint(x: x * size.width, y: size.height * (0.54 + Double(layer) * 0.11 + wave)))
                        }
                        path.addLine(to: CGPoint(x: size.width, y: size.height)); path.closeSubpath()
                    }
                    .fill(Color(red: 0.025 + Double(index) * 0.022, green: 0.13 + Double(index) * 0.009, blue: 0.15 + Double(index) * 0.035).opacity(0.38 + Double(layer) * 0.18))
                }
            }
        }.clipped()
    }
    private var colors: [Color] {
        switch index {
        case 1: return [Color(red: 0.54, green: 0.29, blue: 0.3), Color(red: 0.94, green: 0.65, blue: 0.42), Color(red: 0.25, green: 0.38, blue: 0.4)]
        case 2: return [Color(red: 0.08, green: 0.15, blue: 0.34), Color(red: 0.29, green: 0.45, blue: 0.56), Color(red: 0.56, green: 0.62, blue: 0.67)]
        default: return [Color(red: 0.1, green: 0.28, blue: 0.31), Color(red: 0.47, green: 0.68, blue: 0.63), Color(red: 0.8, green: 0.81, blue: 0.62)]
        }
    }
}

struct VideoArtwork: View {
    var video: Video
    var contentMode: ContentMode = .fill
    var server: MediaServer? = nil
    var body: some View {
        VideoImageCanvas(video: video, server: server, contentMode: contentMode)
    }
}

/// Family recordings use the same portrait canvas before and after image loading.
/// Fit preserves the entire recording without cropping either orientation.
struct VideoPreviewArtwork: View {
    var video: Video
    var server: MediaServer? = nil
    var body: some View {
        VideoImageCanvas(video: video, server: server, contentMode: .fit)
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
    }
}

private struct ArtworkLoadKey: Hashable {
    var identity: String
    var pixels: Int
}

private struct WebDAVArtworkRevisionKey: EnvironmentKey { static let defaultValue: UUID? = nil }
extension EnvironmentValues {
    var webDAVArtworkRevision: UUID? {
        get { self[WebDAVArtworkRevisionKey.self] }
        set { self[WebDAVArtworkRevisionKey.self] = newValue }
    }
}

private enum ArtworkSize {
    static func pixels(_ size: CGSize, scale: CGFloat) -> Int {
        // Buckets avoid restarting image tasks for fractional layout changes.
        let dimension = max(size.width, size.height) * scale
        guard dimension.isFinite, dimension > 0 else { return 256 }
        return min(1600, max(256, Int(ceil(min(dimension, 1600) / 128)) * 128))
    }
}

private struct VideoImageCanvas: View {
    var video: Video
    var server: MediaServer?
    var contentMode: ContentMode
    @Environment(\.rotationQueue) private var rotationQueue
    @Environment(\.displayScale) private var displayScale
    @Environment(\.webDAVArtworkRevision) private var artworkRevision
    @State private var image: UIImage?
    @State private var loadedIdentity = ""

    private var rotationState: RotationItemState? {
        guard let server, server.kind == .jellyfin, let id = video.remoteID else { return nil }
        return rotationQueue?.record(server: server, itemID: id).value
    }
    private var savedPreview: URL? {
        guard let server, let id = video.remoteID else { return nil }
        return rotationQueue?.previewURL(server: server, itemID: id, state: rotationState)
    }
    private var identity: String {
        [video.id, savedPreview?.absoluteString ?? "", video.artwork?.absoluteString ?? "", video.localRelativePath ?? "",video.url?.absoluteString ?? "",
         video.fileModifiedAt.map { String($0.timeIntervalSince1970) } ?? "",
         server?.id.uuidString ?? "", server?.address.absoluteString ?? "", server?.userID ?? "",server?.username ?? "",
         server?.kind == .webDAV ? artworkRevision?.uuidString ?? "" : ""].joined(separator: "|")
    }

    var body: some View {
        GeometryReader { geometry in
            let request = ArtworkLoadKey(identity: identity, pixels: ArtworkSize.pixels(geometry.size, scale: displayScale))
            ZStack {
                ZoetTheme.panel
                if let index = video.demoIndex { LandscapeArt(index: index) }
                else if let image, loadedIdentity == request.identity {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else {
                    Image(systemName: "film.stack")
                        .font(.system(size: 26, weight: .light)).foregroundStyle(ZoetTheme.subtle)
                    if server == nil, let url = video.artwork {
                        AsyncImage(url: url) { phase in
                            if let loaded = phase.image {
                                loaded.resizable().aspectRatio(contentMode: contentMode)
                                    .frame(width: geometry.size.width, height: geometry.size.height)
                            }
                        }
                    }
                }
            }
            .clipped().allowsHitTesting(false)
            .accessibilityElement(children:.ignore).accessibilityLabel("视频预览")
            .accessibilityValue(image == nil && video.demoIndex == nil ? "暂无缩略图" : "缩略图已显示")
            .accessibilityIdentifier("video.preview."+video.id)
            .task(id: request) { await load(request) }
        }
    }

    private func load(_ request: ArtworkLoadKey) async {
        guard !Task.isCancelled else { return }
        if loadedIdentity != request.identity { image = nil; loadedIdentity = request.identity }
        if video.url?.scheme == "zoet-photo" {
            let loaded = await PhotosMediaService.thumbnail(for: video, pixels: request.pixels)
            guard !Task.isCancelled, loadedIdentity == request.identity else { return }
            image = loaded
            return
        }
        guard video.demoIndex == nil, let server else { return }
        var loaded: UIImage?
        if server.kind == .local { loaded = await LocalArtwork.image(video: video, server: server) }
        else if let url = savedPreview {
            loaded = try? await ArtworkCache.shared.image(server: server, url: url, pixels: request.pixels)
            if loaded == nil, let fallback = video.artwork { loaded = try? await ArtworkCache.shared.image(server: server, url: fallback, pixels: request.pixels) }
        }
        else if let url = video.artwork { loaded = try? await ArtworkCache.shared.image(server: server, url: url, pixels: request.pixels) }
        else { loaded = nil }
        if loaded == nil,server.kind == .webDAV,video.offlineOnly != true,video.streamLinkID == nil,let file=video.url {
            loaded=await WebDAVArtwork.image(server:server,file:file,modified:video.fileModifiedAt,pixels:request.pixels)
        }
        guard !Task.isCancelled, loadedIdentity == request.identity else { return }
        image = loaded
    }
}

struct RoundControl: View {
    var symbol: String
    var label: String
    var prominent = false
    var compact = false
    var bare = false
    var action: () -> Void
    var body: some View {
        let side = prominent && !compact ? 60 : ZoetTheme.Layout.touchTarget
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: prominent && !compact ? 22 : 18, weight: .semibold))
                .frame(width: side, height: side)
                .foregroundStyle(prominent ? ZoetTheme.ink : .white)
                .background {
                    if prominent {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [ZoetTheme.mint, ZoetTheme.mint.opacity(0.84)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    } else if !bare {
                        Circle()
                            .fill(.ultraThinMaterial)
                            .overlay { Circle().fill(Color.black.opacity(0.26)) }
                    }
                }
                .overlay {
                    if prominent {
                        Circle().strokeBorder(Color.white.opacity(0.4), lineWidth: 0.9)
                    } else if !bare {
                        Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.9)
                    }
                }
                .shadow(
                    color: prominent ? ZoetTheme.mint.opacity(0.28) : (bare ? .clear : Color.black.opacity(0.24)),
                    radius: prominent ? 12 : 8,
                    y: prominent ? 5 : 3
                )
                .contentShape(Circle())
        }
        .accessibilityLabel(label)
        .zoetPressable(scale: 0.92, brighten: true)
    }
}

struct LibraryFolderTile: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var title: String
    var server: MediaServer
    var folder: MediaFolder? = nil
    var directory: DAVEntry? = nil
    var artworkRevision: UUID? = nil
    var isLibrary = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    HStack(alignment: .center, spacing: 14) {
                        artwork.frame(width: 72, height: 108)
                        metadata
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(ZoetTheme.muted)
                    }.frame(minHeight: 80)
                } else {
                    VStack(alignment: .leading, spacing: 8) { artwork; metadata }
                }
            }.contentShape(Rectangle())
        }.zoetPressable(scale: 0.97).accessibilityLabel((isLibrary ? "媒体库，" : "目录，") + title)
    }
    private var artwork: some View {
        let shape = RoundedRectangle(cornerRadius: ZoetTheme.Layout.cardRadius, style: .continuous)
        return FolderPreviewArtwork(server: server, folder: folder, directory: directory, revision:artworkRevision,
                             preservesImageAspectRatio: !isLibrary || LibraryExperience(collectionType: folder?.collectionType) == .home)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.18), Color.white.opacity(0.03)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            }
            .shadow(color: .black.opacity(0.22), radius: 10, y: 5)
    }
    private var metadata: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(ZoetTheme.Typography.itemTitle).foregroundStyle(ZoetTheme.text)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2).multilineTextAlignment(.leading)
            Label(kindTitle, systemImage: isLibrary ? "square.stack.3d.up" : "folder")
                .font(ZoetTheme.Typography.caption).foregroundStyle(ZoetTheme.muted)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var kindTitle: String {
        guard isLibrary else { return "文件夹" }
        switch LibraryExperience(collectionType: folder?.collectionType) {
        case .movies: return "电影"
        case .shows: return "剧集"
        case .home: return "家庭视频"
        }
    }
}

private struct FolderPreviewArtwork: View {
    private struct Load: Equatable {
        let request: ArtworkLoadKey
        let resolution: FolderCoverSource
        let refresh: UUID?
        let retry: Int
    }

    var server: MediaServer
    var folder: MediaFolder?
    var directory: DAVEntry?
    var revision: UUID?
    var preservesImageAspectRatio: Bool
    @Environment(\.rotationQueue) private var rotationQueue
    @Environment(\.scenePhase) private var phase
    @Environment(\.webDAVArtworkRevision) private var manualRefresh
    @State private var candidates: (owner: String, items: [FolderPreviewCandidate])?
    @State private var needsFallback = ""
    @State private var corrected: (owner: String, url: URL, image: UIImage)?
    @State private var lastPreviewRefresh: UUID?
    @State private var retry = 0

    private var checksCover: Bool {
        server.kind == .jellyfin && folder?.checksRotationCover == true && rotationQueue != nil
    }
    private var coverRecord: FolderCoverRecord? {
        guard checksCover, let folder, let rotationQueue else { return nil }
        return rotationQueue.folderRecord(server, folder: folder)
    }
    private var eligibleVideos: [FolderPreviewCandidate] {
        candidates?.owner == identity ? candidates?.items ?? [] : []
    }
    // An old plugin cannot confirm absence until the batch of candidates
    // has actually been checked. Preserve the last good frame in the meantime.
    private var resolution: FolderCoverSource {
        guard let record = coverRecord, let folder, let queue = rotationQueue else { return .checking }
        guard record.source == .legacy else { return record.source }
        if candidates?.owner == identity, eligibleVideos.isEmpty { return .indexed(nil) }
        guard record.checkedCandidates == eligibleVideos.map(\.id) else { return .checking }
        for video in eligibleVideos {
            let state = queue.record(server: server, itemID: video.id).value
            if let revision = state?.previewRevision(for: video.id) {
                let cover = FolderRotationCover(folderId: folder.id, itemId: video.id, revision: revision)
                if cover.valid { return .indexed(cover) }
            }
        }
        return .indexed(nil)
    }
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var loadedIdentity = ""
    private var identity: String {
        [server.id.uuidString, server.address.absoluteString, server.userID ?? "",
         folder?.id ?? directory?.id ?? "", folder?.primaryImageTag ?? "", checksCover ? "check" : "",
         directory?.modifiedAt.map { String($0.timeIntervalSince1970) } ?? "",revision?.uuidString ?? ""].joined(separator: "|")
    }
    var body: some View {
        GeometryReader { geometry in
            let request = ArtworkLoadKey(identity: identity, pixels: ArtworkSize.pixels(geometry.size, scale: displayScale))
            let refresh = server.kind == .jellyfin ? manualRefresh : nil
            let load = Load(request: request, resolution: resolution, refresh: refresh, retry: retry)
            let preferred = corrected?.owner == request.identity && load.resolution != .indexed(nil) ? corrected?.image : nil
            let visible = preferred ?? (loadedIdentity == request.identity ? image : nil)
            let wantsVideos = folder != nil && (coverRecord?.source == .legacy || needsFallback == request.identity)
            let ids = eligibleVideos.map(\.id)
            let version = checksCover ? rotationQueue?.folderVersion(server) ?? "" : ""
            ZStack {
                LinearGradient(colors: [ZoetTheme.panel, ZoetTheme.raised], startPoint: .topLeading, endPoint: .bottomTrailing)
                if let visible {
                    Image(uiImage: visible).resizable()
                        .aspectRatio(contentMode: preservesImageAspectRatio ? .fit : .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else {
                    Image(systemName: "folder.fill").font(.system(size: 30, weight: .light))
                        .foregroundStyle(ZoetTheme.subtle.opacity(0.55))
                }
            }
            .clipped().allowsHitTesting(false)
            .task(id: load) { await loadArtwork(load) }
            .task(id: [request.identity, String(request.pixels), String(wantsVideos), needsFallback, refresh?.uuidString ?? ""]) {
                guard wantsVideos, let folder else { return }
                await loadCandidates(folder, request: request)
            }
            .task(id: [request.identity, version, refresh?.uuidString ?? "", phase == .active ? "active" : ""] + ids) {
                guard phase == .active, checksCover, let folder, let queue = rotationQueue else { return }
                repeat {
                    queue.refreshCover(server, folder: folder, candidates: ids)
                    let busy = ids.contains { id in
                        let state = queue.record(server: server, itemID: id).value?.state ?? ""
                        return ["queued", "running", "committing"].contains(state)
                    }
                    do { try await Task.sleep(for: .seconds(busy ? 4 : 30)) }
                    catch { return }
                    if case .indexed(let cover?) = resolution, corrected?.url != cover.previewURL(on: server) { retry += 1 }
                } while !Task.isCancelled
            }
        }.aspectRatio(2.0 / 3.0, contentMode: .fit)
            .accessibilityElement(children:.ignore).accessibilityLabel("目录封面")
            .accessibilityValue(image == nil && corrected == nil ? "暂无封面" : "封面已显示")
            .accessibilityIdentifier("folder.preview."+(directory?.name ?? folder?.id ?? ""))
    }

    private func loadCandidates(_ folder: MediaFolder, request: ArtworkLoadKey) async {
        let refresh = server.kind == .jellyfin && lastPreviewRefresh != nil && lastPreviewRefresh != manualRefresh
        guard let items = try? await MediaClient.shared.folderPreview(server: server, folderID: folder.id, refresh: refresh),
              !Task.isCancelled else { return }
        lastPreviewRefresh = manualRefresh
        candidates = (request.identity, items)
        guard needsFallback == request.identity, let video = items.first(where: { $0.tag != nil }) ?? items.first else { return }
        var query = ["maxWidth": String(request.pixels)]
        if let tag = video.tag { query["tag"] = tag }
        let primary = ServerURL.endpoint(server.address, "Items/\(video.id)/Images/Primary", query: query)
        guard let loaded = try? await ArtworkCache.shared.image(server: server, url: primary, pixels: request.pixels),
              !Task.isCancelled, loadedIdentity == request.identity else { return }
        image = loaded
    }

    private func loadArtwork(_ load: Load) async {
        let request = load.request
        guard !Task.isCancelled else { return }
        if loadedIdentity != request.identity {
            image = nil
            corrected = nil
            loadedIdentity = request.identity
        }
        if checksCover, let folder {
            let cache = MediaCache.shared
            let epoch = await cache.epoch(scope: MediaCache.rotationScope(server))
            let cover: FolderRotationCover?
            if case .indexed(let confirmed) = load.resolution {
                cover = confirmed
                if confirmed == nil {
                    guard !Task.isCancelled, resolution == load.resolution else { return }
                    corrected = nil
                    await cache.updateCover(nil, server: server, folder: folder, epoch: epoch)
                }
            } else {
                // Read disk first. Never issue an HTTP request for an unverified
                // old revision, or paint a sideways Primary over a cache hit.
                cover = await cache.savedCover(server: server, folder: folder)
            }
            if let cover, let url = cover.previewURL(on: server),
               let frame = try? await ArtworkCache.shared.image(server: server, url: url, pixels: request.pixels,
                                                               cachedOnly: load.resolution == .checking) {
                guard !Task.isCancelled, resolution == load.resolution else { return }
                if load.resolution != .checking {
                    await cache.updateCover(cover, server: server, folder: folder, epoch: epoch)
                }
                guard !Task.isCancelled, resolution == load.resolution else { return }
                corrected = (request.identity, url, frame)
                needsFallback = ""
                return
            }
            guard !Task.isCancelled, corrected?.owner != request.identity else { return }
        }
        if let folder {
            if let tag = folder.primaryImageTag {
                let url = ServerURL.endpoint(server.address, "Items/\(folder.id)/Images/Primary", query: ["maxWidth": String(request.pixels), "tag": tag])
                let version = server.kind == .jellyfin ? manualRefresh?.uuidString ?? "" : ""
                if let loaded = try? await ArtworkCache.shared.image(server: server, url: url, pixels: request.pixels, version: version),
                   !Task.isCancelled, loadedIdentity == request.identity {
                    image = loaded
                    needsFallback = ""
                    return
                }
            }
            if !Task.isCancelled { needsFallback = request.identity }
        } else if let directory {
            if server.kind == .webDAV {
                let loaded=await WebDAVArtwork.folder(server:server,directory:directory,pixels:request.pixels)
                if !Task.isCancelled,loadedIdentity==request.identity { image=loaded }
                return
            }
            if server.kind == .local {
                if let entries = try? await SourceProviders.directories(for: .local).entries(server: server, directory: directory.url),
                   !Task.isCancelled,
                   let entry = entries.first(where: { !$0.isDirectory && DirectoryScope.isVideo($0.url) }),
                   let relative = try? LocalMediaIdentity.relativePath(root: server.address, file: entry.url) {
                    let video = Video(id: LocalMediaIdentity.id(sourceID: server.id, relativePath: relative), title: entry.name, subtitle: "", sourceID: server.id, url: entry.url, localRelativePath: relative)
                    let loaded = await LocalArtwork.image(video: video, server: server)
                    if !Task.isCancelled { image = loaded }
                }
                return
            }
            guard let provider = try? SourceProviders.directories(for: server.kind),
                  let entries = try? await provider.entries(server: server, directory: directory.url), !Task.isCancelled else { return }
            let pictures = entries.filter {
                !$0.isDirectory && DirectoryScope.contains(root: directory.url, child: $0.url)
                    && $0.url.query == nil && $0.url.fragment == nil
                    && ["jpg", "jpeg", "png", "webp", "heic"].contains($0.url.pathExtension.lowercased())
            }
            let preferred = ["folder", "cover", "poster", "thumb"]
            let cover = pictures.first { preferred.contains($0.url.deletingPathExtension().lastPathComponent.lowercased()) } ?? pictures.first
            if let cover, let loaded = try? await ArtworkCache.shared.image(server: server, url: cover.url, pixels: request.pixels, version: cover.modifiedAt.map { String($0.timeIntervalSince1970) } ?? ""), !Task.isCancelled {
                image = loaded
            }
        }
    }
}
