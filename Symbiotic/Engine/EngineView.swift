import UIKit
import QuartzCore

/// A view backed by a CAMetalLayer that the Rust engine draws into. It owns the engine:
/// creates it once it has a size, resizes it, drives frames with a display link, forwards
/// one-finger touches and pinches, and destroys it when the view goes away.
final class EngineView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    /// The live engine, or nil before the first layout (or if no GPU was available).
    /// nonisolated(unsafe) so deinit can release it; it is only touched on the main thread.
    nonisolated(unsafe) private(set) var engine: OpaquePointer?

    /// Called on the main thread right after the engine is created.
    var onEngineReady: ((OpaquePointer) -> Void)?
    /// Called on the main thread after every drawn frame.
    var onFrame: ((OpaquePointer) -> Void)?

    private let quality: UInt32
    private var seed: UInt32
    private var pixelWidth: UInt32 = 0
    private var pixelHeight: UInt32 = 0
    private var viewWidthPt: CGFloat = 0
    private var viewHeightPt: CGFloat = 0
    private var creationFailed = false

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var inBackground = false

    private var trackedTouch: UITouch?
    private var multiTouchActive = false

    var metalLayer: CAMetalLayer {
        // layerClass guarantees this cast.
        layer as! CAMetalLayer
    }

    init(quality: UInt32, seed: UInt32) {
        self.quality = quality
        self.seed = seed
        super.init(frame: .zero)
        isOpaque = true
        isMultipleTouchEnabled = true
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundColor = UIColor(red: 0.66, green: 0.82, blue: 0.95, alpha: 1)
        inBackground = UIApplication.shared.applicationState == .background

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = self
        addGestureRecognizer(pinch)

        // Two-finger drag slides the camera across the island (free roam), alongside pinch zoom.
        let twoFingerPan = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFingerPan(_:)))
        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2
        twoFingerPan.delegate = self
        addGestureRecognizer(twoFingerPan)

        // Mouse wheel and trackpad scroll (iPhone app on a Mac, or iPad with a mouse) zoom the camera.
        // maximumNumberOfTouches = 0 means it only ever sees scroll events, never a finger,
        // so touch play on the phone is unchanged.
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(handleScroll(_:)))
        scroll.allowedScrollTypesMask = .all
        scroll.maximumNumberOfTouches = 0
        scroll.cancelsTouchesInView = false
        addGestureRecognizer(scroll)

        registerForTraitChanges([UITraitDisplayScale.self]) { (self: EngineView, _) in
            self.setNeedsLayout()
            self.syncDrawableSize()
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    deinit {
        if let engine {
            sym_engine_destroy(engine)
        }
    }

    // MARK: - World

    /// Switches to another island. The engine is rebuilt on the next layout pass.
    func setWorld(seed newSeed: UInt32) {
        guard newSeed != seed else { return }
        seed = newSeed
        destroyEngine()
        creationFailed = false
        setNeedsLayout()
    }

    /// Stops drawing and frees the engine (used when SwiftUI dismantles the view).
    func shutdown() {
        stopDisplayLink()
        destroyEngine()
    }

    private func destroyEngine() {
        if let engine {
            sym_engine_destroy(engine)
        }
        engine = nil
        pixelWidth = 0
        pixelHeight = 0
        viewWidthPt = 0
        viewHeightPt = 0
    }

    // MARK: - Layout

    /// Drawable scale, capped at 2x: the engine scales its own render resolution and upscales
    /// smoothly, so a 3x swapchain would only cost fill rate and battery.
    private var displayScale: CGFloat {
        var scale: CGFloat = 2
        if let s = window?.windowScene?.screen.scale, s > 0 { scale = s }
        else if traitCollection.displayScale > 0 { scale = traitCollection.displayScale }
        return min(scale, 2)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopDisplayLink()
        } else {
            setNeedsLayout()
            startDisplayLinkIfNeeded()
        }
    }

    /// Keeps CAMetalLayer.drawableSize and the Rust swapchain locked to the view's live bounds,
    /// including mid-transition folds/unfolds and Split View resizes on iPhone Duo and iPad.
    @discardableResult
    private func syncDrawableSize() -> (UInt32, UInt32)? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = displayScale
        if contentScaleFactor != scale { contentScaleFactor = scale }
        if metalLayer.contentsScale != scale { metalLayer.contentsScale = scale }

        let widthPx = UInt32(max(1, (bounds.width * scale).rounded()))
        let heightPx = UInt32(max(1, (bounds.height * scale).rounded()))
        let targetDrawable = CGSize(width: CGFloat(widthPx), height: CGFloat(heightPx))
        if metalLayer.drawableSize != targetDrawable {
            metalLayer.drawableSize = targetDrawable
        }

        if let engine {
            if widthPx != pixelWidth || heightPx != pixelHeight {
                pixelWidth = widthPx
                pixelHeight = heightPx
                sym_engine_resize(engine, widthPx, heightPx)
            }
            if bounds.width != viewWidthPt || bounds.height != viewHeightPt {
                viewWidthPt = bounds.width
                viewHeightPt = bounds.height
                sym_engine_set_view_size(engine, Float(bounds.width), Float(bounds.height))
            }
        }
        return (widthPx, heightPx)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let (widthPx, heightPx) = syncDrawableSize() else { return }
        if engine != nil { return }
        guard !creationFailed else { return }

        let layerPointer = Unmanaged.passUnretained(metalLayer).toOpaque()
        let created: OpaquePointer? = sym_engine_create(layerPointer, widthPx, heightPx, quality, seed)
        guard let created else {
            creationFailed = true
            print("Symbiotic: the engine could not start (no GPU device)")
            return
        }
        engine = created
        viewWidthPt = bounds.width
        viewHeightPt = bounds.height
        sym_engine_set_view_size(created, Float(bounds.width), Float(bounds.height))
        pixelWidth = widthPx
        pixelHeight = heightPx
        lastTimestamp = 0
        onEngineReady?(created)
        startDisplayLinkIfNeeded()
    }

    // MARK: - Frames

    private func startDisplayLinkIfNeeded() {
        guard displayLink == nil, window != nil, engine != nil else { return }
        let proxy = DisplayLinkProxy(view: self)
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
        // a steady 60 is smoother (and cooler) than a 120 that keeps dropping
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.isPaused = inBackground
        link.add(to: .main, forMode: .common)
        displayLink = link
        lastTimestamp = 0
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    fileprivate func step(_ link: CADisplayLink) {
        guard let engine else { return }
        syncDrawableSize()
        let now = link.targetTimestamp
        var dt = lastTimestamp > 0 ? now - lastTimestamp : 1.0 / 60.0
        lastTimestamp = now
        dt = min(max(dt, 0), 0.1)
        sym_engine_frame(engine, dt)
        onFrame?(engine)
    }

    @objc private func appDidEnterBackground() {
        inBackground = true
        displayLink?.isPaused = true
    }

    @objc private func appWillEnterForeground() {
        inBackground = false
        lastTimestamp = 0
        displayLink?.isPaused = false
    }

    // MARK: - Touches (one finger only; a second finger cancels the gesture)

    private func liveTouchCount(_ event: UIEvent?) -> Int {
        guard let all = event?.allTouches else { return 0 }
        return all.filter { $0.phase != .ended && $0.phase != .cancelled }.count
    }

    private func send(_ touch: UITouch, phase: Int32) {
        guard let engine else { return }
        let point = touch.location(in: self)
        let id = Int64(ObjectIdentifier(touch).hashValue)
        sym_engine_touch(engine, phase, id, Float(point.x), Float(point.y),
                         Float(bounds.width), Float(bounds.height))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let live = liveTouchCount(event)
        if live > 1 {
            if let tracked = trackedTouch {
                send(tracked, phase: 3)
                trackedTouch = nil
            }
            multiTouchActive = true
            return
        }
        if trackedTouch == nil, !multiTouchActive, let touch = touches.first {
            trackedTouch = touch
            send(touch, phase: 0)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let tracked = trackedTouch, touches.contains(tracked) {
            send(tracked, phase: 1)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let tracked = trackedTouch, touches.contains(tracked) {
            send(tracked, phase: 2)
            trackedTouch = nil
        }
        if liveTouchCount(event) == 0 {
            multiTouchActive = false
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let tracked = trackedTouch, touches.contains(tracked) {
            send(tracked, phase: 3)
            trackedTouch = nil
        }
        if liveTouchCount(event) == 0 {
            multiTouchActive = false
        }
    }

    @objc private func handleScroll(_ gesture: UIPanGestureRecognizer) {
        guard let engine else { return }
        switch gesture.state {
        case .began, .changed:
            let dy = gesture.translation(in: self).y
            gesture.setTranslation(.zero, in: self)
            guard dy != 0 else { return }
            // Scrolling up zooms in, down zooms out; about 2x per 140 points of scroll.
            let factor = exp(Float(dy) * 0.005)
            sym_engine_zoom(engine, factor)
        default:
            break
        }
    }

    @objc private func handleTwoFingerPan(_ gesture: UIPanGestureRecognizer) {
        guard let engine else { return }
        switch gesture.state {
        case .began, .changed:
            let t = gesture.translation(in: self)
            gesture.setTranslation(.zero, in: self)
            guard t.x != 0 || t.y != 0 else { return }
            sym_engine_pan(engine, Float(t.x), Float(t.y))
        default:
            break
        }
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        guard let engine else { return }
        switch gesture.state {
        case .began, .changed:
            sym_engine_zoom(engine, Float(gesture.scale))
            gesture.scale = 1
        default:
            break
        }
    }
}

/// Holds the view weakly so the display link (which retains its target) never keeps it alive.
@MainActor
private final class DisplayLinkProxy: NSObject {
    weak var view: EngineView?

    init(view: EngineView) {
        self.view = view
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let view else {
            link.invalidate()
            return
        }
        view.step(link)
    }
}

extension EngineView: UIGestureRecognizerDelegate {
    /// Pinch and two-finger drag work together, so one two-finger gesture can zoom and slide at once.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
