import Foundation

/// Expand a directory once, after the first displayed frame. Only the item that
/// actually ended may consume an outstanding automatic advance.
struct QueueExpansion {
    enum Phase { case inactive, waitingForFrame, loading, failed, finished }
    private(set) var phase: Phase = .inactive
    private var pendingEnd: String?

    var pending: Bool { phase == .waitingForFrame || phase == .loading }
    mutating func request(frameReady: Bool) {
        guard phase == .inactive || phase == .failed else { return }
        phase = frameReady ? .loading : .waitingForFrame
    }
    mutating func frameDisplayed() {
        if phase == .waitingForFrame { phase = .loading }
    }
    mutating func reachedEnd(of id: String) {
        if pending { pendingEnd = id }
    }
    mutating func cancelAdvance() { pendingEnd = nil }
    mutating func fail() {
        if phase == .loading { phase = .failed }
        pendingEnd = nil
    }
    mutating func finish(currentID: String) -> Bool {
        guard phase == .loading else { return false }
        phase = .finished
        defer { pendingEnd = nil }
        return pendingEnd == currentID
    }
}

/// Only include work that can actually be performed in the task's identity.
/// Two different IDs containing delimiters must never produce the same plan.
enum AdjacentPlaybackPlan: Equatable {
    case cancel
    case suspend
    case prepare(current: String, ids: [String], delay: Duration)

    static func make(queue: PlaybackQueue, enabled: Bool, stable: Bool) -> Self {
        guard enabled, let current = queue.current, current.offlineOnly != true, queue.ordered.count > 1 else { return .cancel }
        guard stable else { return .suspend }
        let targets = queue.neighbours
        guard !targets.isEmpty else { return .cancel }
        let localFiles = targets.allSatisfy { $0.url?.isFileURL == true && $0.sourceID == nil }
        return .prepare(current: current.id, ids: targets.map(\.id), delay: .milliseconds(localFiles ? 60 : 350))
    }
}

/// Lock an axis only after the finger leaves the diagonal dead zone. The final
/// vertical displacement must still agree with the chosen axis and gesture owner.
struct PlaybackSwipe {
    enum Action: Equatable { case move(Int), scrub(Double) }
    private enum Axis { case horizontal, vertical }
    private var axis: Axis?
    private let itemID: String

    init(itemID: String) { self.itemID = itemID }

    mutating func update(x: Double, y: Double, velocityY: Double, currentID: String) -> Action? {
        guard itemID == currentID, x.isFinite, y.isFinite else { return nil }
        let dx = abs(x), dy = abs(y)
        if axis == nil, max(dx, dy) >= 14 {
            if dx > dy * 1.3 { axis = .horizontal }
            if dy > dx * 1.3 { axis = .vertical }
        }
        switch axis {
        case .vertical where dy > dx * 1.2:
            let flick = dy >= 36 && abs(velocityY) >= 700 && velocityY.sign == y.sign
            guard dy >= 72 || flick else { return nil }
            return .move(y < 0 ? 1 : -1)
        case .horizontal:
            // Keep reporting the displacement on reversal, including a return to zero.
            return .scrub(x)
        default: return nil
        }
    }
}


/// All positions are relative to the visible timeline (clip or shared overlap).
/// The playback clock may advance while the finger stays down.
struct ScrubRange: Equatable {
    let origin: Double
    let duration: Double

    init?(position: Double, duration: Double) {
        guard position.isFinite, duration.isFinite, duration > 0 else { return nil }
        self.duration = duration
        origin = max(0, min(position, duration))
    }

    func clamp(_ position: Double) -> Double {
        position.isFinite ? max(0, min(duration, position)) : origin
    }

    func translated(by fraction: Double) -> Double {
        guard fraction.isFinite else { return origin }
        return clamp(origin + max(-1, min(1, fraction)) * duration)
    }
}

enum PlayerGestureMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic
    case cinema
    case feed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "自动（影视调光音／目录上下刷）"
        case .cinema: "影院模式（亮度音量与双击快进）"
        case .feed: "刷片模式（上下滑动切视频）"
        }
    }

    func usesCinemaGestures(isCinema: Bool, channelMode: Bool, isClip: Bool) -> Bool {
        switch self {
        case .cinema: true
        case .feed: false
        case .automatic: isCinema && !channelMode && !isClip
        }
    }
}

enum DoubleTapZone: Equatable, Sendable {
    case backward, toggle, forward

    static func classify(x: Double, width: Double) -> Self {
        guard x.isFinite, width.isFinite, width > 0 else { return .toggle }
        if x < width * 0.3 { return .backward }
        if x > width * 0.7 { return .forward }
        return .toggle
    }
}

struct VerticalLevelGesture: Equatable, Sendable {
    enum Target: Equatable, Sendable { case brightness, volume }
    let target: Target
    let origin: Double

    init(target: Target, origin: Double) {
        self.target = target
        self.origin = origin.isFinite ? min(1, max(0, origin)) : 0
    }

    static func target(x: Double, width: Double) -> Target {
        guard x.isFinite, width.isFinite, width > 0 else { return .volume }
        return x < width / 2 ? .brightness : .volume
    }

    func updatedLevel(translationY: Double, height: Double) -> Double {
        guard translationY.isFinite, height.isFinite, height > 0 else { return origin }
        return min(1, max(0, origin - translationY / max(160, height * 0.72)))
    }
}

struct TemporarySpeedBoost: Equatable, Sendable {
    private(set) var savedRate: Float?
    var isActive: Bool { savedRate != nil }

    mutating func begin(currentRate: Float, targetRate: Float = 2.0) -> Float? {
        guard savedRate == nil, currentRate.isFinite, currentRate > 0 else { return nil }
        savedRate = currentRate
        let boost = targetRate.isFinite && targetRate > 0 ? max(currentRate, targetRate) : currentRate
        return boost
    }

    mutating func end() -> Float? {
        defer { savedRate = nil }
        return savedRate
    }
}

enum SleepTimerOption: Equatable, Hashable, Identifiable, Sendable {
    case off
    case endOfCurrent
    case minutes(Int)

    static let presets: [Self] = [.off, .endOfCurrent, .minutes(15), .minutes(30), .minutes(45), .minutes(60)]

    var id: String {
        switch self {
        case .off: "off"
        case .endOfCurrent: "endOfCurrent"
        case .minutes(let minutes): "minutes.\(minutes)"
        }
    }

    var title: String {
        switch self {
        case .off: "关闭"
        case .endOfCurrent: "播完当前视频后暂停"
        case .minutes(let minutes): "\(minutes) 分钟"
        }
    }
}

struct PlaybackSleepTimer: Equatable, Hashable, Sendable {
    private(set) var option: SleepTimerOption = .off
    private(set) var deadline: Date?
    var pausesAtItemEnd: Bool { option == .endOfCurrent }
    var isActive: Bool { option != .off }

    mutating func configure(_ option: SleepTimerOption, now: Date = Date()) {
        switch option {
        case .off:
            self.option = .off
            deadline = nil
        case .endOfCurrent:
            self.option = .endOfCurrent
            deadline = nil
        case .minutes(let minutes):
            guard minutes > 0 else {
                self.option = .off
                deadline = nil
                return
            }
            self.option = .minutes(minutes)
            deadline = now.addingTimeInterval(Double(minutes) * 60)
        }
    }

    func remainingSeconds(at now: Date = Date()) -> Int? {
        guard let deadline else { return nil }
        let delta = deadline.timeIntervalSince(now)
        guard delta.isFinite else { return nil }
        return max(0, Int(ceil(delta)))
    }

    mutating func pollExpired(at now: Date = Date()) -> Bool {
        guard let deadline, now >= deadline else { return false }
        option = .off
        self.deadline = nil
        return true
    }

    mutating func consumeEndOfItem() -> Bool {
        guard pausesAtItemEnd else { return false }
        option = .off
        deadline = nil
        return true
    }

    var badgeTitle: String? {
        badgeTitle(at: Date())
    }

    func badgeTitle(at now: Date) -> String? {
        switch option {
        case .off: return nil
        case .endOfCurrent: return "播完即停"
        case .minutes:
            guard let seconds = remainingSeconds(at: now) else { return nil }
            return String(format: "定时 %d:%02d", seconds / 60, seconds % 60)
        }
    }
}
