import SwiftUI

struct TodayView: View {
    @Environment(Store.self) private var store
    @State private var newTitle = ""
    @State private var adding = false

    var body: some View {
        let now = Date()
        let dated = store.allTasks.compactMap { t in Store.bucket(t, now: now).map { (bucket: $0, task: t) } }
        let grouped = Dictionary(grouping: dated, by: \.bucket)
        VStack(alignment: .leading, spacing: 10) {
            if let inbox = store.projects.first {
                AddTaskField(prompt: "Add a task, e.g. \u{201C}Call Sam Friday 3pm\u{201D}", text: $newTitle, adding: adding) { add(to: inbox.id) }
                    .help("Dates and times are read from the text. No date means today. Goes to \(inbox.name).")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if dated.isEmpty && !store.isLoading {
                        EmptyNote(text: "Nothing due this week. Tasks with a due date in the next 7 days show up here.")
                    }
                    ForEach(Store.Bucket.allCases, id: \.self) { bucket in
                        if let entries = grouped[bucket] {
                            SectionHeader(title: title(bucket), count: entries.count,
                                          tint: bucket == .overdue ? Theme.overdue : Theme.inkSoft)
                            ForEach(entries.map(\.task).sorted(by: dueOrder)) { TaskRow(task: $0, showProject: true) }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
        }
    }

    private func add(to projectId: String) {
        let parsed = Store.parseQuickAdd(newTitle)
        adding = true
        Task {
            await store.addTask(title: parsed.title, projectId: projectId, due: (parsed.due, parsed.allDay))
            adding = false
            if store.error == nil { newTitle = "" }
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
        let project = ui.selectedProjectId.flatMap { id in store.projects.first { $0.id == id } } ?? store.projects.first
        VStack(alignment: .leading, spacing: 10) {
            if let project {
                Menu {
                    ForEach(store.projects) { p in Button(p.name) { ui.selectedProjectId = p.id } }
                } label: {
                    Text(project.name).font(Theme.display(14, .semibold)).lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .tint(Theme.ink)
                .fixedSize()
                .padding(.horizontal, 18)
                .accessibilityLabel("List: \(project.name)")

                AddTaskField(prompt: "Add a task to \(project.name)", text: $newTitle, adding: adding) { add(to: project.id) }

                let tasks = store.tasks(in: project.id)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if tasks.isEmpty && !store.isLoading { EmptyNote(text: "No open tasks in this list.") }
                        ForEach(tasks) { TaskRow(task: $0, showProject: false) }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 12)
                }
            } else if !store.isLoading {
                EmptyNote(text: "No lists found. Lists you create in TickTick appear here.")
            }
        }
    }

    private func add(to projectId: String) {
        let title = newTitle
        adding = true
        Task {
            await store.addTask(title: title, projectId: projectId)
            adding = false
            if store.error == nil { newTitle = "" }
        }
    }
}

struct AddTaskField: View {
    let prompt: String
    @Binding var text: String
    let adding: Bool
    let submit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: adding ? "hourglass" : "plus").foregroundStyle(Theme.inkSoft).frame(width: 15)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .disabled(adding)
                .onSubmit(submit)
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
        .padding(.horizontal, 10)
    }
}

struct EmptyNote: View {
    let text: String
    var body: some View {
        Text(text).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true).padding(8)
    }
}

struct SectionHeader: View {
    let title: String
    let count: String
    var tint: Color = Theme.inkSoft

    init(title: String, count: Int, tint: Color = Theme.inkSoft) { self.init(title: title, count: "\(count)", tint: tint) }
    init(title: String, count: String, tint: Color = Theme.inkSoft) { self.title = title; self.count = count; self.tint = tint }

    var body: some View {
        HStack(spacing: 8) {
            Eyebrow(text: title, color: tint)
            Text(count).font(Theme.mono(10)).foregroundStyle(Theme.inkSoft)
            Rectangle().fill(Theme.rule).frame(height: 1)
        }
        .padding(.horizontal, 8)
        .padding(.top, 12)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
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
    private var title: String { task.title?.isEmpty == false ? task.title! : "Untitled" }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 10) {
                Button { if !isCompleting { store.complete(task) } } label: {
                    TaskBox(done: isCompleting, color: Theme.priority(task.priority))
                }
                .buttonStyle(.plain)
                .padding(.top, 1)
                .accessibilityLabel(isCompleting ? "Completing \(title)" : "Complete \(title)")

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(Theme.body)
                        .strikethrough(isCompleting, color: Theme.inkSoft)
                        .foregroundStyle(isCompleting ? Theme.inkSoft : Theme.ink)
                        .lineLimit(3)
                    meta
                }
                Spacer(minLength: 4)
                if store.undoable.contains(task.id) {
                    Button("Undo") { store.undoComplete(task) }
                        .buttonStyle(AccentButtonStyle(compact: true))
                } else if !items.isEmpty {
                    Button { expanded.toggle() } label: {
                        HStack(spacing: 3) {
                            Text("\(items.filter(\.isDone).count)/\(items.count)").font(Theme.mono(10))
                            Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundStyle(Theme.inkSoft)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(expanded ? "Hide checklist" : "Show checklist")
                }
            }
            if expanded {
                ForEach(items) { item in
                    Button { Task { await store.toggleChecklistItem(task: task, item: item) } } label: {
                        HStack(alignment: .top, spacing: 8) {
                            TaskBox(done: item.isDone, color: Theme.inkSoft, size: 12)
                                .padding(.top, 2)
                            Text(item.title ?? "")
                                .strikethrough(item.isDone, color: Theme.inkSoft)
                                .foregroundStyle(item.isDone ? Theme.inkSoft : Theme.ink)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 26)
                    .accessibilityLabel("\(item.isDone ? "Reopen" : "Complete") checklist item \(item.title ?? "")")
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .padding(.leading, task.parentId == nil ? 0 : 22)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Focus on this") {
                pomodoro.linkedTask = (task.id, title)
                ui.showSettings = false
                ui.tab = .focus
            }
        }
    }

    @ViewBuilder private var meta: some View {
        let due = Self.dueText(task)
        let project = showProject ? store.projects.first { $0.id == task.projectId } : nil
        if due != nil || project != nil {
            HStack(spacing: 8) {
                if let due { Text(due.text).foregroundStyle(due.overdue ? Theme.overdue : Theme.inkSoft) }
                if let project {
                    HStack(spacing: 4) {
                        Circle().fill(Color(hex: project.color) ?? Theme.inkSoft).frame(width: 5, height: 5)
                        Text(project.name).lineLimit(1)
                    }
                    .foregroundStyle(Theme.inkSoft)
                }
            }
            .font(Theme.mono(10.5))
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

/// Rounded-square checkbox for one-off items (habits use circles, since they repeat).
struct TaskBox: View {
    let done: Bool
    let color: Color
    var size: CGFloat = 15

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27)
            .strokeBorder(done ? Theme.done : color, lineWidth: 1.5)
            .background(RoundedRectangle(cornerRadius: size * 0.27).fill(done ? Theme.done : .clear))
            .overlay {
                if done { Image(systemName: "checkmark").font(.system(size: size * 0.6, weight: .bold)).foregroundStyle(.white) }
            }
            .frame(width: size, height: size)
            // The clear interior isn't hit-testable, so without this only the 1.5 pt border takes clicks.
            .contentShape(Rectangle().inset(by: -5))
    }
}
