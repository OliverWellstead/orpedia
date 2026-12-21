import SwiftUI

struct Sidebar: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            brand
            SearchField()
            if store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                MiniMonth()
                Hairline()
                NowCard()
            } else {
                SearchResults()
            }
            Spacer(minLength: 0)
            coreFooter
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(Palette.sidebar)
    }

    private var brand: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Palette.ink)
                .frame(width: 20, height: 20)
                .overlay(
                    Image(systemName: "calendar")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(Palette.sidebar)
                )
            Text("Chalk")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
            Spacer()
            Button {
                store.schoolDraft = SchoolDraft(school: store.school)
            } label: {
                Image(systemName: "bell.badge")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.muted)
            }
            .buttonStyle(.plain)
            .help("Bell schedule")
        }
    }

    private var coreFooter: some View {
        HStack(spacing: 4) {
            Image(systemName: "bolt.fill").font(.system(size: 7))
            Text(footerText)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(Palette.muted.opacity(0.65))
        .help("Rust core statistics")
    }

    private var footerText: String {
        guard let perf = store.perf else { return "Rust core" }
        return "Rust core · \(perf.events) events · \(perf.lastQueryMicros) µs"
    }
}

// MARK: - Search

struct SearchField: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.muted.opacity(0.7))
            TextField("Search events and classes", text: $store.query)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.ink)
            if !store.query.isEmpty {
                Button {
                    store.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.muted.opacity(0.65))
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.card))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
    }
}

struct SearchHit: Identifiable {
    let id: String
    let title: String
    let detail: String
    let color: Int
    let kind: Int
    let day: Int64
}

struct SearchResults: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: hits.isEmpty ? "No matches" : "\(hits.count) \(hits.count == 1 ? "match" : "matches")")
            if hits.isEmpty {
                Text("Try a title, place, teacher or note.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.muted)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(hits.prefix(30)) { hit in
                            SearchRow(hit: hit)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var hits: [SearchHit] {
        let needle = store.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty, let state = store.state else { return [] }
        var out: [SearchHit] = []
        for event in state.events {
            let hay = [event.title, event.location, event.notes].joined(separator: " ").lowercased()
            if hay.contains(needle) {
                let repeatNote = event.rrule.isEmpty ? "" : " · repeats"
                let span = event.endDay > event.startDay ? " – " + Fmt.shortDate(event.endDay) : ""
                out.append(SearchHit(
                    id: "e:" + event.uid,
                    title: event.title,
                    detail: Fmt.shortDate(event.startDay) + span + " · " + Kind.label(event.kind) + repeatNote,
                    color: event.color,
                    kind: event.kind,
                    day: event.startDay
                ))
            }
        }
        for course in state.courses {
            let hay = [course.title, course.teacher, course.room].joined(separator: " ").lowercased()
            if hay.contains(needle), let next = nextClassDay(course) {
                let roomNote = course.room.isEmpty ? "" : " · \(course.room)"
                out.append(SearchHit(
                    id: "c:" + course.id,
                    title: course.title,
                    detail: Fmt.shortDate(next) + " · " + store.periodName(course.period) + roomNote,
                    color: course.color,
                    kind: Kind.schoolClass,
                    day: next
                ))
            }
        }
        // Upcoming results first (soonest first), then past results (newest first).
        let today = store.today
        return out.sorted { a, b in
            let aPast = a.day < today
            let bPast = b.day < today
            if aPast != bPast { return !aPast }
            if a.day != b.day { return aPast ? a.day > b.day : a.day < b.day }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }

    private func nextClassDay(_ course: CalCourse) -> Int64? {
        guard course.day >= 1, course.day <= 7 else { return nil }
        let start = store.today
        let target = course.day - 1
        let offset = (target - Civ.weekdayMon0(start) + 7) % 7
        for step in stride(from: offset, through: offset + 14, by: 7) {
            let candidate = start + Int64(step)
            if course.week == 0 { return candidate }
            let week = Civ.weekIndex(candidate, termStart: store.school.termStart, cycle: store.school.cycle)
            if week == course.week { return candidate }
        }
        return nil
    }
}

private struct SearchRow: View {
    let hit: SearchHit
    @EnvironmentObject private var store: AppStore
    @StateObject private var hover = HoverBox()

    var body: some View {
        Button {
            store.select(hit.day)
            store.setMode(.day)
            store.query = ""
        } label: {
            HStack(alignment: .top, spacing: 7) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Palette.accent(hit.color))
                    .frame(width: 3, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Image(systemName: Kind.symbol(hit.kind))
                            .font(.system(size: 8))
                        Text(hit.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Palette.ink.opacity(0.9))
                    Text(hit.detail)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hover.isHovering ? Palette.ink.opacity(0.07) : Palette.card.opacity(0.6))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
    }
}

// MARK: - Mini month

struct MiniMonth: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 0) {
                Text(monthLabel)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Spacer()
                IconButton(system: "chevron.left", help: "Previous month") { store.shiftAnchorMonth(-1) }
                IconButton(system: "chevron.right", help: "Next month") { store.shiftAnchorMonth(1) }
            }

            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    Text(Civ.dayInitials[index])
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.muted.opacity(0.7))
                        .frame(maxWidth: .infinity)
                }
            }

            if let grid = store.grid {
                ForEach(0..<grid.weeks, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            let index = week * 7 + column
                            if index < grid.days.count {
                                MiniDayCell(cell: grid.days[index])
                            }
                        }
                    }
                }
            } else {
                ProgressView().controlSize(.mini).frame(height: 100)
            }
        }
    }

    private var monthLabel: String {
        guard let grid = store.grid else { return "—" }
        return "\(Civ.monthNames[grid.month - 1]) \(grid.year)"
    }
}

struct MiniDayCell: View {
    let cell: CalGridDay
    @EnvironmentObject private var store: AppStore
    @StateObject private var hover = HoverBox()

    var body: some View {
        let selected = store.selected == cell.day
        let today = store.today == cell.day
        let busy = !(store.monthItems[cell.day] ?? []).isEmpty

        Button {
            if store.mode == .timetable { store.setMode(.day) }
            store.select(cell.day)
        } label: {
            ZStack {
                if selected {
                    Circle().fill(Palette.ink).frame(width: 19, height: 19)
                } else if hover.isHovering {
                    Circle().fill(Palette.ink.opacity(0.07)).frame(width: 19, height: 19)
                } else if today {
                    Circle()
                        .strokeBorder(Palette.accent(0), lineWidth: 1.2)
                        .frame(width: 19, height: 19)
                }
                VStack(spacing: 1) {
                    Text("\(cell.d)")
                        .font(.system(size: 9.5, weight: selected || today ? .bold : .medium, design: .rounded))
                        .foregroundStyle(numberColor(selected: selected))
                    Circle()
                        .fill(selected ? Palette.sidebar : Palette.accent(0))
                        .frame(width: 2.5, height: 2.5)
                        .opacity(busy ? 1 : 0)
                }
            }
            .frame(height: 22)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
    }

    private func numberColor(selected: Bool) -> Color {
        if selected { return Palette.sidebar }
        if !cell.inMonth { return Palette.muted.opacity(0.4) }
        return Palette.ink.opacity(0.85)
    }
}

// MARK: - Live card

struct NowCard: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: "Right now")
            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
    }

    @ViewBuilder private var content: some View {
        if let now = store.now {
            if let current = now.current {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Palette.accent(current.color))
                        .frame(width: 6, height: 6)
                    Text(current.title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
                Text(progressLine(current, now: now))
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.muted)
                ProgressView(value: fraction(current, now: now))
                    .progressViewStyle(.linear)
                    .tint(Palette.accent(current.color))
                    .controlSize(.mini)
            } else if let next = now.next {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Palette.accent(next.color))
                    Text(next.title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
                Text("Next at \(Fmt.time(next.start)) · in \(Fmt.duration(max(0, next.start - now.minute)))")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.muted)
            } else if now.count > 0 {
                Text("All done for today")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                Text("\(now.count) \(now.count == 1 ? "item" : "items") finished")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.muted.opacity(0.7))
            } else {
                Text("Nothing on today")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                Button {
                    store.setMode(.timetable)
                } label: {
                    Text("Set up your timetable →")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.accent(0))
                }
                .buttonStyle(.plain)
            }
        } else {
            Text("Reading schedule…")
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
        }
    }

    private func fraction(_ item: CalItem, now: CalNow) -> Double {
        let total = max(1, item.duration)
        let elapsed = max(0, min(total, now.minute - item.start))
        return Double(elapsed) / Double(total)
    }

    private func progressLine(_ item: CalItem, now: CalNow) -> String {
        let left = max(0, item.end - now.minute)
        let room = item.sub.isEmpty ? item.note : item.sub
        let tail = room.isEmpty ? "" : " · \(room)"
        return "\(Fmt.duration(left)) left\(tail)"
    }
}
