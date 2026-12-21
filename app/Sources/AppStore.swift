import Foundation
import Combine

enum RepeatMode: String, CaseIterable, Identifiable {
    case never = "Never"
    case daily = "Every day"
    case weekdays = "Every weekday"
    case weekly = "Every week"
    case biweekly = "Every 2 weeks"
    case monthly = "Every month"

    var id: String { rawValue }
}

struct EventDraft: Identifiable {
    let id = UUID()
    var uid: String = ""
    var title: String = ""
    var location: String = ""
    var notes: String = ""
    var day: Int64 = Civ.today()
    var endDay: Int64 = Civ.today()
    var startMinutes: Int = 9 * 60
    var endMinutes: Int = 10 * 60
    var kind: Int = Kind.event
    var color: Int = 0
    var repeatMode: RepeatMode = .never
    var until: Date? = nil

    var isNew: Bool { uid.isEmpty }

    var startDate: Date {
        get { Civ.date(day: day, minutes: startMinutes) }
        set {
            let newDay = Civ.day(from: newValue)
            let newMin = Civ.minutes(from: newValue)
            let span = max(0, endDay - day)
            day = newDay
            endDay = newDay + span
            startMinutes = newMin
            if endDay == day && endMinutes <= startMinutes {
                endMinutes = min(startMinutes + 60, 1439)
            }
        }
    }

    var endDate: Date {
        get { Civ.date(day: endDay, minutes: endMinutes) }
        set {
            let newDay = Civ.day(from: newValue)
            let newMin = Civ.minutes(from: newValue)
            if newDay < day || (newDay == day && newMin < startMinutes) {
                endDay = day
                endMinutes = min(startMinutes + 5, 1439)
            } else {
                endDay = newDay
                endMinutes = newMin
            }
        }
    }

    var ruleString: String {
        let untilSuffix: String = until.map { ";UNTIL=\(Fmt.stamp(Civ.day(from: $0)))" } ?? ""
        switch repeatMode {
        case .never: return ""
        case .daily: return "FREQ=DAILY\(untilSuffix)"
        case .weekdays: return "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR\(untilSuffix)"
        case .weekly: return "FREQ=WEEKLY\(untilSuffix)"
        case .biweekly: return "FREQ=WEEKLY;INTERVAL=2\(untilSuffix)"
        case .monthly: return "FREQ=MONTHLY\(untilSuffix)"
        }
    }

    init(day: Int64, startMinutes: Int) {
        self.day = day
        self.endDay = day
        self.startMinutes = startMinutes
        self.endMinutes = min(startMinutes + 60, 1439)
    }

    init(event: CalEvent) {
        uid = event.uid
        title = event.title
        location = event.location
        notes = event.notes
        day = event.startDay
        endDay = event.endDay
        startMinutes = event.startMin
        endMinutes = event.endMin
        kind = event.kind
        color = event.color
        (repeatMode, until) = EventDraft.parse(rule: event.rrule)
    }

    static func parse(rule: String) -> (RepeatMode, Date?) {
        guard !rule.isEmpty else { return (.never, nil) }
        var mode: RepeatMode = .weekly
        var until: Date? = nil
        for chunk in rule.split(separator: ";") {
            let part = chunk.split(separator: "=", maxSplits: 1).map(String.init)
            guard part.count == 2 else { continue }
            switch part[0] {
            case "FREQ":
                switch part[1] {
                case "DAILY": mode = .daily
                case "MONTHLY": mode = .monthly
                default: mode = .weekly
                }
            case "BYDAY":
                if part[1] == "MO,TU,WE,TH,FR" { mode = .weekdays }
            case "INTERVAL":
                if part[1] == "2", mode == .weekly { mode = .biweekly }
            case "UNTIL":
                if let day = EventDraft.parseStamp(part[1]) {
                    until = Civ.date(day: day, minutes: 0)
                }
            default: break
            }
        }
        return (mode, until)
    }

    static func parseStamp(_ text: String) -> Int64? {
        let digits = text.prefix(8)
        guard digits.count == 8,
              let y = Int(digits.prefix(4)),
              let m = Int(digits.dropFirst(4).prefix(2)),
              let d = Int(digits.dropFirst(6).prefix(2)) else { return nil }
        return Civ.days(y: y, m: m, d: d)
    }
}

struct CourseDraft: Identifiable {
    let id = UUID()
    var courseId: String = ""
    var title: String = ""
    var teacher: String = ""
    var room: String = ""
    var day: Int = 1
    var period: Int = 0
    var week: Int = 0
    var color: Int = 0

    var isNew: Bool { courseId.isEmpty }

    init(day: Int, period: Int, week: Int) {
        self.day = day
        self.period = period
        self.week = week
    }

    init(course: CalCourse) {
        courseId = course.id
        title = course.title
        teacher = course.teacher
        room = course.room
        day = course.day
        period = course.period
        week = course.week
        color = course.color
    }
}

// MARK: - App state

@MainActor
final class AppStore: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case day = "Day"
        case month = "Month"
        case timetable = "Timetable"
        var id: String { rawValue }
    }

    @Published var mode: Mode = .day
    @Published var selected: Int64 = Civ.today()
    @Published var anchor: Int64 = Civ.today()
    @Published var state: CalState?
    @Published var dayItems: [CalItem] = []
    @Published var monthItems: [Int64: [CalItem]] = [:]
    @Published var grid: CalGrid?
    @Published var now: CalNow?
    @Published var perf: CalPerf?
    @Published var weekShown: Int = 1
    @Published var eventDraft: EventDraft?
    @Published var courseDraft: CourseDraft?
    @Published var schoolDraft: SchoolDraft?
    @Published var alertMessage: String?
    @Published var query: String = ""

    private let core = CalCore.shared
    private var ticker: Timer?

    init() {
        switch core.start() {
        case .success(let loaded):
            state = loaded
        case .failure(let error):
            alertMessage = error.message
        }
        weekShown = currentWeek()
        reloadAll()

        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshNow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    deinit {
        ticker?.invalidate()
    }

    // MARK: Derived values

    var today: Int64 { Civ.today() }

    var school: CalSchool {
        state?.school ?? CalSchool(cycle: 1, termStart: today, periods: [])
    }

    var periods: [CalPeriod] { school.periods }

    var title: String {
        switch mode {
        case .day: return Fmt.longDate(selected)
        case .month: return Fmt.monthTitle(anchor)
        case .timetable: return "Week of \(Fmt.shortDate(Civ.startOfWeek(selected)))"
        }
    }

    var subtitle: String {
        switch mode {
        case .day:
            if dayItems.isEmpty { return "Nothing scheduled" }
            let classes = dayItems.filter(\.isClass).count
            let parts = dayItems.count == 1 ? "1 item" : "\(dayItems.count) items"
            return classes > 0 ? "\(parts) · \(classes) classes" : parts
        case .month:
            let first = Civ.days(y: Civ.from(days: anchor).y, m: Civ.from(days: anchor).m, d: 1)
            let last = first + Int64(Civ.daysInMonth(y: Civ.from(days: anchor).y, m: Civ.from(days: anchor).m)) - 1
            let busy = monthItems.count
            return "\(busy) busy \(busy == 1 ? "day" : "days") · \(Fmt.shortDate(first)) – \(Fmt.shortDate(last))"
        case .timetable:
            let count = state?.courses.count ?? 0
            let label = school.cycle > 1 ? "Week \(weekShown == 1 ? "A" : "B")" : "Weekly"
            return "\(label) · \(count) \(count == 1 ? "class" : "classes")"
        }
    }

    var isToday: Bool { selected == Civ.today() }

    /// Weekday columns the timetable should show (weekends only when used).
    var timetableDays: [Int] {
        let courses = state?.courses ?? []
        let weekend = courses.contains { $0.day > 5 }
        return weekend ? Array(1...7) : Array(1...5)
    }

    func periodName(_ index: Int) -> String {
        periods.indices.contains(index) ? periods[index].name : "P\(index + 1)"
    }

    func periodTime(_ index: Int) -> String {
        guard periods.indices.contains(index) else { return "" }
        let period = periods[index]
        return "\(Fmt.time(period.start)) – \(Fmt.time(period.end))"
    }

    /// The course in a slot for the rotation week currently displayed.
    func course(day: Int, period: Int) -> CalCourse? {
        let courses = state?.courses ?? []
        let exact = courses.first { $0.day == day && $0.period == period && $0.week == weekShown }
        if let exact { return exact }
        return courses.first { $0.day == day && $0.period == period && $0.week == 0 }
    }

    func weekLabel(_ week: Int) -> String {
        week == 0 ? "Every week" : "Week \(week == 1 ? "A" : "B")"
    }

    // MARK: Loading

    private func reloadAll() {
        reloadDay()
        reloadMonth()
        refreshNow()
        perf = core.perf()
    }

    private func reloadDay() {
        dayItems = core.day(selected)
    }

    private func reloadMonth() {
        let (y, m, _) = Civ.from(days: anchor)
        guard let fresh = core.grid(year: y, month: m) else { return }
        grid = fresh
        let last = fresh.firstDay + Int64(fresh.weeks * 7 - 1)
        monthItems = core.range(fresh.firstDay, last)
    }

    func refreshNow() {
        now = core.now(day: Civ.today(), minute: Civ.minutesNow())
        if isToday {
            dayItems = core.day(selected)
        }
    }

    private func currentWeek() -> Int {
        guard let state, state.school.cycle > 1 else { return 1 }
        return Civ.weekIndex(selected, termStart: state.school.termStart, cycle: state.school.cycle)
    }

    private func apply(_ result: Result<CalState, CoreError>) {
        switch result {
        case .success(let fresh):
            state = fresh
            reloadAll()
        case .failure(let error):
            alertMessage = error.message
        }
    }

    // MARK: Navigation

    func select(_ day: Int64) {
        selected = day
        let anchorMonth = Civ.from(days: anchor)
        let targetMonth = Civ.from(days: day)
        if anchorMonth.y != targetMonth.y || anchorMonth.m != targetMonth.m {
            anchor = day
        }
        weekShown = currentWeek()
        reloadDay()
        reloadMonth()
        refreshNow()
    }

    func goToday() {
        select(Civ.today())
    }

    func shift(_ delta: Int) {
        switch mode {
        case .day:
            select(selected + Int64(delta))
        case .month:
            anchor = Civ.addMonths(anchor, delta)
            let (y, m, _) = Civ.from(days: anchor)
            let anchorDay = Civ.days(y: y, m: m, d: min(Civ.from(days: selected).d, Civ.daysInMonth(y: y, m: m)))
            selected = anchorDay
            weekShown = currentWeek()
            reloadDay()
            reloadMonth()
        case .timetable:
            select(selected + Int64(delta) * 7)
        }
    }

    func shiftAnchorMonth(_ delta: Int) {
        anchor = Civ.addMonths(anchor, delta)
        let (y, m, _) = Civ.from(days: anchor)
        selected = Civ.days(y: y, m: m, d: min(Civ.from(days: selected).d, Civ.daysInMonth(y: y, m: m)))
        weekShown = currentWeek()
        reloadDay()
        reloadMonth()
    }

    func setMode(_ next: Mode) {
        if next == .month {
            anchor = selected
            reloadMonth()
        }
        if next == .timetable {
            weekShown = currentWeek()
        }
        mode = next
    }

    // MARK: Editing

    func newEvent() {
        let minutes = isToday ? max(8 * 60, Civ.minutesNow()) : 9 * 60
        let rounded = min(((minutes + 29) / 30) * 30, 22 * 60)
        eventDraft = EventDraft(day: selected, startMinutes: rounded)
    }

    func duplicate(_ item: CalItem) {
        guard !item.isClass, let event = state?.events.first(where: { $0.uid == item.id }) else { return }
        var draft = EventDraft(event: event)
        draft.uid = ""
        eventDraft = draft
    }

    func open(_ item: CalItem) {
        if item.isClass {
            if let course = state?.courses.first(where: { $0.id == item.id }) {
                courseDraft = CourseDraft(course: course)
            }
        } else if let event = state?.events.first(where: { $0.uid == item.id }) {
            eventDraft = EventDraft(event: event)
        }
    }

    func openSlot(day: Int, period: Int) {
        if let existing = course(day: day, period: period) {
            courseDraft = CourseDraft(course: existing)
        } else {
            courseDraft = CourseDraft(day: day, period: period, week: weekShown)
        }
    }

    func save(_ draft: EventDraft) {
        let result = core.addEvent(
            uid: draft.uid,
            title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: draft.notes,
            location: draft.location,
            startDay: draft.day,
            startMin: draft.startMinutes,
            endDay: max(draft.endDay, draft.day),
            endMin: draft.endMinutes,
            kind: draft.kind,
            color: draft.color,
            rrule: draft.ruleString
        )
        if case .success = result {
            eventDraft = nil
        }
        apply(result)
    }

    func save(_ draft: CourseDraft) {
        let result = core.addCourse(
            id: draft.courseId,
            title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            teacher: draft.teacher,
            room: draft.room,
            day: draft.day,
            period: draft.period,
            week: draft.week,
            color: draft.color
        )
        if case .success = result {
            courseDraft = nil
        }
        apply(result)
    }

    func save(school draft: SchoolDraft) {
        let result = core.setSchool(cycle: draft.cycle, termStart: draft.termStart, periods: draft.periods)
        if case .success = result {
            schoolDraft = nil
        }
        apply(result)
    }

    func delete(_ item: CalItem) {
        if item.isClass {
            apply(core.deleteCourse(item.id))
        } else {
            apply(core.deleteEvent(item.id))
        }
    }

    func deleteEvent(_ uid: String) {
        apply(core.deleteEvent(uid))
        eventDraft = nil
    }

    func deleteCourse(_ id: String) {
        apply(core.deleteCourse(id))
    }

    func delete(_ draft: CourseDraft) {
        guard !draft.courseId.isEmpty else {
            courseDraft = nil
            return
        }
        apply(core.deleteCourse(draft.courseId))
        courseDraft = nil
    }
}

// MARK: - Bell schedule draft

struct SchoolDraft: Identifiable {
    struct Row: Identifiable {
        let id = UUID()
        var name: String
        var start: Int
        var end: Int
    }

    let id = UUID()
    var cycle: Int
    var termStart: Int64
    var rows: [Row]

    init(school: CalSchool) {
        cycle = max(1, school.cycle)
        termStart = school.termStart
        rows = school.periods.map { Row(name: $0.name, start: $0.start, end: $0.end) }
    }

    var periods: [(name: String, start: Int, end: Int)] {
        rows.map { (name: $0.name, start: $0.start, end: $0.end) }
    }

    var termStartDate: Date {
        get { Civ.date(day: termStart, minutes: 0) }
        set { termStart = Civ.day(from: newValue) }
    }
}
