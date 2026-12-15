import SwiftUI

struct TodayView: View {
    @Environment(Store.self) private var store

    var body: some View {
        let now = Date()
        let dated = store.allTasks.compactMap { t in Store.bucket(t, now: now).map { (bucket: $0, task: t) } }
        let grouped = Dictionary(grouping: dated, by: \.bucket)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if dated.isEmpty && !store.isLoading {
                    Text("Nothing due in the next 7 days.").foregroundStyle(.secondary).padding(14)
                }
                ForEach(Store.Bucket.allCases, id: \.self) { bucket in
                    if let entries = grouped[bucket] {
                        SectionHeader(title: title(bucket), count: entries.count, tint: bucket == .overdue ? .red : .secondary)
                        ForEach(entries.map(\.task).sorted(by: dueOrder)) { TaskRow(task: $0, showProject: true) }
                    }
                }
            }
            .padding(.bottom, 12)
        }
    }

    private func title(_ b: Store.Bucket) -> String {
        switch b { case .overdue: "Overdue"; case .today: "Today"; case .upcoming: "Next 7 days" }
    }

    private func dueOrder(_ a: TTTask, _ b: TTTask) -> Bool {
        (Store.due(a)?.date ?? .distantFuture) < (Store.due(b)?.date ?? .distantFuture)
    }
}

struct ListsView: View {
    @Environment(Store.self) private var store
    @Environment(UIState.self) private var ui
    @State private var newTitle = ""
    @State private var adding = false

    var body: some View {
        @Bindable var ui = ui
        let projectId = ui.selectedProjectId.flatMap { id in store.projects.first { $0.id == id }?.id } ?? store.projects.first?.id
        VStack(spacing: 8) {
            if let projectId {
                Picker("List", selection: Binding(get: { projectId }, set: { ui.selectedProjectId = $0 })) {
                    ForEach(store.projects) { p in Text(p.name).tag(p.id) }
                }
                .labelsHidden()
                .padding(.horizontal, 12)

                TextField("Add a task, press Return", text: $newTitle)
                    .textFieldStyle(.roundedBorder)
                    .disabled(adding)
                    .onSubmit {
                        let title = newTitle
                        adding = true
                        Task {
                            await store.addTask(title: title, projectId: projectId)
                            adding = false
                            newTitle = ""
                        }
                    }
                    .padding(.horizontal, 12)

                let tasks = store.tasks(in: projectId)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if tasks.isEmpty && !store.isLoading {
                            Text("No open tasks.").foregroundStyle(.secondary).padding(14)
                        }
                        ForEach(tasks) { TaskRow(task: $0, showProject: false) }
                    }
                    .padding(.bottom, 12)
                }
            } else if !store.isLoading {
                Text("No lists found.").foregroundStyle(.secondary).padding(14)
            }
        }
    }
}

struct SectionHeader: View {
    let title: String
    let count: Int
    var tint: Color = .secondary

    var body: some View {
        HStack {
            Text(title).font(.subheadline.bold()).foregroundStyle(tint)
            Text("\(count)").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }
}

struct TaskRow: View {
    @Environment(Store.self) private var store
    @Environment(Pomodoro.self) private var pomodoro
    @Environment(UIState.self) private var ui
    let task: TTTask
    let showProject: Bool
    @State private var expanded = false

    private var isCompleting: Bool { store.undoable.contains(task.id) || store.committing.contains(task.id) }
    private var items: [TTChecklistItem] { (task.items ?? []).sorted { ($0.sortOrder ?? 0) < ($1.sortOrder ?? 0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Button { if !isCompleting { store.complete(task) } } label: {
                    Image(systemName: isCompleting ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(priorityColor)
                        .imageScale(.large)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCompleting ? "Completing \(task.title ?? "task")" : "Complete \(task.title ?? "task")")

                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title?.isEmpty == false ? task.title! : "Untitled")
                        .strikethrough(isCompleting)
                        .foregroundStyle(isCompleting ? .secondary : .primary)
                        .lineLimit(3)
                    subtitle
                }
                Spacer(minLength: 4)
                if store.undoable.contains(task.id) {
                    Button("Undo") { store.undoComplete(task) }.controlSize(.small)
                } else if !items.isEmpty {
                    Button { expanded.toggle() } label: {
                        HStack(spacing: 2) {
                            Text("\(items.filter(\.isDone).count)/\(items.count)").font(.caption)
                            Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.caption)
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(expanded ? "Hide checklist" : "Show checklist")
                }
            }
            if expanded {
                ForEach(items) { item in
                    Button { Task { await store.toggleChecklistItem(task: task, item: item) } } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: item.isDone ? "checkmark.square.fill" : "square").foregroundStyle(.secondary)
                            Text(item.title ?? "").strikethrough(item.isDone).foregroundStyle(item.isDone ? .secondary : .primary)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 28)
                }
            }
        }
        .padding(.vertical, 5)
        .padding(.leading, task.parentId == nil ? 14 : 34)
        .padding(.trailing, 14)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Focus on this") {
                pomodoro.linkedTask = (task.id, task.title ?? "Untitled")
                ui.tab = .focus
            }
        }
    }

    @ViewBuilder private var subtitle: some View {
        let due = Self.dueText(task)
        let project = showProject ? store.projects.first { $0.id == task.projectId } : nil
        if due != nil || project != nil {
            HStack(spacing: 6) {
                if let due { Text(due.text).foregroundStyle(due.overdue ? .red : .secondary) }
                if let project {
                    HStack(spacing: 3) {
                        Circle().fill(Color(hex: project.color) ?? .secondary).frame(width: 6, height: 6)
                        Text(project.name)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        }
    }

    private var priorityColor: Color {
        switch task.priority ?? 0 {
        case 5: .red
        case 3: .orange
        case 1: .blue
        default: .secondary
        }
    }

    static func dueText(_ task: TTTask, now: Date = Date(), calendar: Calendar = .current) -> (text: String, overdue: Bool)? {
        guard let (date, allDay) = Store.due(task, calendar: calendar) else { return nil }
        let day: String
        if calendar.isDateInToday(date) { day = "Today" }
        else if calendar.isDateInTomorrow(date) { day = "Tomorrow" }
        else if calendar.isDateInYesterday(date) { day = "Yesterday" }
        else if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day, (0..<7).contains(days) {
            day = date.formatted(.dateTime.weekday(.wide))
        } else {
            day = date.formatted(.dateTime.month(.abbreviated).day())
        }
        let text = allDay ? day : "\(day) \(date.formatted(date: .omitted, time: .shortened))"
        let overdue = Store.bucket(task, now: now, calendar: calendar) == .overdue
        return (text, overdue)
    }
}
