import AppKit
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // menu bar only, no Dock icon
        app.run()
    }

    private let store = Store()
    private let pomodoro = Pomodoro()
    private let ui = UIState()
    private var panel: SidePanelController!
    private var statusItem: NSStatusItem!
    private var timers: [Timer] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        pomodoro.store = store
        panel = SidePanelController(rootView: SidebarView()
            .environment(store)
            .environment(pomodoro)
            .environment(ui))
        panel.onShow = { [store] in Task { await store.refreshIfStale() } }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "TickBar")
        statusItem.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Sidebar", action: #selector(toggleSidebar), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit TickBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        pomodoro.onTick = { [weak self] in
            guard let self else { return }
            statusItem.button?.title = pomodoro.menuBarTitle.map { " \($0)" } ?? ""
        }

        let monitor = EdgeSwipeMonitor.shared
        monitor.onSwipe = { [weak self] open in open ? self?.panel.show() : self?.panel.hide() }
        if monitor.start() <= 0 {
            NSLog("TickBar: no multitouch trackpad found; use the menu bar icon to open the sidebar")
        }
        // Multitouch callbacks can stop after sleep; re-register on wake.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { EdgeSwipeMonitor.shared.start() }
        }

        // The scroll tap needs Accessibility; ask once, then keep checking until it's granted.
        if !monitor.installScrollTap() {
            if !UserDefaults.standard.bool(forKey: "askedAccessibility") {
                UserDefaults.standard.set(true, forKey: "askedAccessibility")
                monitor.requestAccessibility()
            }
            schedule(every: 3) { timer in if EdgeSwipeMonitor.shared.installScrollTap() { timer.invalidate() } }
        }

        schedule(every: 300) { [weak self] _ in
            guard let self, panel.isShown else { return }
            Task { await self.store.refresh() }
        }

        if store.token == nil { panel.show() } // first launch: show the token screen
    }

    @objc private func toggleSidebar() { panel.toggle() }

    private func schedule(every seconds: TimeInterval, _ block: @escaping @MainActor (Timer) -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { timer in MainActor.assumeIsolated { block(timer) } }
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }
}
