import AppKit
import Observation
import UserNotifications

/// Local pomodoro timer. TickTick's API can't share a running timer, so each finished
/// focus session is uploaded as a focus record instead.
@Observable @MainActor
final class Pomodoro {
    enum Phase: String { case focus = "Focus session", shortBreak = "Short break", longBreak = "Long break" }

    private(set) var phase: Phase = .focus
    private(set) var isRunning = false
    private(set) var completedFocusSessions = 0
    private(set) var remaining: TimeInterval
    var linkedTask: (id: String, title: String)?
    var syncNote: String?

    /// Called every second while running and on every state change (menu bar title).
    @ObservationIgnored var onTick: (() -> Void)?
    @ObservationIgnored weak var store: Store?

    @ObservationIgnored private var endDate: Date?
    @ObservationIgnored private var sessionStart: Date?
    @ObservationIgnored private var pausedAt: Date?
    @ObservationIgnored private var pausedSeconds: TimeInterval = 0
    @ObservationIgnored private var timer: Timer?

    static let defaults: [String: Int] = ["focusMinutes": 25, "shortBreakMinutes": 5, "longBreakMinutes": 15, "longBreakEvery": 4]

    init() {
        UserDefaults.standard.register(defaults: Self.defaults)
        remaining = 0
        remaining = length(of: .focus)
    }

    func length(of phase: Phase) -> TimeInterval {
        let key = switch phase {
        case .focus: "focusMinutes"
        case .shortBreak: "shortBreakMinutes"
        case .longBreak: "longBreakMinutes"
        }
        return TimeInterval(max(1, UserDefaults.standard.integer(forKey: key)) * 60)
    }

    var isFresh: Bool { !isRunning && sessionStart == nil }

    var progress: Double { min(1, max(0, 1 - remaining / length(of: phase))) }

    var menuBarTitle: String? {
        guard !isFresh else { return nil }
        let s = Int(remaining.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Controls

    func start() {
        guard !isRunning else { return }
        let now = Date()
        if sessionStart == nil { sessionStart = now }
        if let pausedAt { pausedSeconds += now.timeIntervalSince(pausedAt); self.pausedAt = nil }
        endDate = now.addingTimeInterval(remaining)
        isRunning = true
        requestNotificationPermission()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer!, forMode: .common)
        onTick?()
    }

    func pause() {
        guard isRunning, let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        pausedAt = Date()
        stopTimer()
        onTick?()
    }

    /// Ends the phase now without logging it.
    func skip() { advance(logging: false) }

    /// Back to a fresh focus session.
    func reset() {
        stopTimer()
        phase = .focus
        clearSession()
        onTick?()
    }

    /// Re-reads lengths after Settings change, if the timer hasn't started.
    func settingsChanged() {
        if isFresh { remaining = length(of: phase); onTick?() }
    }

    // MARK: Internals

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 { advance(logging: true) } else { onTick?() }
    }

    private func advance(logging: Bool) {
        let finished = phase
        let start = sessionStart, paused = pausedSeconds + (pausedAt.map { Date().timeIntervalSince($0) } ?? 0)
        stopTimer()
        if finished == .focus {
            if logging, let start { upload(start: start, end: Date(), pauseSeconds: Int(paused)) }
            if logging { completedFocusSessions += 1 }
            let every = max(1, UserDefaults.standard.integer(forKey: "longBreakEvery"))
            phase = logging && completedFocusSessions % every == 0 ? .longBreak : .shortBreak
        } else {
            phase = .focus
        }
        clearSession()
        if logging { notify(finished) }
        onTick?()
    }

    private func clearSession() {
        sessionStart = nil
        pausedAt = nil
        pausedSeconds = 0
        endDate = nil
        remaining = length(of: phase)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        isRunning = false
    }

    private func upload(start: Date, end: Date, pauseSeconds: Int) {
        let taskId = linkedTask?.id
        Task {
            for attempt in 0..<2 {
                do {
                    try await store?.logFocus(start: start, end: end, pauseSeconds: pauseSeconds, taskId: taskId)
                    syncNote = nil
                    return
                } catch {
                    if attempt == 0 { try? await Task.sleep(for: .seconds(5)) }
                    else { syncNote = "Last session didn't sync to TickTick: \(error.localizedDescription)" }
                }
            }
        }
    }

    private func notify(_ finished: Phase) {
        NSSound(named: "Glass")?.play()
        // UNUserNotificationCenter crashes outside an .app bundle (e.g. `swift run`, tests).
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let content = UNMutableNotificationContent()
        content.title = finished == .focus ? "Focus session done" : "Break's over"
        content.body = finished == .focus ? "Time for a \(phase == .longBreak ? "long" : "short") break." : "Ready for the next focus session?"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    private func requestNotificationPermission() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
}
