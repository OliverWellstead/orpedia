import SwiftUI

struct MonthView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        GeometryReader { geo in
            let weeks = max(4, store.grid?.weeks ?? 6)
            let spacing: CGFloat = 5
            let rowHeight = max(54, (geo.size.height - 46 - CGFloat(weeks - 1) * spacing) / CGFloat(weeks))

            VStack(spacing: 0) {
                HStack(spacing: spacing) {
                    ForEach(0..<7, id: \.self) { index in
                        Text(Civ.dayShort[index].uppercased())
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .tracking(0.5)
                            .foregroundStyle(Palette.muted.opacity(0.75))
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 6)

                VStack(spacing: spacing) {
                    if let grid = store.grid {
                        ForEach(0..<grid.weeks, id: \.self) { week in
                            HStack(spacing: spacing) {
                                ForEach(0..<7, id: \.self) { column in
                                    let index = week * 7 + column
                                    if index < grid.days.count {
                                        let cell = grid.days[index]
                                        DayCell(cell: cell, items: store.monthItems[cell.day] ?? [])
                                            .frame(height: rowHeight)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
        }
    }
}

struct DayCell: View {
    let cell: CalGridDay
    let items: [CalItem]

    @EnvironmentObject private var store: AppStore
    @StateObject private var hover = HoverBox()

    var body: some View {
        let isSelected = store.selected == cell.day
        let isToday = store.today == cell.day

        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                Text("\(cell.d)")
                    .font(.system(size: 10.5, weight: isSelected || isToday ? .bold : .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(numberColor(selected: isSelected))
                if isToday && !isSelected {
                    Circle()
                        .fill(Palette.accent(0))
                        .frame(width: 3.5, height: 3.5)
                }
                Spacer(minLength: 0)
                if items.count > 2 {
                    Text("\(items.count)")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.muted.opacity(0.8))
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(items.prefix(2))) { item in
                    HStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Palette.accent(item.color))
                            .frame(width: 3.5, height: 8)
                        Text(item.title)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(Palette.ink.opacity(0.8))
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(background(selected: isSelected))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(
                    isSelected ? Palette.ink.opacity(0.4) : Palette.hairline.opacity(cell.inMonth ? 1 : 0.4),
                    lineWidth: isSelected ? 1.4 : 1
                )
        )
        .contentShape(Rectangle())
        .onHover { hover.isHovering = $0 }
        .onTapGesture(count: 2) {
            store.select(cell.day)
            store.newEvent()
        }
        .onTapGesture { store.select(cell.day) }
        .contextMenu {
            Button("New event") {
                store.select(cell.day)
                store.newEvent()
            }
            Button("Show day") {
                store.select(cell.day)
                store.setMode(.day)
            }
        }
    }

    private func background(selected: Bool) -> Color {
        if selected { return Palette.card }
        if !cell.inMonth { return Palette.ink.opacity(hover.isHovering ? 0.04 : 0.015) }
        return hover.isHovering ? Palette.card.opacity(0.85) : Palette.ink.opacity(0.028)
    }

    private func numberColor(selected: Bool) -> Color {
        if selected { return Palette.ink }
        if !cell.inMonth { return Palette.muted.opacity(0.45) }
        return Palette.ink.opacity(0.8)
    }
}
