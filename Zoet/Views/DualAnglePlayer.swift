import AVFoundation
import SwiftUI

private final class AngleCanvas: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct AngleSurface: UIViewRepresentable {
    let lane: DualAngleSession.Lane

    func makeUIView(context: Context) -> AngleCanvas {
        let canvas = AngleCanvas()
        canvas.videoLayer.videoGravity = .resizeAspect
        canvas.videoLayer.player = lane.player
        lane.engine.attachLayer(canvas.videoLayer)
        return canvas
    }

    func updateUIView(_ uiView: AngleCanvas, context: Context) {}
    static func dismantleUIView(_ uiView: AngleCanvas, coordinator: ()) {
        uiView.videoLayer.player = nil
    }
}

struct DualAnglePlayer: View {
    let pair: DualAnglePair
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var session = DualAngleSession()
    @State private var swapped = false
    @State private var calibrating = false
    @State private var controls = true
    @State private var interaction = 0
    @State private var scrub = TimelineScrub()
    @GestureState private var draggingCanvas = false
    private var scrubbing: Bool { scrub.owner != nil }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 500
            ZStack {
                panes(size: proxy.size, compact: compact)
                    .contentShape(.rect)
                    .simultaneousGesture(canvasDrag(width: proxy.size.width))
                    .onTapGesture {
                        guard !calibrating, session.failure == nil else { return }
                        controls.toggle()
                        interaction += 1
                    }
                if controls || session.failure != nil {
                    VStack(spacing: 0) {
                        header
                        Spacer(minLength: 0)
                        if session.timeline != nil, session.failure == nil {
                            transport(compact: compact)
                        }
                    }
                    .transition(.opacity)
                }
                if let error = session.failure {
                    failureView(error)
                } else if !scrubbing {
                    loading
                }
            }
            .overlayPreferenceValue(TimelineAnchor.self) { anchor in
                TimelinePreview(scrub: scrub, anchor: anchor,
                                provider: { await session.preview(swapped ? .b : .a, at: $0) },
                                second: { await session.preview(swapped ? .a : .b, at: $0) })
            }
            .animation(.easeOut(duration: 0.18), value: controls)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .foregroundStyle(.white)
        .tint(ZoetTheme.mint)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(controls ? .automatic : .hidden)
        .onAppear { session.open(pair) }
        .onDisappear { scrub.reset(); session.close() }
        .onChange(of: draggingCanvas) { _, active in
            if !active, scrub.finish(.canvas) != nil { session.seek(to: session.position) }
        }
        .onChange(of: session.failure) { _, failure in if failure != nil { scrub.reset() } }
        .onChange(of: scene) { _, phase in
            if phase == .background { session.pause(); controls = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            if (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue {
                session.pause()
                controls = true
            }
        }
        .onChange(of: session.phase) { _, phase in
            if phase != .playing { controls = true }
            interaction += 1
        }
        .task(id: interaction) {
            guard controls, session.phase == .playing, !scrubbing, !voiceOver, !calibrating else { return }
            do { try await Task.sleep(for: .seconds(PlaybackPreferences.controlsDelay)) } catch { return }
            if !Task.isCancelled { controls = false }
        }
    }

    private func canvasDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .updating($draggingCanvas) { _, active, _ in active = true }
            .onChanged { drag in
                guard !calibrating, session.failure == nil, let timeline = session.timeline, width > 0 else { return }
                if !scrubbing {
                    guard abs(drag.translation.width) > abs(drag.translation.height) * 1.3,
                          scrub.begin(.canvas, position: session.position, duration: timeline.duration) else { return }
                    session.beginScrub()
                    controls = true
                    interaction += 1
                }
                scrub.translate(Double(drag.translation.width / width))
            }
            .onEnded { drag in
                guard width > 0, scrub.owner == .canvas else { return }
                scrub.translate(Double(drag.translation.width / width))
                if let target = scrub.finish(.canvas) { session.seek(to: target) }
            }
    }

    private var header: some View {
        HStack(spacing: 6) {
            icon("chevron.down", "关闭双视角", "angles.close") { dismiss() }
            Text("双视角").font(.headline).lineLimit(1)
            Spacer(minLength: 2)
            icon("arrow.left.arrow.right", "交换左右视角", "angles.swap") { swapped.toggle() }
            Button {
                ZoetHaptics.tap()
                interaction += 1
                if !calibrating { session.pause() }
                calibrating.toggle()
            } label: {
                Label(calibrating ? "完成" : "校准", systemImage: calibrating ? "checkmark" : "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                    .padding(.horizontal, 12).frame(height: 36)
                    .zoetCinemaGlassPill(prominent: calibrating)
                    .frame(minHeight: 44)
            }
            .zoetPressable(scale: 0.96)
            .accessibilityIdentifier("angles.calibrate")
            .disabled(session.timeline == nil || session.failure != nil)
        }
        .frame(minHeight: 48).padding(.horizontal, 12)
        .background(LinearGradient(colors: [.black.opacity(0.78), .clear], startPoint: .top, endPoint: .bottom))
    }

    private func panes(size: CGSize, compact: Bool) -> some View {
        let width = max(1, (size.width - 2) / 2)
        let room = max(1, size.height - (compact ? 0 : 222))
        let height = min(room, width * 16 / 9)
        return HStack(spacing: 2) {
            ForEach(swapped ? [session.b, session.a] : [session.a, session.b], id: \.camera) { lane in
                AngleSurface(lane: lane)
                    .frame(width: width, height: compact || !controls ? size.height : height)
                    .background(Color(white: 0.035))
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        if controls && session.failure == nil {
                            listenButton(lane)
                                .padding(.top, compact ? 43 : 4)
                                .padding(.horizontal, compact ? 8 : 6)
                        }
                    }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func listenButton(_ lane: DualAngleSession.Lane) -> some View {
        let selected = session.audio == lane.camera
        let title = lane === session.a ? pair.a.title : pair.b.title
        return Button {
            ZoetHaptics.select()
            session.listen(to: lane.camera)
            interaction += 1
        } label: {
            HStack(spacing: 6) {
                Text(lane.camera.rawValue).font(.caption.bold())
                    .foregroundStyle(selected ? ZoetTheme.ink : .white)
                    .frame(width: 23, height: 23)
                    .background(selected ? ZoetTheme.mint : .white.opacity(0.22), in: Circle())
                Text(title).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
                Image(systemName: selected ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.caption).foregroundStyle(selected ? ZoetTheme.mint : .white.opacity(0.7))
            }
            .padding(.leading, 5).padding(.trailing, 10).padding(.vertical, 5)
            .zoetCinemaGlassPill(prominent: selected)
            .frame(minHeight: 44)
        }
        .zoetPressable(scale: 0.96)
        .accessibilityLabel("视角 \(lane.camera.rawValue)，\(title)")
        .accessibilityValue(selected ? "正在听此视角" : "静音")
        .accessibilityHint("切换到这个视角的声音")
        .accessibilityIdentifier("angles.audio." + lane.camera.rawValue)
    }

    private func transport(compact: Bool) -> some View {
        VStack(spacing: compact ? 2 : 10) {
            if calibrating {
                AngleCalibration(session: session)
            }
            AngleScrubber(session: session, scrub: scrub)
                .onChange(of: scrubbing) { _, _ in interaction += 1 }
            if !calibrating {
                HStack(spacing: 32) {
                    icon("gobackward.10", "后退 10 秒", "angles.back") { session.seek(to: session.position - 10) }
                    let ended = session.phase == .ended
                    Button { ZoetHaptics.tap(); session.toggle(); interaction += 1 } label: {
                        Image(systemName: ended ? "arrow.counterclockwise" : session.wantsPlay ? "pause.fill" : "play.fill")
                            .font(.title3.bold()).foregroundStyle(ZoetTheme.ink)
                            .frame(width: compact ? 48 : 58, height: compact ? 48 : 58)
                            .background(ZoetTheme.mint, in: Circle())
                            .shadow(color: ZoetTheme.mint.opacity(0.35), radius: 12, y: 4)
                    }
                    .zoetPressable(scale: 0.92)
                    .accessibilityLabel(ended ? "从头重播" : session.wantsPlay ? "暂停" : "播放")
                    .accessibilityIdentifier("angles.toggle")
                    icon("goforward.10", "快进 10 秒", "angles.forward") { session.seek(to: session.position + 10) }
                }
                .disabled(scrubbing)
            }
        }
        .padding(.horizontal, compact ? 26 : 20)
        .padding(.bottom, compact ? 4 : 14)
        .padding(.top, 10).frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .top, endPoint: .bottom))
    }

    private func icon(_ symbol: String, _ title: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button { action(); interaction += 1 } label: {
            Image(systemName: symbol).font(.title3.weight(.medium)).frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(title).accessibilityIdentifier(id)
    }

    @ViewBuilder private var loading: some View {
        if [.preparing, .aligning, .buffering].contains(session.phase) {
            HStack(spacing: 10) {
                ProgressView().tint(ZoetTheme.mint)
                Text(session.phase == .preparing ? "正在准备两个视角" : session.phase == .buffering ? "正在同步缓冲" : "正在对齐画面")
                    .font(.subheadline.weight(.medium))
            }.padding(.horizontal, 16).frame(minHeight: 46)
                .zoetCinemaGlassPill()
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                .allowsHitTesting(false)
        }
    }

    private func failureView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle").font(.title).foregroundStyle(ZoetTheme.mint)
            Text(message).font(.subheadline).multilineTextAlignment(.center)
                .accessibilityIdentifier("angles.error")
            HStack {
                Button("重试") { restart(compatible: session.compatible) }
                    .buttonStyle(.bordered).accessibilityIdentifier("angles.retry")
                if pair.server?.kind.isCatalogSource == true && !session.compatible {
                    Button("尝试 720p") { restart(compatible: true) }
                        .buttonStyle(.borderedProminent).foregroundStyle(ZoetTheme.ink)
                }
            }
        }
        .padding(20).frame(maxWidth: 340)
        .zoetGlassCard(radius: 22, elevated: true)
        .padding(.horizontal, 16)
    }

    private func restart(compatible: Bool) {
        calibrating = false
        scrub.reset()
        session.open(pair, compatible: compatible)
    }
}

private struct AngleScrubber: View {
    let session: DualAngleSession
    let scrub: TimelineScrub

    var body: some View {
        let duration = session.timeline?.duration ?? 0
        let current = scrub.target ?? session.position
        HStack(spacing: 12) {
            Text(current.mediaTime).accessibilityIdentifier("angles.elapsed")
                #if DEBUG
                .accessibilityValue(debugClocks)
                #endif
            BufferedSeekBar(value: current, duration: duration, ranges: [],
                            onScrubStart: {
                                if scrub.begin(.bar, position: session.position, duration: duration) { session.beginScrub() }
                            }, onScrubChange: scrub.updateBar,
                            onScrubEnd: { target in
                                scrub.updateBar(target)
                                if let value = scrub.finish(.bar) { session.seek(to: value) }
                            }, onScrubCancel: {
                                if scrub.finish(.bar) != nil { session.seek(to: session.position) }
                            }, sharedTimeline: true)
                .anchorPreference(key: TimelineAnchor.self, value: .bounds) { $0 }
            Text(duration.mediaTime).accessibilityIdentifier("angles.duration")
        }
        .font(.caption.weight(.medium).monospacedDigit()).lineLimit(1)
        .frame(minHeight: 38)
    }

    #if DEBUG
    private var debugClocks: String {
        let a = session.a.player, b = session.b.player
        return "\(session.phase.rawValue);\(a.currentTime().seconds);\(b.currentTime().seconds);\(a.isMuted);\(b.isMuted)"
    }
    #endif
}

private struct AngleCalibration: View {
    let session: DualAngleSession
    @State private var increment = 0.1

    var body: some View {
        let offset = session.timeline?.offset ?? 0
        VStack(spacing: 4) {
            HStack {
                Text("B 画面").fontWeight(.medium)
                Text(String(format: "%+.1f 秒", offset)).monospacedDigit()
                    .foregroundStyle(ZoetTheme.mint).accessibilityIdentifier("angles.offset")
                Spacer()
                Button("归零") { session.calibrate(0) }.disabled(offset == 0)
            }
            HStack(spacing: 12) {
                Button { session.calibrate(offset - increment) } label: {
                    Image(systemName: "minus").frame(width: 44, height: 44)
                }.accessibilityLabel("B 后退").accessibilityIdentifier("angles.earlier")
                Picker("调整步长", selection: $increment) {
                    Text("0.1 秒").tag(0.1)
                    Text("1 秒").tag(1.0)
                    Text("10 秒").tag(10.0)
                }.pickerStyle(.segmented).frame(maxWidth: 320)
                Button { session.calibrate(offset + increment) } label: {
                    Image(systemName: "plus").frame(width: 44, height: 44)
                }.accessibilityLabel("B 前进").accessibilityIdentifier("angles.later")
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 6)
        .zoetGlassCard(radius: 18, elevated: true)
    }
}
