import SwiftUI
import UIKit

/// Playback time and buffered ranges invalidate this subtree, not the player menus.
struct PlayerTimeline: View {
    var playback: PlaybackController
    let scrub: TimelineScrub
    var onScrubStart: () -> Void
    var onScrubEnd: () -> Void
    var moments: [Double] = []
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
                            }, moments: moments)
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
    var moments: [Double] = []
    func makeUIView(context: Context) -> BufferedSeekControl {
        let control = BufferedSeekControl()
        if sharedTimeline {
            control.accessibilityIdentifier = "angles.timeline"
            control.accessibilityLabel = "双视角播放进度"
        }
        return control
    }
    func updateUIView(_ view: BufferedSeekControl, context: Context) {
        view.configure(value: value, duration: duration, ranges: ranges, moments: moments)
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
    private var moments: [Double] = []
    private var scrubbing = false
    private var expansion: CGFloat = 0
    private var targetExpansion: CGFloat = 0
    private var displayLink: CADisplayLink?
    private var lastSnappedMomentIndex: Int?
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private var lastSpokenTime: Double?
    private var lastSpokenDuration: Double?
    private var spokenRanges: [BufferedRange] = []
    deinit { displayLink?.invalidate() }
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
    func configure(value: Double, duration: Double, ranges: [BufferedRange], moments: [Double] = []) {
        let newDuration = duration.isFinite ? max(0, duration) : 0
        let newValue = value.isFinite ? max(0, min(value, newDuration)) : 0
        let newMoments = moments.filter { $0.isFinite && $0 >= 0 && $0 <= newDuration }
        guard lastSpokenTime == nil || newDuration != self.duration || (!scrubbing && self.value != newValue) || self.ranges != ranges || self.moments != newMoments else { return }
        self.duration = newDuration
        self.ranges = ranges
        self.moments = newMoments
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
        scrubbing = true
        lastSnappedMomentIndex = nil
        selectionFeedback.prepare()
        selectionFeedback.selectionChanged()
        animateExpansion(to: 1)
        onStart?()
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
        lastSnappedMomentIndex = nil
        animateExpansion(to: 0)
        onCancel?()
        setNeedsDisplay()
    }
    private func update(_ touch: UITouch) {
        value = min(1, max(0, (touch.location(in: self).x - 15) / max(1, bounds.width - 30))) * duration
        checkMomentSnapHaptic()
        onChange?(value)
        updateAccessibility(); setNeedsDisplay()
    }
    private func checkMomentSnapHaptic() {
        guard scrubbing, duration > 0, !moments.isEmpty else { return }
        if let index = moments.firstIndex(where: { abs(($0 - value) / duration) < 0.008 }) {
            if lastSnappedMomentIndex != index {
                lastSnappedMomentIndex = index
                selectionFeedback.selectionChanged()
            }
        } else {
            lastSnappedMomentIndex = nil
        }
    }
    private func finishTracking() {
        guard scrubbing else { return }
        scrubbing = false
        lastSnappedMomentIndex = nil
        animateExpansion(to: 0)
        onEnd?(value)
        updateAccessibility(); setNeedsDisplay()
    }
    private func animateExpansion(to target: CGFloat) {
        targetExpansion = target
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(stepExpansion))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
    }
    @objc private func stepExpansion() {
        let delta = targetExpansion - expansion
        if abs(delta) < 0.015 {
            expansion = targetExpansion
            displayLink?.invalidate()
            displayLink = nil
        } else {
            expansion += delta * 0.28
        }
        setNeedsDisplay()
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
        let t = expansion
        let trackHeight: CGFloat = 5 + 4 * t
        let trackRadius = trackHeight / 2
        let trackY = y - trackHeight / 2

        let track = CGRect(x: 15, y: trackY, width: width, height: trackHeight)
        UIColor.white.withAlphaComponent(0.20 + 0.06 * t).setFill()
        UIBezierPath(roundedRect: track, cornerRadius: trackRadius).fill()

        if duration > 0 {
            UIColor.white.withAlphaComponent(0.45).setFill()
            for range in ranges {
                let start = min(1, max(0, range.start / duration))
                let end = min(1, max(start, range.end / duration))
                let segment = CGRect(x: 15 + width * CGFloat(start), y: trackY, width: width * CGFloat(end - start), height: trackHeight)
                UIBezierPath(roundedRect: segment, cornerRadius: trackRadius).fill()
            }
            UIColor(ZoetTheme.mint).setFill()
            let fraction = min(1, max(0, value / duration))
            UIBezierPath(roundedRect: CGRect(x: 15, y: trackY, width: width * CGFloat(fraction), height: trackHeight), cornerRadius: trackRadius).fill()

            if !moments.isEmpty {
                let champagne = UIColor(ZoetTheme.champagne)
                let tickW: CGFloat = 3.5 + 1.0 * t
                let tickH: CGFloat = trackHeight + 4
                for moment in moments {
                    let position = min(1, max(0, moment / duration))
                    let x = 15 + width * CGFloat(position)
                    champagne.withAlphaComponent(0.36).setFill()
                    UIBezierPath(ovalIn: CGRect(x: x - (tickW + 3) / 2, y: y - (tickH + 3) / 2, width: tickW + 3, height: tickH + 3)).fill()
                    champagne.setFill()
                    UIBezierPath(roundedRect: CGRect(x: x - tickW / 2, y: y - tickH / 2, width: tickW, height: tickH), cornerRadius: tickW / 2).fill()
                }
            }
        }

        let fraction = duration > 0 ? min(1, max(0, value / duration)) : 0
        let thumbCenterX = 15 + width * CGFloat(fraction)
        let thumbSize: CGFloat = 12 + 10 * t

        if t > 0.02 {
            let haloSize = thumbSize + 12 * t
            UIColor(ZoetTheme.mint).withAlphaComponent(0.28 * t).setFill()
            UIBezierPath(ovalIn: CGRect(x: thumbCenterX - haloSize / 2, y: y - haloSize / 2, width: haloSize, height: haloSize)).fill()
        }

        if let context = UIGraphicsGetCurrentContext() {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 5, color: UIColor.black.withAlphaComponent(0.45).cgColor)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: thumbCenterX - thumbSize / 2, y: y - thumbSize / 2, width: thumbSize, height: thumbSize)).fill()
            context.restoreGState()
        } else {
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: thumbCenterX - thumbSize / 2, y: y - thumbSize / 2, width: thumbSize, height: thumbSize)).fill()
        }
    }
}
