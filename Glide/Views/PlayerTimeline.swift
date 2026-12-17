import SwiftUI
import UIKit

/// Playback time and buffered ranges invalidate this subtree, not the player menus.
struct PlayerTimeline: View {
    var playback: PlaybackController
    let scrub: TimelineScrub
    var onScrubStart: () -> Void
    var onScrubEnd: () -> Void
    private var deliveryTitle: String {
        guard let resource = playback.resource else { return "连接中" }
        if !playback.frameReady && resource.isTranscoding {
            switch PlaybackQuality(rawValue: playback.diagnostic.requestedQuality) {
            case .hd1080: return "请求 1080p"
            case .hd720: return "请求 720p"
            default: return "HLS 视频流"
            }
        }
        if resource.url.isFileURL { return "离线播放" }
        return playback.loading && playback.frameReady ? "正在缓冲" : resource.delivery.title
    }
    private var lowerBound: Double { playback.timelineStart }
    private var visibleDuration: Double { playback.timelineLength }
    private var visibleRanges: [BufferedRange] {
        guard playback.clip != nil else { return playback.bufferedRanges }
        return playback.bufferedRanges.compactMap { range in
            let start = max(0, range.start - lowerBound), end = min(visibleDuration, range.end - lowerBound)
            return end > start ? BufferedRange(start: start, end: end) : nil
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            BufferedSeekBar(value: scrub.target ?? max(0, playback.time - lowerBound),
                            duration: visibleDuration, ranges: visibleRanges,
                            onScrubStart: {
                                if scrub.begin(.bar, position: playback.time - lowerBound, duration: visibleDuration) { onScrubStart() }
                            }, onScrubChange: scrub.updateBar,
                            onScrubEnd: { target in
                                scrub.updateBar(target)
                                guard let value = scrub.finish(.bar) else { return }
                                playback.seek(value + lowerBound)
                                onScrubEnd()
                            }, onScrubCancel: {
                                if scrub.finish(.bar) != nil { onScrubEnd() }
                            })
                .anchorPreference(key: TimelineAnchor.self, value: .bounds) { $0 }
            HStack(spacing: 12) {
                Text((scrub.target ?? max(0, playback.time - lowerBound)).mediaTime).accessibilityIdentifier("player.elapsed")
                Spacer(minLength: 8)
                Text(deliveryTitle).font(.caption2).lineLimit(1)
                    .foregroundStyle(.white.opacity(0.82))
                    .accessibilityIdentifier("player.delivery")
                    .accessibilityValue(playback.frameReady ? (playback.resource?.delivery.title ?? "连接中") : deliveryTitle)
                Spacer(minLength: 8)
                Text(visibleDuration.mediaTime).accessibilityLabel("总时长，" + visibleDuration.mediaTime)
            }
            .font(.system(.caption2, design: .monospaced)).monospacedDigit()
            .foregroundStyle(.white.opacity(0.87))
            .padding(.horizontal, 2)
        }
    }
}

struct BufferedSeekBar: UIViewRepresentable {
    var value: Double
    var duration: Double
    var ranges: [BufferedRange]
    var onScrubStart: () -> Void
    var onScrubChange: (Double) -> Void
    var onScrubEnd: (Double) -> Void
    var onScrubCancel: () -> Void
    var sharedTimeline = false
    func makeUIView(context: Context) -> BufferedSeekControl {
        let control = BufferedSeekControl()
        if sharedTimeline {
            control.accessibilityIdentifier = "angles.timeline"
            control.accessibilityLabel = "双视角播放进度"
        }
        return control
    }
    func updateUIView(_ view: BufferedSeekControl, context: Context) {
        view.configure(value: value, duration: duration, ranges: ranges)
        view.onStart = onScrubStart
        view.onChange = onScrubChange
        view.onEnd = onScrubEnd
        view.onCancel = onScrubCancel
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: BufferedSeekControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 300, height: 44)
    }
}

final class BufferedSeekControl: UIControl {
    var onStart: (() -> Void)?
    var onChange: ((Double) -> Void)?
    var onEnd: ((Double) -> Void)?
    var onCancel: (() -> Void)?
    private var value: Double = 0
    private var duration: Double = 0
    private var ranges: [BufferedRange] = []
    private var scrubbing = false
    private var lastSpokenTime: Double?
    private var lastSpokenDuration: Double?
    private var spokenRanges: [BufferedRange] = []
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        // While paused the time does not change. Redraw the thumb when rotating
        // or resizing an iPad window instead of stretching the last bitmap.
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = "播放进度"
        accessibilityIdentifier = "player.seekBar"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func configure(value: Double, duration: Double, ranges: [BufferedRange]) {
        let newDuration = duration.isFinite ? max(0, duration) : 0
        let newValue = value.isFinite ? max(0, min(value, newDuration)) : 0
        guard lastSpokenTime == nil || newDuration != self.duration || (!scrubbing && self.value != newValue) || self.ranges != ranges else { return }
        self.duration = newDuration
        self.ranges = ranges
        isEnabled = self.duration > 0
        if !scrubbing { self.value = newValue }
        updateAccessibility(); setNeedsDisplay()
    }
    private func updateAccessibility() {
        let second = value.rounded(.down)
        let length = duration.rounded(.down)
        guard second != lastSpokenTime || length != lastSpokenDuration || spokenRanges != ranges else { return }
        lastSpokenTime = second
        lastSpokenDuration = length
        spokenRanges = ranges
        if accessibilityIdentifier == "angles.timeline" {
            accessibilityValue = "\(value.mediaTime) / \(duration.mediaTime)"
            accessibilityHint = "上下轻扫，同时调整两个视角的位置"
            return
        }
        let buffered = ranges.isEmpty ? "暂无" : ranges.map { "\($0.start.mediaTime) 至 \($0.end.mediaTime)" }.joined(separator: "，")
        accessibilityValue = "\(value.mediaTime) / \(duration.mediaTime)；已缓冲 " + buffered
        accessibilityHint = "上下轻扫调整播放位置；已缓冲 " + buffered
    }
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard isEnabled else { return false }
        scrubbing = true; onStart?()
        update(touch)
        return true
    }
    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        update(touch); return true
    }
    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        if let touch { update(touch) }
        finishTracking()
    }
    override func cancelTracking(with event: UIEvent?) {
        guard scrubbing else { return }
        scrubbing = false
        onCancel?()
        setNeedsDisplay()
    }
    private func update(_ touch: UITouch) {
        value = min(1, max(0, (touch.location(in: self).x - 15) / max(1, bounds.width - 30))) * duration
        onChange?(value)
        updateAccessibility(); setNeedsDisplay()
    }
    private func finishTracking() {
        guard scrubbing else { return }
        scrubbing = false; onEnd?(value)
        updateAccessibility(); setNeedsDisplay()
    }
    override func accessibilityIncrement() { adjust(by: 5) }
    override func accessibilityDecrement() { adjust(by: -5) }
    private func adjust(by delta: Double) {
        guard isEnabled else { return }
        scrubbing = true; onStart?()
        value = max(0, min(duration, value + delta)); onChange?(value)
        finishTracking()
    }
    override func draw(_ rect: CGRect) {
        let width = max(1, bounds.width - 30), y = bounds.midY
        let track = CGRect(x: 15, y: y - 2, width: width, height: 4)
        UIColor.white.withAlphaComponent(0.18).setFill()
        UIBezierPath(roundedRect: track, cornerRadius: 2).fill()
        if duration > 0 {
            UIColor.white.withAlphaComponent(0.5).setFill()
            for range in ranges {
                let start = min(1, max(0, range.start / duration))
                let end = min(1, max(start, range.end / duration))
                let segment = CGRect(x: 15 + width * CGFloat(start), y: y - 2, width: width * CGFloat(end - start), height: 4)
                UIBezierPath(roundedRect: segment, cornerRadius: 2).fill()
            }
            UIColor(GlideTheme.mint).setFill()
            let fraction = min(1, max(0, value / duration))
            UIBezierPath(roundedRect: CGRect(x: 15, y: y - 2, width: width * CGFloat(fraction), height: 4), cornerRadius: 2).fill()
        }
        let fraction = duration > 0 ? min(1, max(0, value / duration)) : 0
        UIColor.white.setFill()
        UIBezierPath(ovalIn: CGRect(x: 15 + width * CGFloat(fraction) - 10, y: y - 10, width: 20, height: 20)).fill()
    }
}
