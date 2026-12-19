import SwiftUI
import UniformTypeIdentifiers
import Compression

struct SubtitleControlsView: View {
    var playback: PlaybackController
    var requestImport: (SubtitleLane) -> Void
    @State private var importingFont = false
    @State private var fontMessage: String?
    @Environment(\.dismiss) private var dismiss
    @AppStorage("externalSubtitleBottom") private var bottom = 12.0
    @AppStorage("subtitleScriptMode") private var scriptModeRaw = SubtitleScriptMode.original.rawValue
    private var scriptModeBinding: Binding<SubtitleScriptMode> {
        Binding(
            get: { SubtitleScriptMode(rawValue: scriptModeRaw) ?? .original },
            set: { mode in
                scriptModeRaw = mode.rawValue
                playback.subtitles.applyScriptMode(mode)
                playback.secondarySubtitles.applyScriptMode(mode)
            }
        )
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        OnlineSubtitleSearchView(playback: playback, video: playback.current)
                    } label: {
                        Label("在线搜索字幕…", systemImage: "magnifyingglass")
                    }.accessibilityIdentifier("player.subtitle.onlineSearch")
                    NavigationLink("字幕全文与台词定位") { SubtitleTranscriptView(playback: playback) }.accessibilityIdentifier("subtitles.transcript.open")
                    NavigationLink("单句重播与 A–B 循环") { PlaybackLoopView(playback: playback) }.accessibilityIdentifier("subtitles.loop.open")
                    NavigationLink("字幕样式与预览") { SubtitleAppearanceView() }.accessibilityIdentifier("subtitles.appearance.open")
                }
                if !playback.serverSubtitleOptions.isEmpty {
                    Section {
                        NavigationLink {
                            ServerSubtitleChoices(playback: playback)
                        } label: {
                            LabeledContent("服务器字幕", value: "\(playback.serverSubtitleOptions.count) 条可选")
                        }.accessibilityIdentifier("subtitles.server.open")
                    }
                }
                laneSection(playback.subtitles)
                laneSection(playback.secondarySubtitles)
                Section("ASS 原样渲染") {
                    Text("ASS／SSA 保留原字体、颜色、定位和特效，不受普通字幕样式和底部距离设置影响。优先使用视频附带字体；缺失时可导入原字体。").font(.footnote).foregroundStyle(.secondary)
                    Button("导入字幕字体…", systemImage: "textformat") { importingFont = true }.accessibilityIdentifier("subtitles.font.import")
                    if let fontMessage { Text(fontMessage).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("显示") {
                    Picker("简繁转换", selection: scriptModeBinding) {
                        ForEach(SubtitleScriptMode.allCases) { mode in Text(mode.title).tag(mode) }
                    }.accessibilityIdentifier("player.subtitle.scriptMode")
                    Stepper("底部距离：\(Int(bottom))%", value: $bottom, in: 5...35, step: 2)
                    Text("主字幕在上，第二字幕在下。两路分别调整偏移，正值让字幕晚出现，负值让字幕早出现。").font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Button("关闭全部字幕") { playback.closeExternalSubtitles() }.accessibilityIdentifier("subtitles.closeAll")
                    if playback.subtitles.hasMemory || playback.secondarySubtitles.hasMemory {
                        Button("清除此视频的两路记忆", role: .destructive) { playback.forgetSubtitles() }.accessibilityIdentifier("subtitles.forgetAll")
                    }
                    Text("双字幕支持外部 SRT／VTT／ASS／SSA。ASS 保持各自原始布局，重叠时请选择另一字幕。先选择主字幕，再添加第二字幕。内嵌字幕使用单字幕模式；外部字幕仅显示在本机画面中。").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("subtitles.controls.list")
            .font(ZoetTheme.Typography.body).scrollContentBackground(.hidden).background(ZoetTheme.background)
            .navigationTitle("字幕控制").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() }.accessibilityIdentifier("subtitles.done") } }
        }.fileImporter(isPresented: $importingFont, allowedContentTypes: [UTType(filenameExtension: "ttf") ?? .data, UTType(filenameExtension: "otf") ?? .data, UTType(filenameExtension: "ttc") ?? .data]) { result in
            Task { @MainActor in
                do {
                    let url = try result.get()
                    try await Task.detached { try ASSFontStore.importFont(url) }.value
                    playback.subtitles.reloadASSFonts(); playback.secondarySubtitles.reloadASSFonts()
                    fontMessage = "字体已导入，当前 ASS 字幕已重新渲染。"
                } catch { fontMessage = error.localizedDescription }
            }
        }.tint(ZoetTheme.accent).presentationDetents([.large]).presentationDragIndicator(.visible)
    }
    private func currentTrack(_ session: SubtitleSession) -> String {
        guard session.lane == .primary else { return session.activeName ?? "关闭" }
        if let index = playback.serverSubtitlePendingIndex {
            return "字幕 #\(index) · " + (playback.pendingPGSStatus ?? "读取中")
        }
        if let active = session.activeName ?? playback.selectedServerSubtitle?.label ?? playback.selectedSubtitle?.displayName { return active }
        if let index = playback.failedServerSubtitleIndex { return "字幕 #\(index) 读取失败" }
        return "关闭"
    }
    @ViewBuilder private func laneSection(_ session: SubtitleSession) -> some View {
        let lane = session.lane
        let enabled = lane == .primary || playback.subtitles.hasASS || session.hasASS || !playback.subtitles.cues.isEmpty || !session.cues.isEmpty
        Section(lane.title) {
            LabeledContent("当前", value: currentTrack(session))
                .accessibilityIdentifier("subtitles." + lane.rawValue + ".name")
            if session.discovering || session.reading { ProgressView(session.reading ? "正在读取…" : "正在匹配…") }
            Button(lane == .primary ? "导入主字幕…" : "导入第二字幕…", systemImage: "doc.badge.plus") {
                requestImport(lane); dismiss()
            }.disabled(!enabled || session.reading).accessibilityIdentifier("subtitles." + lane.rawValue + ".import")
            if let saved = session.importedCopy {
                Button("使用已导入：" + saved.name) { session.useImportedCopy() }
                    .disabled(!enabled || session.reading).accessibilityIdentifier("subtitles." + lane.rawValue + ".imported")
            }
            if !session.candidates.isEmpty {
                NavigationLink {
                    SubtitleCandidateList(session: session, excludedName: lane == .secondary ? playback.subtitles.activeName : nil)
                } label: { Text("选择同目录字幕") }
                .disabled(!enabled || session.reading).accessibilityIdentifier("subtitles." + lane.rawValue + ".candidates")
            }
            if !session.cues.isEmpty || session.hasBitmap || session.hasASS {
                Stepper("时间偏移：\(session.delay, specifier: "%.1f") 秒", value: Binding(get: { session.delay }, set: { session.setDelay($0) }), in: -30...30, step: 0.1)
                    .accessibilityIdentifier("subtitles." + lane.rawValue + ".delay")
                Button("偏移归零") { session.setDelay(0) }.disabled(session.delay == 0)
                    .accessibilityIdentifier("subtitles." + lane.rawValue + ".resetDelay")
                if lane == .secondary { Button("关闭第二字幕") { session.selectEmbedded(nil, engine: playback.engineDescriptor.id) }.accessibilityIdentifier("subtitles.secondary.off") }
            }
            if let message = session.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
        }
    }
}

private struct ServerSubtitleChoices: View {
    var playback: PlaybackController
    var body: some View {
        List {
            Button("关闭字幕") { playback.closeExternalSubtitles() }.accessibilityIdentifier("subtitles.server.off")
            Section("可用字幕 · \(playback.serverSubtitleOptions.count)") {
                ForEach(playback.serverSubtitleOptions) { stream in
                    Button { playback.chooseServerSubtitle(stream) } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(TrackDisplay.summary(stream) + " · #\(stream.Index)").font(.subheadline.weight(.medium)).foregroundStyle(ZoetTheme.text)
                                if let title = stream.DisplayTitle { Text(title).font(.caption).foregroundStyle(.secondary) }
                                if !CatalogSubtitlePolicy.textCodecs.contains(stream.Codec?.lowercased() ?? "") {
                                    Text(playback.supportsClientPGS && CatalogSubtitlePolicy.pgsCodecs.contains(stream.Codec?.lowercased() ?? "") ? "PGS 图形字幕 · 客户端显示" : "图形字幕，由服务器处理").font(.caption2).foregroundStyle(.secondary)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            if playback.serverSubtitlePendingIndex == stream.Index {
                                if let status = playback.pendingPGSStatus { Text(status).font(.caption).monospacedDigit() }
                                else { ProgressView() }
                            }
                            else if playback.failedServerSubtitleIndex == stream.Index { Text("重试").foregroundStyle(ZoetTheme.accent) }
                            else if playback.selectedServerSubtitleIndex == stream.Index { Image(systemName: "checkmark").foregroundStyle(ZoetTheme.accent) }
                        }.frame(minHeight: 44).padding(.vertical, 4).contentShape(Rectangle())
                    }.disabled(playback.pictureInPicture.active)
                        .accessibilityIdentifier("subtitles.server.\(stream.Index)")
                        .accessibilityValue(playback.serverSubtitlePendingIndex == stream.Index
                            ? playback.pendingPGSStatus ?? "读取中"
                            : playback.selectedServerSubtitleIndex == stream.Index ? "已选择" : "")
                }
            }
            if let message = playback.subtitles.message { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
        }.scrollContentBackground(.hidden).background(ZoetTheme.background)
            .navigationTitle("服务器字幕").navigationBarTitleDisplayMode(.inline)
    }
}

private struct SubtitleCandidateList: View {
    var session: SubtitleSession
    var excludedName: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List(session.candidates) { candidate in
            Button {
                session.choose(candidate); dismiss()
            } label: {
                HStack {
                    Text(candidate.name).lineLimit(3)
                    Spacer()
                    if session.activeName == candidate.name { Image(systemName: "checkmark").foregroundStyle(ZoetTheme.accent) }
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.disabled(candidate.name == excludedName)
                .accessibilityIdentifier("subtitles." + session.lane.rawValue + ".sidecar." + candidate.name)
        }.font(ZoetTheme.Typography.body).scrollContentBackground(.hidden).background(ZoetTheme.background)
            .navigationTitle(session.lane.title).navigationBarTitleDisplayMode(.inline)
    }
}

struct OnlineSubtitleSearchView: View {
    var playback: PlaybackController
    var video: Video?
    var onMounted: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var token: String = Credentials.read(PlaybackPreferences.assrtTokenCredentialID) ?? ""
    @State private var tokenDraft = ""
    @State private var editingToken = false
    @State private var query = ""
    @State private var targetLane: SubtitleLane = .primary
    @State private var searching = false
    @State private var results: [AssrtSearchItem] = []
    @State private var hasSearched = false
    @State private var loadingID: Int?
    @State private var pickedFiles: [AssrtSelectableFile] = []
    @State private var pickedTitle = ""
    @State private var mountingFile = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            if token.isEmpty || editingToken {
                tokenSetupSection
            } else {
                searchControlsSection
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                }
                if !pickedFiles.isEmpty {
                    Section("从「\(pickedTitle)」选择字幕文件") {
                        ForEach(pickedFiles) { entry in
                            Button {
                                Task { await mountEntry(entry) }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.filename).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                                        if let size = entry.sizeText, !size.isEmpty {
                                            Text(size).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    if mountingFile { ProgressView() }
                                    else { Image(systemName: "arrow.down.circle").foregroundStyle(ZoetTheme.accent) }
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(mountingFile)
                        }
                        Button("返回搜索结果") { pickedFiles = []; pickedTitle = "" }
                            .foregroundStyle(.secondary)
                    }
                } else {
                    resultsSection
                }
            }
        }
        .scrollContentBackground(.hidden).background(ZoetTheme.background)
        .navigationTitle("在线搜索字幕").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !token.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editingToken ? "取消" : "Token") {
                        tokenDraft = ""
                        editingToken.toggle()
                    }
                }
            }
        }
        .onAppear {
            if query.isEmpty, let video {
                query = OnlineSubtitleQuery.suggestedQuery(
                    title: video.title,
                    seriesTitle: video.seriesTitle,
                    season: video.seasonNumber,
                    episode: video.episodeNumber
                )
            }
            if !token.isEmpty, !query.isEmpty, !hasSearched {
                Task { await search() }
            }
        }
    }

    private var tokenSetupSection: some View {
        Section {
            Text("Zoet 支持使用您自己的 Assrt（射手网伪）API Token 直连 api.assrt.net 搜索并下载字幕。Token 仅保存在本机系统钥匙串中，绝不经由任何 Zoet 服务器中转片名。")
                .font(.footnote).foregroundStyle(.secondary)
            SecureField("粘贴 Assrt API Token", text: $tokenDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("onlineSubtitle.tokenField")
            Button("保存 Token 并开始搜索") { saveToken() }
                .disabled(tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("onlineSubtitle.saveToken")
            if !token.isEmpty {
                Button("清除已保存的 Token", role: .destructive) {
                    Credentials.delete(PlaybackPreferences.assrtTokenCredentialID)
                    token = ""; tokenDraft = ""; editingToken = false
                    results = []; hasSearched = false; errorMessage = nil
                }
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.orange)
            }
        } header: {
            Text("配置 Assrt API Token")
        }
    }

    private var searchControlsSection: some View {
        Section {
            Picker("挂载位置", selection: $targetLane) {
                Text("主字幕").tag(SubtitleLane.primary)
                Text("第二字幕").tag(SubtitleLane.secondary)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("onlineSubtitle.lane")
            HStack(spacing: 8) {
                TextField("输入片名、英文名或 S01E02", text: $query)
                    .submitLabel(.search)
                    .onSubmit { Task { await search() } }
                    .accessibilityIdentifier("onlineSubtitle.query")
                Button {
                    Task { await search() }
                } label: {
                    if searching { ProgressView() }
                    else { Text("搜索").fontWeight(.semibold) }
                }
                .disabled(searching || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("onlineSubtitle.search")
            }
        }
    }

    @ViewBuilder private var resultsSection: some View {
        if searching && results.isEmpty {
            Section {
                HStack { Spacer(); ProgressView("正在搜索字幕…"); Spacer() }.padding(.vertical, 12)
            }
        } else if hasSearched && results.isEmpty {
            Section {
                ContentUnavailableView("未找到匹配字幕", systemImage: "captions.bubble",
                                       description: Text("可尝试精简关键词或改用英文片名重新搜索。"))
            }
        } else if !results.isEmpty {
            Section("搜索结果 · \(results.count)") {
                ForEach(results) { item in
                    Button {
                        Task { await selectResult(item) }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.displayName).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                                HStack(spacing: 8) {
                                    if let subtype = item.subtype, !subtype.isEmpty {
                                        let isASS = subtype.uppercased().contains("ASS") || subtype.uppercased().contains("SSA")
                                        Text(subtype.uppercased()).font(.caption2.weight(.bold))
                                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                                            .background((isASS ? ZoetTheme.champagne : ZoetTheme.accent).opacity(0.18), in: Capsule())
                                            .overlay(Capsule().strokeBorder((isASS ? ZoetTheme.champagne : ZoetTheme.accent).opacity(0.45), lineWidth: 0.6))
                                            .foregroundStyle(isASS ? ZoetTheme.champagne : ZoetTheme.accent)
                                    }
                                    if let lang = item.languageDescription, !lang.isEmpty {
                                        Text(lang).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    if let date = item.shortUploadDate {
                                        Text(date).font(.caption2).foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            Spacer(minLength: 8)
                            if loadingID == item.id { ProgressView() }
                            else { Image(systemName: "arrow.down.circle").foregroundStyle(ZoetTheme.accent) }
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(loadingID != nil || mountingFile)
                }
            }
        }
    }

    private func saveToken() {
        let cleaned = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        do {
            try Credentials.save(cleaned, for: PlaybackPreferences.assrtTokenCredentialID)
            token = cleaned
            tokenDraft = ""
            editingToken = false
            errorMessage = nil
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { await search() }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !token.isEmpty else { return }
        searching = true; errorMessage = nil; pickedFiles = []; pickedTitle = ""
        defer { searching = false; hasSearched = true }
        do {
            results = try await AssrtSubtitleClient.search(query: q, token: token)
        } catch {
            errorMessage = error.localizedDescription
            results = []
        }
    }

    private func selectResult(_ item: AssrtSearchItem) async {
        loadingID = item.id; errorMessage = nil
        defer { loadingID = nil }
        do {
            let detail = try await AssrtSubtitleClient.detail(id: item.id, token: token)
            let directFiles = detail.directSubtitleFiles
            if directFiles.count == 1, let only = directFiles.first {
                await mountEntry(only)
                return
            }
            if directFiles.count > 1 {
                pickedTitle = item.displayName
                pickedFiles = directFiles
                return
            }
            if let urlString = detail.url, let url = URL(string: urlString) {
                let name = detail.filename ?? url.lastPathComponent
                let ext = (name as NSString).pathExtension.lowercased()
                if ["srt", "ass", "ssa", "vtt"].contains(ext) {
                    let data = try await AssrtSubtitleClient.downloadBounded(url: url)
                    try await applyDownloaded(data: data, filename: name)
                    return
                }
                if ext == "zip" {
                    let archive = try await AssrtSubtitleClient.downloadBounded(url: url)
                    let extracted = MiniZipExtractor.extractSubtitleFiles(from: archive)
                    if extracted.count == 1, let only = extracted.first {
                        try await applyDownloaded(data: only.data, filename: only.filename)
                        return
                    }
                    if extracted.count > 1 {
                        pickedTitle = item.displayName
                        pickedFiles = extracted.map {
                            AssrtSelectableFile(filename: $0.filename, url: nil, inMemoryData: $0.data,
                                                sizeText: ByteCountFormatter.string(fromByteCount: Int64($0.data.count), countStyle: .file))
                        }
                        return
                    }
                    throw MediaError.message("压缩包内未找到 SRT／ASS／SSA／VTT 字幕文件，请选择另一条结果。")
                }
                let kind = ext.isEmpty ? "归档" : ext.uppercased()
                throw MediaError.message("该字幕包为 \(kind) 压缩格式且未提供单文件直链，请选择另一条结果。")
            }
            throw MediaError.message("此结果没有可下载的字幕文件链接。")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func mountEntry(_ entry: AssrtSelectableFile) async {
        mountingFile = true; errorMessage = nil
        defer { mountingFile = false }
        do {
            let data: Data
            if let cached = entry.inMemoryData {
                data = cached
            } else if let url = entry.url {
                data = try await AssrtSubtitleClient.downloadBounded(url: url)
            } else {
                throw MediaError.message("无效的字幕下载地址。")
            }
            try await applyDownloaded(data: data, filename: entry.filename)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyDownloaded(data: Data, filename: String) async throws {
        let session = targetLane == .primary ? playback.subtitles : playback.secondarySubtitles
        try await session.importDownloadedData(data, filename: filename)
        ZoetHaptics.success()
        onMounted?(filename)
        dismiss()
    }
}

private struct AssrtSearchItem: Identifiable, Decodable, Sendable {
    struct Lang: Decodable, Sendable { var desc: String? }
    let id: Int
    var native_name: String?
    var videoname: String?
    var subtype: String?
    var lang: Lang?
    var upload_time: String?

    var displayName: String {
        let native = native_name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !native.isEmpty { return native }
        let video = videoname?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return video.isEmpty ? "字幕 #\(id)" : video
    }
    var languageDescription: String? { lang?.desc?.trimmingCharacters(in: .whitespacesAndNewlines) }
    var shortUploadDate: String? {
        guard let upload_time, !upload_time.isEmpty else { return nil }
        return String(upload_time.prefix(10))
    }
}

private struct AssrtSelectableFile: Identifiable, Sendable {
    let id = UUID()
    let filename: String
    let url: URL?
    let inMemoryData: Data?
    let sizeText: String?
}

private struct AssrtDetailItem: Decodable, Sendable {
    struct FileEntry: Decodable, Sendable {
        var f: String?
        var url: String?
        var s: String?
    }
    var id: Int?
    var filename: String?
    var url: String?
    var filelist: [FileEntry]?

    var directSubtitleFiles: [AssrtSelectableFile] {
        (filelist ?? []).compactMap { entry in
            guard let name = entry.f?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  let urlString = entry.url, let url = URL(string: urlString),
                  ["srt", "ass", "ssa", "vtt"].contains((name as NSString).pathExtension.lowercased()) else { return nil }
            return AssrtSelectableFile(filename: (name as NSString).lastPathComponent, url: url, inMemoryData: nil, sizeText: entry.s)
        }
    }
}

private enum AssrtSubtitleClient {
    private static let maxDownloadBytes = 10 * 1024 * 1024

    private struct SearchEnvelope: Decodable {
        struct SubBody: Decodable { var subs: [AssrtSearchItem]? }
        var status: Int?
        var errmsg: String?
        var sub: SubBody?
    }

    private struct DetailEnvelope: Decodable {
        struct SubBody: Decodable { var subs: [AssrtDetailItem]? }
        var status: Int?
        var errmsg: String?
        var sub: SubBody?
    }

    static func search(query: String, token: String) async throws -> [AssrtSearchItem] {
        var components = URLComponents(string: "https://api.assrt.net/v1/sub/search")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "cnt", value: "15"),
            URLQueryItem(name: "token", value: token)
        ]
        guard let url = components.url else { throw MediaError.message("无法构建搜索请求。") }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw MediaError.message("Assrt 接口暂时不可用，请稍后重试。")
        }
        let envelope = try JSONDecoder().decode(SearchEnvelope.self, from: data)
        if let status = envelope.status, status != 0 {
            throw MediaError.message(envelope.errmsg ?? "Assrt 搜索失败（错误码 \(status)），请检查 Token。")
        }
        return envelope.sub?.subs ?? []
    }

    static func detail(id: Int, token: String) async throws -> AssrtDetailItem {
        var components = URLComponents(string: "https://api.assrt.net/v1/sub/detail")!
        components.queryItems = [
            URLQueryItem(name: "id", value: String(id)),
            URLQueryItem(name: "token", value: token)
        ]
        guard let url = components.url else { throw MediaError.message("无法构建字幕详情请求。") }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw MediaError.message("无法读取字幕详情，请稍后重试。")
        }
        let envelope = try JSONDecoder().decode(DetailEnvelope.self, from: data)
        if let status = envelope.status, status != 0 {
            throw MediaError.message(envelope.errmsg ?? "读取字幕详情失败（错误码 \(status)）。")
        }
        guard let first = envelope.sub?.subs?.first else {
            throw MediaError.message("服务器未返回字幕文件详情。")
        }
        return first
    }

    static func downloadBounded(url: URL) async throws -> Data {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            throw MediaError.message("不支持的字幕下载协议。")
        }
        let request = URLRequest(url: url, timeoutInterval: 30)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw MediaError.message("字幕下载失败，请稍后重试。")
        }
        if response.expectedContentLength > Int64(maxDownloadBytes) {
            throw MediaError.message("字幕文件超过 10 MB 限制，已停止下载。")
        }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count > maxDownloadBytes {
                throw MediaError.message("字幕文件超过 10 MB 限制，已停止下载。")
            }
        }
        return data
    }
}

private enum MiniZipExtractor {
    struct Entry: Sendable {
        let filename: String
        let data: Data
    }

    private static let allowedExtensions: Set<String> = ["srt", "ass", "ssa", "vtt"]

    static func extractSubtitleFiles(from archive: Data) -> [Entry] {
        guard archive.count >= 22 else { return [] }
        let bytes = [UInt8](archive)

        func u16(_ offset: Int) -> Int {
            Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
        }
        func u32(_ offset: Int) -> Int {
            Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8) | (Int(bytes[offset + 2]) << 16) | (Int(bytes[offset + 3]) << 24)
        }

        // Locate End of Central Directory (PK\x05\x06)
        let searchStart = max(0, bytes.count - 65_557)
        var eocdOffset: Int?
        var idx = bytes.count - 22
        while idx >= searchStart {
            if bytes[idx] == 0x50, bytes[idx + 1] == 0x4B, bytes[idx + 2] == 0x05, bytes[idx + 3] == 0x06 {
                eocdOffset = idx
                break
            }
            idx -= 1
        }
        guard let eocd = eocdOffset else { return [] }
        let totalEntries = u16(eocd + 10)
        let cdOffset = u32(eocd + 16)
        guard cdOffset >= 0, cdOffset < bytes.count else { return [] }

        var cursor = cdOffset
        var entries: [Entry] = []
        for _ in 0..<min(totalEntries, 256) {
            guard cursor + 46 <= bytes.count,
                  bytes[cursor] == 0x50, bytes[cursor + 1] == 0x4B, bytes[cursor + 2] == 0x01, bytes[cursor + 3] == 0x02 else { break }
            let method = u16(cursor + 10)
            let compressedSize = u32(cursor + 20)
            let uncompressedSize = u32(cursor + 24)
            let nameLen = u16(cursor + 28)
            let extraLen = u16(cursor + 30)
            let commentLen = u16(cursor + 32)
            let localHeaderOffset = u32(cursor + 42)
            let nextCursor = cursor + 46 + nameLen + extraLen + commentLen
            guard nextCursor <= bytes.count else { break }
            defer { cursor = nextCursor }

            let nameBytes = Data(bytes[(cursor + 46)..<(cursor + 46 + nameLen)])
            let rawName = String(data: nameBytes, encoding: .utf8) ?? String(data: nameBytes, encoding: .isoLatin1) ?? ""
            guard !rawName.isEmpty, !rawName.hasSuffix("/"), !rawName.contains("__MACOSX") else { continue }
            let filename = (rawName as NSString).lastPathComponent
            let ext = (filename as NSString).pathExtension.lowercased()
            guard allowedExtensions.contains(ext),
                  compressedSize >= 0, uncompressedSize > 0,
                  uncompressedSize <= SubtitleDocument.maximumBytes,
                  localHeaderOffset >= 0, localHeaderOffset + 30 <= bytes.count,
                  bytes[localHeaderOffset] == 0x50, bytes[localHeaderOffset + 1] == 0x4B,
                  bytes[localHeaderOffset + 2] == 0x03, bytes[localHeaderOffset + 3] == 0x04 else { continue }

            let localNameLen = u16(localHeaderOffset + 26)
            let localExtraLen = u16(localHeaderOffset + 28)
            let payloadStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let payloadEnd = payloadStart + compressedSize
            guard payloadStart >= 0, payloadEnd <= bytes.count else { continue }

            if method == 0 {
                entries.append(Entry(filename: filename, data: Data(bytes[payloadStart..<payloadEnd])))
            } else if method == 8 {
                let capacity = uncompressedSize
                var output = Data(count: capacity)
                let decodedCount: Int = output.withUnsafeMutableBytes { dstBuf in
                    bytes[payloadStart..<payloadEnd].withUnsafeBytes { srcBuf in
                        guard let dst = dstBuf.bindMemory(to: UInt8.self).baseAddress,
                              let src = srcBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                        return compression_decode_buffer(dst, capacity, src, compressedSize, nil, COMPRESSION_ZLIB)
                    }
                }
                if decodedCount > 0 {
                    output.count = decodedCount
                    entries.append(Entry(filename: filename, data: output))
                }
            }
            if entries.count >= 20 { break }
        }
        return entries
    }
}
