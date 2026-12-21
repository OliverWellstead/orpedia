import SwiftUI

// MARK: - Shared sheet chrome

private struct SheetHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SheetActions: View {
    var deleteTitle: String? = nil
    var canSave: Bool = true
    var onDelete: (() -> Void)? = nil
    var onCancel: () -> Void
    var onSave: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let deleteTitle, let onDelete {
                Button(deleteTitle) { onDelete() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.accent(7))
            }
            Spacer()
            Button("Cancel") { onCancel() }
                .keyboardShortcut(.cancelAction)
            Button("Save") { onSave() }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
        }
        .controlSize(.regular)
        .padding(.top, 4)
    }
}

private struct TitleField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.card))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
    }
}

// MARK: - Event editor

struct EventEditor: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var box: ObservableBox<EventDraft>

    init(draft: EventDraft) {
        _box = StateObject(wrappedValue: ObservableBox(draft))
    }

    private var draft: EventDraft { box.value }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            SheetHeader(
                title: draft.isNew ? "New event" : "Edit event",
                subtitle: draft.endDay > draft.day
                    ? "\(Fmt.longDate(draft.day)) – \(Fmt.longDate(draft.endDay))"
                    : Fmt.longDate(draft.day)
            )

            TitleField(placeholder: "What is it?", text: $box.value.title)

            FieldRow(label: "Starts") {
                DatePicker(
                    "",
                    selection: $box.value.startDate,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
            }

            FieldRow(label: "Ends") {
                DatePicker(
                    "",
                    selection: $box.value.endDate,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
            }

            FieldRow(label: "Where") {
                TextField("Room, link…", text: $box.value.location)
                    .textFieldStyle(.roundedBorder)
            }

            FieldRow(label: "Type") {
                Picker("", selection: $box.value.kind) {
                    Text("Event").tag(Kind.event)
                    Text("Exam").tag(Kind.exam)
                    Text("Work").tag(Kind.assignment)
                    Text("Holiday").tag(Kind.holiday)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
            }

            FieldRow(label: "Repeat") {
                HStack(spacing: 8) {
                    Picker("", selection: $box.value.repeatMode) {
                        ForEach(RepeatMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 150)

                    if draft.repeatMode != .never {
                        Toggle("Until", isOn: Binding(
                            get: { box.value.until != nil },
                            set: { box.value.until = $0 ? Civ.date(day: box.value.day + 30, minutes: 0) : nil }
                        ))
                        .toggleStyle(.checkbox)

                        if draft.until != nil {
                            DatePicker(
                                "",
                                selection: Binding(
                                    get: { box.value.until ?? Date() },
                                    set: { box.value.until = $0 }
                                ),
                                displayedComponents: .date
                            )
                            .labelsHidden()
                        }
                    }
                }
            }

            FieldRow(label: "Colour") {
                ColorSwatches(selection: $box.value.color)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Notes")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                TextEditor(text: $box.value.notes)
                    .font(.system(size: 11.5))
                    .scrollContentBackground(.hidden)
                    .padding(5)
                    .frame(height: 54)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.card))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 1)
                    )
            }

            SheetActions(
                deleteTitle: draft.isNew ? nil : "Delete",
                canSave: !draft.title.trimmingCharacters(in: .whitespaces).isEmpty,
                onDelete: draft.isNew ? nil : { store.deleteEvent(draft.uid) },
                onCancel: { store.eventDraft = nil },
                onSave: { store.save(box.value) }
            )
        }
        .padding(20)
        .frame(width: 430)
        .background(Palette.canvas)
    }
}

// MARK: - Course editor

struct CourseEditor: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var box: ObservableBox<CourseDraft>

    init(draft: CourseDraft) {
        _box = StateObject(wrappedValue: ObservableBox(draft))
    }

    private var draft: CourseDraft { box.value }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            SheetHeader(
                title: draft.isNew ? "New class" : "Edit class",
                subtitle: periodSubtitle
            )

            TitleField(placeholder: "Subject", text: $box.value.title)

            FieldRow(label: "Teacher") {
                TextField("Optional", text: $box.value.teacher)
                    .textFieldStyle(.roundedBorder)
            }

            FieldRow(label: "Room") {
                TextField("Optional", text: $box.value.room)
                    .textFieldStyle(.roundedBorder)
            }

            FieldRow(label: "Day") {
                Picker("", selection: $box.value.day) {
                    ForEach(1...7, id: \.self) { day in
                        Text(Civ.dayShort[day - 1]).tag(day)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
            }

            FieldRow(label: "Period") {
                Picker("", selection: $box.value.period) {
                    ForEach(Array(store.periods.enumerated()), id: \.offset) { index, period in
                        Text("\(period.name) · \(Fmt.time(period.start))–\(Fmt.time(period.end))").tag(index)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 226)
            }

            if store.school.cycle > 1 {
                FieldRow(label: "Weeks") {
                    Picker("", selection: $box.value.week) {
                        Text("Every").tag(0)
                        Text("Week A").tag(1)
                        Text("Week B").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                }
            }

            FieldRow(label: "Colour") {
                ColorSwatches(selection: $box.value.color)
            }

            SheetActions(
                deleteTitle: draft.isNew ? nil : "Delete",
                canSave: !draft.title.trimmingCharacters(in: .whitespaces).isEmpty,
                onDelete: draft.isNew ? nil : { store.delete(draft) },
                onCancel: { store.courseDraft = nil },
                onSave: { store.save(box.value) }
            )
        }
        .padding(20)
        .frame(width: 420)
        .background(Palette.canvas)
    }

    private var periodSubtitle: String {
        let day = Civ.dayShort[max(0, min(6, draft.day - 1))]
        return "\(day) · \(store.periodTime(draft.period))"
    }
}

// MARK: - Bell schedule editor

struct SchoolEditor: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var box: ObservableBox<SchoolDraft>

    init(draft: SchoolDraft) {
        _box = StateObject(wrappedValue: ObservableBox(draft))
    }

    private var draft: SchoolDraft { box.value }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            SheetHeader(title: "Bell schedule", subtitle: "The periods classes are placed into")

            FieldRow(label: "Rotation") {
                Picker("", selection: $box.value.cycle) {
                    Text("Weekly").tag(1)
                    Text("A + B weeks").tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 180)
            }

            FieldRow(label: "Week A from") {
                DatePicker("", selection: $box.value.termStartDate, displayedComponents: .date)
                    .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Periods")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)

                VStack(spacing: 5) {
                    ForEach($box.value.rows) { $row in
                        HStack(spacing: 8) {
                            TextField("Name", text: $row.name)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 64)
                            timePicker(minutes: $row.start)
                            Text("–").foregroundStyle(Palette.muted)
                            timePicker(minutes: $row.end)
                            Spacer(minLength: 0)
                            Button {
                                box.value.rows.removeAll { $0.id == row.id }
                            } label: {
                                Image(systemName: "minus.circle")
                                    .foregroundStyle(Palette.muted.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                            .help("Remove period")
                        }
                    }
                }

                Button {
                    addPeriod()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                        Text("Add period").font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(Palette.accent(0))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }

            Text("Classes already placed in a removed period are dropped automatically.")
                .font(.system(size: 10))
                .foregroundStyle(Palette.muted.opacity(0.75))

            SheetActions(
                canSave: !draft.rows.isEmpty,
                onCancel: { store.schoolDraft = nil },
                onSave: { store.save(school: box.value) }
            )
        }
        .padding(20)
        .frame(width: 430)
        .background(Palette.canvas)
    }

    private func timePicker(minutes: Binding<Int>) -> some View {
        DatePicker(
            "",
            selection: Binding(
                get: { Civ.date(day: 0, minutes: minutes.wrappedValue) },
                set: { minutes.wrappedValue = Civ.minutes(from: $0) }
            ),
            displayedComponents: .hourAndMinute
        )
        .labelsHidden()
        .frame(width: 80)
    }

    private func addPeriod() {
        let last = box.value.rows.last
        let start = last.map { $0.end + 10 } ?? 8 * 60 + 30
        let end = min(start + 50, 1439)
        box.value.rows.append(SchoolDraft.Row(name: "P\(box.value.rows.count + 1)", start: start, end: end))
    }
}
