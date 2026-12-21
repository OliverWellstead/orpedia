// End-to-end check of the Rust C ABI plus the Codable payloads the app decodes,
// using the exact same wrapper the app links against.
//
//     make smoke

import Foundation

@main
struct Smoke {
    static func main() {
        let dir = NSTemporaryDirectory() + "chalk_smoke_\(UInt32.random(in: 0...99999))"
        guard case .success(let state0) = CalCore.shared.start(directory: dir) else {
            print("FAIL: core did not start")
            exit(1)
        }
        print("periods:", state0.school.periods.count, "cycle:", state0.school.cycle)

        let today = Civ.today()
        let added = CalCore.shared.addEvent(
            uid: "",
            title: "Maths revision",
            notes: "Chapter 3",
            location: "Library",
            startDay: today,
            startMin: 540,
            endDay: today,
            endMin: 600,
            kind: 1,
            color: 2,
            rrule: "FREQ=WEEKLY;BYDAY=MO,WE,FR"
        )
        guard case .success(let state1) = added, let event = state1.events.first else {
            print("FAIL: could not add event")
            exit(1)
        }
        print("event:", event.title, event.startMin, "kind:", event.kind, "colour:", event.color, event.rrule)

        let course = CalCore.shared.addCourse(
            id: "",
            title: "Physics",
            teacher: "Ms Ito",
            room: "Lab 1",
            day: Civ.weekdayMon0(today) + 1,
            period: 1,
            week: 0,
            color: 4
        )
        guard case .success(let state2) = course, let storedCourse = state2.courses.first else {
            print("FAIL: could not add class")
            exit(1)
        }
        print("class:", storedCourse.title, "day:", storedCourse.day, "period:", storedCourse.period, storedCourse.room)

        print("agenda:", CalCore.shared.day(today).map { "\(Fmt.time($0.start)) \($0.title)" })

        guard let grid = CalCore.shared.grid(year: 2026, month: 12) else {
            print("FAIL: month grid")
            exit(1)
        }
        print("grid:", grid.days.count, "cells,", grid.weeks, "weeks, first day", grid.firstDay)
        print("in-month cells:", grid.days.filter(\.inMonth).count)

        let busy = CalCore.shared.range(grid.firstDay, grid.firstDay + 41)
        print("busy days in grid:", busy.count)

        let now = CalCore.shared.now(day: today, minute: 550)
        print("now phase:", now?.phase ?? "nil", "next:", now?.next?.title ?? "-")

        // The rule starts today (a Saturday) with BYDAY=MO,WE,FR: the Friday of
        // this week precedes the start, the next Friday is an occurrence.
        let thisFriday = Civ.startOfWeek(today) + 4
        print("friday this week:", CalCore.shared.day(thisFriday).map(\.title))
        print("friday next week:", CalCore.shared.day(thisFriday + 7).map(\.title))

        // Round trip through the on-disk store.
        guard case .success(let reloaded) = CalCore.shared.start(directory: dir) else {
            print("FAIL: reload")
            exit(1)
        }
        print("after reload:", reloaded.events.count, "events,", reloaded.courses.count, "classes")

        // Rejections should come back as readable errors, not crashes.
        if case .failure(let error) = CalCore.shared.addEvent(
            uid: "", title: "", notes: "", location: "",
            startDay: today, startMin: 600, endDay: today, endMin: 500,
            kind: 0, color: 0, rrule: ""
        ) {
            print("rejected invalid event:", error.message)
        } else {
            print("FAIL: empty event was accepted")
            exit(1)
        }

        if let perf = CalCore.shared.perf() {
            print("perf: load \(perf.loadMicros)µs, last query \(perf.lastQueryMicros)µs, store \(perf.bytes) bytes")
        }

        try? FileManager.default.removeItem(atPath: dir)
        print("OK")
    }
}
