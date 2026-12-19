import Foundation
import CoreGraphics

enum AppSection: String, CaseIterable, Codable, Identifiable, Sendable {
    case home, library, personal, tasks, downloads, sources, settings
    static let primary: [AppSection] = [.home, .library, .personal, .tasks]
    var primaryDestination: AppSection {
        switch self {
        case .downloads: return .tasks
        case .sources, .settings: return .library
        default: return self
        }
    }
    var title: String {
        switch primaryDestination {
        case .home: return "在看"
        case .library: return "片库"
        case .personal: return "珍藏"
        default: return "随身"
        }
    }
    var symbol: String {
        switch primaryDestination {
        case .home: return "play.rectangle.fill"
        case .library: return "square.stack.fill"
        case .personal: return "sparkles.rectangle.stack.fill"
        default: return "arrow.down.circle.fill"
        }
    }
    var id: String { rawValue }
}

struct DisplayDivision: Equatable, Sendable {
    var lower: Double
    var upper: Double
}
enum MediaGridKind: Sendable { case poster, folder, video }

/// A continuous minimum avoids dropping a column at the compact / regular boundary.
/// Width is the space the grid actually receives after sidebar and content margins.
enum MediaDensity: String, CaseIterable, Sendable {
    case compact, standard, spacious
    static let key = "glide.mediaDensity"

    func minimum(for kind: MediaGridKind, width: Double, largeText: Bool = false) -> Double {
        let limits: (Double, Double)
        switch (kind, self) {
        case (.poster, .compact): limits = (82, 100)
        case (.poster, .standard): limits = (104, 124)
        case (.poster, .spacious): limits = (138, 158)
        case (.folder, .compact): limits = (84, 96)
        case (.folder, .standard): limits = (100, 116)
        case (.folder, .spacious): limits = (128, 150)
        case (.video, .compact): limits = (84, 110)
        case (.video, .standard): limits = (110, 136)
        case (.video, .spacious): limits = (166, 198)
        }
        let fraction = min(1, max(0, (width - 360) / 200))
        let minimum = limits.0 + fraction * (limits.1 - limits.0)
        return largeText ? max(150, minimum) : minimum
    }
}

struct MediaGridPlan: Equatable, Sendable {
    var widths: [Double]
    var spacings: [Double]
    var leadingInset: Double = 0

    static func make(width: Double, minimum: Double, spacing: Double = 12, singleColumn: Bool = false,
                     verticalDivision: DisplayDivision? = nil) -> Self {
        guard width.isFinite, width > 0, minimum.isFinite, minimum > 0, spacing.isFinite, spacing >= 0 else {
            return Self(widths: [], spacings: [])
        }
        func columns(_ available: Double, limit: Int) -> Self {
            let count = singleColumn ? 1 : max(1, Int(min(Double(limit), (available + spacing) / (minimum + spacing))))
            let cell = (available - Double(count - 1) * spacing) / Double(count)
            var gaps = Array(repeating: spacing, count: count)
            gaps[count - 1] = 0
            return Self(widths: Array(repeating: cell, count: count), spacings: gaps)
        }
        guard let division = verticalDivision, division.lower.isFinite, division.upper.isFinite,
              division.lower >= 0, division.upper <= width, division.upper > division.lower,
              division.lower > 0 || division.upper < width else { return columns(width, limit: 10) }

        let leading = division.lower, trailing = width - division.upper
        // A list or a clipped sliver beside the hinge belongs on the larger side.
        if singleColumn || min(leading, trailing) < minimum {
            var plan = columns(max(leading, trailing), limit: 10)
            if trailing > leading { plan.leadingInset = division.upper }
            return plan
        }
        var left = columns(leading, limit: 5)
        let right = columns(trailing, limit: 5)
        left.spacings[left.widths.count - 1] = division.upper - division.lower
        return Self(widths: left.widths + right.widths, spacings: left.spacings + right.spacings)
    }
}

/// A viewport resize preserves the relative focal point and retires in-flight gestures.
enum VideoViewport {
    static func offset(_ offset: CGSize, from old: CGSize, to new: CGSize, zoom: Double) -> CGSize {
        guard old.width.isFinite, old.height.isFinite, new.width.isFinite, new.height.isFinite,
              old.width > 0, old.height > 0, new.width > 0, new.height > 0, zoom.isFinite, zoom >= 1,
              offset.width.isFinite, offset.height.isFinite else { return CGSize(width: 0, height: 0) }
        let limitX = new.width * (zoom - 1) / 2, limitY = new.height * (zoom - 1) / 2
        return CGSize(width: max(-limitX, min(limitX, offset.width * new.width / old.width)),
                      height: max(-limitY, min(limitY, offset.height * new.height / old.height)))
    }
}

/// Occlusions use the current content coordinates; their frames already include margins.
struct PlayerChromeInsets: Equatable {
    var top: CGFloat = 0
    var leading: CGFloat = 0
    var trailing: CGFloat = 0
    static func avoiding(size: CGSize, headerHeight: CGFloat, occlusions: [CGRect]) -> Self {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              headerHeight.isFinite, headerHeight > 0 else { return Self() }
        let bounds = CGRect(origin: .zero, size: size)
        let band = CGRect(x: 0, y: 0, width: size.width, height: min(size.height, headerHeight))
        let regions = occlusions.compactMap { frame -> CGRect? in
            guard frame.origin.x.isFinite, frame.origin.y.isFinite, frame.width.isFinite, frame.height.isFinite else { return nil }
            let visible = frame.intersection(bounds)
            return visible.isEmpty ? nil : visible
        }
        var result = Self()
        for frame in regions where !frame.intersection(band).isEmpty && frame.height > band.height {
            if frame.minX == 0, frame.maxX < size.width { result.leading = max(result.leading, frame.maxX) }
            if frame.maxX == size.width, frame.minX > 0 { result.trailing = max(result.trailing, size.width - frame.minX) }
        }
        let header = CGRect(x: result.leading, y: 0, width: max(0, size.width - result.leading - result.trailing), height: band.height)
        for frame in regions where !frame.intersection(header).isEmpty { result.top = max(result.top, frame.maxY) }
        return result
    }
}
