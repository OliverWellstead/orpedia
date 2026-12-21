import SwiftUI

struct TimetableView: View {
    @EnvironmentObject private var store: AppStore

    private var days: [Int] { store.timetableDays }

    var body: some View {
        VStack(spacing: 8) {
            controls
            ScrollView {
                if store.periods.isEmpty {
                    emptyState
                } else {
                    grid
                        .padding(.horizontal, 14)
                        .padding(.bottom, 16)
                }
            }
        }
        .padding(.top, 10)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if store.school.cycle > 1 {
                Picker("", selection: $store.weekShown) {
                    Text("Week A").tag(1)
                    Text("Week B").tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 132)
            } else {
                Text("Weekly rotation")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            if let perf = store.perf {
                Text("\(perf.courses) classes")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(Palette.muted.opacity(0.7))
            }
            PillButton(title: "Bell schedule", systemImage: "bell") {
                store.schoolDraft = SchoolDraft(school: store.school)
            }
        }
        .padding(.horizontal, 16)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "tablecells")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Palette.muted.opacity(0.5))
            Text("No periods defined")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.ink.opacity(0.75))
            Text("Set up your bell schedule first, then tap any slot to add a class.")
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
            PillButton(title: "Bell schedule", systemImage: "bell") {
                store.schoolDraft = SchoolDraft(school: store.school)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private var grid: some View {
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                Color.clear.frame(width: 60, height: 1)
                ForEach(days, id: \.self) { day in
                    VStack(spacing: 1) {
                        Text(Civ.dayShort[day - 1])
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.ink.opacity(0.75))
                        Text("\(dayNumber(day))")
                            .font(.system(size: 8.5, weight: .medium, design: .rounded))
                            .foregroundStyle(isToday(day) ? Palette.accent(0) : Palette.muted.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 2)

            ForEach(Array(store.periods.enumerated()), id: \.offset) { index, period in
                HStack(spacing: 6) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(period.name)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(Palette.ink.opacity(0.8))
                        Text(Fmt.time(period.start))
                            .font(.system(size: 8.5, design: .rounded))
                            .foregroundStyle(Palette.muted.opacity(0.75))
                            .monospacedDigit()
                    }
                    .frame(width: 60, alignment: .trailing)

                    ForEach(days, id: \.self) { day in
                        SlotCell(day: day, period: index, periodLength: period.end - period.start)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 56)
            }
        }
    }

    private func dayNumber(_ weekday: Int) -> Int {
        let base = Civ.startOfWeek(store.selected)
        let day = base + Int64(weekday - 1)
        return Civ.from(days: day).d
    }

    private func isToday(_ weekday: Int) -> Bool {
        Civ.weekdayMon0(store.today) == weekday - 1 && Civ.startOfWeek(store.today) == Civ.startOfWeek(store.selected)
    }
}

struct SlotCell: View {
    let day: Int
    let period: Int
    let periodLength: Int

    @EnvironmentObject private var store: AppStore
    @StateObject private var hover = HoverBox()

    var body: some View {
        let course = store.course(day: day, period: period)
        Button {
            store.openSlot(day: day, period: period)
        } label: {
            Group {
                if let course {
                    filled(course)
                } else {
                    emptySlot
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("\(store.periodName(period)) · \(Fmt.duration(periodLength))")
        .onHover { hover.isHovering = $0 }
        .contextMenu {
            if let course {
                Button("Edit…") { store.openSlot(day: day, period: period) }
                Button("Delete", role: .destructive) { store.deleteCourse(course.id) }
            } else {
                Button("Add class…") { store.openSlot(day: day, period: period) }
            }
        }
    }

    private func filled(_ course: CalCourse) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(course.title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.ink.opacity(0.9))
                .lineLimit(1)
            if !course.room.isEmpty {
                Text(course.room)
                    .font(.system(size: 9))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
            if !course.teacher.isEmpty {
                Text(course.teacher)
                    .font(.system(size: 8.5))
                    .foregroundStyle(Palette.muted.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Palette.accent(course.color).opacity(hover.isHovering ? 0.2 : 0.13))
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Palette.accent(course.color))
                .frame(width: 3)
                .padding(.vertical, 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var emptySlot: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Palette.ink.opacity(hover.isHovering ? 0.055 : 0.022))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        Palette.hairline.opacity(hover.isHovering ? 0.9 : 0.5),
                        style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                    )
            )
            .overlay(
                Image(systemName: "plus")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Palette.muted.opacity(hover.isHovering ? 0.9 : 0))
            )
    }
}
