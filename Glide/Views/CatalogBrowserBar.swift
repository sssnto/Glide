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
                        Text(title).font(.headline).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            .foregroundStyle(GlideTheme.text).accessibilityAddTraits(.isHeader)
                        Text(selection.active ? "选择视频 · 原始画面" : "\(total) 部" + (shows ? "节目" : "电影"))
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.leading, 4)
                }.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 0) {
                    if selection.active {
                        Button("取消选择") { selection.end() }
                            .frame(minHeight: 44).accessibilityIdentifier("rotation.inline.cancel")
                    } else {
                        sortMenu
                        if jellyfin && !shows {
                            Button { selection.begin() } label: {
                                Image(systemName: "checkmark.circle").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("选择视频以批量旋转").accessibilityIdentifier("rotation.inline.begin")
                        }
                        if !searching && query.isEmpty {
                            Button { searching = true } label: {
                                Image(systemName: "magnifyingglass").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(shows ? "搜索节目" : "搜索电影")
                            .accessibilityIdentifier("library.search.open")
                        }
                        options
                    }
                }
            }.padding(.vertical, 6)
            if (searching || !query.isEmpty) && !selection.active {
                searchRow.padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: 1100).frame(maxWidth: .infinity)
        .background(GlideTheme.background)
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
            HStack(spacing: 4) {
                Image(systemName: order.descending ? "arrow.down" : "arrow.up")
                Text(order.sort.title).font(.subheadline.weight(.medium)).lineLimit(1)
            }.frame(minWidth: 44, minHeight: 44)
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
            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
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
            .background(GlideTheme.panel, in: .rect(cornerRadius: 12))
            Button("取消") {
                focused = false
                query = ""
                searching = false
            }.frame(minWidth: 44, minHeight: 44)
        }
        .padding(.horizontal, 8)
        .onAppear { if query.isEmpty { focused = true } }
    }
}
