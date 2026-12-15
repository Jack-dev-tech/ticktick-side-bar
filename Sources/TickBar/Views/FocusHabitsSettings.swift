import ServiceManagement
import SwiftUI

struct FocusView: View {
    @Environment(Store.self) private var store
    @Environment(Pomodoro.self) private var pomodoro

    var body: some View {
        VStack(spacing: 16) {
            Text(pomodoro.phase.rawValue).font(.headline).foregroundStyle(.secondary)
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 10)
                Circle()
                    .trim(from: 0, to: pomodoro.progress)
                    .stroke(pomodoro.phase == .focus ? Color.red : Color.green, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(timeString(pomodoro.remaining))
                    .font(.system(size: 44, weight: .medium, design: .rounded).monospacedDigit())
            }
            .frame(width: 200, height: 200)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(pomodoro.phase.rawValue), \(timeString(pomodoro.remaining)) left")

            HStack(spacing: 12) {
                Button(pomodoro.isRunning ? "Pause" : (pomodoro.isFresh ? "Start" : "Resume")) {
                    pomodoro.isRunning ? pomodoro.pause() : pomodoro.start()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.space, modifiers: [])
                Button("Skip") { pomodoro.skip() }.help("End this phase without logging it")
                Button("Reset") { pomodoro.reset() }.disabled(pomodoro.isFresh && pomodoro.phase == .focus)
            }

            if let task = pomodoro.linkedTask {
                HStack {
                    Image(systemName: "link")
                    Text(task.title).lineLimit(1)
                    Button { pomodoro.linkedTask = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("Unlink task")
                }
                .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Right-click a task → Focus on this, to link it.").font(.caption).foregroundStyle(.secondary)
            }

            if let note = pomodoro.syncNote {
                Text(note).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text("Today").font(.subheadline.bold())
                HStack {
                    Label("\(store.focusTodayPomos) pomo\(store.focusTodayPomos == 1 ? "" : "s")", systemImage: "timer")
                    Spacer()
                    Label(durationString(store.focusTodaySeconds), systemImage: "clock")
                }
                .foregroundStyle(.secondary)
                Text("Includes sessions from all your TickTick devices.").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(16)
    }

    private func timeString(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func durationString(_ seconds: Int) -> String {
        let m = seconds / 60
        return m >= 60 ? "\(m / 60)h \(m % 60)m focused" : "\(m)m focused"
    }
}

struct HabitsView: View {
    @Environment(Store.self) private var store

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if store.habits.isEmpty && !store.isLoading {
                    Text("No habits scheduled for today.").foregroundStyle(.secondary).padding(14)
                }
                ForEach(store.habits) { habit in
                    let done = store.todayCheckins[habit.id]?.isDone ?? false
                    Button { Task { await store.toggleCheckin(habit) } } label: {
                        HStack(spacing: 10) {
                            if store.busyHabits.contains(habit.id) {
                                ProgressView().controlSize(.small).frame(width: 20)
                            } else {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .imageScale(.large)
                                    .foregroundStyle(Color(hex: habit.color) ?? .accentColor)
                                    .frame(width: 20)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(habit.name).strikethrough(done).foregroundStyle(done ? .secondary : .primary)
                                if let goal = habit.goal, goal > 1 {
                                    Text("Goal: \(goal.formatted()) \(habit.unit ?? "")").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(habit.name), \(done ? "checked in" : "not checked in")")
                }
            }
            .padding(.bottom, 12)
        }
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
                Text("Swipe two fingers right from the left edge of the trackpad to open or close the sidebar.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                if hasAccessibility {
                    Label("Browser back-swipe is blocked during the gesture.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Text("Without Accessibility access, the same swipe also goes Back in browsers. Grant access, or turn off System Settings → Trackpad → More Gestures → Swipe between pages.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
                Button("Disconnect TickTick", role: .destructive) { store.signOut() }
                Button("Quit TickBar") { NSApp.terminate(nil) }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onChange(of: [focus, shortBreak, longBreak, longEvery]) { pomodoro.settingsChanged() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            hasAccessibility = EdgeSwipeMonitor.shared.hasAccessibility
        }
    }
}
