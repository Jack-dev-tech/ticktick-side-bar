import ServiceManagement
import SwiftUI

struct FocusView: View {
    @Environment(Store.self) private var store
    @Environment(Pomodoro.self) private var pomodoro
    @AppStorage("longBreakEvery") private var longEvery = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Eyebrow(text: pomodoro.phase.rawValue, color: pomodoro.phase == .focus ? Theme.inkSoft : Theme.done)
                Text(timeString(pomodoro.remaining))
                    .font(Theme.display(64, .semibold).monospacedDigit())
                    .contentTransition(.numericText(countsDown: true))
                    .accessibilityLabel("\(timeString(pomodoro.remaining)) left")
                ProgressBar(value: pomodoro.progress, color: pomodoro.phase == .focus ? Theme.accent : Theme.done)
                sessionDots
                    .padding(.top, 4)
            }

            HStack(spacing: 14) {
                Button(primaryLabel) { pomodoro.isRunning ? pomodoro.pause() : pomodoro.start() }
                    .buttonStyle(AccentButtonStyle())
                    .keyboardShortcut(.space, modifiers: [])
                Button("Skip") { pomodoro.skip() }
                    .buttonStyle(PressStyle())
                    .help("End this \(pomodoro.phase.rawValue.lowercased()) without saving it to TickTick")
                Button("Reset") { pomodoro.reset() }
                    .buttonStyle(PressStyle())
                    .disabled(pomodoro.isFresh && pomodoro.phase == .focus)
            }
            .font(Theme.mono(11, .semibold))
            .foregroundStyle(Theme.inkSoft)

            VStack(alignment: .leading, spacing: 4) {
                Eyebrow(text: "Working on")
                if let task = pomodoro.linkedTask {
                    HStack(spacing: 6) {
                        Text(task.title).lineLimit(2)
                        Button { pomodoro.linkedTask = nil } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkSoft)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("Unlink \(task.title)")
                    }
                } else {
                    Text("No task linked. Right-click a task and choose Focus on this.")
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let note = pomodoro.syncNote {
                Text(note).font(.callout).foregroundStyle(Theme.overdue).fixedSize(horizontal: false, vertical: true)
            }

            Rectangle().fill(Theme.rule).frame(height: 1)

            VStack(alignment: .leading, spacing: 4) {
                Eyebrow(text: "Today, all devices")
                Text("\(store.focusTodayPomos) pomo\(store.focusTodayPomos == 1 ? "" : "s") · \(durationString(store.focusTodaySeconds)) focused")
                    .font(Theme.mono(12))
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
    }

    private var primaryLabel: String {
        if pomodoro.isRunning { return "Pause" }
        if !pomodoro.isFresh { return "Resume" }
        return pomodoro.phase == .focus ? "Start focus" : "Start break"
    }

    /// One dot per focus session in the cycle before the long break.
    private var sessionDots: some View {
        let every = max(1, longEvery)
        let done = pomodoro.completedFocusSessions % every
        return HStack(spacing: 5) {
            ForEach(0..<every, id: \.self) { i in
                Circle()
                    .fill(i < done ? Theme.accent : .clear)
                    .overlay(Circle().strokeBorder(i < done ? Theme.accent : Theme.inkSoft, lineWidth: 1.2))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) of \(every) sessions before the long break")
    }

    private func timeString(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func durationString(_ seconds: Int) -> String {
        let m = seconds / 60
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }
}

struct HabitsView: View {
    @Environment(Store.self) private var store

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if store.habits.isEmpty && !store.isLoading {
                    EmptyNote(text: "No habits scheduled for today.")
                } else if !store.habits.isEmpty {
                    let done = store.habits.filter { store.todayCheckins[$0.id]?.isDone == true }.count
                    SectionHeader(title: "Checked in", count: "\(done)/\(store.habits.count)")
                        .accessibilityLabel("\(done) of \(store.habits.count) habits checked in")
                }
                ForEach(store.habits) { HabitRow(habit: $0) }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
    }
}

struct HabitRow: View {
    @Environment(Store.self) private var store
    let habit: TTHabit

    var body: some View {
        let done = store.todayCheckins[habit.id]?.isDone ?? false
        let color = Color(hex: habit.color) ?? Theme.accent
        Button { Task { await store.toggleCheckin(habit) } } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().strokeBorder(color, lineWidth: 1.5)
                    if done {
                        Circle().fill(color)
                        Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                    }
                    if store.busyHabits.contains(habit.id) { ProgressView().controlSize(.mini) }
                }
                .frame(width: 16, height: 16)
                Text(habit.name)
                    .strikethrough(done, color: Theme.inkSoft)
                    .foregroundStyle(done ? Theme.inkSoft : Theme.ink)
                Spacer()
                if let goal = habit.goal, goal > 1 {
                    Text("\(goal.formatted()) \(habit.unit ?? "")").font(Theme.mono(10.5)).foregroundStyle(Theme.inkSoft)
                }
            }
            .padding(.vertical, 11)
            .padding(.horizontal, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .card()
        .accessibilityLabel("\(habit.name), \(done ? "checked in today. Undo check-in" : "not checked in. Check in")")
    }
}

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(Pomodoro.self) private var pomodoro
    @AppStorage("focusMinutes") private var focus = 25
    @AppStorage("shortBreakMinutes") private var shortBreak = 5
    @AppStorage("longBreakMinutes") private var longBreak = 15
    @AppStorage("longBreakEvery") private var longEvery = 4
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var hasAccessibility = EdgeSwipeMonitor.shared.hasAccessibility

    var body: some View {
        Form {
            Section("Pomodoro") {
                Stepper("Focus: \(focus) min", value: $focus, in: 1...180)
                Stepper("Short break: \(shortBreak) min", value: $shortBreak, in: 1...60)
                Stepper("Long break: \(longBreak) min", value: $longBreak, in: 1...120)
                Stepper("Long break every \(longEvery) sessions", value: $longEvery, in: 1...12)
            }
            Section("Gesture") {
                Text("Swipe two fingers right from the left edge of the trackpad to open the sidebar. Swipe two fingers left anywhere to close it.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                if hasAccessibility {
                    Label("Browsers won't go Back when you swipe.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.done)
                } else {
                    Text("Without Accessibility access, the same swipe also goes Back in browsers. Grant access, or turn off System Settings → Trackpad → More Gestures → Swipe between pages.")
                        .font(.callout).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                    Button("Grant Accessibility Access…") { EdgeSwipeMonitor.shared.requestAccessibility() }
                }
            }
            Section("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(Theme.overdue) }
                Button("Disconnect TickTick", role: .destructive) { store.signOut() }
                Button("Quit TickBar") { NSApp.terminate(nil) }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(.horizontal, -8)
        .onChange(of: [focus, shortBreak, longBreak, longEvery]) { pomodoro.settingsChanged() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            hasAccessibility = EdgeSwipeMonitor.shared.hasAccessibility
        }
    }
}
