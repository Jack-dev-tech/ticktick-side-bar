import Foundation
import Observation

@Observable @MainActor
final class Store {
    var token: String?
    var projects: [TTProject] = []            // Inbox first, then lists in TickTick's order
    var tasksByProject: [String: [TTTask]] = [:]
    var habits: [TTHabit] = []
    var todayCheckins: [String: TTCheckin] = [:]
    var focusTodaySeconds = 0
    var focusTodayPomos = 0
    var error: String?
    var isLoading = false
    var undoable: Set<String> = []          // completed in the UI, still inside the 3 s undo window
    var committing: Set<String> = []        // completion request in flight
    var busyHabits: Set<String> = []
    private var lastRefresh: Date?

    init() { token = Keychain.readToken() }

    private var api: TickTickAPI? { token.map { TickTickAPI(token: $0) } }

    // MARK: Auth

    func connect(token raw: String) async {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        do {
            _ = try await TickTickAPI(token: token).projects()
        } catch {
            self.error = (error as? TTError).map { _ in "That token didn't work. Copy it again from TickTick → Settings → Account → API Token." }
                ?? error.localizedDescription
            return
        }
        guard Keychain.saveToken(token) else { self.error = "Couldn't save the token to the Keychain."; return }
        self.token = token
        error = nil
        await refresh()
    }

    func signOut() {
        Keychain.deleteToken()
        token = nil
        projects = []; tasksByProject = [:]; habits = []; todayCheckins = [:]
        lastRefresh = nil
    }

    private func handle(_ error: Error) {
        if case TTError.unauthorized = error { token = nil } // shows the token screen; keychain is replaced on reconnect
        self.error = error.localizedDescription
    }

    // MARK: Loading

    func refreshIfStale() async {
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < 30 { return }
        await refresh()
    }

    func refresh() async {
        guard let api, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let lists = try await api.projects()
                .filter { $0.closed != true && $0.kind?.uppercased() != "NOTE" }
                .sorted { ($0.sortOrder ?? 0) < ($1.sortOrder ?? 0) }
            // One list failing to load keeps its previous tasks rather than failing the whole refresh.
            var loaded: [String: TTProjectData] = [:]
            await withTaskGroup(of: (String, TTProjectData?).self) { group in
                group.addTask { ("inbox", try? await api.projectData("inbox")) }
                for p in lists { group.addTask { (p.id, try? await api.projectData(p.id)) } }
                for await (id, data) in group { if let data { loaded[id] = data } }
            }
            var byProject: [String: [TTTask]] = [:]
            var all = lists
            if let inbox = loaded["inbox"] {
                let inboxId = inbox.project?.id ?? inbox.tasks?.first?.projectId ?? "inbox"
                all.insert(TTProject(id: inboxId, name: "Inbox"), at: 0)
                byProject[inboxId] = inbox.tasks ?? []
            }
            for p in lists { byProject[p.id] = loaded[p.id]?.tasks ?? tasksByProject[p.id] ?? [] }
            projects = all
            tasksByProject = byProject
            lastRefresh = Date()
            error = nil
        } catch {
            handle(error)
            return
        }
        async let habitsDone: Void = loadHabits()
        async let focusDone: Void = loadFocusStats()
        _ = await (habitsDone, focusDone)
    }

    func loadHabits() async {
        guard let api else { return }
        do {
            let weekday = Calendar.current.component(.weekday, from: Date())
            let active = try await api.habits()
                .filter { $0.status != 1 && $0.archivedTime == nil && Self.isScheduled($0.repeatRule, weekday: weekday) }
                .sorted { ($0.sortOrder ?? 0) < ($1.sortOrder ?? 0) }
            let today = TTDate.stamp(Date())
            let checkins = try await api.checkins(habitIds: active.map(\.id), from: today, to: today)
            habits = active
            todayCheckins = checkins.compactMapValues { $0.last { $0.stamp == today } }
        } catch {
            handle(error)
        }
    }

    func loadFocusStats() async {
        guard let api else { return }
        let start = Calendar.current.startOfDay(for: Date())
        do {
            async let pomos = api.focusRecords(from: start, to: Date(), type: 0)
            async let timing = api.focusRecords(from: start, to: Date(), type: 1)
            let (p, t) = try await (pomos, timing)
            focusTodayPomos = p.count
            focusTodaySeconds = (p + t).reduce(0) { $0 + $1.focusedSeconds }
        } catch {
            handle(error)
        }
    }

    // MARK: Tasks

    func tasks(in projectId: String) -> [TTTask] {
        Self.nested((tasksByProject[projectId] ?? []).sorted { ($0.sortOrder ?? 0) < ($1.sortOrder ?? 0) })
    }

    var allTasks: [TTTask] { tasksByProject.values.flatMap { $0 } }

    func addTask(title: String, projectId: String, due: (date: Date, allDay: Bool)? = nil) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let api, !title.isEmpty else { return }
        do {
            let task = try await api.createTask(title: title, projectId: projectId, due: due)
            tasksByProject[projectId, default: []].append(task)
        } catch { handle(error) }
    }

    /// There's no "uncomplete" endpoint, so completion waits 3 s for an Undo before it is sent.
    func complete(_ task: TTTask) {
        undoable.insert(task.id)
        Task {
            try? await Task.sleep(for: .seconds(3))
            guard undoable.remove(task.id) != nil, let api else { return }
            committing.insert(task.id)
            defer { committing.remove(task.id) }
            do {
                try await api.completeTask(task)
                for key in tasksByProject.keys { tasksByProject[key]?.removeAll { $0.id == task.id } }
            } catch { handle(error) }
        }
    }

    func undoComplete(_ task: TTTask) { undoable.remove(task.id) }

    func toggleChecklistItem(task: TTTask, item: TTChecklistItem) async {
        guard let api else { return }
        do {
            let updated = try await api.setChecklistItem(task: task, itemId: item.id, done: !item.isDone)
            for key in tasksByProject.keys {
                if let i = tasksByProject[key]?.firstIndex(where: { $0.id == task.id }) { tasksByProject[key]?[i] = updated }
            }
        } catch { handle(error) }
    }

    // MARK: Habits and focus

    func toggleCheckin(_ habit: TTHabit) async {
        guard let api, !busyHabits.contains(habit.id) else { return }
        busyHabits.insert(habit.id)
        defer { busyHabits.remove(habit.id) }
        let today = TTDate.stamp(Date())
        let done = !(todayCheckins[habit.id]?.isDone ?? false)
        do {
            try await api.checkIn(habit: habit, stamp: today, done: done)
            let goal = habit.goal ?? 1
            todayCheckins[habit.id] = TTCheckin(stamp: today, value: done ? goal : 0, goal: goal, status: done ? 2 : 0)
        } catch { handle(error) }
    }

    func logFocus(start: Date, end: Date, pauseSeconds: Int, taskId: String?) async throws {
        guard let api else { throw TTError.unauthorized }
        try await api.createFocus(start: start, end: end, pauseSeconds: pauseSeconds, taskId: taskId)
        await loadFocusStats()
    }

    // MARK: Pure helpers (unit-tested)

    enum Bucket: Int, CaseIterable { case overdue, today, upcoming }

    /// When a task is due, as a local date. All-day dates are read as a calendar day in the task's own time zone.
    nonisolated static func due(_ task: TTTask, calendar: Calendar = .current) -> (date: Date, allDay: Bool)? {
        guard let raw = task.dueDate ?? task.startDate, let date = TTDate.parse(raw) else { return nil }
        guard task.isAllDay == true else { return (date, false) }
        var taskCalendar = Calendar(identifier: .gregorian)
        taskCalendar.timeZone = task.timeZone.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone
        let day = taskCalendar.dateComponents([.year, .month, .day], from: date)
        return calendar.date(from: day).map { ($0, true) }
    }

    /// Overdue, today, or within the next 7 days; nil for later or undated tasks.
    nonisolated static func bucket(_ task: TTTask, now: Date = Date(), calendar: Calendar = .current) -> Bucket? {
        guard let (date, allDay) = due(task, calendar: calendar) else { return nil }
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let weekOut = calendar.date(byAdding: .day, value: 8, to: today)!
        if allDay ? date < today : date < now { return .overdue }
        if date < tomorrow { return .today }
        return date < weekOut ? .upcoming : nil
    }

    /// Orders subtasks directly under their parent; orphans stay top level.
    nonisolated static func nested(_ tasks: [TTTask]) -> [TTTask] {
        let ids = Set(tasks.map(\.id))
        let children = Dictionary(grouping: tasks.filter { $0.parentId.map(ids.contains) == true }, by: { $0.parentId! })
        var out: [TTTask] = []
        func add(_ t: TTTask, depth: Int) {
            out.append(t)
            if depth < 8 { for c in children[t.id] ?? [] { add(c, depth: depth + 1) } }
        }
        for t in tasks where t.parentId.map(ids.contains) != true { add(t, depth: 0) }
        return out
    }

    /// "Call mum tomorrow at 5pm" → ("Call mum", tomorrow 17:00, timed). No date found → today, all day.
    nonisolated static func parseQuickAdd(_ text: String, now: Date = Date()) -> (title: String, due: Date, allDay: Bool) {
        let ns = text as NSString
        let detector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        guard let match = detector.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let date = match.date else {
            return (text.trimmingCharacters(in: .whitespaces), now, true)
        }
        let phrase = ns.substring(with: match.range)
        // NSDataDetector fills in noon for bare days, so only an explicit time makes it timed.
        let hasTime = phrase.range(of: #"\d\s*(am|pm)|\d:\d\d|noon|midnight"#, options: [.regularExpression, .caseInsensitive]) != nil
        // Also drop a lead-in word like "on Friday" / "due tomorrow".
        let before = ns.substring(to: match.range.location) as NSString
        let lead = before.range(of: #"\b(on|at|by|due)\s*$"#, options: [.regularExpression, .caseInsensitive])
        let start = lead.location == NSNotFound ? match.range.location : lead.location
        var title = ns.replacingCharacters(in: NSRange(location: start, length: NSMaxRange(match.range) - start), with: " ")
        title = title.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return (title.isEmpty ? phrase : title, date, !hasTime)
    }

    /// Weekly habits with BYDAY only show on those days; everything else shows daily.
    nonisolated static func isScheduled(_ rule: String?, weekday: Int) -> Bool {
        guard let rule, rule.contains("FREQ=WEEKLY"),
              let byDay = rule.split(separator: ";").first(where: { $0.hasPrefix("BYDAY=") }) else { return true }
        let codes = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]
        return byDay.dropFirst(6).split(separator: ",").contains { $0.hasSuffix(codes[weekday - 1]) }
    }
}
