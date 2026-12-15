import AppKit
import ApplicationServices
import CMultitouch
import os

/// Recognizes the open gesture (two fingers swiping right from the left edge of the trackpad)
/// and, while the sidebar is open, the close gesture (two fingers swiping left, anywhere).
/// Pure state machine: fed one frame of finger positions (normalized 0...1) at a time.
struct EdgeSwipeRecognizer {
    static let edge: Float = 0.10         // to open, both fingers must land in the leftmost 10% of the pad
    static let minDistance: Float = 0.15  // then travel at least 15% of the pad width
    static let maxDuration = 0.6          // within this many seconds

    private var start: SIMD2<Float>?
    private var startTime = 0.0
    private var direction: Float = 1      // +1 open (rightward), -1 close (leftward); fixed when fingers land
    private var rejected = false
    private(set) var fired = false

    /// From two fingers landing until they lift, unless the movement turned into something else.
    var isArmed: Bool { start != nil && !rejected }

    /// Whether the current gesture is the open swipe (false: the close swipe).
    var opens: Bool { direction > 0 }

    /// Returns true exactly once per gesture, on the frame it is recognized.
    /// `closing` (sidebar open) looks for the close swipe instead of the open one.
    mutating func update(_ points: [SIMD2<Float>], time: Double, closing: Bool = false) -> Bool {
        if points.isEmpty { self = EdgeSwipeRecognizer(); return false }
        if rejected || fired { return false }
        if points.count > 2 { rejected = true; return false }
        if points.count == 1 {
            if start != nil { rejected = true } // a finger lifted mid-gesture; before start, the 2nd finger may just be late
            return false
        }
        let center = (points[0] + points[1]) / 2
        guard let start else {
            if closing || points.allSatisfy({ $0.x < Self.edge }) {
                self.start = center
                startTime = time
                direction = closing ? -1 : 1
            } else {
                rejected = true
            }
            return false
        }
        let dx = (center.x - start.x) * direction, dy = abs(center.y - start.y)
        if time - startTime > Self.maxDuration || dx < -0.05 || (dy > 0.08 && dy > dx) {
            rejected = true
            return false
        }
        if dx >= Self.minDistance && dx > 2 * dy {
            fired = true
            return true
        }
        return false
    }
}

/// Feeds raw trackpad touches into the recognizer and, with Accessibility permission,
/// swallows the scroll events of those gestures so browsers don't also go Back or Forward.
final class EdgeSwipeMonitor {
    static let shared = EdgeSwipeMonitor()

    enum Suppression { case none, horizontal, all }

    /// Called on the main thread when a gesture is recognized: true = open, false = close.
    var onSwipe: ((_ open: Bool) -> Void)?

    private struct State {
        var recognizer = EdgeSwipeRecognizer()
        var suppressUntil = 0.0
        var panelOpen = false
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private var tap: CFMachPort? // main thread only
    private let debug = ProcessInfo.processInfo.environment["TICKBAR_DEBUG_TOUCH"] != nil

    /// Returns the number of trackpads found, or -1 if MultitouchSupport is unavailable.
    @discardableResult
    func start() -> Int { Int(TBMultitouchStart(touchCallback)) }

    func stop() { TBMultitouchStop() }

    /// While the sidebar is open, a two-finger swipe left anywhere closes it.
    func setPanelOpen(_ open: Bool) { state.withLock { $0.panelOpen = open } }

    fileprivate func handle(_ points: [SIMD2<Float>]) {
        if debug { print("touches:", points.map { String(format: "(%.2f, %.2f)", $0.x, $0.y) }) }
        let now = ProcessInfo.processInfo.systemUptime
        let (fired, open) = state.withLock { s -> (Bool, Bool) in
            let hadFired = s.recognizer.fired
            let fired = s.recognizer.update(points, time: now, closing: s.panelOpen)
            // Momentum scroll events keep coming briefly after the fingers lift.
            if points.isEmpty && hadFired { s.suppressUntil = now + 0.5 }
            return (fired, s.recognizer.opens)
        }
        if fired { DispatchQueue.main.async { self.onSwipe?(open) } }
    }

    fileprivate var suppression: Suppression {
        state.withLock { s in
            if s.recognizer.fired || ProcessInfo.processInfo.systemUptime < s.suppressUntil { return .all }
            return s.recognizer.isArmed ? .horizontal : .none
        }
    }

    // MARK: Scroll suppression (needs Accessibility)

    var hasAccessibility: Bool { AXIsProcessTrusted() }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Installs the scroll event tap if permission allows. Safe to call repeatedly.
    @discardableResult
    func installScrollTap() -> Bool {
        if tap != nil { return true }
        guard AXIsProcessTrusted() else { return false }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: scrollTapCallback, userInfo: nil) else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        return true
    }

    fileprivate func reenableTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    fileprivate func shouldSwallow(_ event: CGEvent) -> Bool {
        switch suppression {
        case .none: return false
        case .all: return true
        case .horizontal:
            // While undecided, only sideways scrolling is held back so vertical scrolls at the edge still work.
            let vertical = abs(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1))
            let horizontal = abs(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2))
            return horizontal > vertical
        }
    }
}

private let touchCallback: MTFrameCallbackFunction = { _, touches, count, _, _ in
    var points: [SIMD2<Float>] = []
    if let touches, count > 0 {
        for i in 0..<Int(count) where touches[i].state == 3 || touches[i].state == 4 { // making touch / touching
            let p = touches[i].normalized.position
            points.append(SIMD2(p.x, p.y))
        }
    }
    EdgeSwipeMonitor.shared.handle(points)
}

private func scrollTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                               refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        EdgeSwipeMonitor.shared.reenableTap()
        return Unmanaged.passUnretained(event)
    }
    return EdgeSwipeMonitor.shared.shouldSwallow(event) ? nil : Unmanaged.passUnretained(event)
}
