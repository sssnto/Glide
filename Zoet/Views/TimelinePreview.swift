import SwiftUI

enum CanvasScrubEvent {
    case changed(Double), ended(Double), cancelled
}

/// The slider and the video surface own the same draft position, never the playback clock.
@MainActor @Observable final class TimelineScrub {
    enum Owner { case bar, canvas }
    private(set) var owner: Owner?
    private(set) var range: ScrubRange?
    private(set) var target: Double?
    private(set) var id = UUID()
    var timeOnly = false

    @discardableResult
    func begin(_ owner: Owner, position: Double, duration: Double) -> Bool {
        guard self.owner == nil, let range = ScrubRange(position: position, duration: duration) else { return false }
        timeOnly = false
        self.owner = owner
        self.range = range
        id = UUID()
        target = range.origin
        return true
    }

    func updateBar(_ value: Double) {
        guard owner == .bar, let range else { return }
        target = range.clamp(value)
    }

    func translate(_ fraction: Double) {
        guard owner == .canvas else { return }
        target = range?.translated(by: fraction)
    }

    @discardableResult
    func finish(_ owner: Owner) -> Double? {
        guard self.owner == owner else { return nil }
        defer { reset() }
        return target
    }

    func reset() {
        owner = nil
        target = nil
        range = nil
    }
}

struct TimelineAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

typealias ScrubFrameProvider = @MainActor (Double) async -> UIImage?

/// Draw over the canvas, including when the slider is in a separate iPad control panel.
struct TimelinePreview: View {
    let scrub: TimelineScrub
    let anchor: Anchor<CGRect>?
    var turn: VideoQuarterTurn = .original
    var sourceSize: CGSize = .zero
    let provider: ScrubFrameProvider
    var second: ScrubFrameProvider? = nil

    var body: some View {
        if let time = scrub.target, let range = scrub.range {
            GeometryReader { proxy in
                let bar = anchor.map { proxy[$0] }
                let available = max(0, (bar?.midY ?? proxy.size.height) - 34)
                let paired = second != nil
                let portrait = turn.swapsAxes ? sourceSize.width > sourceSize.height : sourceSize.height > sourceSize.width
                let wide = proxy.size.width > 660
                let singleWidth: CGFloat = portrait ? (wide ? 146 : 126) : (wide ? 210 : 176)
                let width = min(max(0, proxy.size.width - 24), paired ? 326 : singleWidth)
                let aspect: CGFloat = paired ? 0.28 : (portrait ? 1.35 : 0.5625)
                let height = max(0, min((width - 8) * aspect, available - 39))
                let left = (bar?.minX ?? 0) + 15
                let x = bar.map { left + max(0, $0.width - 30) * CGFloat(time / range.duration) } ?? proxy.size.width / 2
                let imageHeight = scrub.timeOnly || height < 30 ? 0 : height
                let y = bar == nil ? proxy.size.height * 0.5 : available - (imageHeight + 34) * 0.5
                VStack(spacing: 4) {
                    if height >= 30 {
                        HStack(spacing: 2) {
                            ScrubFrame(time: time, turn: turn, provider: provider) { available in
                                if !paired { scrub.timeOnly = !available }
                            }
                            if let second { ScrubFrame(time: time, turn: .original, provider: second) }
                        }
                        .frame(height: imageHeight)
                        .clipShape(.rect(cornerRadius: 10, style: .continuous))
                    }
                    HStack(spacing: 6) {
                        Text(time.mediaTime).foregroundStyle(ZoetTheme.mint)
                        Text("/").foregroundStyle(.white.opacity(0.45))
                        Text(range.duration.mediaTime).foregroundStyle(.white.opacity(0.92))
                    }
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(.white.opacity(0.08), in: Capsule())
                }
                .padding(5).frame(width: width)
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 14, style: .continuous))
                .background(Color.black.opacity(0.55), in: .rect(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(ZoetTheme.glassBorder, lineWidth: 1.2)
                }
                .shadow(color: .black.opacity(0.55), radius: 18, y: 8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("定位预览 " + time.mediaTime)
                .accessibilityIdentifier("player.timelinePreview")
                .position(x: min(proxy.size.width - width / 2 - 8, max(width / 2 + 8, x)), y: max(20, y))
            }
            .id(scrub.id)
            .allowsHitTesting(false)
            .transaction { $0.animation = nil }
        }
    }
}

private struct ScrubFrame: View {
    let time: Double
    let turn: VideoQuarterTurn
    let provider: ScrubFrameProvider
    var onAvailability: ((Bool) -> Void)? = nil
    @State private var image: UIImage?
    @State private var unavailable = false
    @State private var sink: AsyncStream<Double>.Continuation?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.white.opacity(0.07)
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(width: turn.swapsAxes ? proxy.size.height : proxy.size.width,
                               height: turn.swapsAxes ? proxy.size.width : proxy.size.height)
                        .rotationEffect(.degrees(Double(turn.degrees)))
                } else if unavailable {
                    Image(systemName: "film").foregroundStyle(.white.opacity(0.65))
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .onChange(of: time) { _, value in sink?.yield(value) }
        .task {
            // Keep one decoder request in flight. Sample the latest pending time
            // instead of restarting a debounce timer on every drag event.
            let requests = AsyncStream<Double>.makeStream(bufferingPolicy: .bufferingNewest(1))
            sink = requests.continuation
            requests.continuation.yield(time)
            var previous: Double?
            for await value in requests.stream {
                guard !Task.isCancelled else { return }
                if let previous, abs(previous - value) < 0.15 { continue }
                previous = value
                let frame = await provider(value)
                guard !Task.isCancelled else { return }
                image = frame
                if unavailable != (frame == nil) {
                    unavailable = frame == nil
                    onAvailability?(frame != nil)
                }
                do { try await Task.sleep(for: .milliseconds(frame == nil ? 350 : 85)) } catch { return }
            }
        }
    }
}
