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
    var compact = false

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
                .background(ZoetTheme.panel, in: .rect(cornerRadius: 14))
            }.accessibilityLabel("筛选视频，" + selection.title)
        } else { chips }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibraryFilter.allCases, id: \.self) { filter in
                    let selected = filter == selection
                    Button { selection = filter } label: {
                        Group {
                            if compact { Text(filter.title) }
                            else { Label(filter.title, systemImage: filter.symbol) }
                        }
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(selected ? ZoetTheme.onAccent : ZoetTheme.text)
                        .padding(.horizontal, compact ? 10 : 15).padding(.vertical, 8).frame(minWidth: 44)
                        .background(selected ? ZoetTheme.accent : ZoetTheme.panel, in: Capsule())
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

/// Keep navigation on one line even when an external display moves system
/// toolbar items into a side rail. The title opens the entire ancestor path.
struct LibraryTrail: View {
    let library: LibraryStore
    let detail: String

    private var ancestors: [String] {
        guard let server = library.selectedServer else { return [] }
        let path = server.kind.isCatalogSource
            ? ["媒体库"] + library.jellyPath.map(\.name)
            : [server.name] + library.path.map(\.lastPathComponent)
        return Array(path.dropLast())
    }

    var body: some View {
        if library.hasParent {
            Button { Task { await library.back() } } label: {
                Image(systemName: "chevron.left").font(.headline)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("返回上一级目录").accessibilityIdentifier("directory.back")
            Menu {
                // The menu can still render during dismissal after jump(to:)
                // has shortened the live path. Keep each label with its depth.
                ForEach(Array(ancestors.enumerated().reversed()), id: \.offset) { depth, name in
                    Button(name, systemImage: depth == 0 ? "externaldrive" : "folder") {
                        Task { await library.jump(to: depth) }
                    }.accessibilityIdentifier("directory.jump.\(depth)")
                }
            } label: { title }
            .accessibilityHint("查看上级目录").accessibilityIdentifier("directory.path")
        } else { title }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(library.selectedID == nil ? "片库" : library.currentDirectoryName)
                    .font(.headline).truncationMode(.middle)
                if library.hasParent {
                    Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(ZoetTheme.muted)
                }
            }
            if !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(ZoetTheme.muted)
                    .accessibilityIdentifier("videos.heading")
            }
        }
        .foregroundStyle(ZoetTheme.text).lineLimit(1).frame(minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }
}
