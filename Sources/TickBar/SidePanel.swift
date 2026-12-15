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

        let background = NSVisualEffectView()
        background.material = .sidebar
        background.blendingMode = .behindWindow
        background.state = .active
        let host = NSHostingView(rootView: rootView)
        host.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            host.topAnchor.constraint(equalTo: background.topAnchor),
            host.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        contentView = background
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Esc
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Owns the panel and its slide-in/out from the left edge of the screen under the pointer.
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
        let area = screen.visibleFrame
        let shown = NSRect(x: area.minX, y: area.minY, width: SidePanel.width, height: area.height)
        if !isShown { panel.setFrame(shown.offsetBy(dx: -SidePanel.width, dy: 0), display: false) }
        isShown = true
        panel.orderFrontRegardless()
        panel.makeKey()
        animate(to: shown)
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
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        animate(to: panel.frame.offsetBy(dx: -SidePanel.width, dy: 0)) { [weak self] in
            guard let self, !self.isShown else { return } // re-opened mid-animation
            self.panel.orderOut(nil)
        }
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
