import SwiftUI

// iPad's floating tab bar can overlap the navigation titles of adjacent stacks.
enum WorkspaceTabInset {
    static func additionalTop(in geometry: GeometryProxy) -> CGFloat {
        // Native stacks can extend under the iPad tab strip. A custom header
        // may already be placed entirely below it, so never pay twice.
        guard #available(iOS 18, *), UIDevice.current.userInterfaceIdiom == .pad else { return 0 }
        let tabHeight: CGFloat = 56
        return geometry.frame(in: .global).minY >= tabHeight ? 0 : tabHeight
    }
}

struct LibrarySelectionActiveKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

private struct SidebarVisibility: EnvironmentKey {
    static let defaultValue: Binding<Bool>? = nil
}

extension EnvironmentValues {
    var librarySidebar: Binding<Bool>? {
        get { self[SidebarVisibility.self] }
        set { self[SidebarVisibility.self] = newValue }
    }
}

struct LibrarySidebarButton: View {
    @Environment(\.librarySidebar) private var visibility
    var body: some View {
        if let visibility {
            Button {
                visibility.wrappedValue.toggle()
            } label: {
                Label(visibility.wrappedValue ? "收起来源栏" : "显示来源栏", systemImage: "sidebar.left")
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
            }
            .accessibilityIdentifier("library.sidebar.toggle")
        }
    }
}

struct AdaptiveLibraryRoot: View {
    @State private var selectingMedia = false
    @SceneStorage("glide.browserSidebar") private var sidebarVisible = true
    var library: LibraryStore
    @SceneStorage("glide.selectedSection") private var selectedSection = AppSection.home.rawValue
    @State private var personalPlayback: Video?
    @State private var personalRequestedMode: PersonalLibraryMode?
    @State private var libraryVisit = UUID()
    @State private var managingSources = false
    @State private var missingLocation = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
#if DEBUG
    @State private var appliedLaunchDestination=false
#endif
    private var selection: Binding<AppSection> {
        Binding(get: { (AppSection(rawValue: selectedSection) ?? .home).primaryDestination }, set: { selectedSection = $0.rawValue })
    }
    var body: some View {
        Group {
            if #available(iOS 18, *) { adaptiveTabs }
            else { legacyTabs }
        }
        .tint(ZoetTheme.accent)
        .fullScreenCover(item: $personalPlayback) { video in
            PlayerView(library: library, queue: PlaybackQueue(videos: [video], mode: .sequential), scopeName: "个人片库", cinematic: ["Movie", "Episode"].contains(video.mediaType ?? ""))
        }
#if DEBUG
        .onAppear {
            guard !appliedLaunchDestination else { return };appliedLaunchDestination=true
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--glide-v2-preview") { selectedSection = AppSection.home.rawValue }
            if arguments.contains("--glide-discovery-fixture") { selectedSection = AppSection.home.rawValue }
            if arguments.contains("--glide-trip-fixture") { selectedSection = AppSection.tasks.rawValue }
            if arguments.contains("--glide-link-fixture") { selectedSection = AppSection.library.rawValue }
            guard arguments.contains("--glide-ui-audit") else { return }
            selectedSection = AppSection.library.rawValue
            if arguments.contains("--glide-ui-audit-settings") { selectedSection = AppSection.library.rawValue }
            if arguments.contains("--glide-ui-audit-downloads") { selectedSection = AppSection.tasks.rawValue }
            if arguments.contains("--glide-ui-audit-personal") { selectedSection = AppSection.personal.rawValue }
            if arguments.contains("--glide-ui-audit-player") {
                personalPlayback = Video(id: "ui-audit-demo", title: "Zoet 播放预览", subtitle: "本地演示", url: Bundle.main.url(forResource: "demo0", withExtension: "mp4"), demoIndex: 0)
            }
        }
#endif
    }
    private var watch: some View {
        DiscoveryHomeView(
            library: library,
            openLibrary: {
                // Explicitly opening a source resets any previously pushed detail.
                // A regular tab switch retains its navigation stack.
                libraryVisit = UUID()
                selection.wrappedValue = .library
            },
            openHistory: {
                personalRequestedMode = .history
                selection.wrappedValue = .personal
            },
            openOffline: {
                selection.wrappedValue = .tasks
            }
        )
    }

    private var browser: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 800 && sizeClass == .regular && !typeSize.isAccessibilitySize
            let tabInset = selectingMedia ? 0 : WorkspaceTabInset.additionalTop(in: geometry)
            HStack(spacing: 0) {
                if wide && sidebarVisible {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            WatchSources(library: library, manage: { managingSources = true }, select: selectSource)
                            WatchPlacesView(library: library, stacked: true, openLibrary: nil) { item in
                                guard library.beginVisit(item) else { missingLocation = true; return }
                                libraryVisit = UUID()
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 16)
                    }
                    .frame(width: min(264, geometry.size.width * 0.27))
                    .background(ZoetTheme.panel.opacity(0.65))
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(ZoetTheme.outline.opacity(0.45))
                            .frame(width: 0.75)
                    }
                    .accessibilityIdentifier("library.sidebar")
                }
                LibraryView(library: library, compactTabInset: wide ? 0 : tabInset).id(libraryVisit)
                    .environment(\.librarySidebar, wide ? $sidebarVisible : nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.top, wide ? tabInset : 0)
            .background(ZoetTheme.background)
            .onPreferenceChange(LibrarySelectionActiveKey.self) { selectingMedia = $0 }
        }
        .sheet(isPresented: $managingSources) { SourcesView(library: library, onBrowse: selectSource) }
        .alert("目录已不可用", isPresented: $missingLocation) {
            Button("知道了", role: .cancel) {}
        } message: { Text("请从媒体来源重新选择目录。") }
    }

    private func selectSource(_ server: MediaServer?) {
        if let server { library.beginBrowsing(server.id) }
        else { library.showDemo() }
        libraryVisit = UUID()
    }

    @available(iOS 18, *) private var adaptiveTabs: some View {
        TabView(selection: selection) {
            Tab(AppSection.home.title, systemImage: AppSection.home.symbol, value: AppSection.home) { watch }
            Tab(AppSection.library.title, systemImage: AppSection.library.symbol, value: AppSection.library) { browser }
            Tab(AppSection.personal.title, systemImage: AppSection.personal.symbol, value: AppSection.personal) { personal }
            Tab(AppSection.tasks.title, systemImage: AppSection.tasks.symbol, value: AppSection.tasks) { OfflineWorkspaceRoot(library: library) }
        }
        // The library already owns a collapsible source column. A second
        // system sidebar would reserve a third of the landscape window.
        .tabViewStyle(.tabBarOnly)
    }
    private var legacyTabs: some View {
        TabView(selection: selection) {
            watch.tabItem { Label(AppSection.home.title, systemImage: AppSection.home.symbol) }.tag(AppSection.home)
            browser.tabItem { Label(AppSection.library.title, systemImage: AppSection.library.symbol) }.tag(AppSection.library)
            personal.tabItem { Label(AppSection.personal.title, systemImage: AppSection.personal.symbol) }.tag(AppSection.personal)
            OfflineWorkspaceRoot(library: library).tabItem { Label(AppSection.tasks.title, systemImage: AppSection.tasks.symbol) }.tag(AppSection.tasks)
        }
    }
    private var personal: some View {
        PersonalLibraryView(
            library: library,
            onPlay: { personalPlayback = $0 },
            presentedAsSheet: false,
            externalMode: $personalRequestedMode
        )
    }
}
