import SwiftUI
import AVKit
import UniformTypeIdentifiers

struct SettingsView: View {
    var library: LibraryStore
    @State private var syncService = CloudSyncService.shared
    @AppStorage("appAppearance") private var appearance = ZoetAppearance.system.rawValue
    @AppStorage("preferredAudioLanguage") private var audio = ""
    @AppStorage("preferredSubtitleLanguage") private var subtitle = ""
    @AppStorage("forcedSubtitlesOnly") private var forced = false
    @AppStorage("subtitleScale") private var scale = 100.0
    @AppStorage("subtitleScriptMode") private var subtitleScript = SubtitleScriptMode.original.rawValue
    @AppStorage("cellularPlayback") private var cellular = true
    @AppStorage("downloadWiFiOnly") private var wifi = true
    @AppStorage("downloadLimitGB") private var limit = 20
    @AppStorage("seekInterval") private var seek = 10.0
    @AppStorage("controlsDelay") private var delay = 3.0
    @AppStorage("playerGestureMode") private var gestureMode = PlayerGestureMode.automatic.rawValue
    @AppStorage("privacyAutoLockOnBackground") private var autoLock = true
    @AppStorage("privacyBackgroundBlur") private var backgroundBlur = true
    @State private var sourcesOpen = false
    @State private var clearing = false
    @State private var message: String?
    @State private var exportPromptOpen = false
    @State private var exportDocument: ZoetBackupDocument?
    @State private var fileExporterOpen = false
    @State private var fileImporterOpen = false
    @State private var pendingImportData: PendingBackupImport?
    @State private var backupStatus: String?
    @State private var backupError: String?
    @State private var deepLinkCopied = false
    var body: some View {
        Form {
            Section("媒体") {
                Button {
                    ZoetHaptics.tap()
                    sourcesOpen = true
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("externaldrive.fill", tint: ZoetTheme.accent)
                        Text("媒体来源").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                NavigationLink { WorkspaceTasksView(library: library) } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("arrow.down.circle.fill", tint: .cyan)
                        Text("任务与离线").foregroundStyle(.primary)
                    }
                }
                .listRowBackground(ZoetTheme.panel)
            }
            Section("外观") {
                Picker(selection: $appearance) {
                    ForEach(ZoetAppearance.allCases) { mode in Text(mode.title).tag(mode.rawValue) }
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("circle.lefthalf.filled", tint: .indigo)
                        Text("显示模式")
                    }
                }
                .accessibilityIdentifier("settings.appearance")
                .listRowBackground(ZoetTheme.panel)
                HStack(spacing: 12) {
                    ZoetSettingsIcon("square.grid.2x2.fill", tint: .purple)
                    MediaDensityPicker()
                }
                .listRowBackground(ZoetTheme.panel)
            }
            Section {
                Toggle(isOn: $cellular) {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("antenna.radiowaves.left.and.right", tint: .green)
                        Text("允许蜂窝网络播放")
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                Picker(selection: $gestureMode) {
                    ForEach(PlayerGestureMode.allCases) { mode in Text(mode.title).tag(mode.rawValue) }
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("hand.draw.fill", tint: .cyan)
                        Text("画面手势")
                    }
                }
                .accessibilityIdentifier("settings.gestureMode")
                .listRowBackground(ZoetTheme.panel)
                Picker(selection: $seek) {
                    ForEach([5.0, 10, 15, 30], id: \.self) { Text("\(Int($0)) 秒").tag($0) }
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("goforward.10", tint: ZoetTheme.accent)
                        Text("快进与快退")
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                Picker(selection: $delay) {
                    ForEach([3.0, 5, 8], id: \.self) { Text("\(Int($0)) 秒").tag($0) }
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("timer", tint: .teal)
                        Text("控制栏自动隐藏")
                    }
                }
                .listRowBackground(ZoetTheme.panel)

            } header: { Text("播放") } footer: { Text("画面手势默认自动按场景切换：影视播放上下拖动调亮度与音量，目录与频道上下滑动切换视频。播放器优先使用原画，必要时请求 Jellyfin 或 Emby 转码。服务器需允许当前账号转码。") }
            Section {
                languagePicker("首选声音", symbol: "speaker.wave.2.fill", tint: ZoetTheme.champagne, selection: $audio, allowOff: false)
                    .listRowBackground(ZoetTheme.panel)
                languagePicker("首选字幕", symbol: "captions.bubble.fill", tint: ZoetTheme.champagne, selection: $subtitle, allowOff: true)
                    .listRowBackground(ZoetTheme.panel)
                Toggle(isOn: $forced) {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("text.badge.checkmark", tint: .orange)
                        Text("仅匹配强制字幕")
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                Picker(selection: $scale) {
                    ForEach([80.0, 100, 125, 150], id: \.self) { Text("\(Int($0))%").tag($0) }
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("textformat.size", tint: ZoetTheme.champagne)
                        Text("文字字幕大小")
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                Picker(selection: $subtitleScript) {
                    ForEach(SubtitleScriptMode.allCases) { mode in Text(mode.title).tag(mode.rawValue) }
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("character.book.closed.fill", tint: .amberFallback)
                        Text("字幕简繁转换")
                    }
                }
                .accessibilityIdentifier("settings.subtitleScript")
                .listRowBackground(ZoetTheme.panel)

            } header: { Text("声音与字幕") } footer: { Text("优先按语言匹配下一集；找不到时使用服务器默认。字幕大小适用于系统文字字幕，简繁转换会实时作用于外挂与服务器文本/ASS字幕。") }
            Section {
                KeychainTokenRow(
                    title: "TMDB API Key / Read Token",
                    placeholder: "输入 TMDB API Key 或 Read Access Token",
                    symbol: "film.stack.fill",
                    tint: ZoetTheme.champagne,
                    credentialID: PlaybackPreferences.tmdbKeyCredentialID,
                    accessibilityID: "settings.tmdbKey"
                )
                .listRowBackground(ZoetTheme.panel)
                KeychainTokenRow(
                    title: "Assrt 在线字幕 Token",
                    placeholder: "输入 Assrt（射手网伪）API Token",
                    symbol: "globe.badge.chevron.backward",
                    tint: .orange,
                    credentialID: PlaybackPreferences.assrtTokenCredentialID,
                    accessibilityID: "settings.assrtToken"
                )
                .listRowBackground(ZoetTheme.panel)
            } header: { Text("刮削与在线字幕") } footer: { Text("密钥仅保存在本机系统钥匙串中，绝不上传至任何 Zoet 服务器。仅在您配置密钥并主动使用时，本机才会直连 TMDB 或 Assrt 接口。") }
            Section {
                Toggle(isOn: Binding(
                    get: { syncService.isEnabled },
                    set: { enabled in
                        syncService.isEnabled = enabled
                        if enabled {
                            Task { await syncService.syncNow(library: library) }
                        }
                    }
                )) {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("icloud.fill", tint: .cyan)
                        Text("iCloud 自动同步")
                    }
                }
                .accessibilityIdentifier("settings.icloud.toggle")
                .listRowBackground(ZoetTheme.panel)
                Button {
                    ZoetHaptics.tap()
                    Task { await syncService.syncNow(library: library) }
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("arrow.triangle.2.circlepath.icloud.fill", tint: .blue)
                        Text(syncService.isSyncing ? "正在与 iCloud 同步…" : "立即与 iCloud 同步")
                            .foregroundStyle(.primary)
                        Spacer()
                        if syncService.isSyncing {
                            ProgressView()
                        } else if let date = syncService.lastSyncedAt {
                            Text(date.formatted(date: .omitted, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(syncService.isSyncing || !syncService.isEnabled)
                .accessibilityIdentifier("settings.icloud.syncNow")
                .listRowBackground(ZoetTheme.panel)
                if !syncService.syncStatus.isEmpty {
                    Text(syncService.syncStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .listRowBackground(ZoetTheme.panel)
                }
                Button {
                    ZoetHaptics.tap()
                    backupError = nil
                    exportPromptOpen = true
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("lock.doc.fill", tint: ZoetTheme.accent)
                        Text("导出加密全量备份 (.zoetbackup)…").foregroundStyle(.primary)
                    }
                }
                .accessibilityIdentifier("settings.backup.export")
                .listRowBackground(ZoetTheme.panel)
                Button {
                    ZoetHaptics.tap()
                    backupError = nil
                    fileImporterOpen = true
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("arrow.counterclockwise.circle.fill", tint: .indigo)
                        Text("从备份文件恢复…").foregroundStyle(.primary)
                    }
                }
                .accessibilityIdentifier("settings.backup.import")
                .listRowBackground(ZoetTheme.panel)
                if let backupStatus {
                    Text(backupStatus).font(.caption).foregroundStyle(ZoetTheme.accent)
                        .listRowBackground(ZoetTheme.panel)
                }
                if let backupError {
                    Text(backupError).font(.caption).foregroundStyle(.orange)
                        .listRowBackground(ZoetTheme.panel)
                }
            } header: { Text("iCloud 同步与备份迁移") } footer: { Text("iCloud 自动同步网络媒体来源、观看进度、收藏、私人频道、时刻与片段集（不含单机本地目录与密码）。全量加密备份在设备本地使用 AES-GCM 加密，可按需打包凭据用于换机迁移。") }
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("URL Scheme 播放模板")
                        .font(.subheadline.weight(.medium))
                    Text("zoet://play?url=<编码后的视频链接>&title=<片名>")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 2)
                .listRowBackground(ZoetTheme.panel)
                Button {
                    ZoetHaptics.success()
                    UIPasteboard.general.string = "zoet://play?url="
                    deepLinkCopied = true
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon(deepLinkCopied ? "checkmark.circle.fill" : "link.badge.plus", tint: .indigo)
                        Text(deepLinkCopied ? "已复制调用模板：zoet://play?url=" : "复制 URL 调用模板")
                            .foregroundStyle(.primary)
                    }
                }
                .accessibilityIdentifier("settings.deeplink.copy")
                .listRowBackground(ZoetTheme.panel)
            } header: { Text("外部调用与快捷指令") } footer: { Text("可在 Alist、OpenList 或浏览器脚本中将外部播放器设为 zoet://play?url=。也支持在 Apple「快捷指令」中调用「继续观看上次影片」「用 Zoet 播放视频直链」与「开启 Zoet 私人频道」。") }
            Section {
                if library.hasPrivacyLockedSources {
                    let privacy = PrivacyLockStore.shared
                    Button {
                        ZoetHaptics.tap()
                        if privacy.isUnlocked {
                            privacy.lock()
                        } else {
                            Task { _ = await privacy.unlock() }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon(privacy.isUnlocked ? "lock.fill" : "faceid", tint: .purple)
                            Text(privacy.isUnlocked ? "立即上锁私密空间" : "使用面容 ID 解锁私密空间")
                                .foregroundStyle(.primary)
                        }
                    }
                    .accessibilityIdentifier("settings.privacyToggle")
                    .listRowBackground(ZoetTheme.panel)
                    if let authError = privacy.authError {
                        Text(authError).font(.caption).foregroundStyle(.orange)
                            .listRowBackground(ZoetTheme.panel)
                    }
                }
                Toggle(isOn: $autoLock) {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("lock.shield.fill", tint: .purple)
                        Text("切到后台时自动重新上锁")
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                Toggle(isOn: $backgroundBlur) {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("eye.slash.fill", tint: .indigo)
                        Text("多任务切换时模糊遮挡画面")
                    }
                }
                .listRowBackground(ZoetTheme.panel)
            } header: { Text("隐私与安全") } footer: { Text("可在「媒体来源」中将任意服务器或目录设为私密来源；未解锁时其内容、观看历史与收藏都会保持隐藏。") }
            Section {
                if let message = library.storageMessage {
                    Label(message, systemImage: "externaldrive.badge.exclamationmark").font(.footnote).foregroundStyle(.orange)
                        .accessibilityIdentifier("settings.storageStatus")
                        .listRowBackground(ZoetTheme.panel)
                }
                Toggle(isOn: $wifi) {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("wifi", tint: .green)
                        Text("新下载仅使用 Wi-Fi")
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                Picker(selection: $limit) {
                    ForEach([5, 10, 20, 50, 100], id: \.self) { Text("\($0) GB").tag($0) }
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("internaldrive.fill", tint: ZoetTheme.accent)
                        Text("离线容量预算")
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                ForEach(library.servers.filter { $0.kind == .jellyfin }) { server in
                    NavigationLink { RotationQueueView(library: library, server: server) } label: {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon("rotate.right", tint: .orange)
                            Text("旋转任务 · " + server.name).foregroundStyle(.primary)
                        }
                    }
                    .listRowBackground(ZoetTheme.panel)
                }
                NavigationLink { MediaCleanupView(library: library) } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("externaldrive.badge.checkmark", tint: .green)
                        Text("空间清理 · 旋转备份与回收视频").foregroundStyle(.primary)
                    }
                }
                .accessibilityIdentifier("settings.cleanup")
                .listRowBackground(ZoetTheme.panel)
                NavigationLink { DownloadsView(library: library) } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("arrow.down.circle.fill", tint: ZoetTheme.accent)
                        Text("管理离线下载").foregroundStyle(.primary)
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                Button {
                    ZoetHaptics.tap()
                    clearing = true
                    Task {
                        for server in library.servers { await MediaCache.shared.clear(server: server) }
                        await ArtworkCache.shared.clear(); clearing = false; message = "已清理缓存，收藏、进度和下载文件保留。"
                    }
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("sparkles.rectangle.stack", tint: .teal)
                        Text(clearing ? "正在清理…" : "清理海报与媒体缓存").foregroundStyle(.primary)
                    }
                }
                .disabled(clearing)
                .accessibilityIdentifier("settings.clearCache")
                .listRowBackground(ZoetTheme.panel)
                if let message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                        .listRowBackground(ZoetTheme.panel)
                }

            } header: { Text("下载与存储") } footer: { Text("Wi-Fi 偏好仅作用于新下载；已暂停的任务可继续。") }
            Section {
                NavigationLink { DiagnosticView(diagnostic: PlaybackController.lastDiagnostic) } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("waveform.path.ecg", tint: .cyan)
                        Text("最近一次播放诊断").foregroundStyle(.primary)
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                NavigationLink { GestureHelpView() } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("book.pages.fill", tint: ZoetTheme.accent)
                        Text("操作指南").foregroundStyle(.primary)
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                NavigationLink { PrivacySupportView() } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("hand.raised.fill", tint: .indigo)
                        Text("数据、隐私与帮助").foregroundStyle(.primary)
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                NavigationLink { OpenSourceNoticesView() } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("chevron.left.forwardslash.chevron.right", tint: .secondary)
                        Text("开源组件").foregroundStyle(.primary)
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                LabeledContent {
                    Text(PlaybackPreferences.appVersion).font(ZoetTheme.Typography.technical)
                } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("info.circle.fill", tint: ZoetTheme.champagne)
                        Text("版本")
                    }
                }
                .listRowBackground(ZoetTheme.panel)

            } header: { Text("帮助与反馈") } footer: { Text("反馈时请附版本、设备和复现步骤。诊断导出前可预览，内容不包含片名、服务器地址或凭据。") }
        }
            .sheet(isPresented:$sourcesOpen) { SourcesView(library:library) }
            .sheet(isPresented: $exportPromptOpen) {
                BackupExportSheet { password, includeCredentials in
                    let data = try syncService.exportBackup(library: library, password: password, includeCredentials: includeCredentials)
                    exportDocument = ZoetBackupDocument(data: data)
                    exportPromptOpen = false
                    fileExporterOpen = true
                }
            }
            .sheet(item: $pendingImportData) { pending in
                BackupImportPasswordSheet(filename: pending.filename) { password in
                    let summary = try await syncService.importBackup(pending.data, into: library, password: password)
                    backupStatus = summary
                    backupError = nil
                    pendingImportData = nil
                }
            }
            .fileExporter(
                isPresented: $fileExporterOpen,
                document: exportDocument,
                contentType: .data,
                defaultFilename: "Zoet-Backup.zoetbackup"
            ) { result in
                exportDocument = nil
                switch result {
                case .success:
                    backupStatus = "加密备份文件已导出。"
                    backupError = nil
                case .failure(let error):
                    backupError = "导出失败：" + error.localizedDescription
                }
            }
            .fileImporter(
                isPresented: $fileImporterOpen,
                allowedContentTypes: [.data, .item]
            ) { result in
                switch result {
                case .success(let url):
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let values = try url.resourceValues(forKeys: [.fileSizeKey])
                        if let size = values.fileSize, size > 25 * 1024 * 1024 {
                            backupError = "备份文件超过 25 MB 限制，请确认选择了正确的 .zoetbackup 文件。"
                            return
                        }
                        let data = try Data(contentsOf: url)
                        pendingImportData = PendingBackupImport(filename: url.lastPathComponent, data: data)
                        backupError = nil
                    } catch {
                        backupError = "无法读取备份文件：" + error.localizedDescription
                    }
                case .failure(let error):
                    backupError = "无法打开备份文件：" + error.localizedDescription
                }
            }
            .tint(ZoetTheme.accent)
            .listSectionSpacing(16).scrollContentBackground(.hidden).background(ZoetTheme.background)
            .font(.body).navigationTitle("设置").navigationBarTitleDisplayMode(.inline).accessibilityIdentifier("settings.screen")
    }
    private func languagePicker(_ title: String, symbol: String, tint: Color, selection: Binding<String>, allowOff: Bool) -> some View {
        Picker(selection: selection) {
            Text("服务器默认").tag("")
            if allowOff { Text("关闭字幕").tag("off") }
            Text("中文").tag("zh"); Text("英语").tag("en"); Text("日语").tag("ja"); Text("韩语").tag("ko")
        } label: {
            HStack(spacing: 12) {
                ZoetSettingsIcon(symbol, tint: tint)
                Text(title)
            }
        }
    }
}

private extension Color {
    static let amberFallback = Color(red: 0.96, green: 0.68, blue: 0.25)
}

private struct KeychainTokenRow: View {
    let title: String
    let placeholder: String
    var symbol: String = "key.fill"
    var tint: Color = ZoetTheme.accent
    let credentialID: UUID
    let accessibilityID: String

    @State private var configured = false
    @State private var editing = false
    @State private var draft = ""
    @State private var statusMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                draft = ""
                statusMessage = nil
                editing.toggle()
            } label: {
                HStack(spacing: 12) {
                    ZoetSettingsIcon(symbol, tint: tint)
                    Text(title).foregroundStyle(.primary)
                    Spacer()
                    Text(configured ? "已配置" : "未配置")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(configured ? ZoetTheme.accent : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(configured ? ZoetTheme.accent.opacity(0.14) : ZoetTheme.elevated, in: Capsule())
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(accessibilityID)
            if editing {
                SecureField(placeholder, text: $draft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack(spacing: 12) {
                    Button("保存") {
                        let cleaned = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleaned.isEmpty else { return }
                        do {
                            try Credentials.save(cleaned, for: credentialID)
                            configured = true
                            draft = ""
                            editing = false
                            statusMessage = nil
                        } catch {
                            statusMessage = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if configured {
                        Button("清除", role: .destructive) {
                            Credentials.delete(credentialID)
                            configured = false
                            draft = ""
                            editing = false
                            statusMessage = nil
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                    Button("取消") {
                        draft = ""
                        editing = false
                        statusMessage = nil
                    }
                    .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
            if let statusMessage {
                Text(statusMessage).font(.caption).foregroundStyle(.orange)
            }
        }
        .onAppear {
            let stored = Credentials.read(credentialID)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            configured = !stored.isEmpty
        }
    }
}

private struct OpenSourceNoticesView: View {
    private var notices: String {
        let names = ["ThirdPartyNotices", "MobileVLCKit-LGPL-2.1", "SubtitleFont-OFL"]
        return names.compactMap { name in
            Bundle.main.url(forResource: name, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }.joined(separator: "\n\n")
    }
    var body: some View {
        ScrollView { Text(notices).font(.footnote).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding() }
            .navigationTitle("开源组件").navigationBarTitleDisplayMode(.inline)
    }
}

struct DiagnosticView: View {
    let diagnostic: PlaybackDiagnostic
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    MediaInfoChip(diagnostic.state, symbol: "waveform.path.ecg", emphasized: true)
                    Spacer()
                    Text(diagnostic.version).font(ZoetTheme.Typography.technical).foregroundStyle(ZoetTheme.muted)
                }
                if let elapsed = diagnostic.totalStartupElapsedSeconds {
                    VStack(spacing: 8) {
                        LabeledContent(diagnostic.firstFrameSeconds == nil ? "起播已等待" : "起播总耗时", value: String(format: "%.1f 秒", elapsed))
                        if let times = diagnostic.playbackInfoSeconds {
                            ForEach(times.indices, id: \.self) { index in
                                LabeledContent("取址请求 \(index + 1)", value: String(format: "%.2f 秒", times[index]))
                            }
                        }
                        if let time = diagnostic.resourceReadySeconds {
                            LabeledContent("本次资源就绪", value: String(format: "%.2f 秒", time))
                        }
                        if let time = diagnostic.firstBufferedSeconds {
                            LabeledContent("本次首次缓冲", value: String(format: "%.2f 秒", time))
                        }
                    }
                    .font(.subheadline).monospacedDigit()
                }
                Text("媒体参数来自服务器；输出尺寸与观察码率由播放器测得。服务器流的处理方式未确认时会如实标注。").font(ZoetTheme.Typography.secondary).foregroundStyle(.secondary)
                Text(diagnostic.export).font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("diagnostic.json")
                ShareLink(item: diagnostic.export) { Label("分享诊断", systemImage: "square.and.arrow.up") }.accessibilityIdentifier("diagnostic.share")
            }.padding(20).frame(maxWidth: 720)
        }.frame(maxWidth: .infinity).background(ZoetTheme.background).navigationTitle("播放诊断").navigationBarTitleDisplayMode(.inline)
    }
}

struct AirPlayControl: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView(); view.tintColor = .white; view.activeTintColor = .systemGreen
        view.prioritizesVideoDevices = true; view.accessibilityLabel = "AirPlay 播放设备"; return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

private struct PendingBackupImport: Identifiable {
    let id = UUID()
    let filename: String
    let data: Data
}

private struct ZoetBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct BackupExportSheet: View {
    let onExport: (String, Bool) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var includeCredentials = true
    @State private var error: String?

    private var canExport: Bool {
        password.count >= 4 && password == confirmPassword
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("设置备份口令（至少 4 位）", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("再次输入备份口令", text: $confirmPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("端到端加密口令")
                } footer: {
                    Text("备份文件在设备本地使用 AES-GCM 加密。口令不会上传或留存，忘记口令将无法恢复。")
                }
                Section {
                    Toggle("同时加密打包服务器登录密码与 API 密钥", isOn: $includeCredentials)
                } footer: {
                    Text("开启后换机恢复时可免去重新输入媒体源密码、TMDB 与 Assrt Token。")
                }
                if !confirmPassword.isEmpty && password != confirmPassword {
                    Text("两次输入的口令不一致。").font(.caption).foregroundStyle(.orange)
                }
                if let error {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            }
            .scrollContentBackground(.hidden)
            .background(ZoetTheme.background)
            .navigationTitle("导出加密备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("生成并保存") {
                        do {
                            try onExport(password, includeCredentials)
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                    .disabled(!canExport)
                }
            }
        }
        .tint(ZoetTheme.accent)
    }
}

private struct BackupImportPasswordSheet: View {
    let filename: String
    let onImport: (String) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("备份文件", value: filename)
                    SecureField("输入备份口令", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("恢复过程会与当前设备数据智能合并，不会丢失已有的本地目录或更新的观看进度。")
                }
                if let error {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            }
            .scrollContentBackground(.hidden)
            .background(ZoetTheme.background)
            .navigationTitle("解密并恢复备份")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(busy)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "恢复中…" : "恢复") {
                        busy = true
                        error = nil
                        Task {
                            do {
                                try await onImport(password)
                            } catch {
                                self.error = error.localizedDescription
                                busy = false
                            }
                        }
                    }
                    .disabled(busy || password.count < 4)
                }
            }
        }
        .tint(ZoetTheme.accent)
    }
}
