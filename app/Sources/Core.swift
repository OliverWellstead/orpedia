import Foundation

// MARK: - Payloads decoded from the Rust core

struct CalPeriod: Codable, Identifiable, Hashable {
    let name: String
    let start: Int
    let end: Int
    var id: String { name }
}

struct CalSchool: Codable, Hashable {
    let cycle: Int
    let termStart: Int64
    let periods: [CalPeriod]
}

struct CalEvent: Codable, Identifiable, Hashable {
    let uid: String
    let startDay: Int64
    let startMin: Int
    let endDay: Int64
    let endMin: Int
    let kind: Int
    let color: Int
    let rrule: String
    let title: String
    let notes: String
    let location: String
    var id: String { uid }
}

struct CalCourse: Codable, Identifiable, Hashable {
    let id: String
    let day: Int
    let period: Int
    let week: Int
    let color: Int
    let title: String
    let teacher: String
    let room: String
}

struct CalState: Codable {
    let ok: Bool
    let school: CalSchool
    let events: [CalEvent]
    let courses: [CalCourse]
}

/// One agenda row: either a calendar event or a timetabled class.
struct CalItem: Codable, Identifiable, Hashable {
    let id: String
    let src: Int
    let title: String
    let sub: String
    let note: String
    let day: Int64
    let start: Int
    let end: Int
    let color: Int
    let kind: Int
    let period: Int

    var isClass: Bool { src == 1 }
    var duration: Int { max(0, end - start) }
}

struct CalDay: Codable {
    let day: Int64
    let weekday: Int
    let items: [CalItem]
}

struct CalRange: Codable {
    let from: Int64
    let to: Int64
    let days: [CalDay]
}

struct CalGridDay: Codable, Identifiable, Hashable {
    let day: Int64
    let d: Int
    let inMonth: Bool
    var id: Int64 { day }
}

struct CalGrid: Codable {
    let year: Int
    let month: Int
    let firstDay: Int64
    let lead: Int
    let weeks: Int
    let days: [CalGridDay]
}

struct CalNow: Codable {
    let day: Int64
    let minute: Int
    let phase: String
    let count: Int
    let current: CalItem?
    let next: CalItem?
}

struct CalPerf: Codable {
    let events: Int
    let recurring: Int
    let courses: Int
    let periods: Int
    let bytes: Int
    let loadMicros: Int
    let lastQueryMicros: Int
}

struct CalError: Codable {
    let ok: Bool
    let error: String
}

/// Failure reported by the Rust core, surfaced in the UI as an alert.
struct CoreError: Error {
    let message: String
}

// MARK: - FFI wrapper

final class CalCore {
    static let shared = CalCore()

    private let decoder = JSONDecoder()

    private func take(_ pointer: UnsafeMutablePointer<CChar>?) -> String {
        guard let pointer else { return "" }
        let text = String(cString: pointer)
        cal_free(pointer)
        return text
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) -> T? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    private func result(_ json: String) -> Result<CalState, CoreError> {
        if let state = decode(CalState.self, json), state.ok {
            return .success(state)
        }
        if let failure = decode(CalError.self, json) {
            return .failure(CoreError(message: failure.error))
        }
        return .failure(CoreError(message: "The calendar engine did not answer."))
    }

    // MARK: Lifecycle & reads

    @discardableResult
    func start(directory: String? = nil) -> Result<CalState, CoreError> {
        let json: String
        if let directory {
            json = directory.withCString { take(cal_init($0)) }
        } else {
            json = take(cal_init(nil))
        }
        return result(json)
    }

    func state() -> CalState? {
        decode(CalState.self, take(cal_state()))
    }

    func day(_ day: Int64) -> [CalItem] {
        decode(CalDay.self, take(cal_day(day)))?.items ?? []
    }

    func range(_ from: Int64, _ to: Int64) -> [Int64: [CalItem]] {
        guard let payload = decode(CalRange.self, take(cal_range(from, to))) else { return [:] }
        var out: [Int64: [CalItem]] = [:]
        out.reserveCapacity(payload.days.count)
        for entry in payload.days {
            out[entry.day] = entry.items
        }
        return out
    }

    func grid(year: Int, month: Int) -> CalGrid? {
        decode(CalGrid.self, take(cal_month_grid(Int64(year), Int64(month))))
    }

    func now(day: Int64, minute: Int) -> CalNow? {
        decode(CalNow.self, take(cal_now(day, Int32(minute))))
    }

    func perf() -> CalPerf? {
        decode(CalPerf.self, take(cal_perf()))
    }

    // MARK: Mutations

    func addEvent(
        uid: String,
        title: String,
        notes: String,
        location: String,
        startDay: Int64,
        startMin: Int,
        endDay: Int64,
        endMin: Int,
        kind: Int,
        color: Int,
        rrule: String
    ) -> Result<CalState, CoreError> {
        let json: String = uid.withCString { uidPtr in
            title.withCString { titlePtr in
                notes.withCString { notesPtr in
                    location.withCString { locationPtr in
                        rrule.withCString { rulePtr in
                            var input = CalEventInput(
                                uid: uidPtr,
                                start_day: startDay,
                                start_min: Int32(startMin),
                                end_day: endDay,
                                end_min: Int32(endMin),
                                kind: Int32(kind),
                                color: Int32(color),
                                rrule: rulePtr,
                                title: titlePtr,
                                notes: notesPtr,
                                location: locationPtr
                            )
                            return take(cal_add_event(&input))
                        }
                    }
                }
            }
        }
        return result(json)
    }

    func deleteEvent(_ uid: String) -> Result<CalState, CoreError> {
        result(uid.withCString { take(cal_delete_event($0)) })
    }

    func addCourse(
        id: String,
        title: String,
        teacher: String,
        room: String,
        day: Int,
        period: Int,
        week: Int,
        color: Int
    ) -> Result<CalState, CoreError> {
        let json: String = id.withCString { idPtr in
            title.withCString { titlePtr in
                teacher.withCString { teacherPtr in
                    room.withCString { roomPtr in
                        var input = CalCourseInput(
                            id: idPtr,
                            day: Int32(day),
                            period: Int32(period),
                            week: Int32(week),
                            color: Int32(color),
                            title: titlePtr,
                            teacher: teacherPtr,
                            room: roomPtr
                        )
                        return take(cal_add_course(&input))
                    }
                }
            }
        }
        return result(json)
    }

    func deleteCourse(_ id: String) -> Result<CalState, CoreError> {
        result(id.withCString { take(cal_delete_course($0)) })
    }

    func setSchool(cycle: Int, termStart: Int64, periods: [(name: String, start: Int, end: Int)]) -> Result<CalState, CoreError> {
        let tsv = periods
            .map { "\($0.name)\t\($0.start)\t\($0.end)" }
            .joined(separator: "\n")
        let json = tsv.withCString { take(cal_set_school(Int32(cycle), termStart, $0)) }
        return result(json)
    }
}

// MARK: - Date math (mirrors core/src/date.rs)

enum Civ {
    static func days(y: Int, m: Int, d: Int) -> Int64 {
        var yy = Int64(y)
        if m <= 2 { yy -= 1 }
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let mp = (Int64(m) + 9) % 12
        let doy = (153 * mp + 2) / 5 + Int64(d) - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    static func from(days z0: Int64) -> (y: Int, m: Int, d: Int) {
        let z = z0 + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (Int(m <= 2 ? y + 1 : y), Int(m), Int(d))
    }

    /// Monday = 0 ... Sunday = 6.
    static func weekdayMon0(_ z: Int64) -> Int {
        Int(((z + 3) % 7 + 7) % 7)
    }

    static func startOfWeek(_ z: Int64) -> Int64 {
        z - Int64(weekdayMon0(z))
    }

    static func today() -> Int64 {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return days(y: parts.year ?? 1970, m: parts.month ?? 1, d: parts.day ?? 1)
    }

    static func minutesNow() -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    static func date(day: Int64, minutes: Int) -> Date {
        let (y, m, d) = from(days: day)
        var parts = DateComponents()
        parts.year = y
        parts.month = m
        parts.day = d
        parts.hour = minutes / 60
        parts.minute = minutes % 60
        return Calendar.current.date(from: parts) ?? Date()
    }

    static func day(from date: Date) -> Int64 {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return days(y: parts.year ?? 1970, m: parts.month ?? 1, d: parts.day ?? 1)
    }

    static func minutes(from date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    static func addMonths(_ day: Int64, _ delta: Int) -> Int64 {
        let (y, m, d) = from(days: day)
        let index = y * 12 + (m - 1) + delta
        let ny = index / 12
        let nm = index % 12 + 1
        let clamped = min(d, daysInMonth(y: ny, m: nm))
        return days(y: ny, m: nm, d: clamped)
    }

    static func daysInMonth(y: Int, m: Int) -> Int {
        switch m {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        default: return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 ? 29 : 28
        }
    }

    /// 1-based rotation week (1 = A, 2 = B ...) for a day.
    static func weekIndex(_ day: Int64, termStart: Int64, cycle: Int) -> Int {
        guard cycle > 1 else { return 1 }
        let weeks = (startOfWeek(day) - startOfWeek(termStart)) / 7
        let wrapped = ((weeks % Int64(cycle)) + Int64(cycle)) % Int64(cycle)
        return Int(wrapped) + 1
    }

    static let monthNames = ["January", "February", "March", "April", "May", "June",
                             "July", "August", "September", "October", "November", "December"]
    static let dayShort = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    static let dayInitials = ["M", "T", "W", "T", "F", "S", "S"]
}

// MARK: - Formatting

enum Fmt {
    static let uses24Hour: Bool = {
        switch Locale.current.hourCycle {
        case .zeroToTwentyThree, .oneToTwentyFour: return true
        default: return false
        }
    }()

    static func time(_ minutes: Int) -> String {
        let clamped = max(0, min(1440, minutes))
        let h = clamped / 60
        let m = clamped % 60
        if uses24Hour {
            return String(format: "%02d:%02d", h, m)
        }
        let suffix = h >= 12 ? "pm" : "am"
        let hour = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d %@", hour, m, suffix)
    }

    static func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    static func longDate(_ day: Int64) -> String {
        let (y, m, d) = Civ.from(days: day)
        let weekday = Civ.dayShort[Civ.weekdayMon0(day)]
        return "\(weekday), \(d) \(Civ.monthNames[m - 1]) \(y)"
    }

    static func shortDate(_ day: Int64) -> String {
        let (_, m, d) = Civ.from(days: day)
        let weekday = Civ.dayShort[Civ.weekdayMon0(day)]
        return "\(weekday) \(d) \(Civ.monthNames[m - 1].prefix(3))"
    }

    static func monthTitle(_ day: Int64) -> String {
        let (y, m, _) = Civ.from(days: day)
        return "\(Civ.monthNames[m - 1]) \(y)"
    }

    static func stamp(_ day: Int64) -> String {
        let (y, m, d) = Civ.from(days: day)
        return String(format: "%04d%02d%02d", y, m, d)
    }
}

enum Kind {
    static let event = 0
    static let exam = 1
    static let assignment = 2
    static let holiday = 3
    static let schoolClass = 4

    static func label(_ kind: Int) -> String {
        switch kind {
        case exam: return "Exam"
        case assignment: return "Assignment"
        case holiday: return "Holiday"
        case schoolClass: return "Class"
        default: return "Event"
        }
    }

    static func symbol(_ kind: Int) -> String {
        switch kind {
        case exam: return "checkmark.seal"
        case assignment: return "doc.text"
        case holiday: return "sun.max"
        case schoolClass: return "graduationcap"
        default: return "circle"
        }
    }
}
