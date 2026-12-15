import SwiftUI

@Observable @MainActor
final class UIState {
    enum Tab: String, CaseIterable { case today = "Today", lists = "Lists", focus = "Focus", habits = "Habits" }
    var tab: Tab = .today
    var showSettings = false
    var selectedProjectId: String?
}

struct SidebarView: View {
    @Environment(Store.self) private var store
    @Environment(UIState.self) private var ui

    var body: some View {
        @Bindable var ui = ui
        VStack(spacing: 0) {
            header
            if store.token == nil {
                TokenView()
            } else if ui.showSettings {
                SettingsView()
            } else {
                Picker("Section", selection: $ui.tab) {
                    ForEach(UIState.Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                Group {
                    switch ui.tab {
                    case .today: TodayView()
                    case .lists: ListsView()
                    case .focus: FocusView()
                    case .habits: HabitsView()
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            if let error = store.error {
                Button { store.error = nil } label: {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help("Dismiss")
                .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack {
            Text(ui.showSettings ? "Settings" : "TickTick").font(.title2.bold())
            Spacer()
            if store.isLoading { ProgressView().controlSize(.small) }
            if store.token != nil {
                Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh")
                    .disabled(store.isLoading)
                Button { ui.showSettings.toggle() } label: { Image(systemName: ui.showSettings ? "xmark" : "gearshape") }
                    .help(ui.showSettings ? "Close settings" : "Settings")
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }
}

struct TokenView: View {
    @Environment(Store.self) private var store
    @State private var token = ""
    @State private var connecting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect TickTick").font(.headline)
            Text("In TickTick, open Settings → Account → API Token, copy the token and paste it here. It's stored in your Keychain.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SecureField("API token", text: $token)
                .textFieldStyle(.roundedBorder)
                .onSubmit(connect)
            Button(connecting ? "Connecting…" : "Connect", action: connect)
                .buttonStyle(.borderedProminent)
                .disabled(connecting || token.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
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
