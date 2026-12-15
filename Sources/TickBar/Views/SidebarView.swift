import SwiftUI

@Observable @MainActor
final class UIState {
    enum Tab: String, CaseIterable {
        case today = "Today", lists = "Lists", focus = "Focus", habits = "Habits"
        var icon: String {
            switch self {
            case .today: "sun.max"
            case .lists: "list.bullet"
            case .focus: "timer"
            case .habits: "repeat"
            }
        }
    }
    var tab: Tab = .today
    var showSettings = false
    var selectedProjectId: String?

    func open(_ tab: Tab) { showSettings = false; self.tab = tab }
}

struct SidebarView: View {
    @Environment(Store.self) private var store
    @Environment(UIState.self) private var ui

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.token != nil { TabBar() }
            header
            Group {
                if store.token == nil {
                    TokenView()
                } else if ui.showSettings {
                    SettingsView()
                } else {
                    switch ui.tab {
                    case .today: TodayView()
                    case .lists: ListsView()
                    case .focus: FocusView()
                    case .habits: HabitsView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if let error = store.error { ErrorBanner(message: error) { store.error = nil } }
            if store.token != nil && !(ui.tab == .focus && !ui.showSettings) { TimerDock() }
        }
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .overlay {
            RoundedRectangle(cornerRadius: Theme.panelRadius)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var title: String {
        if store.token == nil { return "Connect TickTick" }
        return ui.showSettings ? "Settings" : ui.tab.rawValue
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(Theme.display(22, .bold))
            Spacer()
            Text(Date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)).uppercased())
                .font(Theme.mono(10.5, .semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.inkSoft)
            if store.token != nil && !ui.showSettings {
                Button { Task { await store.refresh() } } label: {
                    Group {
                        if store.isLoading { ProgressView().controlSize(.mini) }
                        else { Image(systemName: "arrow.clockwise") }
                    }
                    .frame(width: 16, height: 16)
                    .foregroundStyle(Theme.inkSoft)
                }
                .buttonStyle(PressStyle())
                .help("Refresh from TickTick")
                .accessibilityLabel("Refresh from TickTick")
                .disabled(store.isLoading)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, store.token == nil ? 20 : 12)
        .padding(.bottom, 10)
    }
}

/// Icon tabs: the selected one expands into an ultramarine pill with its name.
struct TabBar: View {
    @Environment(UIState.self) private var ui
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(UIState.Tab.allCases, id: \.self) { tab in
                item(icon: tab.icon, label: tab.rawValue, selected: !ui.showSettings && ui.tab == tab) { ui.open(tab) }
            }
            Spacer(minLength: 4)
            item(icon: "gearshape", label: "Settings", selected: ui.showSettings, showsLabel: false) { ui.showSettings.toggle() }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.15), value: ui.tab)
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.15), value: ui.showSettings)
    }

    private func item(icon: String, label: String, selected: Bool, showsLabel: Bool = true,
                      action: @escaping () -> Void) -> some View {
        TabItem(icon: icon, label: label, selected: selected, showsLabel: showsLabel, pill: pill, action: action)
    }
}

private struct TabItem: View {
    let icon: String
    let label: String
    let selected: Bool
    let showsLabel: Bool
    let pill: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                if selected && showsLabel { Text(label).font(.system(size: 12.5, weight: .semibold)).fixedSize() }
            }
            .foregroundStyle(selected ? .white : (hovering ? Theme.ink : Theme.inkSoft))
            .padding(.horizontal, selected && showsLabel ? 12 : 9)
            .frame(height: 30)
            .background {
                if selected {
                    Capsule().fill(Theme.accent).matchedGeometryEffect(id: "pill", in: pill)
                } else if hovering {
                    Capsule().fill(Theme.card)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The pomodoro, always one glance away at the bottom of every page except Focus.
struct TimerDock: View {
    @Environment(Pomodoro.self) private var pomodoro
    @Environment(UIState.self) private var ui

    var body: some View {
        HStack(spacing: 10) {
            Button { pomodoro.isRunning ? pomodoro.pause() : pomodoro.start() } label: {
                Image(systemName: pomodoro.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Theme.accent, in: Circle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(pomodoro.isRunning ? "Pause timer" : (pomodoro.isFresh ? "Start focus session" : "Resume timer"))

            Button { ui.open(.focus) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(pomodoro.linkedTask?.title ?? pomodoro.phase.rawValue)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Spacer()
                        Text(TimerDock.clock(pomodoro.remaining)).font(Theme.mono(12, .semibold)).monospacedDigit()
                    }
                    ProgressBar(value: pomodoro.progress, color: pomodoro.phase == .focus ? Theme.accent : Theme.done)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(pomodoro.phase.rawValue), \(TimerDock.clock(pomodoro.remaining)) left. Open timer")
        }
        .padding(10)
        .card()
        .padding(10)
    }

    static func clock(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct ProgressBar: View {
    let value: Double
    var color: Color = Theme.accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.rule)
                Capsule().fill(color).frame(width: max(0, geo.size.width * value))
            }
        }
        .frame(height: 4)
        .animation(reduceMotion ? nil : .linear(duration: 0.5), value: value)
        .accessibilityHidden(true)
    }
}

struct ErrorBanner: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.overdue)
            Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: dismiss) { Image(systemName: "xmark").foregroundStyle(Theme.inkSoft) }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Dismiss error")
        }
        .padding(12)
        .background(Theme.overdue.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }
}

struct TokenView: View {
    @Environment(Store.self) private var store
    @State private var token = ""
    @State private var connecting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Paste your TickTick API token to show your lists, focus time and habits here.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                Eyebrow(text: "Where to find it")
                Text("TickTick → Settings → Account → API Token").font(Theme.mono(11))
            }
            SecureField("API token", text: $token)
                .textFieldStyle(.plain)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                .onSubmit(connect)
            Button(connecting ? "Connecting…" : "Connect TickTick", action: connect)
                .buttonStyle(AccentButtonStyle())
                .disabled(connecting || token.trimmingCharacters(in: .whitespaces).isEmpty)
            Text("The token is stored in your Mac's Keychain.").font(.caption).foregroundStyle(Theme.inkSoft)
        }
        .padding(.horizontal, 18)
    }

    private func connect() {
        guard !connecting else { return }
        connecting = true
        Task {
            await store.connect(token: token)
            connecting = false
            if store.token != nil { token = "" }
        }
    }
}

extension Color {
    /// TickTick colors are "#RRGGBB".
    init?(hex: String?) {
        guard let hex, hex.hasPrefix("#"), hex.count == 7, let v = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
