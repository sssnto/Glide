import SwiftUI

/// Keep navigation and the current scope in the content column, even when the
/// system tab bar moves between the top and trailing edge of the window.
struct CatalogBrowserBar: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focused: Bool
    @State private var searching = false
    @Binding var query: String
    @Binding var order: CatalogOrder
    let title: String
    let total: Int
    let shows: Bool
    let jellyfin: Bool
    let selection: RotationInlineSelection
    let back: () -> Void
    let openQueue: () -> Void
    let searchAll: () -> Void
    let saveOrder: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            let layout = typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: 2))
            layout {
                HStack(spacing: 0) {
                    Button(action: back) {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("媒体库").accessibilityIdentifier("catalog.back")
                    LibrarySidebarButton()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            .foregroundStyle(ZoetTheme.text).accessibilityAddTraits(.isHeader)
                        Text(selection.active
                             ? "选择视频 · 原始画面"
                             : "\(total) 部" + (shows ? "节目" : "电影") + " · " + order.sort.title + (order.descending ? " ↓" : " ↑"))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }.padding(.leading, 4)
                }.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 2) {
                    if selection.active {
                        Button("取消选择") { selection.end() }
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            .frame(minHeight: 44).accessibilityIdentifier("rotation.inline.cancel")
                    } else {
                        sortMenu
                        if jellyfin && !shows {
                            Button {
                                ZoetHaptics.tap()
                                selection.begin()
                            } label: {
                                Text("整理")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 10).frame(height: 30)
                                    .background(ZoetTheme.accent.opacity(0.14), in: Capsule())
                                    .frame(minHeight: 44)
                            }
                            .zoetPressable(scale: 0.96)
                            .accessibilityLabel("整理视频以批量下载或旋转").accessibilityIdentifier("rotation.inline.begin")
                        }
                        if !searching && query.isEmpty {
                            Button {
                                ZoetHaptics.tap()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { searching = true }
                            } label: {
                                Image(systemName: "magnifyingglass").frame(width: 38, height: 44)
                            }
                            .accessibilityLabel(shows ? "搜索节目" : "搜索电影")
                            .accessibilityIdentifier("library.search.open")
                        }
                        options
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            }.padding(.vertical, 6)
            if (searching || !query.isEmpty) && !selection.active {
                searchRow
                    .padding(.bottom, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: searching)
        .padding(.horizontal, 8)
        .frame(maxWidth: 1100).frame(maxWidth: .infinity)
        .background(ZoetTheme.background)
        .buttonStyle(.borderless)
    }

    private var sortMenu: some View {
        Menu {
            ForEach(CatalogSort.allCases.filter { !shows || $0 != .size }) { sort in
                Button { order.sort = sort; saveOrder() } label: {
                    Label(sort.title, systemImage: order.sort == sort ? "checkmark" : "line.3.horizontal.decrease")
                }
            }
            Divider()
            Button(order.descending ? "改为升序" : "改为降序") { order.descending.toggle(); saveOrder() }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.subheadline.weight(.medium))
                .frame(width: 38, height: 44)
        }
        .accessibilityLabel("排序：" + order.sort.title + (order.descending ? "，降序" : "，升序"))
        .accessibilityIdentifier("catalog.sort")
    }

    private var options: some View {
        Menu {
            MediaDensityPicker().pickerStyle(.menu)
            Button("跨来源搜索", systemImage: "text.magnifyingglass", action: searchAll)
            if jellyfin {
                Divider()
                Button("旋转任务", systemImage: "list.bullet.rectangle", action: openQueue)
            }
        } label: {
            Image(systemName: "ellipsis").frame(width: 38, height: 44)
        }
        .accessibilityLabel("片库选项").accessibilityIdentifier("rotation.batch.menu")
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(shows ? "搜索当前片库的节目" : "搜索当前片库的电影", text: $query)
                    .focused($focused).submitLabel(.search).autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { focused = false }
                    .accessibilityIdentifier("library.search")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel("清除搜索")
                }
            }
            .padding(.leading, 12).frame(minHeight: 44)
            .background(ZoetTheme.panel.opacity(0.9), in: .rect(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(ZoetTheme.glassBorder, lineWidth: 0.7)
            }
            Button("取消") {
                focused = false
                query = ""
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { searching = false }
            }.frame(minWidth: 44, minHeight: 44)
        }
        .padding(.horizontal, 8)
        .onAppear { if query.isEmpty { focused = true } }
    }
}
