# Chalk

An extremely fast, lightweight calendar for macOS with a school timetable manager.
The calendar engine is Rust; the interface is SwiftUI. No dependencies on either
side, no background daemon, no account.

```
Chalk.app  ──  SwiftUI views, one observable store
                    │  C ABI (app/include/cal_core.h)
                    ▼
             libcal_core.a  ──  date math · recurrence · timetable · storage
```

## Build

Requires the Rust toolchain (`cargo`) and the macOS Command Line Tools
(`swiftc`). Full Xcode is not needed.

```sh
make          # builds core + app into build/Chalk.app
make run      # builds and launches it
make icon     # renders the app icon into app/Icon/Chalk.icns
make test     # 22 Rust unit tests
make smoke    # end-to-end check of the C ABI through the Swift wrapper
make bench    # throughput probe (20,000 events)
make clean
```

The app is ad-hoc code-signed by the Makefile so it launches from Finder without
quarantine prompts on the machine that built it.

## What it does

**Day** — the agenda for the selected day, merging calendar events with the
classes your timetable generates, with a live "now" line placed at the current
time, current-item highlighting and a right-click menu to edit, duplicate or
delete. Multi-day events show "All day" on the days they cover fully.

**Month** — a 42-day grid with per-day items, busy-day dots in the sidebar,
click to select, double-click to create an event on that day.

**Timetable** — a periods × weekdays grid for school. Click any empty slot to add
a class, click a filled slot to edit it, right-click to delete. Optional A/B week
rotation, and a bell-schedule editor for period names and times.

Recurring events support daily, weekday, weekly, fortnightly and monthly repeats
with an optional end date, using a small RFC-5545-style rule string
(`FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE;UNTIL=20270301`). Events can span several
days by setting an end date in the editor.

**Search** — the sidebar search box finds events by title, place or note, and
classes by subject, teacher or room. Upcoming results come first. Click a
result to jump to its day.

Keyboard: `⌘N` new event, `⌘T` today, `⌘1/⌘2/⌘3` switch view, `⌘←/⌘→` previous
or next day/week/month.

## Where the data lives

`~/Library/Application Support/Chalk/store.tsv`

A plain tab-separated file (`S` school, `P` period, `C` class, `E` event) written
atomically via a temporary file. Human-readable and trivially backup-able.

## Measured on this machine (arm64, 20,000 events)

| Operation | Time |
| --- | --- |
| Cold load of the store | 6.0 ms |
| One day's agenda | 1.6 µs |
| A month of days (42 range queries) | 240 µs |
| Full state snapshot to JSON | 3.5 ms |

Build output: `build/Chalk.app` is 4.3 MB with the engine statically linked
(1.4 MB of that is the multi-resolution app icon).

The engine keeps events sorted by start day, answers a day with one binary search
plus a scan of only the recurring events, and expands recurrence lazily for the
requested window instead of materialising series. Date arithmetic is integer
math on epoch days — no `DateFormatter` or `Calendar` in the hot path.

## Implementation notes

- `core/` — zero-dependency Rust: `date.rs` (civil date math), `rrule.rs`
  (recurrence), `model.rs`, `store.rs` (persistence + queries),
  `api.rs` (C ABI returning JSON), `json.rs` (append-only JSON writer).
- `app/` — SwiftUI. `Core.swift` wraps the C ABI and decodes payloads with
  `Codable`; `AppStore.swift` holds the single source of truth; the views follow.
- SwiftUI's `@State` is a macro in current SDKs and its plugin ships only with
  Xcode, so local view state uses small `ObservableObject` boxes
  (`Theme.swift`) instead. `@StateObject`, `@EnvironmentObject`, `@Binding` and
  `@Published` are unaffected.
- The app forces the light "paper" appearance by design.
- `tools/make-icon.swift` draws the icon — a chalk calendar on a greenboard —
  as vector art, rendered fresh at all ten macOS sizes and packed into
  `app/Icon/Chalk.icns` by `make icon`. `CFBundleIconFile` points at it.

## Not included

No syncing, CalDAV/iCal import, notifications, or multiple windows.
