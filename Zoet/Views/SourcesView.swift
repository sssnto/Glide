import Darwin
import Network
import Observation
import Photos
import SwiftUI
import UniformTypeIdentifiers

@MainActor
@Observable
final class LANDiscoveryModel {
    struct DiscoveredService: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let kind: SourceKind
        let host: String
        let port: Int?
        let suggestedAddress: String
        let detail: String
    }

    private(set) var services: [DiscoveredService] = []
    private(set) var scanning = false
    @ObservationIgnored private var browsers: [NWBrowser] = []
    @ObservationIgnored private var connections: [UUID: NWConnection] = [:]
    @ObservationIgnored private var udpTask: Task<Void, Never>?
    @ObservationIgnored private var stopTask: Task<Void, Never>?

    func start(for kind: SourceKind) {
        stop()
        guard kind.requiresCredentials else { return }
        scanning = true
        services = []

        let types: [(serviceType: String, scheme: String, defaultPort: Int)]
        switch kind {
        case .smb:
            types = [("_smb._tcp", "smb", 445)]
        case .webDAV:
            types = [
                ("_webdavs._tcp", "https", 443),
                ("_webdav._tcp", "http", 80),
                ("_http._tcp", "http", 80)
            ]
        case .jellyfin, .emby:
            types = [
                ("_http._tcp", "http", 8096),
                ("_https._tcp", "https", 8920)
            ]
        case .local:
            types = []
        }

        for entry in types {
            let descriptor = NWBrowser.Descriptor.bonjour(type: entry.serviceType, domain: "local.")
            let params = NWParameters()
            params.includePeerToPeer = true
            let browser = NWBrowser(for: descriptor, using: params)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                let discovered: [(name: String, type: String, domain: String)] = results.compactMap { result in
                    guard case let .service(name, type, domain, _) = result.endpoint else { return nil }
                    return (name, type, domain)
                }
                Task { @MainActor [weak self] in
                    self?.handleResults(discovered, kind: kind, scheme: entry.scheme, defaultPort: entry.defaultPort)
                }
            }
            browser.start(queue: .global(qos: .utility))
            browsers.append(browser)
        }

        if kind == .jellyfin || kind == .emby {
            let probe = kind == .jellyfin ? "who is JellyfinServer?" : "who is EmbyServer?"
            udpTask = Task { [weak self] in
                let found = await Self.discoverMediaServerUDP(probe: probe, kind: kind)
                guard !Task.isCancelled else { return }
                for item in found {
                    self?.upsert(item)
                }
            }
        }

        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.scanning = false
        }
    }

    func stop() {
        stopTask?.cancel(); stopTask = nil
        udpTask?.cancel(); udpTask = nil
        for browser in browsers { browser.cancel() }
        browsers.removeAll()
        for connection in connections.values {
            connection.stateUpdateHandler = nil
            connection.cancel()
        }
        connections.removeAll()
        scanning = false
    }

    private func handleResults(_ discovered: [(name: String, type: String, domain: String)], kind: SourceKind, scheme: String, defaultPort: Int) {
        for item in discovered {
            let lower = item.name.lowercased()
            if (kind == .jellyfin || kind == .emby),
               !lower.contains("jellyfin"), !lower.contains("emby"), !lower.contains("nas"), !lower.contains("media") {
                continue
            }
            let fallbackHost = Self.sanitizedBonjourHost(item.name)
            let fallbackAddress = Self.buildAddress(kind: kind, scheme: scheme, host: fallbackHost, port: nil)
            let id = "\(kind.rawValue):\(item.type):\(item.name)"
            upsert(DiscoveredService(
                id: id,
                name: item.name,
                kind: kind,
                host: fallbackHost,
                port: nil,
                suggestedAddress: fallbackAddress,
                detail: "\(item.type) · 局域网设备"
            ))
            let endpoint = NWEndpoint.service(name: item.name, type: item.type, domain: item.domain, interface: nil)
            resolveEndpoint(endpoint, id: id, name: item.name, kind: kind, scheme: scheme, defaultPort: defaultPort)
        }
    }

    private func resolveEndpoint(_ endpoint: NWEndpoint, id: String, name: String, kind: SourceKind, scheme: String, defaultPort: Int) {
        let connectionID = UUID()
        let connection = NWConnection(to: endpoint, using: .tcp)
        connections[connectionID] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                let resolvedEndpoint = connection.currentPath?.remoteEndpoint
                var resolvedHost: String?
                var resolvedPort: Int?
                if case let .hostPort(host, port) = resolvedEndpoint {
                    resolvedHost = Self.cleanHost("\(host)")
                    resolvedPort = Int(port.rawValue)
                }
                connection.stateUpdateHandler = nil
                connection.cancel()
                Task { @MainActor [weak self] in
                    self?.connections.removeValue(forKey: connectionID)
                    if let hostString = resolvedHost, let portValue = resolvedPort {
                        let addr = Self.buildAddress(kind: kind, scheme: scheme, host: hostString, port: portValue)
                        self?.upsert(DiscoveredService(
                            id: id,
                            name: name,
                            kind: kind,
                            host: hostString,
                            port: portValue,
                            suggestedAddress: addr,
                            detail: "\(hostString):\(portValue)"
                        ))
                    }
                }
            case .failed, .cancelled:
                connection.stateUpdateHandler = nil
                Task { @MainActor [weak self] in
                    self?.connections.removeValue(forKey: connectionID)
                }
            default:
                break
            }
        }
        connection.start(queue: .global(qos: .utility))
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if let active = self?.connections.removeValue(forKey: connectionID) {
                active.stateUpdateHandler = nil
                active.cancel()
            }
        }
    }

    private func upsert(_ service: DiscoveredService) {
        if let index = services.firstIndex(where: { $0.id == service.id }) {
            services[index] = service
        } else {
            services.append(service)
            services.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    nonisolated private static func sanitizedBonjourHost(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: " ", with: "-")
        return cleaned.hasSuffix(".local") ? cleaned : cleaned + ".local"
    }

    nonisolated private static func cleanHost(_ raw: String) -> String {
        if let pct = raw.firstIndex(of: "%") {
            return String(raw[..<pct])
        }
        return raw
    }

    nonisolated private static func buildAddress(kind: SourceKind, scheme: String, host: String, port: Int?) -> String {
        let formattedHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        if kind == .smb {
            if let port, port != 445 { return "\(formattedHost):\(port)" }
            return formattedHost
        }
        if let port, !((scheme == "http" && port == 80) || (scheme == "https" && port == 443)) {
            return "\(scheme)://\(formattedHost):\(port)"
        }
        return "\(scheme)://\(formattedHost)"
    }

    nonisolated private static func discoverMediaServerUDP(probe: String, kind: SourceKind) async -> [DiscoveredService] {
        await Task.detached(priority: .utility) {
            let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
            guard fd >= 0 else { return [] }
            defer { Darwin.close(fd) }

            var broadcast: Int32 = 1
            Darwin.setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &broadcast, socklen_t(MemoryLayout<Int32>.size))
            var tv = timeval(tv_sec: 0, tv_usec: 400_000)
            Darwin.setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

            var dest = sockaddr_in()
            dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            dest.sin_family = sa_family_t(AF_INET)
            dest.sin_port = UInt16(7359).bigEndian
            dest.sin_addr = in_addr(s_addr: INADDR_BROADCAST.bigEndian)

            let payload = Array(probe.utf8)
            _ = withUnsafePointer(to: &dest) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.sendto(fd, payload, payload.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }

            struct Reply: Decodable {
                var Address: String?
                var Name: String?
            }

            var results: [DiscoveredService] = []
            var seen = Set<String>()
            var buffer = [UInt8](repeating: 0, count: 4096)
            let deadline = Date().addingTimeInterval(2.2)

            while Date() < deadline && !Task.isCancelled {
                var sender = sockaddr_in()
                var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                let count = withUnsafeMutablePointer(to: &sender) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                        Darwin.recvfrom(fd, &buffer, buffer.count, 0, sockPtr, &senderLen)
                    }
                }
                guard count > 0 else { continue }
                let data = Data(buffer[0..<count])
                guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
                      let address = reply.Address?.trimmingCharacters(in: .whitespacesAndNewlines),
                      let url = try? ServerURL.parse(address) else { continue }
                let id = "udp:\(kind.rawValue):\(url.absoluteString.lowercased())"
                guard seen.insert(id).inserted else { continue }
                let name = reply.Name?.trimmingCharacters(in: .whitespacesAndNewlines)
                results.append(DiscoveredService(
                    id: id,
                    name: (name?.isEmpty == false ? name! : (url.host ?? kind.title)),
                    kind: kind,
                    host: url.host ?? "",
                    port: url.port,
                    suggestedAddress: url.absoluteString,
                    detail: "局域网广播 · " + url.absoluteString
                ))
            }
            return results
        }.value
    }
}

struct SourcesView: View {
    var library: LibraryStore
    var onBrowse: ((MediaServer?) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var editing: MediaServer?
    @State private var removing: MediaServer?
    @State private var importingVideos = false
    @State private var mountingDirectory = false
    @State private var reauthorizing: MediaServer?
    @State private var importing = false
    @State private var importMessage: String?
    @State private var importError: String?
    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                Section {
                    Button {
                        ZoetHaptics.tap()
                        if let onBrowse { onBrowse(nil) } else { library.showDemo() }
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon("sparkles", tint: ZoetTheme.champagne)
                            Text("离线演示片库").foregroundStyle(.primary)
                            Spacer()
                            if library.selectedID == nil {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(ZoetTheme.accent)
                            }
                        }
                    }
                    .listRowBackground(ZoetTheme.panel)
                }.disabled(importing)
                Section("本地视频") {
                    NavigationLink { PhotosVideoBrowserView(library: library) } label: {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon("photo.on.rectangle.angled", tint: .pink)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("系统相册视频").foregroundStyle(.primary)
                                Text("零拷贝直连播放长视频与相簿，不占用额外存储空间")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(ZoetTheme.panel)
                    .accessibilityIdentifier("sources.photos")
                    Button {
                        ZoetHaptics.tap()
                        importingVideos = true
                    } label: {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon("square.and.arrow.down", tint: ZoetTheme.accent)
                            Text("导入视频文件").foregroundStyle(.primary)
                        }
                    }
                    .listRowBackground(ZoetTheme.panel)
                    .accessibilityIdentifier("sources.importVideos")
                    Button {
                        ZoetHaptics.tap()
                        reauthorizing = nil
                        mountingDirectory = true
                    } label: {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon("folder.badge.plus", tint: ZoetTheme.champagne)
                            Text("添加本地目录").foregroundStyle(.primary)
                        }
                    }
                    .listRowBackground(ZoetTheme.panel)
                    .accessibilityIdentifier("sources.mountDirectory")
                    if importing {
                        ProgressView("正在导入，请保持应用打开…")
                            .listRowBackground(ZoetTheme.panel)
                    }
                    if let importMessage {
                        Text(importMessage).font(.footnote).foregroundStyle(.secondary)
                            .listRowBackground(ZoetTheme.panel)
                    }
                    Text("导入会复制视频到 Zoet；添加目录只保存授权，文件仍留在原位置。播放格式取决于设备与所选播放器。")
                        .font(.footnote).foregroundStyle(.secondary)
                        .listRowBackground(ZoetTheme.panel)
                }.disabled(importing)
                Section("网络直链") {
                    let linkCount = StreamLinkStore.shared.links.count
                    NavigationLink { StreamLinksView(library: library) } label: {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon("link", tint: .indigo)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("链接与 STRM").foregroundStyle(.primary)
                                Text("HTTP(S) 视频直链与 STRM 文件 · 已保存 \(linkCount) 条")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    .listRowBackground(ZoetTheme.panel)
                    .accessibilityIdentifier("sources.links")
                }.disabled(importing)
                Section("我的来源") {
                    ForEach(library.visibleServers) { server in
                        let isSelected = library.selectedID == server.id
                        let tint: Color = switch server.kind {
                        case .jellyfin: .indigo
                        case .emby: .green
                        case .webDAV: .cyan
                        case .smb: .blue
                        case .local: ZoetTheme.champagne
                        }
                        Button {
                            ZoetHaptics.tap()
                            if let onBrowse { onBrowse(server) }
                            else { Task { await library.select(server.id) } }
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                ZStack(alignment: .bottomTrailing) {
                                    Image(systemName: server.kind.symbol)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(tint)
                                        .frame(width: 40, height: 40)
                                        .background(
                                            LinearGradient(colors: [tint.opacity(0.26), tint.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                            in: .rect(cornerRadius: 11, style: .continuous)
                                        )
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                .strokeBorder(tint.opacity(0.32), lineWidth: 0.8)
                                        }
                                    if isSelected {
                                        Circle()
                                            .fill(ZoetTheme.mint)
                                            .frame(width: 9, height: 9)
                                            .overlay { Circle().strokeBorder(ZoetTheme.panel, lineWidth: 1.5) }
                                            .offset(x: 2, y: 2)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(server.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if server.isPrivacyLocked == true {
                                            Image(systemName: "lock.fill")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.purple)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(Color.purple.opacity(0.16), in: Capsule())
                                        }
                                        if server.kind.isFileSource {
                                            let isCinema = server.effectiveFileStyle == .cinema
                                            Text(isCinema ? "海报墙" : "目录")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(isCinema ? ZoetTheme.accent : .secondary)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(isCinema ? ZoetTheme.accent.opacity(0.14) : ZoetTheme.elevated, in: Capsule())
                                        }
                                    }
                                    HStack(spacing: 5) {
                                        Text(server.kind.title)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(tint)
                                        Text("·").font(.caption2).foregroundStyle(.tertiary)
                                        Text(server.kind == .local ? (server.localBookmark == nil ? "设备内导入的视频" : "已授权本地目录") : server.address.absoluteString)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(ZoetTheme.accent)
                                }
                            }.padding(.vertical, 5)
                        }
                        .listRowBackground(ZoetTheme.panel)
                        .accessibilityIdentifier("source." + server.id.uuidString).id(server.id)
                        .swipeActions {
                            if server.kind != .local || server.localBookmark != nil { Button("移除", role: .destructive) { removing = server } }
                            if server.kind.requiresCredentials { Button("重新登录") { editing = server }.tint(.blue) }
                            else if server.localBookmark != nil { Button("重新授权") { reauthorizing = server; mountingDirectory = true }.tint(.blue) }
                        }
                        .contextMenu {
                            if server.kind.requiresCredentials { Button("编辑与重新登录") { editing = server } }
                            else if server.localBookmark != nil { Button("重新授权目录") { reauthorizing = server; mountingDirectory = true } }
                            if server.kind.isFileSource {
                                let nextStyle: FileLibraryStyle = server.effectiveFileStyle == .cinema ? .personal : .cinema
                                Button(nextStyle == .cinema ? "切换为影视海报墙" : "切换为个人目录", systemImage: nextStyle.symbol) {
                                    library.setFileLibraryStyle(nextStyle, for: server.id)
                                }
                            }
                            let locked = server.isPrivacyLocked == true
                            Button(locked ? "取消私密锁定" : "设为私密来源", systemImage: locked ? "lock.open" : "lock") {
                                library.setPrivacyLocked(!locked, for: server.id)
                            }
                        }
                    }

                }.disabled(importing)
                if library.hasPrivacyLockedSources {
                    Section("私密空间") {
                        if PrivacyLockStore.shared.isUnlocked {
                            Button {
                                ZoetHaptics.tap()
                                PrivacyLockStore.shared.lock()
                                library.enforcePrivacyLock()
                            } label: {
                                HStack(spacing: 12) {
                                    ZoetSettingsIcon("lock.open.fill", tint: .purple)
                                    Text("私密来源已解锁 · 点击立即上锁")
                                        .foregroundStyle(ZoetTheme.accent)
                                }
                            }
                            .listRowBackground(ZoetTheme.panel)
                            .accessibilityIdentifier("sources.privacy.lock")
                        } else {
                            Button {
                                ZoetHaptics.tap()
                                Task { _ = await PrivacyLockStore.shared.unlock() }
                            } label: {
                                HStack(spacing: 12) {
                                    ZoetSettingsIcon("faceid", tint: .purple)
                                    Text("解锁私密来源").foregroundStyle(.primary)
                                }
                            }
                            .listRowBackground(ZoetTheme.panel)
                            .accessibilityIdentifier("sources.privacy.unlock")
                        }
                        if let authError = PrivacyLockStore.shared.authError {
                            Text(authError).font(.caption).foregroundStyle(ZoetTheme.warning)
                                .listRowBackground(ZoetTheme.panel)
                        }
                    }
                }
                Section {
                    NavigationLink { SettingsView(library: library) } label: {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon("gearshape.fill", tint: .secondary)
                            Text("设置").foregroundStyle(.primary)
                        }
                    }
                    .listRowBackground(ZoetTheme.panel)
                }
                Section {
                    Text("Jellyfin 与 Emby 支持媒体库与服务器转码。NAS 可通过 SMB 2/3 或 WebDAV 浏览视频；SMB 使用兼容播放器，WebDAV 使用系统播放器。")
                    Text("账号凭据仅保存在此设备的系统钥匙串中。")
                }.font(.footnote).foregroundStyle(.secondary)
            }.accessibilityIdentifier("sources.list")
                .scrollContentBackground(.hidden).background(ZoetTheme.background)
                .font(ZoetTheme.Typography.body).navigationTitle("媒体来源").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button { adding = true } label: { Label("添加媒体源", systemImage: "plus") }.accessibilityIdentifier("sources.add").disabled(importing) }
                    ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() }.disabled(importing) }
                }
                .confirmationDialog("移除媒体来源", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                    if let server = removing {
                        Button("移除来源，保留已下载影片", role: .destructive) { library.remove(server); removing = nil }
                        if server.kind != .local { Button("同时删除此来源的离线影片", role: .destructive) { library.remove(server, includingDownloads: true); removing = nil } }
                    }
                    Button("取消", role: .cancel) { removing = nil }
                } message: { Text(removing?.kind == .local ? "仅移除来源和对应的本机收藏，原目录与已导入的视频文件保留。再次导入或授权可重新观看。" : "未完成的下载会停止；本机收藏与历史会移除。服务器文件不受影响。") }
                .sheet(isPresented: $adding) { AddSourceView(library: library) }
                .sheet(item: $editing) { ReconnectSourceView(library: library, server: $0) }
                .fileImporter(isPresented: $importingVideos, allowedContentTypes: [.movie, .video], allowsMultipleSelection: true) { result in
                    do {
                        let urls = try result.get()
                        guard !urls.isEmpty else { return }
                        importing = true; importMessage = nil
                        Task {
                            defer { importing = false }
                            do { let count = try await library.importLocalVideos(urls); importMessage = "已导入 \(count) 个视频。" }
                            catch { importError = error.localizedDescription }
                        }
                    } catch { importError = error.localizedDescription }
                }
                .fileImporter(isPresented: $mountingDirectory, allowedContentTypes: [.folder]) { result in
                    do {
                        let url = try result.get(), original = reauthorizing
                        reauthorizing = nil
                        Task {
                            do { try await library.mountLocalDirectory(url, replacing: original); importMessage = "目录已添加，可返回片库开始观看。" }
                            catch { importError = error.localizedDescription }
                        }
                    } catch { importError = error.localizedDescription }
                }
                .alert("本地来源", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                    Button("知道了") { importError = nil }
                } message: { Text(importError ?? "") }
                .interactiveDismissDisabled(importing)
                .onAppear { if let id = library.selectedID { proxy.scrollTo(id, anchor: .center) } }
                .onChange(of: library.selectedID) { _, id in if let id { proxy.scrollTo(id, anchor: .center) } }
                .onChange(of: adding) { _, open in if !open, let id = library.selectedID { proxy.scrollTo(id, anchor: .center) } }
            }
        }.tint(ZoetTheme.accent)
    }
}

struct AddSourceView: View {
    var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var kind: SourceKind
    init(library: LibraryStore, initialKind: SourceKind = .jellyfin) {
        self.library = library
        _kind = State(initialValue: initialKind)
    }
    @State private var name = ""
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var share = ""
    @State private var guest = false
    @State private var domain = ""
    @State private var encrypted = false
    @State private var verifiedSMB: SMBVerification?
    @State private var remembersPlayback = false
    @State private var fileStyle: FileLibraryStyle = .personal
    @State private var isPrivacyLocked = false
    @State private var discovery = LANDiscoveryModel()
    @State private var connecting = false
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    private enum Field: Hashable { case name, address, share, username, password }
    @FocusState private var focusedField: Field?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "externaldrive.badge.wifi").font(.title2).foregroundStyle(ZoetTheme.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("连接媒体服务器").font(ZoetTheme.Typography.sectionTitle)
                            Text("填写地址与账号，直接浏览现有媒体库。").font(ZoetTheme.Typography.secondary).foregroundStyle(ZoetTheme.muted)
                        }
                    }.padding(.vertical, 4)
                }.listRowBackground(Color.clear)
                Section {
                    Picker("连接方式", selection: $kind) { ForEach(SourceKind.allCases.filter(\.requiresCredentials)) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                }
                Section {
                    if discovery.services.isEmpty {
                        HStack(spacing: 10) {
                            if discovery.scanning { ProgressView() }
                            Text(discovery.scanning ? "正在扫描局域网中的 \(kind.title) 服务…" : "未发现广播服务，可重新扫描或手动填写地址")
                                .font(.footnote).foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            if !discovery.scanning {
                                Button("重新扫描") { discovery.start(for: kind) }
                                    .font(.caption.weight(.semibold))
                            }
                        }
                    } else {
                        ForEach(discovery.services) { service in
                            Button {
                                if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { name = service.name }
                                address = service.suggestedAddress
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "bonjour").foregroundStyle(ZoetTheme.accent)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(service.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                        Text(service.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Text("填入").font(.caption.weight(.semibold)).foregroundStyle(ZoetTheme.accent)
                                }
                            }
                            .accessibilityIdentifier("sources.discovered." + service.id)
                        }
                        if !discovery.scanning {
                            Button("重新扫描局域网", systemImage: "arrow.clockwise") { discovery.start(for: kind) }
                                .font(.footnote)
                        }
                    }
                } header: {
                    HStack {
                        Text("局域网发现")
                        if discovery.scanning && !discovery.services.isEmpty { ProgressView().scaleEffect(0.75) }
                    }
                }
                Section("服务器") {
                    TextField("名称（可选）", text: $name)
                        .focused($focusedField, equals: .name).submitLabel(.next).onSubmit { focusedField = .address }
                    TextField(kind == .smb ? "192.168.1.10" : kind.isCatalogSource ? "http://192.168.1.10:8096" : "https://nas.example.com:5006/video/", text: $address)
                        .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel("服务器地址")
                        .focused($focusedField, equals: .address).submitLabel(.next).onSubmit { focusedField = kind == .smb ? .share : .username }
                    if kind == .webDAV {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                webDAVTemplateButton(title: "Alist /dav (:5244)", port: 5244, path: "/dav/")
                                webDAVTemplateButton(title: "群晖 (:5005)", port: 5005, path: "/")
                                webDAVTemplateButton(title: "绿联 / 飞牛 (:5005)", port: 5005, path: "/dav/")
                            }
                        }
                    }
                    if kind == .smb {
                        TextField("共享目录，例如 video/家庭视频", text: $share)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("sources.smbShare")
                            .focused($focusedField, equals: .share).submitLabel(.next).onSubmit { focusedField = guest ? nil : .username }
                    }
                }
                Section("登录账号") {
                    if kind == .smb { Toggle("访客访问", isOn: $guest).accessibilityIdentifier("sources.smbGuest") }
                    if kind != .smb || !guest {
                    TextField("用户名", text: $username).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($focusedField, equals: .username).submitLabel(.next).onSubmit { focusedField = .password }
                    SecureField("密码", text: $password).textContentType(.password)
                        .focused($focusedField, equals: .password).submitLabel(.done).onSubmit { focusedField = nil }
                    }
                    if kind == .smb {
                        DisclosureGroup("高级选项") {
                            TextField("域（可选）", text: $domain).textInputAutocapitalization(.never).autocorrectionDisabled()
                            Toggle("要求 SMB 3 加密", isOn: $encrypted)
                        }
                        Button("测试连接") { testSMB() }.accessibilityIdentifier("sources.testSMB")
                            .disabled(address.isEmpty)
                        if let verifiedSMB {
                            Label("连接成功，可读取 \(verifiedSMB.entries.count) 个条目", systemImage: "checkmark.circle.fill")
                                .font(.caption).foregroundStyle(ZoetTheme.accent)
                        }
                    }
                }
                Section {
                    Label(kind == .smb ? "在 NAS 中启用 SMB 2/3，填写服务器地址与共享目录。只读访问，不会修改远端文件。访客访问需要服务器允许。" : kind.isCatalogSource ? "连接同一网络的 \(kind.title)，或填写可访问的远程地址。支持服务器配置的路径前缀，例如 /emby 或 /jellyfin。" : "请先在 NAS 中启用 WebDAV，并填写视频目录地址。支持 Basic 认证；服务器需要支持 Range 分段读取。", systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
                    if address.lowercased().hasPrefix("http://") { Text("此地址使用明文 HTTP，仅建议在可信局域网中使用。远程连接请使用 HTTPS。") .font(.footnote).foregroundStyle(.orange) }
                }
                if kind.isFileSource {
                    Section("展示与播放记录") {
                        Picker("展示形态", selection: $fileStyle) {
                            ForEach(FileLibraryStyle.allCases) { style in
                                Label(style.title, systemImage: style.symbol).tag(style)
                            }
                        }.accessibilityIdentifier("sources.fileStyle")
                        Toggle("记住播放进度", isOn: $remembersPlayback).accessibilityIdentifier("sources.remembersPlayback")
                        Text("选择「影视海报墙」将按片名自动聚合剧集与电影海报；开启播放进度后同步到最近观看。").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("隐私保护") {
                    Toggle("设为私密来源（面容 ID 解锁）", isOn: $isPrivacyLocked)
                        .accessibilityIdentifier("sources.privacyLock")
                    Text("开启后，此来源及关联的观看记录、收藏与搜索结果在解锁前完全隐藏。").font(.caption).foregroundStyle(.secondary)
                }
                if let error { Section { Text(error).font(.callout).foregroundStyle(.red) } }
            }.disabled(connecting).scrollContentBackground(.hidden).background(ZoetTheme.background)
                .safeAreaInset(edge: .bottom) {
                    Button(action: connect) {
                        HStack(spacing: 10) {
                            if connecting { ProgressView().tint(ZoetTheme.onAccent) }
                            Text(connecting ? "正在连接…" : "连接并打开片库").fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(ZoetTheme.onAccent)
                        .background(ZoetTheme.accent, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(connecting || address.isEmpty || (kind.isCatalogSource && username.isEmpty))
                    .opacity(connecting || address.isEmpty || (kind.isCatalogSource && username.isEmpty) ? 0.5 : 1)
                    .accessibilityIdentifier("sources.connect")
                    .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8)
                    .background(ZoetTheme.background)
                }
                .font(ZoetTheme.Typography.body).navigationTitle("添加媒体源").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { task?.cancel(); dismiss() } } }
                .interactiveDismissDisabled(connecting)
                .onAppear { discovery.start(for: kind) }
                .onChange(of: kind) { _, newKind in discovery.start(for: newKind) }
                .onDisappear { task?.cancel(); discovery.stop() }
                .onChange(of: [address, share, username, password, domain, String(guest), String(encrypted)]) { _, _ in verifiedSMB = nil }
        }.tint(ZoetTheme.accent)
    }
    private func webDAVTemplateButton(title: String, port: Int, path: String) -> some View {
        Button(title) {
            let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
            if let existing = URL(string: trimmed), let host = existing.host, !host.isEmpty {
                let scheme = existing.scheme ?? "http"
                address = "\(scheme)://\(host):\(port)\(path)"
            } else {
                address = "http://192.168.1.10:\(port)\(path)"
            }
        }
        .font(.caption.weight(.medium))
        .buttonStyle(.bordered)
    }
    private func connect() {
        connecting = true; error = nil
        task = Task {
            do {
                let url = try kind == .smb ? SMBLocation.parse(address: address, share: share).absoluteString : address
                try await library.add(name: name, kind: kind, address: url, username: kind == .smb && guest ? "" : username, password: kind == .smb && guest ? "" : password,
                    smb: kind == .smb ? SMBOptions(guest: guest, domain: domain, encrypted: encrypted) : nil,
                    verifiedSMB: kind == .smb ? verifiedSMB : nil, remembersPlayback: remembersPlayback,
                    fileLibraryStyle: kind.isFileSource ? fileStyle : nil, isPrivacyLocked: isPrivacyLocked)
                password = ""; dismiss()
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            connecting = false
        }
    }
    private func testSMB() {
        connecting = true; error = nil; verifiedSMB = nil
        task = Task {
            do {
                var candidate = MediaServer(name: name, kind: .smb, address: try SMBLocation.parse(address: address, share: share), username: guest ? "" : username)
                candidate.smb = SMBOptions(guest: guest, domain: domain, encrypted: encrypted)
                verifiedSMB = try await SMBSourceProvider.verify(server: candidate, password: guest ? "" : password)
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            connecting = false
        }
    }
}

struct GestureHelpView: View {
    @Environment(\.dismiss) private var dismiss
    private struct GestureGroup: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let items: [(symbol: String, title: String, detail: String)]
    }
    private let groups: [GestureGroup] = [
        GestureGroup(
            id: "cinema",
            title: "影院模式（电影与剧集默认）",
            subtitle: "避免误切整部影片，聚焦亮度、音量与精确定位",
            items: [
                ("sun.max", "左半屏上下滑 / 右半屏上下滑", "未放大时，左半屏调节屏幕亮度，右半屏调节音量"),
                ("playpause", "双击画面", "双击中间播放或暂停，双击左侧快退、右侧快进"),
                ("forward.fill", "单指长按画面", "临时 2.0× 倍速快进，松手即恢复原播放速度"),
                ("timeline.selection", "左右横滑预览进度", "向左回看、向右快进，松手精准跳转")
            ]
        ),
        GestureGroup(
            id: "feed",
            title: "刷片模式（家庭目录、私人频道与片段集默认）",
            subtitle: "保留快速连刷节奏，随时切换与加速",
            items: [
                ("hand.draw", "上下滑动", "未放大时直接切换下一条 / 上一条视频"),
                ("timeline.selection", "左右横滑预览进度", "拖动预览画面，快速回看或快进"),
                ("forward.fill", "单指长按画面", "临时 2.0× 倍速快进，松手即恢复原播放速度")
            ]
        ),
        GestureGroup(
            id: "common",
            title: "通用手势",
            subtitle: "所有场景下保持一致的触控体验",
            items: [
                ("arrow.up.left.and.arrow.down.right", "双指捏合与拖动", "1–4 倍缩放画面，放大后可任意方向拖动；切片后自动复位"),
                ("hand.tap", "单击 / 双指轻点", "单击显隐控制栏；双指轻点播放或暂停"),
                ("lock", "锁屏防误触", "锁定触控避免误操作，点击屏幕后可随时解锁")
            ]
        )
    ]
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.title).font(ZoetTheme.Typography.sectionTitle)
                                Text(group.subtitle).font(.caption).foregroundStyle(ZoetTheme.muted)
                            }
                            VStack(alignment: .leading, spacing: 16) {
                                ForEach(group.items, id: \.title) { item in
                                    HStack(alignment: .top, spacing: 16) {
                                        Image(systemName: item.symbol)
                                            .font(.title3.weight(.semibold))
                                            .foregroundStyle(ZoetTheme.accent)
                                            .frame(width: 34, height: 34)
                                            .background(ZoetTheme.accent.opacity(0.10), in: .rect(cornerRadius: 9))
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(item.title).font(ZoetTheme.Typography.itemTitle)
                                            Text(item.detail).font(ZoetTheme.Typography.secondary).foregroundStyle(ZoetTheme.muted)
                                        }
                                    }
                                }
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ZoetTheme.panel, in: .rect(cornerRadius: 16))
                        }
                    }
                    Text("可在「设置 → 播放」切换自动、影院或刷片手势模式。也可以通过播放按钮、上一部／下一部按钮和进度条操作，支持 iPhone 与 iPad 横竖屏。")
                        .font(.footnote)
                        .foregroundStyle(ZoetTheme.muted)
                        .padding(.top, 4)
                }.padding(20).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }.background(ZoetTheme.background).navigationTitle("手势指南").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("知道了") { dismiss() } } }
        }.tint(ZoetTheme.accent)
    }
}


struct ReconnectSourceView: View {
    var library: LibraryStore
    var server: MediaServer
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var password = ""
    @State private var busy = false
    @State private var remembersPlayback = false
    @State private var fileStyle: FileLibraryStyle = .personal
    @State private var isPrivacyLocked = false
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    var body: some View {
        NavigationStack {
            Form {
                Section("来源") {
                    TextField("名称", text: $name)
                    TextField("服务器地址", text: $address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(server.kind.isFileSource)
                    LabeledContent("账号", value: server.username)
                    SecureField("重新输入密码", text: $password)
                    if server.kind.isFileSource {
                        Picker("展示形态", selection: $fileStyle) {
                            ForEach(FileLibraryStyle.allCases) { style in
                                Label(style.title, systemImage: style.symbol).tag(style)
                            }
                        }
                        Toggle("记住播放进度", isOn: $remembersPlayback)
                    }
                    Toggle("设为私密来源（面容 ID 解锁）", isOn: $isPrivacyLocked)
                    Text("保留此来源的收藏、目录和观看记录。切换账号请添加新来源。").font(.caption).foregroundStyle(.secondary)
                }
                if let error { Text(error).foregroundStyle(.orange) }
                Button(busy ? "正在验证…" : "验证并保存") {
                    busy = true; error = nil
                    task = Task {
                        do {
                            try await library.reconnect(
                                server, name: name, address: address, password: password,
                                remembersPlayback: server.kind.isFileSource ? remembersPlayback : nil,
                                fileLibraryStyle: server.kind.isFileSource ? fileStyle : nil,
                                isPrivacyLocked: isPrivacyLocked
                            )
                            password = ""; dismiss()
                        }
                        catch { if !Task.isCancelled { self.error = error.localizedDescription } }
                        busy = false
                    }
                }.disabled(busy).accessibilityIdentifier("source.reconnect")
            }.font(ZoetTheme.Typography.body).scrollContentBackground(.hidden).background(ZoetTheme.background).navigationTitle("编辑与重新登录").navigationBarTitleDisplayMode(.inline).interactiveDismissDisabled(busy)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { task?.cancel(); dismiss() } } }
                .onAppear {
                    name = server.name
                    address = server.address.absoluteString
                    remembersPlayback = server.remembersPlayback == true
                    fileStyle = server.effectiveFileStyle
                    isPrivacyLocked = server.isPrivacyLocked == true
                }
                .onDisappear { task?.cancel() }
        }
    }
}

private struct PhotosPlaybackSelection: Identifiable {
    let id = UUID()
    let queue: PlaybackQueue
    let scopeName: String
}

struct PhotosVideoBrowserView: View {
    var library: LibraryStore
    @Environment(\.openURL) private var openURL
    @State private var status = PhotosMediaService.authorizationStatus()
    @State private var groups: [PhotosMediaService.PhotoAlbumGroup] = []
    @State private var selectedGroup: PhotosMediaService.PhotoAlbumGroup?
    @State private var videos: [Video] = []
    @State private var loadingGroups = false
    @State private var loadingVideos = false
    @State private var playing: PhotosPlaybackSelection?

    var body: some View {
        Group {
            switch status {
            case .authorized, .limited:
                authorizedContent
            case .notDetermined:
                ContentUnavailableView {
                    Label("直连系统相册视频", systemImage: "photo.on.rectangle.angled")
                } description: {
                    Text("无需复制文件，直接流式播放相册里的长视频与相簿，支持倍速、缩放、上下滑刷看和收藏片段。")
                } actions: {
                    Button("允许访问相册视频") {
                        Task {
                            status = await PhotosMediaService.requestAuthorization()
                            if status == .authorized || status == .limited {
                                await loadGroups()
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("photos.authorize")
                }
            default:
                ContentUnavailableView {
                    Label("尚未获得相册权限", systemImage: "photo.badge.exclamationmark")
                } description: {
                    Text("请在系统「设置 → 隐私与安全性 → 照片」中允许 Zoet 访问照片，即可直接播放相册视频。")
                } actions: {
                    if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        Button("打开系统设置") { openURL(settingsURL) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ZoetTheme.background.ignoresSafeArea())
        .navigationTitle("系统相册视频")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            status = PhotosMediaService.authorizationStatus()
            if status == .authorized || status == .limited {
                await loadGroups()
            }
        }
        .fullScreenCover(item: $playing) { selection in
            PlayerView(
                library: library,
                queue: selection.queue,
                scopeName: selection.scopeName,
                cinematic: false,
                returnLabel: "返回相册"
            )
        }
    }

    private var authorizedContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !groups.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(groups) { group in
                                let active = selectedGroup?.id == group.id
                                Button {
                                    selectedGroup = group
                                    Task { await loadVideos(for: group) }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: group.symbol)
                                            .font(.caption.weight(.semibold))
                                        Text(group.title)
                                            .font(.subheadline.weight(active ? .semibold : .regular))
                                        Text("\(group.count)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(active ? ZoetTheme.onAccent.opacity(0.85) : ZoetTheme.muted)
                                    }
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(active ? ZoetTheme.onAccent : .primary)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 38)
                                    .background(active ? ZoetTheme.accent : ZoetTheme.panel, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("photos.group." + group.id)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                if !videos.isEmpty {
                    HStack(spacing: 10) {
                        Button {
                            ZoetHaptics.tap()
                            startPlayback(mode: .sequential, startID: videos.first?.id)
                        } label: {
                            Label("整组连播", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(ZoetTheme.onAccent)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 42)
                                .background(ZoetTheme.accent, in: Capsule())
                        }
                        .zoetPressable(scale: 0.96)
                        .accessibilityIdentifier("photos.playSequential")

                        Button {
                            ZoetHaptics.tap()
                            startPlayback(mode: .random, startID: nil)
                        } label: {
                            Label("随机开刷", systemImage: "shuffle")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(ZoetTheme.accent)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 42)
                                .background(ZoetTheme.panel, in: Capsule())
                        }
                        .zoetPressable(scale: 0.96)
                        .accessibilityIdentifier("photos.playRandom")

                        Spacer(minLength: 0)
                        Text("\(videos.count) 条")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 16)
                }

                if loadingGroups || loadingVideos {
                    ProgressView("正在读取相册视频…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                } else if videos.isEmpty {
                    ContentUnavailableView(
                        "当前分组暂无视频",
                        systemImage: "video.slash",
                        description: Text("可以切换上方分组（如「全部相册视频」），或在系统设置中授予更多照片访问权限。")
                    )
                    .padding(.top, 24)
                } else {
                    AdaptiveMediaGrid(kind: .video) {
                        ForEach(videos) { video in
                            Button {
                                startPlayback(mode: .sequential, startID: video.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    ZStack(alignment: .bottomTrailing) {
                                        Color.clear
                                            .aspectRatio(16.0 / 10.0, contentMode: .fit)
                                            .overlay {
                                                VideoArtwork(video: video, server: nil)
                                            }
                                            .clipShape(.rect(cornerRadius: 12))
                                        if video.duration > 0 {
                                            Text(video.duration.mediaTime)
                                                .font(.caption2.weight(.semibold).monospacedDigit())
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(.black.opacity(0.68), in: .rect(cornerRadius: 6))
                                                .padding(6)
                                        }
                                    }
                                    Text(video.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    if !video.subtitle.isEmpty {
                                        Text(video.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(library.favorites.contains(video.id) ? "取消收藏" : "收藏视频",
                                       systemImage: library.favorites.contains(video.id) ? "heart.slash" : "heart") {
                                    library.remember([video])
                                    library.toggleFavorite(video)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 12)
        }
        .refreshable {
            await loadGroups()
        }
    }

    private func loadGroups() async {
        loadingGroups = true
        let fetched = await PhotosMediaService.fetchGroups()
        groups = fetched
        let preferred = selectedGroup.flatMap { current in fetched.first { $0.id == current.id } }
            ?? fetched.first(where: { $0.kind == .long5Min && $0.count > 0 })
            ?? fetched.first(where: { $0.kind == .long1Min && $0.count > 0 })
            ?? fetched.first
        selectedGroup = preferred
        loadingGroups = false
        if let preferred {
            await loadVideos(for: preferred)
        } else {
            videos = []
        }
    }

    private func loadVideos(for group: PhotosMediaService.PhotoAlbumGroup) async {
        loadingVideos = true
        let fetched = await PhotosMediaService.fetchVideos(for: group)
        videos = fetched
        library.remember(fetched)
        loadingVideos = false
    }

    private func startPlayback(mode: PlaybackMode, startID: String?) {
        guard !videos.isEmpty else { return }
        library.remember(videos)
        let queue = PlaybackQueue(videos: videos, mode: mode, startID: startID)
        playing = PhotosPlaybackSelection(queue: queue, scopeName: selectedGroup?.title ?? "系统相册")
    }
}
