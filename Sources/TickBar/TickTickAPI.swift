import Foundation

// MARK: Models (fields per developer.ticktick.com/docs/openapi.md; everything optional except ids so odd payloads still decode)

struct TTProject: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var color: String?
    var closed: Bool?
    var kind: String?
    var sortOrder: Int64?
}

struct TTChecklistItem: Codable, Identifiable, Hashable {
    var id: String
    var title: String?
    var status: Int?          // 0 open, 1 done
    var sortOrder: Int64?
    var isDone: Bool { status == 1 }
}

struct TTTask: Codable, Identifiable, Hashable {
    var id: String
    var projectId: String
    var title: String?
    var content: String?
    var isAllDay: Bool?
    var startDate: String?
    var dueDate: String?
    var timeZone: String?
    var priority: Int?        // 0 none, 1 low, 3 medium, 5 high
    var status: Int?          // 0 open, 2 done
    var items: [TTChecklistItem]?
    var sortOrder: Int64?
    var parentId: String?
    var kind: String?
}

struct TTProjectData: Decodable {
    var project: TTProject?
    var tasks: [TTTask]?
}

struct TTFocus: Decodable, Identifiable {
    var id: String
    var type: Int?
    var startTime: String?
    var endTime: String?
    var pauseDuration: Int?
    var duration: Int64?

    /// Seconds of actual focus. Start/end are unambiguous; `duration`'s unit isn't stated in the docs, so it's only a fallback.
    var focusedSeconds: Int {
        if let s = startTime.flatMap(TTDate.parse), let e = endTime.flatMap(TTDate.parse) {
            return max(0, Int(e.timeIntervalSince(s)) - (pauseDuration ?? 0))
        }
        return Int(duration ?? 0)
    }
}

struct TTHabit: Decodable, Identifiable, Hashable {
    var id: String
    var name: String
    var color: String?
    var status: Int?          // 1 = archived; nil/0 = active
    var archivedTime: String?
    var goal: Double?
    var unit: String?
    var repeatRule: String?
    var sortOrder: Int64?
    var type: String?
}

struct TTCheckin: Hashable {
    var stamp: Int
    var value: Double
    var goal: Double
    var status: Int?
    /// TickTick marks a completed check-in with status 2; value >= goal also means done.
    var isDone: Bool { status == 2 || value >= goal }
}

// MARK: Dates

enum TTDate {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f
    }
    private static let parsers = [
        formatter("yyyy-MM-dd'T'HH:mm:ss.SSSZ"),
        formatter("yyyy-MM-dd'T'HH:mm:ssZ"),
        formatter("yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX"),
        formatter("yyyy-MM-dd'T'HH:mm:ssXXXXX"),
    ]
    static func parse(_ string: String) -> Date? {
        for f in parsers { if let d = f.date(from: string) { return d } }
        return nil
    }

    /// TickTick's format, e.g. 2026-04-07T01:00:00+0000. Pass a time zone to write a local offset.
    static func string(_ date: Date, timeZone: TimeZone = TimeZone(identifier: "UTC")!) -> String {
        let f = formatter("yyyy-MM-dd'T'HH:mm:ssZ")
        f.timeZone = timeZone
        return f.string(from: date)
    }

    /// YYYYMMDD stamp for a local calendar day (habits).
    static func stamp(_ date: Date, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return c.year! * 10000 + c.month! * 100 + c.day!
    }
}

// MARK: Client

enum TTError: LocalizedError {
    case unauthorized
    case http(Int, String)
    var errorDescription: String? {
        switch self {
        case .unauthorized: return "TickTick rejected the API token. Paste a new one in Settings."
        case .http(let code, let body): return "TickTick error \(code)\(body.isEmpty ? "" : ": \(body.prefix(200))")"
        }
    }
}

struct TickTickAPI {
    let token: String
    var base = URL(string: "https://api.ticktick.com/open/v1/")!
    var session = URLSession.shared

    // Projects and tasks

    func projects() async throws -> [TTProject] { try await get("project") }

    func projectData(_ projectId: String) async throws -> TTProjectData { try await get("project/\(projectId)/data") }

    func createTask(title: String, projectId: String, due: (date: Date, allDay: Bool)? = nil) async throws -> TTTask {
        var json: [String: Any] = ["title": title, "projectId": projectId]
        if let due {
            let date = TTDate.string(due.allDay ? Calendar.current.startOfDay(for: due.date) : due.date, timeZone: .current)
            json.merge(["dueDate": date, "startDate": date, "isAllDay": due.allDay,
                        "timeZone": TimeZone.current.identifier]) { $1 }
        }
        return try await send("POST", "task", json: json)
    }

    func completeTask(_ task: TTTask) async throws {
        try await sendNoContent("POST", "project/\(task.projectId)/task/\(task.id)/complete")
    }

    /// Toggles one checklist item. Re-reads the full task and posts it back so no field the app doesn't model is lost.
    func setChecklistItem(task: TTTask, itemId: String, done: Bool) async throws -> TTTask {
        let raw = try await getRaw("project/\(task.projectId)/task/\(task.id)")
        guard var object = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
              var items = object["items"] as? [[String: Any]] else { throw TTError.http(0, "Task has no checklist") }
        for i in items.indices where items[i]["id"] as? String == itemId {
            items[i]["status"] = done ? 1 : 0
            if done { items[i]["completedTime"] = TTDate.string(Date()) } else { items[i].removeValue(forKey: "completedTime") }
        }
        object["items"] = items
        return try await send("POST", "task/\(task.id)", body: try JSONSerialization.data(withJSONObject: object))
    }

    // Focus

    func focusRecords(from: Date, to: Date, type: Int) async throws -> [TTFocus] {
        try await get("focus", query: ["from": TTDate.string(from, timeZone: .current),
                                       "to": TTDate.string(to, timeZone: .current),
                                       "type": String(type)])
    }

    func createFocus(start: Date, end: Date, pauseSeconds: Int, taskId: String?) async throws {
        var body: [String: Any] = [
            "type": 0, // pomodoro
            "startTime": TTDate.string(start),
            "endTime": TTDate.string(end),
            "pauseDuration": pauseSeconds,
            "duration": max(0, Int(end.timeIntervalSince(start)) - pauseSeconds),
        ]
        if let taskId { body["taskId"] = taskId }
        try await sendNoContent("POST", "focus", body: try JSONSerialization.data(withJSONObject: body))
    }

    // Habits

    func habits() async throws -> [TTHabit] { try await get("habit") }

    /// Check-ins keyed by habit id. The response shape isn't documented precisely, so both
    /// an array of {habitId, checkins:[...]} and a {habitId: [...]} map are accepted.
    func checkins(habitIds: [String], from: Int, to: Int) async throws -> [String: [TTCheckin]] {
        guard !habitIds.isEmpty else { return [:] }
        let raw = try await getRaw("habit/checkins", query: ["habitIds": habitIds.joined(separator: ","),
                                                            "from": String(from), "to": String(to)])
        return Self.parseCheckins(try JSONSerialization.jsonObject(with: raw))
    }

    static func parseCheckins(_ json: Any) -> [String: [TTCheckin]] {
        func entries(_ any: Any?) -> [TTCheckin] {
            (any as? [[String: Any]] ?? []).compactMap { e in
                guard let stamp = (e["stamp"] as? NSNumber)?.intValue else { return nil }
                return TTCheckin(stamp: stamp,
                                 value: (e["value"] as? NSNumber)?.doubleValue ?? 0,
                                 goal: (e["goal"] as? NSNumber)?.doubleValue ?? 1,
                                 status: (e["status"] as? NSNumber)?.intValue)
            }
        }
        var result: [String: [TTCheckin]] = [:]
        if let array = json as? [[String: Any]] {
            for record in array {
                guard let habitId = record["habitId"] as? String else { continue }
                result[habitId, default: []] += entries(record["checkins"])
            }
        } else if let map = json as? [String: Any] {
            for (habitId, value) in map {
                if let records = value as? [[String: Any]], records.first?["checkins"] != nil {
                    for r in records { result[habitId, default: []] += entries(r["checkins"]) }
                } else {
                    result[habitId, default: []] += entries(value)
                }
            }
        }
        return result
    }

    func checkIn(habit: TTHabit, stamp: Int, done: Bool) async throws {
        let goal = habit.goal ?? 1
        let now = TTDate.string(Date())
        let body: [String: Any] = ["stamp": stamp, "value": done ? goal : 0, "goal": goal,
                                   "status": done ? 2 : 0, "time": now, "opTime": now]
        try await sendNoContent("POST", "habit/\(habit.id)/checkin", body: try JSONSerialization.data(withJSONObject: body))
    }

    // MARK: Plumbing

    private func request(_ method: String, _ path: String, query: [String: String] = [:], body: Data? = nil) -> URLRequest {
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            // URLComponents leaves "+" unescaped, which servers read as a space; time zone offsets need it escaped.
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "+&=,")
            components.percentEncodedQuery = query.sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed)!)" }
                .joined(separator: "&")
        }
        var req = URLRequest(url: components.url!)
        req.httpMethod = method
        req.timeoutInterval = 20
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    private func perform(_ req: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw TTError.unauthorized }
        guard (200..<300).contains(code) else { throw TTError.http(code, String(data: data, encoding: .utf8) ?? "") }
        return data
    }

    private func getRaw(_ path: String, query: [String: String] = [:]) async throws -> Data {
        try await perform(request("GET", path, query: query))
    }

    private func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await getRaw(path, query: query))
    }

    private func send<T: Decodable>(_ method: String, _ path: String, json: [String: Any]) async throws -> T {
        try await send(method, path, body: try JSONSerialization.data(withJSONObject: json))
    }

    private func send<T: Decodable>(_ method: String, _ path: String, body: Data) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await perform(request(method, path, body: body)))
    }

    private func sendNoContent(_ method: String, _ path: String, body: Data? = nil) async throws {
        _ = try await perform(request(method, path, body: body))
    }
}
