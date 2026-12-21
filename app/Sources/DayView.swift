import SwiftUI

struct DayView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if store.dayItems.isEmpty {
                    EmptyDay()
                        .padding(.top, 24)
                } else if store.isToday, let now = store.now, now.count > 0 {
                    ForEach(Array(store.dayItems.enumerated()), id: \.offset) { index, item in
                        if showNow(before: index, minute: now.minute) {
                            TimelineNow(minute: now.minute)
                        }
                        DayRow(item: item, nowMinute: now.minute)
                    }
                    if showNowAfterLast(minute: now.minute) {
                        TimelineNow(minute: now.minute)
                    }
                } else {
                    ForEach(store.dayItems) { item in
                        DayRow(item: item, nowMinute: currentMinute)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var currentMinute: Int? {
        store.isToday ? store.now?.minute : nil
    }

    private func showNow(before index: Int, minute: Int) -> Bool {
        let items = store.dayItems
        guard items.indices.contains(index), items[index].start > minute else { return false }
        return index == 0 || items[index - 1].start <= minute
    }

    private func showNowAfterLast(minute: Int) -> Bool {
        guard let last = store.dayItems.last else { return false }
        return last.start <= minute
    }
}

private struct TimelineNow: View {
    let minute: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(Fmt.time(minute))
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.accent(7))
                .monospacedDigit()
            Rectangle()
                .fill(Palette.accent(7))
                .frame(height: 1)
            Text("now")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.accent(7))
        }
    }
}

struct DayRow: View {
    let item: CalItem
    let nowMinute: Int?
    @EnvironmentObject private var store: AppStore
    @StateObject private var hover = HoverBox()

    private var isCurrent: Bool {
        guard let nowMinute else { return false }
        return item.start <= nowMinute && nowMinute < item.end
    }

    private var isPast: Bool {
        guard let nowMinute else { return false }
        return item.end <= nowMinute
    }

    /// A multi-day event that covers the whole of this day.
    private var isAllDay: Bool {
        !item.isClass && item.start == 0 && item.end >= 1440
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .trailing, spacing: 1) {
                if isAllDay {
                    Text("All day")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.ink.opacity(isPast ? 0.45 : 0.75))
                        .padding(.top, 2)
                } else {
                    Text(Fmt.time(item.start))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.ink.opacity(isPast ? 0.45 : 0.9))
                        .monospacedDigit()
                    Text(Fmt.time(item.end))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Palette.muted.opacity(0.65))
                        .monospacedDigit()
                }
            }
            .frame(width: 62, alignment: .trailing)
            .padding(.top, 12)

            card
        }
        .opacity(isPast ? 0.7 : 1)
        .contentShape(Rectangle())
        .onHover { hover.isHovering = $0 }
        .onTapGesture { store.open(item) }
        .contextMenu {
            Button("Edit…") { store.open(item) }
            if !item.isClass {
                Button("Duplicate…") { store.duplicate(item) }
            }
            Button("Delete", role: .destructive) { store.delete(item) }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if item.isClass {
                    Text(store.periodName(item.period))
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Palette.ink.opacity(0.06)))
                }
                Spacer(minLength: 4)
                if isCurrent {
                    Text("NOW")
                        .font(.system(size: 8, weight: .heavy, design: .rounded))
                        .foregroundStyle(Palette.accent(item.color))
                }
                KindChip(kind: item.kind, color: item.color)
            }

            if !item.sub.isEmpty || !item.note.isEmpty {
                HStack(spacing: 10) {
                    if !item.sub.isEmpty {
                        detail(icon: item.isClass ? "mappin.and.ellipse" : "mappin.and.ellipse", text: item.sub)
                    }
                    if !item.note.isEmpty {
                        detail(icon: item.isClass ? "person" : "text.alignleft", text: item.note)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Palette.card)
                .shadow(color: Palette.ink.opacity(hover.isHovering ? 0.07 : 0.03), radius: hover.isHovering ? 5 : 2, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isCurrent ? Palette.accent(item.color).opacity(0.55) : Palette.hairline,
                    lineWidth: isCurrent ? 1.4 : 1
                )
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Palette.accent(item.color))
                .frame(width: 3.5)
                .padding(.vertical, 9)
                .padding(.leading, 0)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func detail(icon: String, text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 8.5))
            Text(text).font(.system(size: 10.5)).lineLimit(1)
        }
        .foregroundStyle(Palette.muted)
    }
}

struct EmptyDay: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "sun.max")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Palette.muted.opacity(0.5))
            Text("Nothing scheduled")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.ink.opacity(0.75))
            Text("Add an event, or fill your weekly timetable and classes appear here automatically.")
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            HStack(spacing: 8) {
                PillButton(title: "New event", systemImage: "plus") { store.newEvent() }
                PillButton(title: "Timetable", systemImage: "graduationcap") { store.setMode(.timetable) }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
    }
}
