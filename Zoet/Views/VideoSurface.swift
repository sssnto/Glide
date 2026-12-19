import SwiftUI
import AVFoundation
import MediaPlayer

@MainActor final class VideoInteractionState {
    let videoLayer = AVPlayerLayer()
    var identity = ""
    var viewportSize = CGSize.zero
    var zoom: CGFloat = 1
    var offset = CGPoint.zero
}

struct VideoSurface: UIViewRepresentable {
    let presentation: PlaybackPresentation
    var onLayer: (AVPlayerLayer?) -> Void
    let identity: String
    var title: String
    var frameReady: Bool
    var locked: Bool
    var filled: Bool
    var onSwipe: (Int) -> Void
    var onToggle: () -> Void
    var onSeek: (Double) -> Void
    var onScrub: ((CanvasScrubEvent) -> Void)? = nil
    var onHUD: (String) -> Void
    var subtitleSession: SubtitleSession? = nil
    var secondarySubtitleSession: SubtitleSession? = nil
    var subtitleClock: (() -> Double?)? = nil
    var subtitleVideoMatrix = ""
    var subtitleSourceSize = CGSize(width: 1920, height: 1080)
    var interactionState: VideoInteractionState? = nil
    var evidenceContext = ""
    var quarterTurn = VideoQuarterTurn.original
    var swipePreview: ((Int) -> String?)? = nil
    var cinemaGestures = false
    var canHoldSpeed = true
    var onHoldSpeed: ((Bool) -> Void)? = nil
    var onDoubleTapInteraction: (() -> Void)? = nil
    var aspectOverride: VideoAspectOverride = .fit
    func makeUIView(context: Context) -> GestureVideoView { let view = GestureVideoView(); updateUIView(view, context: context); return view }
    func updateUIView(_ view: GestureVideoView, context: Context) {
        if let interactionState { view.useInteraction(interactionState) }
        switch presentation {
        case .native(let player):
            view.setCustomView(nil)
            if view.videoLayer.player !== player { view.videoLayer.player = player }
            onLayer(view.videoLayer)
        case .custom(let surface):
            view.videoLayer.player = nil
            view.setCustomView(surface)
            onLayer(nil)
        }
        view.accessibilityLabel = "视频画面，" + title + (frameReady ? "，已显示画面" : "，正在准备画面")
        view.swipePreview = swipePreview
        view.cinemaGestures = cinemaGestures
        view.canHoldSpeed = canHoldSpeed
        view.onHoldSpeed = onHoldSpeed
        view.onDoubleTapInteraction = onDoubleTapInteraction
        view.onSwipe = onSwipe; view.onToggle = onToggle; view.onSeek = onSeek
        view.onScrub = onScrub; view.onHUD = onHUD
        view.locked = locked; view.evidenceContext = evidenceContext; view.updateAccessibleActions()
        view.setQuarterTurn(quarterTurn)
        if view.interaction.identity != identity { view.interaction.identity = identity; view.resetZoom() }
        view.identity = identity
        let effectiveAspect: VideoAspectOverride = (aspectOverride == .fit && filled) ? .fill : aspectOverride
        view.setAspectOverride(effectiveAspect)
        view.videoLayer.videoGravity = effectiveAspect == .fit ? .resizeAspect : .resizeAspectFill
        view.filled = view.videoLayer.player != nil && (effectiveAspect != .fit); view.subtitleSourceSize = subtitleSourceSize
        for (canvas, session) in [(view.assCanvas, subtitleSession), (view.secondaryASSCanvas, secondarySubtitleSession)] {
            canvas.videoMatrix = subtitleVideoMatrix; canvas.clock = subtitleClock; canvas.sourceSize = subtitleSourceSize; canvas.delay = session?.delay ?? 0
            canvas.onStatus = { [weak session] warning in session?.message = warning }
            canvas.configure(session?.ass)
        }
    }
}

final class GestureVideoView: UIView, UIGestureRecognizerDelegate {
    var videoLayer: AVPlayerLayer { interaction.videoLayer }
    private let contentView = UIView()
    let assCanvas = ASSCanvasView()
    let secondaryASSCanvas = ASSCanvasView()
    var filled = false
    private(set) var aspectOverride: VideoAspectOverride = .fit
    func setAspectOverride(_ value: VideoAspectOverride) {
        guard aspectOverride != value else { return }
        aspectOverride = value
        setNeedsLayout()
    }
    private(set) var quarterTurn = VideoQuarterTurn.original
    func setQuarterTurn(_ turn: VideoQuarterTurn) {
        guard quarterTurn != turn else { return }
        quarterTurn=turn;resetZoom();setNeedsLayout()
    }
    var subtitleSourceSize = CGSize(width: 1920, height: 1080)
    private var customView: UIView?
    var identity = "" { didSet { if identity != oldValue { cancelSwipe(); endHoldSpeedIfNeeded() } } }
    var locked = false { didSet { if locked { cancelSwipe(); endHoldSpeedIfNeeded() } } }
    var cinemaGestures = false { didSet { if cinemaGestures != oldValue { cancelSwipe(); updateAccessibilityHint() } } }
    var canHoldSpeed = true
    var swipePreview: ((Int) -> String?)?
    var onSwipe: ((Int) -> Void)?
    var onToggle: (() -> Void)?
    var onSeek: ((Double) -> Void)?
    var onScrub: ((CanvasScrubEvent) -> Void)?
    var onHoldSpeed: ((Bool) -> Void)?
    var onDoubleTapInteraction: (() -> Void)?
    private var isScrubbing = false
    private var holdSpeedActive = false
    private var levelGesture: VerticalLevelGesture?
    private var panStartLocation = CGPoint.zero
    private var volumeView: MPVolumeView?
    private var simulatedVolume: Double = 0.5
    private var simulatedBrightness: Double = 0.5
    var onHUD: ((String) -> Void)?
    var interaction = VideoInteractionState()
    var evidenceContext = "" { didSet { updateAccessibilityValue() } }
    private var viewportSize: CGSize { get { interaction.viewportSize } set { interaction.viewportSize = newValue } }
    private var zoom: CGFloat { get { interaction.zoom } set { interaction.zoom = newValue } }
    private var originZoom: CGFloat = 1
    private var offset: CGPoint { get { interaction.offset } set { interaction.offset = newValue } }
    private var originOffset = CGPoint.zero
    private var swipe: PlaybackSwipe?
    private var swipeIndicator: UILabel?
    private var panningZoomedContent = false
    private var twoPanLastTranslation = CGPoint.zero
    private var zoomIndicator: UILabel?
    private var zoomIndicatorTask: Task<Void, Never>?
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black; clipsToBounds = true
        contentView.isUserInteractionEnabled = false
        addSubview(contentView); contentView.layer.addSublayer(videoLayer)
        for canvas in [assCanvas, secondaryASSCanvas] {
            contentView.addSubview(canvas)
            canvas.videoRect = { [weak self] in self?.subtitleRect ?? .zero }
            canvas.onRender = { [weak self] in self?.updateAccessibilityValue() }
        }
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.numberOfTouchesRequired = 1
        let twoTap = UITapGestureRecognizer(target: self, action: #selector(twoTapped)); twoTap.numberOfTouchesRequired = 2
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:))); pan.maximumNumberOfTouches = 1
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        longPress.minimumPressDuration = 0.5
        longPress.allowableMovement = 16
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        let twoPan = UIPanGestureRecognizer(target: self, action: #selector(twoPanned(_:))); twoPan.minimumNumberOfTouches = 2; twoPan.maximumNumberOfTouches = 2
        for gesture in [doubleTap, twoTap, pan, longPress, pinch, twoPan] { gesture.delegate = self; addGestureRecognizer(gesture) }
        isAccessibilityElement = true
        accessibilityLabel = "视频画面"
        accessibilityIdentifier = "player.canvas"
        updateAccessibilityHint()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func useInteraction(_ state: VideoInteractionState) {
        guard interaction !== state else { return }
        if videoLayer.superlayer === contentView.layer { videoLayer.removeFromSuperlayer() }
        interaction = state
        contentView.layer.addSublayer(videoLayer)
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { return }
        if viewportSize != bounds.size {
            if viewportSize.width > 0, viewportSize.height > 0 {
                let adjusted = VideoViewport.offset(CGSize(width: offset.x, height: offset.y), from: viewportSize, to: bounds.size, zoom: Double(zoom))
                offset = CGPoint(x: adjusted.width, y: adjusted.height)
                for gesture in gestureRecognizers ?? [] where gesture.state == .began || gesture.state == .changed {
                    gesture.isEnabled = false; gesture.isEnabled = true
                }
                cancelSwipe(); endHoldSpeedIfNeeded(); panningZoomedContent = false; originOffset = offset; originZoom = zoom; twoPanLastTranslation = .zero
            }
            viewportSize = bounds.size
        }
        layoutContent()
        applyTransform()
        layoutZoomIndicator()
    }
    func updateAccessibleActions() {
        guard !locked else { accessibilityCustomActions = []; return }
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "播放或暂停", target: self, selector: #selector(accessibleToggle)),
            UIAccessibilityCustomAction(name: "下一个视频", target: self, selector: #selector(accessibleNext)),
            UIAccessibilityCustomAction(name: "上一个视频", target: self, selector: #selector(accessiblePrevious)),
            UIAccessibilityCustomAction(name: "快进", target: self, selector: #selector(accessibleForward)),
            UIAccessibilityCustomAction(name: "快退", target: self, selector: #selector(accessibleBackward)),
            UIAccessibilityCustomAction(name: "恢复画面大小", target: self, selector: #selector(accessibleReset))
        ]
    }
    @objc private func accessibleToggle() -> Bool { guard !locked else { return false }; onToggle?(); return true }
    @objc private func accessibleNext() -> Bool { guard !locked else { return false }; onSwipe?(1); return true }
    @objc private func accessiblePrevious() -> Bool { guard !locked else { return false }; onSwipe?(-1); return true }
    @objc private func accessibleForward() -> Bool { guard !locked else { return false }; onSeek?(PlaybackPreferences.seekInterval); return true }
    @objc private func accessibleBackward() -> Bool { guard !locked else { return false }; onSeek?(-PlaybackPreferences.seekInterval); return true }
    @objc private func accessibleReset() -> Bool { guard !locked else { return false }; resetZoom(); return true }
    func setCustomView(_ view: UIView?) {
        videoLayer.isHidden = view != nil
        guard customView !== view else { return }
        customView?.removeFromSuperview(); customView = view
        if let view { view.isUserInteractionEnabled = false; contentView.insertSubview(view, at: 0) }
        setNeedsLayout()
    }
    private var subtitleRect: CGRect {
        if let target = aspectOverride.targetFrame(in: contentView.bounds.size) { return target }
        if customView == nil, !videoLayer.videoRect.isEmpty { return videoLayer.videoRect }
        let size = subtitleSourceSize
        guard size.width > 0, size.height > 0 else { return .zero }
        let viewport=contentView.bounds.size
        let scale = filled ? max(viewport.width / size.width, viewport.height / size.height) : min(viewport.width / size.width, viewport.height / size.height)
        return CGRect(x: (viewport.width - size.width * scale) / 2, y: (viewport.height - size.height * scale) / 2, width: size.width * scale, height: size.height * scale)
    }
    func resetZoom() { zoom = 1; offset = .zero; panningZoomedContent = false; applyTransform() }
    private func layoutContent() {
        // Decoder and libass geometry follows the viewport, never the pinch scale.
        // Use bounds/center: the content host can already have a non-identity transform.
        let size=quarterTurn.swapsAxes ? CGSize(width:bounds.height,height:bounds.width) : bounds.size
        let rect = CGRect(origin: .zero, size: size)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let targetFrame = aspectOverride.targetFrame(in: size)
        let videoBounds = CGRect(origin: .zero, size: targetFrame?.size ?? size)
        let videoCenter = CGPoint(x: targetFrame?.midX ?? rect.midX, y: targetFrame?.midY ?? rect.midY)
        let canvasCenter = CGPoint(x: rect.midX, y: rect.midY)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if contentView.bounds != rect { contentView.bounds = rect }
        if contentView.center != center { contentView.center = center }
        videoLayer.masksToBounds = targetFrame != nil
        if videoLayer.bounds != videoBounds { videoLayer.bounds = videoBounds }
        if videoLayer.position != videoCenter { videoLayer.position = videoCenter }
        if let customView {
            // UIView geometry setters also resize VLCKit's autoresizing drawable.
            customView.clipsToBounds = targetFrame != nil
            if customView.bounds != videoBounds { customView.bounds = videoBounds }
            if customView.center != videoCenter { customView.center = videoCenter }
        }
        for canvas in [assCanvas, secondaryASSCanvas] {
            if canvas.bounds != rect { canvas.bounds = rect }
            if canvas.center != canvasCenter { canvas.center = canvasCenter }
        }
        CATransaction.commit()
    }
    private func updateAccessibilityHint() {
        if zoom > 1.001 {
            accessibilityHint = "拖动画面查看放大区域，双指捏合恢复原大小。"
        } else if cinemaGestures {
            accessibilityHint = "轻点显示播放控制，双击左右快退快进、中间播放暂停，上下拖动左半屏调亮度、右半屏调音量，左右滑动预览进度，长按临时 2 倍速。"
        } else {
            accessibilityHint = "轻点显示播放控制，上下滑动切换视频，左右滑动预览进度，松手跳转，双击播放或暂停，长按临时 2 倍速。"
        }
    }
    private func applyTransform() {
        updateAccessibilityValue()
        updateAccessibilityHint()
        let xLimit = bounds.width * (zoom - 1) / 2
        let yLimit = bounds.height * (zoom - 1) / 2
        offset.x = max(-xLimit, min(xLimit, offset.x)); offset.y = max(-yLimit, min(yLimit, offset.y))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let transform = CGAffineTransform(translationX: offset.x, y: offset.y).rotated(by:CGFloat(quarterTurn.degrees) * .pi/180).scaledBy(x: zoom, y: zoom)
        if contentView.transform != transform { contentView.transform = transform }
        CATransaction.commit()
    }
    override var accessibilityValue: String? {
        get {
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--glide-duo-fixture"), let window {
                let picture = contentView.convert(subtitleRect, to: window)
                var visible = picture.intersection(window.bounds)
                var ancestor: UIView? = self
                while let view = ancestor, view !== window {
                    if view.clipsToBounds { visible = visible.intersection(view.convert(view.bounds, to: window)) }
                    ancestor = view.superview
                }
                let area = picture.width * picture.height
                let cropped = area > 0 ? 1 - max(0, visible.width * visible.height) / area : -1
                let aspect = subtitleRect.height > 0 ? subtitleRect.width / subtitleRect.height : 0
                return (super.accessibilityValue ?? "") + String(format: ";pictureAspect=%.5f;croppedFraction=%.5f;", aspect, cropped)
            }
#endif
            return super.accessibilityValue
        }
        set { super.accessibilityValue = newValue }
    }
    private func updateAccessibilityValue() {
        let rendered = assCanvas.presentedLayerCount + secondaryASSCanvas.presentedLayerCount
        let value = String(format: "缩放 %.1f 倍", zoom) + "，方向 \(quarterTurn.degrees)°" + (rendered > 0 ? "，ASS已渲染 \(rendered) 层" : "") + evidenceContext
        if super.accessibilityValue != value { super.accessibilityValue = value }
    }
    @objc private func doubleTapped(_ gesture: UITapGestureRecognizer) {
        guard !locked, zoom <= 1 else { return }
        onDoubleTapInteraction?()
        if cinemaGestures {
            let interval = PlaybackPreferences.seekInterval
            switch DoubleTapZone.classify(x: Double(gesture.location(in: self).x), width: Double(bounds.width)) {
            case .backward:
                onSeek?(-interval)
                onHUD?("快退 \(Int(interval)) 秒")
            case .forward:
                onSeek?(interval)
                onHUD?("快进 \(Int(interval)) 秒")
            case .toggle:
                onToggle?()
            }
        } else {
            onToggle?()
        }
    }
    @objc private func twoTapped() { if !locked { onToggle?() } }
    func setZoomScale(_ value: CGFloat) {
        guard value.isFinite else { return }
        zoom = max(1, min(4, value))
        applyTransform()
    }
    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        guard !locked else { return }
        if gesture.state == .began { originZoom = zoom; zoomIndicatorTask?.cancel() }
        setZoomScale(originZoom * gesture.scale)
        if gesture.state == .ended && zoom < 1.05 { resetZoom() }
        if gesture.state == .cancelled || gesture.state == .failed { zoomIndicator?.isHidden = true; return }
        showZoomIndicator()
        if gesture.state == .ended {
            zoomIndicatorTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                self?.zoomIndicator?.isHidden = true
            }
        }
    }
    private func showZoomIndicator() {
        if zoomIndicator == nil {
            let label = UILabel()
            label.font = .systemFont(ofSize: 15, weight: .semibold)
            label.textColor = .white; label.textAlignment = .center
            label.backgroundColor = UIColor.black.withAlphaComponent(0.65)
            label.layer.cornerRadius = 20; label.clipsToBounds = true
            label.isAccessibilityElement = false; label.isUserInteractionEnabled = false
            addSubview(label); zoomIndicator = label; layoutZoomIndicator()
        }
        let text = String(format: "画面 %.1f×", zoom)
        if zoomIndicator?.text != text { zoomIndicator?.text = text }
        zoomIndicator?.isHidden = false
    }
    private func layoutZoomIndicator() {
        guard let zoomIndicator else { return }
        zoomIndicator.bounds = CGRect(x: 0, y: 0, width: min(120, max(0, bounds.width - 32)), height: 40)
        zoomIndicator.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }
    @objc private func twoPanned(_ gesture: UIPanGestureRecognizer) {
        guard !locked else { return }
        if gesture.state == .began { twoPanLastTranslation = .zero }
        let translation = gesture.translation(in: self)
        let delta = CGPoint(x: translation.x - twoPanLastTranslation.x, y: translation.y - twoPanLastTranslation.y)
        twoPanLastTranslation = translation
        guard zoom > 1 else { return }
        offset = CGPoint(x: offset.x + delta.x, y: offset.y + delta.y)
        applyTransform()
    }
    @objc private func longPressed(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard !locked, zoom <= 1 else { return }
            if canHoldSpeed, let onHoldSpeed {
                holdSpeedActive = true
                onHoldSpeed(true)
            } else {
                let interval = PlaybackPreferences.seekInterval
                let seconds = gesture.location(in: self).x < bounds.midX ? -interval : interval
                onSeek?(seconds)
                onHUD?(seconds > 0 ? "快进 \(Int(interval)) 秒" : "快退 \(Int(interval)) 秒")
            }
        case .ended, .cancelled, .failed:
            endHoldSpeedIfNeeded()
        default:
            break
        }
    }
    private func endHoldSpeedIfNeeded() {
        guard holdSpeedActive else { return }
        holdSpeedActive = false
        onHoldSpeed?(false)
    }
    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        guard !locked, gesture.state != .cancelled, gesture.state != .failed else {
            panningZoomedContent = false
            cancelSwipe()
            return
        }
        let translation = gesture.translation(in: self)
        if gesture.state == .began {
            cancelSwipe()
            panningZoomedContent = zoom > 1
            panStartLocation = gesture.location(in: self)
            if !panningZoomedContent { swipe = PlaybackSwipe(itemID: identity) }
            if panningZoomedContent { originOffset = offset }
        }
        if panningZoomedContent {
            if gesture.state == .changed {
                offset = CGPoint(x: originOffset.x + translation.x, y: originOffset.y + translation.y)
                applyTransform()
            }
            if gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed {
                panningZoomedContent = false
            }
            return
        }
        guard zoom <= 1 else { cancelSwipe(); return }
        let ended = gesture.state == .ended
        if cinemaGestures {
            if let levelGesture {
                if !ended {
                    let newLevel = levelGesture.updatedLevel(translationY: Double(translation.y), height: Double(bounds.height))
                    applyLevel(levelGesture.target, value: newLevel)
                } else {
                    cancelSwipe()
                }
                return
            }
            if !isScrubbing {
                let dx = abs(Double(translation.x)), dy = abs(Double(translation.y))
                if max(dx, dy) >= 14, dy > dx * 1.3 {
                    let target = VerticalLevelGesture.target(x: Double(panStartLocation.x), width: Double(bounds.width))
                    let origin = target == .brightness ? currentScreenBrightness() : currentOutputVolume()
                    let gestureState = VerticalLevelGesture(target: target, origin: origin)
                    levelGesture = gestureState
                    swipe = nil
                    if !ended {
                        let newLevel = gestureState.updatedLevel(translationY: Double(translation.y), height: Double(bounds.height))
                        applyLevel(target, value: newLevel)
                    } else {
                        cancelSwipe()
                    }
                    return
                }
            }
            let action = swipe?.update(x: Double(translation.x), y: Double(translation.y),
                                       velocityY: 0, currentID: identity)
            if case .scrub(let x) = action, bounds.width > 0 {
                swipeIndicator?.isHidden = true
                let fraction = x / Double(bounds.width)
                isScrubbing = !ended
                onScrub?(ended ? .ended(fraction) : .changed(fraction))
                if ended { swipe = nil }
            } else if ended {
                cancelSwipe()
            }
            return
        }
        let action = swipe?.update(x: translation.x, y: translation.y,
                                   velocityY: ended ? gesture.velocity(in: self).y : 0, currentID: identity)
        if case .scrub(let x) = action, bounds.width > 0 {
            swipeIndicator?.isHidden = true
            let fraction = x / Double(bounds.width)
            isScrubbing = !ended
            onScrub?(ended ? .ended(fraction) : .changed(fraction))
            if ended { swipe = nil }
        } else if ended {
            cancelSwipe()
            if case .move(let step) = action { onSwipe?(step) }
        } else if case .move(let step) = action, let title = swipePreview?(step) {
            previewSwipe(step: step, title: title)
        } else {
            swipeIndicator?.isHidden = true
        }
    }
    private func systemVolumeSlider() -> UISlider? {
        if volumeView == nil {
            let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
            view.alpha = 0.01
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
            addSubview(view)
            volumeView = view
        }
        return volumeView?.subviews.compactMap { $0 as? UISlider }.first
    }
    private func currentScreenBrightness() -> Double {
        if let screen = window?.windowScene?.screen, screen.brightness.isFinite {
            simulatedBrightness = Double(screen.brightness)
            return simulatedBrightness
        }
        return simulatedBrightness
    }
    private func applyScreenBrightness(_ level: Double) {
        let clamped = min(1, max(0, level))
        simulatedBrightness = clamped
        window?.windowScene?.screen.brightness = CGFloat(clamped)
    }
    private func currentOutputVolume() -> Double {
        if let slider = systemVolumeSlider() {
            let hardware = Double(AVAudioSession.sharedInstance().outputVolume)
            if hardware.isFinite, hardware >= 0 {
                simulatedVolume = hardware
                return hardware
            }
            if slider.value.isFinite {
                simulatedVolume = Double(slider.value)
                return simulatedVolume
            }
        }
        if let player = videoLayer.player, player.volume.isFinite {
            simulatedVolume = Double(player.volume)
        }
        return simulatedVolume
    }
    private func applyOutputVolume(_ level: Double) {
        let clamped = min(1, max(0, level))
        simulatedVolume = clamped
        if let slider = systemVolumeSlider() {
            slider.setValue(Float(clamped), animated: false)
            slider.sendActions(for: .valueChanged)
        } else {
            videoLayer.player?.volume = Float(clamped)
        }
    }
    private func applyLevel(_ target: VerticalLevelGesture.Target, value: Double) {
        let clamped = min(1, max(0, value))
        switch target {
        case .brightness:
            applyScreenBrightness(clamped)
            onHUD?("亮度 \(Int((clamped * 100).rounded()))%")
        case .volume:
            applyOutputVolume(clamped)
            onHUD?("音量 \(Int((clamped * 100).rounded()))%")
        }
    }
    private func cancelSwipe() {
        if isScrubbing {
            isScrubbing = false
            onScrub?(.cancelled)
        }
        swipe = nil
        levelGesture = nil
        swipeIndicator?.isHidden = true
    }
    private func previewSwipe(step: Int, title: String) {
        let text = (step > 0 ? "↑" : "↓") + "  松手切换  ·  " + title
        if swipeIndicator?.text == text, swipeIndicator?.isHidden == false { return }
        let label = swipeIndicator ?? UILabel()
        if swipeIndicator == nil {
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .white
            label.textAlignment = .center
            label.backgroundColor = .black.withAlphaComponent(0.78)
            label.layer.cornerRadius = 18
            label.clipsToBounds = true
            label.isAccessibilityElement = false
            label.isUserInteractionEnabled = false
            addSubview(label)
            swipeIndicator = label
        }
        label.text = text
        let width = min(label.intrinsicContentSize.width + 36, max(0, bounds.width - 48))
        label.bounds = CGRect(x: 0, y: 0, width: width, height: max(44, label.font.lineHeight + 18))
        label.center = CGPoint(x: bounds.midX, y: bounds.midY)
        label.isHidden = false
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        (gestureRecognizer is UIPinchGestureRecognizer && (otherGestureRecognizer as? UIPanGestureRecognizer)?.minimumNumberOfTouches == 2) || (otherGestureRecognizer is UIPinchGestureRecognizer && (gestureRecognizer as? UIPanGestureRecognizer)?.minimumNumberOfTouches == 2)
    }
    deinit { zoomIndicatorTask?.cancel() }
}
