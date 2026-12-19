import SwiftUI

struct TimePickView: View {
    var library: LibraryStore
    var store: DiscoveryStore
    @State private var scopes: [DiscoveryScope]
    @State private var minutes = 45
    @State private var preference = ViewingPreference.any
    @State private var videos: [Video] = []
    @State private var excluded = Set<String>()
    @State private var loading = true
    @State private var count = 0
    @State private var error: String?
    @State private var note: String?
    @State private var retry = 0
    @State private var playing: DiscoveryPlayback?
    private enum Sheet: String, Identifiable { case scopes; var id: String { rawValue } }
    private struct LoadKey: Equatable { var scopes: [DiscoveryScope]; var retry: Int }
    @State private var sheet: Sheet?
    init(library: LibraryStore, store: DiscoveryStore) {
        self.library = library; self.store = store
        _scopes = State(initialValue: store.timeScopes.isEmpty ? [DiscoveryResolver.current(library)] : store.timeScopes)
    }
    private var picks: [TimePick] { TimePickPlanner.recommendations(videos, minutes: minutes, preference: preference, positions: [:], excluding: excluded) }
    private var unknownCount: Int { videos.filter { !$0.duration.isFinite || $0.duration <= 0 }.count }
    var body: some View {
        List {
            Section("现在有多少时间") {
                HStack(spacing: 8) {
                    let presets = [20, 45, 90] + ([20, 45, 90].contains(minutes) ? [] : [minutes])
                    ForEach(presets, id: \.self) { value in
                        let selected = minutes == value
                        Button {
                            ZoetHaptics.select()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                minutes = value
                            }
                        } label: {
                            Text("\(value) 分钟")
                                .font(.subheadline.weight(selected ? .bold : .medium))
                                .monospacedDigit()
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(selected ? ZoetTheme.onAccent : ZoetTheme.text)
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background {
                                    if selected {
                                        Capsule().fill(ZoetTheme.accent)
                                            .shadow(color: ZoetTheme.accent.opacity(0.32), radius: 8, y: 3)
                                    } else {
                                        Capsule().fill(ZoetTheme.elevated)
                                    }
                                }
                                .overlay {
                                    if !selected {
                                        Capsule().strokeBorder(ZoetTheme.glassBorder, lineWidth: 0.7)
                                    }
                                }
                                .frame(minHeight: 44)
                        }
                        .zoetPressable(scale: 0.96)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("discovery.time.minutes")
                Stepper("自定义：\(minutes) 分钟", value: $minutes, in: 5...240, step: 5).accessibilityIdentifier("discovery.time.custom")
                Picker("想看什么", selection: $preference) {
                    ForEach(ViewingPreference.allCases) { value in Text(value.title).tag(value) }
                }.accessibilityIdentifier("discovery.time.preference")
            }
            .listRowBackground(ZoetTheme.panel)
            Section {
                Button { sheet = .scopes } label: { LabeledContent("内容范围", value: "\(scopes.count) 个") }
                    .accessibilityIdentifier("discovery.time.scopes")
                Text(scopes.map(\.name).joined(separator: "、")).font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(ZoetTheme.panel)
            if loading { Section { ProgressView("正在挑选 · 已读取 \(count) 条").accessibilityIdentifier("discovery.loading") }.listRowBackground(ZoetTheme.panel) }
            if let error { Section { Text(error).foregroundStyle(.secondary); Button("重新读取") { retry += 1 } }.listRowBackground(ZoetTheme.panel) }
            if !loading && error == nil {
                Section {
                    if picks.isEmpty {
                        ContentUnavailableView("当前没有合适的内容", systemImage: "clock", description: Text("试试增加时间、更换类型或扩大内容范围。已看完及片长未知的内容不参与推荐。"))
                    }
                    ForEach(picks) { pick in
                        Button {
                            ZoetHaptics.tap()
                            playing = DiscoveryPlayback(videos: [pick.video], title: "给我选一部", resumeAt: pick.resumeAt)
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                DiscoveryVideoRow(video: pick.video, library: library, detail: (pick.resumeAt > 1 ? "剩余 " : "片长 ") + pick.remaining.mediaTime, showsWorkIdentity: true)
                                if !pick.reasons.isEmpty {
                                    HStack(spacing: 6) {
                                        ForEach(pick.reasons.prefix(3), id: \.self) { reason in
                                            Text(reason)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(ZoetTheme.champagne)
                                                .padding(.horizontal, 8).padding(.vertical, 3)
                                                .background(ZoetTheme.champagne.opacity(0.14), in: Capsule())
                                                .overlay(Capsule().strokeBorder(ZoetTheme.champagne.opacity(0.35), lineWidth: 0.6))
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .zoetGlassCard(radius: 16, elevated: true, shadow: false)
                            .contentShape(.rect(cornerRadius: 16, style: .continuous))
                        }
                        .zoetPressable(scale: 0.97)
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("discovery.pick." + pick.id)
                    }
                    if !picks.isEmpty {
                        Button("换一组", systemImage: "arrow.triangle.2.circlepath") {
                            let next = excluded.union(picks.map(\.id))
                            if TimePickPlanner.recommendations(videos, minutes: minutes, preference: preference, positions: [:], excluding: next).isEmpty {
                                excluded = []; note = "符合条件的候选数量有限，已重新展示。"
                            } else { excluded = next; note = nil }
                        }
                        .listRowBackground(ZoetTheme.panel)
                        .accessibilityIdentifier("discovery.time.refresh")
                    }
                } header: { Text("为你挑选") } footer: { Text("根据片长、观看进度和类型挑选；优先继续未看完的内容，剧集保持剧情顺序。") }
                if unknownCount > 0 { Section { Text("\(unknownCount) 条内容缺少可靠片长，暂未参与推荐。NAS 视频可加入私人频道；本地文件每次最多读取 200 条片长。").font(.footnote).foregroundStyle(.secondary) }.listRowBackground(ZoetTheme.panel) }
                if let note { Section { Text(note).font(.footnote).foregroundStyle(.secondary) }.listRowBackground(ZoetTheme.panel) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(ZoetTheme.background)
        .navigationTitle("给我选一部").navigationBarTitleDisplayMode(.inline)
            .task(id: LoadKey(scopes: scopes, retry: retry)) {
                loading = true; videos = []; excluded = []; error = nil; count = 0; note = nil
                do {
                    let batches = try await DiscoveryResolver.batches(scopes, library: library, readDurations: true) { count = $0 }
                    try Task.checkCancellation()
                    var seen = Set<String>(); videos = batches.flatMap(\.videos).filter { seen.insert($0.id).inserted }; loading = false
                } catch { if !Task.isCancelled { self.error = error.localizedDescription; loading = false } }
            }
            .onChange(of: minutes) { _, _ in excluded = []; note = nil }
            .onChange(of: preference) { _, _ in excluded = []; note = nil }
            .sheet(item: $sheet) { _ in DiscoveryScopePicker(library: library, selected: scopes) { values in
                do { try store.setTimeScopes(values); scopes = values } catch { self.error = error.localizedDescription }
            } }
            .fullScreenCover(item: $playing, onDismiss: { retry += 1 }) { selection in DiscoveryPlayer(library: library, selection: selection, store: store) }
    }
}
