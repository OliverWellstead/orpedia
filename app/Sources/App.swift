import SwiftUI
import AppKit

@main
struct ChalkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup("Chalk") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 900, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Event") { store.newEvent() }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("Go") {
                Button("Today") { store.goToday() }
                    .keyboardShortcut("t", modifiers: .command)
                Divider()
                Button("Day") { store.setMode(.day) }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Month") { store.setMode(.month) }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Timetable") { store.setMode(.timetable) }
                    .keyboardShortcut("3", modifiers: .command)
                Divider()
                Button("Previous") { store.shift(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Next") { store.shift(1) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Chalk is a paper-coloured app by design; keep the palette honest.
        NSApp.appearance = NSAppearance(named: .aqua)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

// MARK: - Root

struct ContentView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 226)
            Rectangle()
                .fill(Palette.hairline)
                .frame(width: 1)
            VStack(spacing: 0) {
                HeaderBar()
                Rectangle()
                    .fill(Palette.hairline)
                    .frame(height: 1)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.top, 28)
        .background(Palette.canvas)
        .sheet(item: $store.eventDraft) { draft in
            EventEditor(draft: draft).environmentObject(store)
        }
        .sheet(item: $store.courseDraft) { draft in
            CourseEditor(draft: draft).environmentObject(store)
        }
        .sheet(item: $store.schoolDraft) { draft in
            SchoolEditor(draft: draft).environmentObject(store)
        }
        .alert(
            "Could not save",
            isPresented: Binding(
                get: { store.alertMessage != nil },
                set: { if !$0 { store.alertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { store.alertMessage = nil }
        } message: {
            Text(store.alertMessage ?? "")
        }
    }

    @ViewBuilder private var content: some View {
        switch store.mode {
        case .day:
            DayView()
        case .month:
            MonthView()
        case .timetable:
            TimetableView()
        }
    }
}

// MARK: - Header

struct HeaderBar: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(store.title)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(store.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)

            Picker("", selection: Binding(get: { store.mode }, set: { store.setMode($0) })) {
                ForEach(AppStore.Mode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 208)

            HStack(spacing: 2) {
                IconButton(system: "chevron.left", help: "Previous (⌘←)") { store.shift(-1) }
                IconButton(system: "chevron.right", help: "Next (⌘→)") { store.shift(1) }
            }
            PillButton(title: "Today") { store.goToday() }

            Button {
                store.newEvent()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.canvas)
                    .frame(width: 25, height: 25)
                    .background(Circle().fill(Palette.ink))
            }
            .buttonStyle(.plain)
            .help("New event (⌘N)")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(Palette.canvas)
    }
}
