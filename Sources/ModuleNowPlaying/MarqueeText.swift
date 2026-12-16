import AppKit
import QuartzCore
import SwiftUI

/// Timing and keyframe values for one continuous marquee loop: hold at start, glide left at a calm
/// reading speed, hold at the end, and glide back to start.
struct MarqueeTimeline: Equatable, Sendable {
    let overflow: CGFloat
    let startPause: TimeInterval
    let scrollDuration: TimeInterval
    let endPause: TimeInterval
    let returnDuration: TimeInterval

    var totalDuration: TimeInterval {
        startPause + scrollDuration + endPause + returnDuration
    }

    /// Translation offsets (`transform.translation.x`) at each keyframe.
    var translationValues: [CGFloat] {
        [0, 0, -overflow, -overflow, 0]
    }

    /// Normalized keyframe times (`0...1`) matching `translationValues`.
    var keyTimes: [Double] {
        let total = totalDuration
        guard total > 0 else { return [0, 0, 0.5, 0.5, 1] }
        let t1 = startPause / total
        let t2 = (startPause + scrollDuration) / total
        let t3 = (startPause + scrollDuration + endPause) / total
        return [0, t1, t2, t3, 1]
    }
}

/// Pure state machine for `MarqueeText`, tested without drawing.
///
/// State chart:
/// - `staticFit`: text fits within `containerWidth` (+1 pt tolerance) -> static, no mask, 0% CPU.
/// - `reducedMotion`: text overflows, Reduce Motion is on -> static tail truncation (`…`), no mask.
/// - `paused`: text overflows, Reduce Motion is off, view is not active/visible -> static at `x = 0`, trailing fade.
/// - `scrolling`: text overflows, Reduce Motion is off, view is active/visible -> Core Animation keyframe loop on the render server.
enum MarqueeState: Equatable, Sendable {
    case staticFit
    case reducedMotion
    case paused
    case scrolling(MarqueeTimeline)
}

enum MarqueePlan {
    /// Minimum overflow in points before scrolling starts, avoiding jitter from subpixel rounding.
    static let overflowTolerance: CGFloat = 1
    /// Default reading speed while gliding left (points per second).
    static let defaultScrollSpeed: CGFloat = 28
    /// Slightly brisker glide back to the start (points per second).
    static let defaultReturnSpeed: CGFloat = 48
    /// Default hold at the start and end of each pass (seconds).
    static let defaultPause: TimeInterval = 1.8
    /// Maximum soft-edge fade width in points.
    static let maxFadeWidth: CGFloat = 12

    /// How many points the text extends past `containerWidth` (0 when it fits).
    static func overflow(textWidth: CGFloat, containerWidth: CGFloat) -> CGFloat {
        guard containerWidth > 0 else { return 0 }
        let raw = ceil(textWidth - containerWidth)
        return raw > overflowTolerance ? raw : 0
    }

    /// Fraction of `containerWidth` used for each soft-edge fade, capped so narrow widgets stay legible.
    static func fadeFraction(containerWidth: CGFloat) -> CGFloat {
        guard containerWidth > 0 else { return 0 }
        return min(maxFadeWidth, containerWidth * 0.15) / containerWidth
    }

    /// Resolves the current marquee state from layout, motion, and visibility inputs.
    static func resolve(
        textWidth: CGFloat,
        containerWidth: CGFloat,
        reduceMotion: Bool,
        isActive: Bool,
        startPause: TimeInterval = defaultPause,
        endPause: TimeInterval = defaultPause,
        scrollSpeed: CGFloat = defaultScrollSpeed,
        returnSpeed: CGFloat = defaultReturnSpeed
    ) -> MarqueeState {
        let excess = overflow(textWidth: textWidth, containerWidth: containerWidth)
        guard excess > 0 else { return .staticFit }
        if reduceMotion { return .reducedMotion }
        guard isActive else { return .paused }
        let scrollDuration = max(0.6, Double(excess) / Double(max(1, scrollSpeed)))
        let returnDuration = max(0.5, Double(excess) / Double(max(1, returnSpeed)))
        return .scrolling(MarqueeTimeline(
            overflow: excess,
            startPause: max(0, startPause),
            scrollDuration: scrollDuration,
            endPause: max(0, endPause),
            returnDuration: returnDuration
        ))
    }

    /// Measures single-line size for `text` in `font` with a 1 pt right buffer so overhanging glyphs never clip.
    static func measure(_ text: String, font: NSFont) -> CGSize {
        guard !text.isEmpty else {
            return CGSize(width: 0, height: ceil(font.ascender - font.descender + font.leading))
        }
        let size = NSAttributedString(string: text, attributes: [.font: font]).size()
        return CGSize(width: ceil(size.width) + 1, height: ceil(size.height))
    }
}

/// Single-line text that gently glides left, pauses, and returns when it overflows its container.
///
/// Driven by Core Animation on the window server (~0% app CPU while scrolling), stops automatically
/// when hidden, occluded, or when screens sleep, and falls back to static tail truncation under
/// Reduce Motion or off-screen snapshots.
struct MarqueeText: View {
    let text: String
    let fontSize: CGFloat
    let weight: NSFont.Weight
    let opacity: Double
    let isActive: Bool
    let isSnapshot: Bool
    let startPause: TimeInterval
    let endPause: TimeInterval

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        _ text: String,
        fontSize: CGFloat,
        weight: NSFont.Weight = .semibold,
        opacity: Double = 1,
        isActive: Bool = true,
        isSnapshot: Bool = false,
        startPause: TimeInterval = MarqueePlan.defaultPause,
        endPause: TimeInterval = MarqueePlan.defaultPause
    ) {
        self.text = text
        self.fontSize = fontSize
        self.weight = weight
        self.opacity = opacity
        self.isActive = isActive
        self.isSnapshot = isSnapshot
        self.startPause = startPause
        self.endPause = endPause
    }

    var body: some View {
        Group {
            if isSnapshot {
                snapshotView
            } else if reduceMotion {
                staticText
            } else {
                MarqueeRepresentable(configuration: MarqueeConfiguration(
                    text: text,
                    fontSize: fontSize,
                    weight: weight,
                    opacity: opacity,
                    isActive: isActive,
                    reduceMotion: false,
                    startPause: startPause,
                    endPause: endPause
                ))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(text))
    }

    private var nsFont: NSFont {
        NSFont.systemFont(ofSize: fontSize, weight: weight)
    }

    private var swiftUIFont: Font {
        .system(size: fontSize, weight: Self.swiftUIWeight(weight))
    }

    private var staticText: some View {
        Text(text)
            .font(swiftUIFont)
            .foregroundStyle(.white.opacity(opacity))
            .lineLimit(1)
            .truncationMode(.tail)
            .minimumScaleFactor(1)
    }

    /// Plain SwiftUI stand-in for off-screen snapshots (Core Animation layers don't render in `ImageRenderer`).
    /// Under Reduce Motion it shows standard tail truncation (`…`); otherwise overflowing titles clip cleanly
    /// with a soft trailing fade matching the resting marquee frame.
    @ViewBuilder
    private var snapshotView: some View {
        if reduceMotion {
            staticText
        } else {
            ViewThatFits(in: .horizontal) {
                Text(text)
                    .font(swiftUIFont)
                    .foregroundStyle(.white.opacity(opacity))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                staticText
                    .opacity(0)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            let fade = MarqueePlan.fadeFraction(containerWidth: proxy.size.width)
                            Text(text)
                                .font(swiftUIFont)
                                .foregroundStyle(.white.opacity(opacity))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
                                .clipped()
                                .mask {
                                    LinearGradient(
                                        stops: [
                                            .init(color: .white, location: 0),
                                            .init(color: .white, location: max(0, 1 - fade)),
                                            .init(color: .clear, location: 1),
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                }
                        }
                    }
            }
        }
    }

    private static func swiftUIWeight(_ weight: NSFont.Weight) -> Font.Weight {
        switch weight {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        default: .regular
        }
    }
}

struct MarqueeConfiguration: Equatable {
    var text: String
    var fontSize: CGFloat
    var weight: NSFont.Weight
    var opacity: Double
    var isActive: Bool
    var reduceMotion: Bool
    var startPause: TimeInterval
    var endPause: TimeInterval
}

private struct MarqueeRepresentable: NSViewRepresentable {
    let configuration: MarqueeConfiguration

    func makeNSView(context: Context) -> MarqueeNSView {
        MarqueeNSView()
    }

    func updateNSView(_ view: MarqueeNSView, context: Context) {
        view.update(configuration)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MarqueeNSView, context: Context) -> CGSize? {
        let measured = nsView.measuredSize(for: configuration)
        let width: CGFloat = if let proposed = proposal.width, proposed.isFinite {
            min(proposed, measured.width)
        } else {
            measured.width
        }
        return CGSize(width: max(0, width), height: measured.height)
    }

    static func dismantleNSView(_ view: MarqueeNSView, coordinator: ()) {
        view.tearDown()
    }
}

/// Renders single-line text in a `CATextLayer` and animates horizontal overflow on the render server.
/// Stops all animations when hidden, occluded, or when screens sleep.
final class MarqueeNSView: NSView {
    private let clipLayer = CALayer()
    let textLayer = CATextLayer()
    let fadeMask = CAGradientLayer()

    private var configuration: MarqueeConfiguration?
    private var measured = CGSize.zero
    private(set) var state: MarqueeState = .staticFit
    private var lastAppliedWidth: CGFloat = -1
    private var lastAppliedText: String?

    private var occlusionObserver: NSObjectProtocol?
    private var sleepObservers: [NSObjectProtocol] = []
    private var screensAsleep = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipLayer.masksToBounds = true
        textLayer.alignmentMode = .left
        textLayer.isWrapped = false
        textLayer.truncationMode = .none
        fadeMask.startPoint = CGPoint(x: 0, y: 0.5)
        fadeMask.endPoint = CGPoint(x: 1, y: 0.5)
        clipLayer.addSublayer(textLayer)
        layer?.addSublayer(clipLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func measuredSize(for config: MarqueeConfiguration) -> CGSize {
        MarqueePlan.measure(config.text, font: NSFont.systemFont(ofSize: config.fontSize, weight: config.weight))
    }

    func update(_ config: MarqueeConfiguration) {
        let contentChanged = configuration?.text != config.text
            || configuration?.fontSize != config.fontSize
            || configuration?.weight != config.weight
            || configuration?.opacity != config.opacity
        let timingChanged = configuration?.startPause != config.startPause
            || configuration?.endPause != config.endPause
        configuration = config
        if contentChanged {
            let font = NSFont.systemFont(ofSize: config.fontSize, weight: config.weight)
            measured = MarqueePlan.measure(config.text, font: font)
            let color = NSColor.white.withAlphaComponent(config.opacity)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            textLayer.string = NSAttributedString(string: config.text, attributes: [.font: font, .foregroundColor: color])
            CATransaction.commit()
            needsLayout = true
        }
        refresh(forceRestart: contentChanged || timingChanged)
    }

    func tearDown() {
        configuration = nil
        stopAnimations()
        removeObservers()
    }

    override func layout() {
        super.layout()
        let widthChanged = abs(bounds.width - lastAppliedWidth) > 0.5
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clipLayer.frame = bounds
        fadeMask.frame = bounds
        let textWidth = max(bounds.width, measured.width)
        let y = floor((bounds.height - measured.height) / 2)
        textLayer.frame = CGRect(x: 0, y: y, width: textWidth, height: measured.height)
        updateContentsScale()
        CATransaction.commit()
        if widthChanged {
            lastAppliedWidth = bounds.width
            refresh(forceRestart: true)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = nil
        if let window {
            occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh(forceRestart: false) }
            }
            if sleepObservers.isEmpty {
                let workspace = NSWorkspace.shared.notificationCenter
                sleepObservers = [
                    workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.screensAsleep = true; self?.refresh(forceRestart: false) }
                    },
                    workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.screensAsleep = false; self?.refresh(forceRestart: false) }
                    },
                ]
            }
            updateContentsScale()
        } else {
            removeObservers()
        }
        refresh(forceRestart: false)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateContentsScale()
    }

    private func updateContentsScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        clipLayer.contentsScale = scale
        textLayer.contentsScale = scale
        fadeMask.contentsScale = scale
    }

    private func removeObservers() {
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = nil
        for observer in sleepObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        sleepObservers = []
    }

    private var isOnScreen: Bool {
        guard let window, !screensAsleep else { return false }
        return window.occlusionState.contains(.visible)
    }

    private func refresh(forceRestart: Bool) {
        guard let configuration else {
            stopAnimations()
            state = .staticFit
            return
        }
        let nextState = MarqueePlan.resolve(
            textWidth: measured.width,
            containerWidth: bounds.width,
            reduceMotion: configuration.reduceMotion,
            isActive: configuration.isActive && isOnScreen,
            startPause: configuration.startPause,
            endPause: configuration.endPause
        )
        let textChanged = lastAppliedText != configuration.text
        if !forceRestart && !textChanged && nextState == state { return }
        lastAppliedText = configuration.text
        state = nextState
        apply(nextState)
    }

    private func apply(_ nextState: MarqueeState) {
        stopAnimations()
        let opaque = NSColor.white.cgColor
        let clear = NSColor.clear.cgColor
        let fade = MarqueePlan.fadeFraction(containerWidth: bounds.width)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        textLayer.transform = CATransform3DIdentity
        switch nextState {
        case .staticFit, .reducedMotion:
            textLayer.truncationMode = nextState == .reducedMotion ? .end : .none
            clipLayer.mask = nil
        case .paused:
            textLayer.truncationMode = .none
            fadeMask.locations = [0, NSNumber(value: Double(fade)), NSNumber(value: Double(1 - fade)), 1]
            fadeMask.colors = [opaque, opaque, opaque, clear]
            clipLayer.mask = fadeMask
        case .scrolling(let timeline):
            textLayer.truncationMode = .none
            fadeMask.locations = [0, NSNumber(value: Double(fade)), NSNumber(value: Double(1 - fade)), 1]
            fadeMask.colors = [opaque, opaque, opaque, clear]
            clipLayer.mask = fadeMask
            startScrolling(timeline, opaque: opaque, clear: clear)
        }
        CATransaction.commit()
    }

    private func startScrolling(_ timeline: MarqueeTimeline, opaque: CGColor, clear: CGColor) {
        let now = CACurrentMediaTime()
        let times = timeline.keyTimes

        let slide = CAKeyframeAnimation(keyPath: "transform.translation.x")
        slide.values = timeline.translationValues.map { NSNumber(value: Double($0)) }
        slide.keyTimes = times.map { NSNumber(value: $0) }
        slide.timingFunctions = [
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(name: .easeInEaseOut),
        ]
        slide.duration = timeline.totalDuration
        slide.repeatCount = .infinity
        slide.beginTime = now
        slide.isRemovedOnCompletion = false
        textLayer.add(slide, forKey: "marquee.slide")

        // Sync soft edge fades so the leading edge only fades while scrolled and the trailing edge
        // clears once the end of the title reaches rest.
        let startRest = [opaque, opaque, opaque, clear]
        let moving = [clear, opaque, opaque, clear]
        let endRest = [clear, opaque, opaque, opaque]
        let ramp = min(0.15 / max(0.01, timeline.totalDuration), 0.04)
        let t1 = times[1], t2 = times[2], t3 = times[3]
        let maskTimes: [Double] = [
            0,
            t1,
            min(t1 + ramp, (t1 + t2) / 2),
            max(t2 - ramp, (t1 + t2) / 2),
            t2,
            t3,
            min(t3 + ramp, (t3 + 1) / 2),
            max(1 - ramp, (t3 + 1) / 2),
            1,
        ]
        let maskAnim = CAKeyframeAnimation(keyPath: "colors")
        maskAnim.values = [startRest, startRest, moving, moving, endRest, endRest, moving, moving, startRest]
        maskAnim.keyTimes = maskTimes.map { NSNumber(value: $0) }
        maskAnim.duration = timeline.totalDuration
        maskAnim.repeatCount = .infinity
        maskAnim.beginTime = now
        maskAnim.isRemovedOnCompletion = false
        fadeMask.add(maskAnim, forKey: "marquee.fade")
    }

    private func stopAnimations() {
        textLayer.removeAnimation(forKey: "marquee.slide")
        fadeMask.removeAnimation(forKey: "marquee.fade")
    }
}
