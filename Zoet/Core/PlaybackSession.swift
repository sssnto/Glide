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
