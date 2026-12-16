import SwiftUI

enum LibraryFilter: String, CaseIterable {
    case all, inProgress, favorites

    var title: String {
        switch self {
        case .all: "全部"
        case .inProgress: "未看完"
        case .favorites: "收藏"
        }
    }
    var symbol: String {
        switch self {
        case .all: "rectangle.stack"
        case .inProgress: "clock"
        case .favorites: "heart"
        }
    }
    var heading: String {
        switch self {
        case .all: "全部视频"
        case .inProgress: "继续观看"
        case .favorites: "收藏视频"
        }
    }
    var emptyTitle: String {
        switch self {
        case .all: "这里还没有视频"
        case .inProgress: "这里没有未看完的视频"
        case .favorites: "此范围还没有收藏"
        }
    }
}

struct LibraryFilters: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var selection: LibraryFilter

    var body: some View {
        if typeSize.isAccessibilitySize {
            Menu {
                Picker("筛选视频", selection: $selection) {
                    ForEach(LibraryFilter.allCases, id: \.self) { filter in
                        Label(filter.title, systemImage: filter.symbol).tag(filter)
                    }
                }
            } label: {
                HStack {
                    Label(selection.title, systemImage: selection.symbol)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(GlideTheme.panel, in: .rect(cornerRadius: 14))
            }.accessibilityLabel("筛选视频，" + selection.title)
        } else { chips }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibraryFilter.allCases, id: \.self) { filter in
                    let selected = filter == selection
                    Button { selection = filter } label: {
                        Label(filter.title, systemImage: filter.symbol).font(.subheadline.weight(.medium))
                            .foregroundStyle(selected ? GlideTheme.onAccent : GlideTheme.text)
                            .padding(.horizontal, 15).padding(.vertical, 9)
                            .background(selected ? GlideTheme.accent : GlideTheme.panel, in: Capsule())
                            .frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("library.filter." + filter.rawValue)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

struct LibraryTrail: View {
    let library: LibraryStore

    private func path(for server: MediaServer) -> [String] {
        if server.kind.isCatalogSource { return ["媒体库"] + library.jellyPath.map(\.name) }
        return [server.name] + library.path.map(\.lastPathComponent)
    }

    var body: some View {
        if library.hasParent, let server = library.selectedServer {
            let names = path(for: server)
            HStack(spacing: 8) {
                Button { Task { await library.back() } } label: {
                    Image(systemName: "arrow.turn.up.left").frame(width: 44, height: 44)
                        .background(GlideTheme.panel, in: .circle)
                }
                .accessibilityLabel("返回上一级目录").accessibilityIdentifier("directory.back")
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(names.indices, id: \.self) { depth in
                                if depth != 0 {
                                    Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
                                }
                                if depth == names.count - 1 {
                                    Text(names[depth]).fontWeight(.semibold).foregroundStyle(GlideTheme.text)
                                        .frame(minHeight: 44).id("current")
                                } else {
                                    Button(names[depth]) { Task { await library.jump(to: depth) } }
                                        .frame(minHeight: 44).accessibilityIdentifier("directory.jump.\(depth)")
                                }
                            }
                        }.lineLimit(1)
                    }
                    .onChange(of: names, initial: true) { _, _ in proxy.scrollTo("current", anchor: .trailing) }
                }
                if library.canPinDirectory {
                    Button { library.toggleDirectoryPin() } label: {
                        Image(systemName: library.isDirectoryPinned ? "pin.fill" : "pin")
                            .frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .accessibilityLabel(library.isDirectoryPinned ? "取消固定此目录" : "固定此目录")
                    .accessibilityIdentifier("directory.quickPin")
                }
            }.font(.subheadline)
        }
    }
}
