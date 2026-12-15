import AppKit
import SwiftUI

/// Floating panel that can take keyboard focus without activating the app or leaving full-screen spaces.
final class SidePanel: NSPanel {
    static let width: CGFloat = 360

    var onCancel: (() -> Void)?

    init<Content: View>(rootView: Content) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 600),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true

        // Frosted glass that blurs whatever is behind the panel, clipped to the panel's rounded shape.
        let glass = NSVisualEffectView()
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = Self.roundedMask(radius: Theme.panelRadius)

        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = [] // the controller sets the frame; don't let SwiftUI resize the window
        host.translatesAutoresizingMaskIntoConstraints = false
        glass.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            host.topAnchor.constraint(equalTo: glass.topAnchor),
            host.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
        ])
        contentView = glass
    }

    /// A stretchable rounded-rect mask; the window shadow follows its shape.
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Esc
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Owns the panel and its slide-in/out at the left of the screen under the pointer, inset from the edges.
@MainActor
final class SidePanelController {
    private let panel: SidePanel
    private var clickMonitor: Any?
    private(set) var isShown = false
    var onShow: (() -> Void)?

    init<Content: View>(rootView: Content) {
        panel = SidePanel(rootView: rootView)
        panel.onCancel = { [weak self] in self?.hide() }
    }

    func toggle() { isShown ? hide() : show() }

    func show() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame.insetBy(dx: Theme.panelInset, dy: Theme.panelInset)
        let shown = NSRect(x: area.minX, y: area.minY, width: SidePanel.width, height: area.height)
        if !isShown { panel.setFrame(offscreen(shown, screenLeft: screen.frame.minX), display: false) }
        isShown = true
        EdgeSwipeMonitor.shared.setPanelOpen(true)
        panel.orderFrontRegardless()
        panel.makeKey()
        animate(to: shown) { [panel] in panel.invalidateShadow() }
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.hide() }
            }
        }
        onShow?()
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        EdgeSwipeMonitor.shared.setPanelOpen(false)
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        animate(to: offscreen(panel.frame, screenLeft: panel.screen?.frame.minX ?? panel.frame.minX - Theme.panelInset)) { [weak self] in
            guard let self, !self.isShown else { return } // re-opened mid-animation
            self.panel.orderOut(nil)
        }
    }

    /// Fully past the screen's left edge, shadow included.
    private func offscreen(_ frame: NSRect, screenLeft: CGFloat) -> NSRect {
        frame.offsetBy(dx: screenLeft - frame.maxX - 30, dy: 0)
    }

    private func animate(to frame: NSRect, completion: (() -> Void)? = nil) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduceMotion ? 0 : 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
        }, completionHandler: {
            if let completion { MainActor.assumeIsolated { completion() } }
        })
    }
}
