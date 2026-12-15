import XCTest
@testable import TickBar

final class EdgeSwipeRecognizerTests: XCTestCase {
    /// Feeds two fingers moving from `from` to `to` (centers) over `duration`, 10 frames, then lifts.
    private func run(_ r: inout EdgeSwipeRecognizer, fingers: Int = 2, from: SIMD2<Float>, to: SIMD2<Float>,
                     duration: Double = 0.2) -> Int {
        var fires = 0
        for i in 0...10 {
            let t = Float(i) / 10
            let c = from + (to - from) * t
            let pts = (0..<fingers).map { SIMD2<Float>(c.x, c.y + Float($0) * 0.05) }
            if r.update(pts, time: Double(t) * duration) { fires += 1 }
        }
        _ = r.update([], time: duration + 0.01)
        return fires
    }

    func testFiresOnceForLeftEdgeSwipeRight() {
        var r = EdgeSwipeRecognizer()
        XCTAssertEqual(run(&r, from: [0.03, 0.5], to: [0.4, 0.52]), 1)
    }

    func testArmedDuringGestureAndResetAfterLift() {
        var r = EdgeSwipeRecognizer()
        _ = r.update([[0.02, 0.5], [0.04, 0.6]], time: 0)
        XCTAssertTrue(r.isArmed)
        _ = r.update([[0.3, 0.5], [0.32, 0.6]], time: 0.1)
        XCTAssertTrue(r.fired)
        XCTAssertTrue(r.isArmed, "stays armed after firing so trailing scrolls are swallowed")
        _ = r.update([], time: 0.2)
        XCTAssertFalse(r.isArmed)
        XCTAssertFalse(r.fired)
    }

    func testIgnoresOneOrThreeFingers() {
        var r = EdgeSwipeRecognizer()
        XCTAssertEqual(run(&r, fingers: 1, from: [0.03, 0.5], to: [0.4, 0.5]), 0)
        XCTAssertEqual(run(&r, fingers: 3, from: [0.03, 0.5], to: [0.4, 0.5]), 0)
    }

    func testIgnoresStartAwayFromEdge() {
        var r = EdgeSwipeRecognizer()
        XCTAssertEqual(run(&r, from: [0.3, 0.5], to: [0.8, 0.5]), 0)
    }

    func testIgnoresVerticalScrollAtEdge() {
        var r = EdgeSwipeRecognizer()
        XCTAssertEqual(run(&r, from: [0.04, 0.2], to: [0.08, 0.8]), 0)
    }

    func testIgnoresSlowDrag() {
        var r = EdgeSwipeRecognizer()
        XCTAssertEqual(run(&r, from: [0.03, 0.5], to: [0.4, 0.5], duration: 2), 0)
    }

    func testIgnoresLeftwardSwipe() {
        var r = EdgeSwipeRecognizer()
        XCTAssertEqual(run(&r, from: [0.05, 0.5], to: [0.0, 0.5]), 0)
    }

    func testSecondFingerLandingLateStillWorks() {
        var r = EdgeSwipeRecognizer()
        _ = r.update([[0.03, 0.5]], time: 0)
        _ = r.update([[0.03, 0.5], [0.05, 0.6]], time: 0.02)
        XCTAssertTrue(r.update([[0.3, 0.5], [0.32, 0.6]], time: 0.15))
    }

    func testCloseSwipeLeftAnywhereWhenOpen() {
        var r = EdgeSwipeRecognizer()
        _ = r.update([[0.6, 0.5], [0.62, 0.6]], time: 0, closing: true)
        XCTAssertTrue(r.isArmed)
        XCTAssertFalse(r.opens)
        XCTAssertFalse(r.update([[0.55, 0.5], [0.57, 0.6]], time: 0.05, closing: true))
        XCTAssertTrue(r.update([[0.4, 0.5], [0.42, 0.6]], time: 0.15, closing: true))
    }

    func testCloseModeIgnoresRightwardAndVertical() {
        var r = EdgeSwipeRecognizer()
        _ = r.update([[0.03, 0.5], [0.05, 0.6]], time: 0, closing: true)
        XCTAssertFalse(r.update([[0.4, 0.5], [0.42, 0.6]], time: 0.1, closing: true), "the open swipe doesn't close")
        _ = r.update([], time: 0.2)
        _ = r.update([[0.5, 0.2], [0.52, 0.3]], time: 0.3, closing: true)
        XCTAssertFalse(r.update([[0.45, 0.8], [0.47, 0.9]], time: 0.4, closing: true), "a vertical scroll doesn't close")
    }

    func testOpenSwipeReportsOpening() {
        var r = EdgeSwipeRecognizer()
        _ = r.update([[0.03, 0.5], [0.05, 0.6]], time: 0)
        XCTAssertTrue(r.opens)
    }

    func testRecognizesAgainAfterLift() {
        var r = EdgeSwipeRecognizer()
        XCTAssertEqual(run(&r, from: [0.03, 0.5], to: [0.4, 0.5]), 1)
        XCTAssertEqual(run(&r, from: [0.03, 0.5], to: [0.4, 0.5]), 1)
    }
}

final class DateAndBucketTests: XCTestCase {
    func testParsesTickTickFormats() {
        let expected = Date(timeIntervalSince1970: 1_573_614_000) // 2019-11-13T03:00:00Z
        XCTAssertEqual(TTDate.parse("2019-11-13T03:00:00+0000"), expected)
        XCTAssertEqual(TTDate.parse("2019-11-13T03:00:00.000+0000"), expected)
        XCTAssertEqual(TTDate.parse("2019-11-13T11:00:00+0800"), expected)
        XCTAssertEqual(TTDate.parse("2019-11-13T03:00:00+00:00"), expected)
        XCTAssertNil(TTDate.parse("garbage"))
    }

    func testWritesTickTickFormat() {
        XCTAssertEqual(TTDate.string(Date(timeIntervalSince1970: 1_573_614_000)), "2019-11-13T03:00:00+0000")
        XCTAssertEqual(TTDate.string(Date(timeIntervalSince1970: 1_573_614_000), timeZone: TimeZone(identifier: "Asia/Shanghai")!),
                       "2019-11-13T11:00:00+0800")
    }

    private var la: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }

    private func task(due: String, allDay: Bool, tz: String = "America/Los_Angeles") -> TTTask {
        TTTask(id: "t", projectId: "p", isAllDay: allDay, dueDate: due, timeZone: tz)
    }

    func testAllDayDueIsReadInTaskTimeZone() {
        // All-day Nov 13 in Shanghai is stored as 2019-11-12T16:00:00Z; it must still show as Nov 13 for a user in LA.
        let t = task(due: "2019-11-12T16:00:00+0000", allDay: true, tz: "Asia/Shanghai")
        let due = Store.due(t, calendar: la)!
        XCTAssertTrue(due.allDay)
        XCTAssertEqual(la.dateComponents([.month, .day], from: due.date), DateComponents(month: 11, day: 13))
    }

    func testBuckets() {
        let now = TTDate.parse("2019-11-13T10:00:00-0800")! // Wed Nov 13, 10am in LA
        // All-day today (midnight LA = 08:00Z) is "today", not overdue, even though midnight has passed.
        XCTAssertEqual(Store.bucket(task(due: "2019-11-13T08:00:00+0000", allDay: true), now: now, calendar: la), .today)
        XCTAssertEqual(Store.bucket(task(due: "2019-11-12T08:00:00+0000", allDay: true), now: now, calendar: la), .overdue)
        XCTAssertEqual(Store.bucket(task(due: "2019-11-13T09:00:00-0800", allDay: false), now: now, calendar: la), .overdue)
        XCTAssertEqual(Store.bucket(task(due: "2019-11-13T15:00:00-0800", allDay: false), now: now, calendar: la), .today)
        XCTAssertEqual(Store.bucket(task(due: "2019-11-20T08:00:00+0000", allDay: true), now: now, calendar: la), .upcoming)
        XCTAssertNil(Store.bucket(task(due: "2019-11-21T08:00:00+0000", allDay: true), now: now, calendar: la))
        XCTAssertNil(Store.bucket(TTTask(id: "x", projectId: "p"), now: now, calendar: la))
    }

    func testNestedPutsSubtasksUnderParent() {
        let tasks = [TTTask(id: "c", projectId: "p", parentId: "a"), TTTask(id: "a", projectId: "p"),
                     TTTask(id: "b", projectId: "p"), TTTask(id: "o", projectId: "p", parentId: "missing")]
        XCTAssertEqual(Store.nested(tasks).map(\.id), ["a", "c", "b", "o"])
    }

    func testQuickAddParsesDates() {
        let now = TTDate.parse("2019-11-13T10:00:00-0800")!
        let timed = Store.parseQuickAdd("Call Sam tomorrow at 3pm", now: now)
        XCTAssertEqual(timed.title, "Call Sam")
        XCTAssertFalse(timed.allDay)
        XCTAssertEqual(Calendar.current.component(.hour, from: timed.due), 15)
        let day = Store.parseQuickAdd("Pay rent on Friday", now: now)
        XCTAssertEqual(day.title, "Pay rent")
        XCTAssertTrue(day.allDay)
        let none = Store.parseQuickAdd("Buy milk", now: now)
        XCTAssertEqual(none.title, "Buy milk")
        XCTAssertTrue(none.allDay)
        XCTAssertEqual(none.due, now)
    }

    func testHabitSchedule() {
        XCTAssertTrue(Store.isScheduled(nil, weekday: 2))
        XCTAssertTrue(Store.isScheduled("RRULE:FREQ=DAILY;INTERVAL=1", weekday: 2))
        XCTAssertTrue(Store.isScheduled("RRULE:FREQ=WEEKLY;BYDAY=MO,WE", weekday: 2)) // Monday
        XCTAssertFalse(Store.isScheduled("RRULE:FREQ=WEEKLY;BYDAY=MO,WE", weekday: 3)) // Tuesday
    }

    func testParseCheckinsBothShapes() {
        let array: Any = [["habitId": "h1", "checkins": [["stamp": 20261215, "value": 1, "goal": 1, "status": 2]]]]
        XCTAssertEqual(TickTickAPI.parseCheckins(array)["h1"]?.first?.isDone, true)
        let map: Any = ["h2": [["stamp": 20261215, "value": 0, "goal": 1, "status": 0]]]
        XCTAssertEqual(TickTickAPI.parseCheckins(map)["h2"]?.first?.isDone, false)
    }

    func testFocusSecondsPreferStartEnd() {
        let f = TTFocus(id: "f", type: 0, startTime: "2026-04-07T09:00:00+0800", endTime: "2026-04-07T09:25:00+0800",
                        pauseDuration: 60, duration: 999_999)
        XCTAssertEqual(f.focusedSeconds, 24 * 60)
    }
}
