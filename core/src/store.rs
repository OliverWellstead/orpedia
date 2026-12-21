//! In-memory store: sorted event list, timetable, lazy recurrence expansion,
//! and a compact tab-separated file on disk.

use std::fs;
use std::path::{Path, PathBuf};

use crate::date;
use crate::json::Json;
use crate::model::*;
use crate::rrule;

const FILE_NAME: &str = "store.tsv";
const HEADER: &str = "CAL1";

pub struct Store {
    pub dir: PathBuf,
    pub school: School,
    pub events: Vec<Event>,
    pub courses: Vec<Course>,
    pub max_span: i64,
    recurring: Vec<usize>,
}

impl Store {
    pub fn open(dir: impl AsRef<Path>) -> Store {
        let dir = dir.as_ref().to_path_buf();
        let mut store = Store {
            dir,
            school: School::default(),
            events: Vec::new(),
            courses: Vec::new(),
            max_span: 0,
            recurring: Vec::new(),
        };
        if store.file().exists() {
            store.load();
        } else {
            let _ = fs::create_dir_all(&store.dir);
            let _ = store.save();
        }
        store.reindex();
        store
    }

    pub fn file(&self) -> PathBuf {
        self.dir.join(FILE_NAME)
    }

    fn load(&mut self) {
        let text = match fs::read_to_string(self.file()) {
            Ok(t) => t,
            Err(_) => return,
        };
        for line in text.lines() {
            let fields: Vec<&str> = line.split('\t').collect();
            if fields.is_empty() {
                continue;
            }
            match fields[0] {
                "S" if fields.len() >= 3 => {
                    self.school.cycle_weeks = fields[1].parse().unwrap_or(1).clamp(1, 4);
                    self.school.term_start = fields[2].parse().unwrap_or(School::default().term_start);
                    self.school.periods.clear();
                }
                "P" if fields.len() >= 4 => {
                    if let (Ok(start), Ok(end)) = (fields[2].parse::<i32>(), fields[3].parse::<i32>()) {
                        self.school.periods.push(Period {
                            name: fields[1].to_string(),
                            start: start.clamp(0, 1439),
                            end: end.clamp(0, 1440),
                        });
                    }
                }
                "E" => {
                    if let Some(ev) = Event::from_tsv(&fields) {
                        self.events.push(ev);
                    }
                }
                "C" => {
                    if let Some(c) = Course::from_tsv(&fields) {
                        self.courses.push(c);
                    }
                }
                _ => {}
            }
        }
        if self.school.periods.is_empty() {
            self.school.periods = default_periods();
        }
    }

    pub fn save(&self) -> Result<(), String> {
        let mut out = String::with_capacity(4096 + self.events.len() * 96);
        out.push_str(HEADER);
        out.push('\n');
        out.push_str(&format!(
            "S\t{}\t{}\n",
            self.school.cycle_weeks, self.school.term_start
        ));
        for p in &self.school.periods {
            out.push_str(&p.to_tsv());
            out.push('\n');
        }
        for c in &self.courses {
            out.push_str(&c.to_tsv());
            out.push('\n');
        }
        for e in &self.events {
            out.push_str(&e.to_tsv());
            out.push('\n');
        }
        fs::create_dir_all(&self.dir).map_err(|e| e.to_string())?;
        let tmp = self.file().with_extension("tsv.tmp");
        fs::write(&tmp, out).map_err(|e| e.to_string())?;
        fs::rename(&tmp, self.file()).map_err(|e| e.to_string())?;
        Ok(())
    }

    /// Restores invariants after a mutation: sorted events, cached max span
    /// and the list of recurring events.
    pub fn reindex(&mut self) {
        self.events.sort_by_key(|e| e.start_day);
        self.recurring.clear();
        self.max_span = 0;
        for (i, ev) in self.events.iter().enumerate() {
            if !ev.rrule.is_empty() {
                self.recurring.push(i);
            }
            self.max_span = self.max_span.max(ev.span_days());
        }
    }

    // ---- mutations -------------------------------------------------------

    pub fn upsert_event(&mut self, mut ev: Event) -> Result<(), String> {
        ev.title = clean(&ev.title);
        ev.notes = clean(&ev.notes);
        ev.location = clean(&ev.location);
        ev.rrule = clean(&ev.rrule);
        ev.uid = clean(&ev.uid);
        if ev.title.is_empty() {
            return Err("event needs a title".into());
        }
        if ev.uid.is_empty() {
            ev.uid = new_id("e");
        }
        if ev.end_day < ev.start_day
            || (ev.end_day == ev.start_day && ev.end_min < ev.start_min)
        {
            return Err("event ends before it starts".into());
        }
        ev.start_min = ev.start_min.clamp(0, 1439);
        ev.end_min = ev.end_min.clamp(0, 1440);
        ev.kind = ev.kind.clamp(0, 9);
        ev.color = ev.color.rem_euclid(8);
        // Drop rules we cannot understand instead of storing dead text.
        if rrule::parse(&ev.rrule).is_none() {
            ev.rrule.clear();
        }
        match self.events.iter_mut().find(|e| e.uid == ev.uid) {
            Some(slot) => *slot = ev,
            None => self.events.push(ev),
        }
        self.reindex();
        self.save()
    }

    pub fn delete_event(&mut self, uid: &str) -> Result<bool, String> {
        let before = self.events.len();
        self.events.retain(|e| e.uid != uid);
        let removed = self.events.len() != before;
        if removed {
            self.reindex();
            self.save()?;
        }
        Ok(removed)
    }

    pub fn upsert_course(&mut self, mut c: Course) -> Result<(), String> {
        c.title = clean(&c.title);
        c.teacher = clean(&c.teacher);
        c.room = clean(&c.room);
        c.id = clean(&c.id);
        if c.title.is_empty() {
            return Err("class needs a subject".into());
        }
        if c.day < 1 || c.day > 7 {
            return Err("class day out of range".into());
        }
        if c.period < 0 || c.period as usize >= self.school.periods.len() {
            return Err("class period out of range".into());
        }
        c.week = c.week.clamp(0, self.school.cycle_weeks.max(1));
        c.color = c.color.rem_euclid(8);
        if c.id.is_empty() {
            c.id = new_id("c");
        }
        match self.courses.iter_mut().find(|x| x.id == c.id) {
            Some(slot) => *slot = c,
            None => self.courses.push(c),
        }
        self.save()
    }

    pub fn delete_course(&mut self, id: &str) -> Result<bool, String> {
        let before = self.courses.len();
        self.courses.retain(|c| c.id != id);
        let removed = self.courses.len() != before;
        if removed {
            self.save()?;
        }
        Ok(removed)
    }

    /// Replaces the bell schedule. `periods` may be empty to keep the current
    /// one (used when only the cycle/term changes).
    pub fn set_school(&mut self, cycle_weeks: i32, term_start: i64, periods: Vec<Period>) -> Result<(), String> {
        self.school.cycle_weeks = cycle_weeks.clamp(1, 4);
        self.school.term_start = term_start;
        if !periods.is_empty() {
            self.school.periods = periods;
            // Keep classes attached to a valid period.
            let len = self.school.periods.len() as i32;
            self.courses.retain(|c| c.period < len);
        }
        self.save()
    }

    // ---- queries ---------------------------------------------------------

    /// Merged agenda for one day, sorted by start time.
    pub fn items_for_day(&self, day: i64) -> Vec<Item> {
        let mut items = Vec::with_capacity(8);

        // Non-recurring events: binary search the [day - max_span, day] band.
        let from = day - self.max_span;
        let mut i = self.events.partition_point(|e| e.start_day < from);
        while i < self.events.len() {
            let ev = &self.events[i];
            if ev.start_day > day {
                break;
            }
            if ev.rrule.is_empty() && ev.end_day >= day {
                items.push(self.event_item(ev, ev.start_day, day));
            }
            i += 1;
        }

        // Recurring events: expand just the days that can reach `day`.
        for &idx in &self.recurring {
            let ev = &self.events[idx];
            let Some(rule) = rrule::parse(&ev.rrule) else {
                continue;
            };
            let span = ev.span_days();
            let hits = rrule::occurrences(&rule, ev.start_day, day - span, day);
            if let Some(&occ) = hits.iter().find(|&&d| d <= day && day <= d + span) {
                items.push(self.event_item(ev, occ, day));
            }
        }

        // Timetabled classes.
        let weekday = date::weekday_mon0(day) as i32 + 1;
        let week_idx = self.school.week_index(day) as i32;
        for c in &self.courses {
            if c.day != weekday {
                continue;
            }
            if self.school.cycle_weeks > 1 && c.week != 0 && c.week - 1 != week_idx {
                continue;
            }
            let Some(p) = self.school.periods.get(c.period as usize) else {
                continue;
            };
            items.push(Item {
                src: SRC_CLASS,
                id: c.id.clone(),
                title: c.title.clone(),
                sub: c.room.clone(),
                note: c.teacher.clone(),
                day,
                start_min: p.start,
                end_min: p.end,
                color: c.color,
                kind: KIND_CLASS,
                period: c.period,
            });
        }

        items.sort_by(|a, b| {
            a.start_min
                .cmp(&b.start_min)
                .then(a.end_min.cmp(&b.end_min))
                .then(a.title.cmp(&b.title))
        });
        items
    }

    /// `occ_day` is the day this occurrence starts (equal to the event start
    /// for one-off events). Multi-day items are clamped to the day boundary.
    fn event_item(&self, ev: &Event, occ_day: i64, day: i64) -> Item {
        let occ_end = occ_day + ev.span_days();
        let start_min = if day == occ_day { ev.start_min } else { 0 };
        let end_min = if day == occ_end {
            ev.end_min
        } else {
            date::MINUTES_PER_DAY as i32
        };
        Item {
            src: SRC_EVENT,
            id: ev.uid.clone(),
            title: ev.title.clone(),
            sub: ev.location.clone(),
            note: ev.notes.clone(),
            day,
            start_min,
            end_min,
            color: ev.color,
            kind: ev.kind,
            period: -1,
        }
    }

    /// Days in `[from, to]` that have at least one item.
    pub fn days_with_items(&self, from: i64, to: i64) -> Vec<(i64, Vec<Item>)> {
        let mut out = Vec::new();
        let mut day = from;
        while day <= to {
            let items = self.items_for_day(day);
            if !items.is_empty() {
                out.push((day, items));
            }
            day += 1;
        }
        out
    }

    // ---- JSON payloads ---------------------------------------------------

    pub fn state_json(&self) -> String {
        let mut j = Json::with_capacity(1024 + self.events.len() * 160);
        j.push("{\"ok\":true,\"cycles\":");
        j.num(self.school.cycle_weeks as i64);
        j.push(",\"school\":{\"cycle\":");
        j.num(self.school.cycle_weeks as i64);
        j.push(",\"termStart\":");
        j.num(self.school.term_start);
        j.push(",\"periods\":[");
        for (i, p) in self.school.periods.iter().enumerate() {
            if i > 0 {
                j.push(",");
            }
            j.push("{\"name\":");
            j.string(&p.name);
            j.push(",\"start\":");
            j.num(p.start as i64);
            j.push(",\"end\":");
            j.num(p.end as i64);
            j.push("}");
        }
        j.push("]},\"events\":[");
        for (i, e) in self.events.iter().enumerate() {
            if i > 0 {
                j.push(",");
            }
            j.push("{\"uid\":");
            j.string(&e.uid);
            j.push(",\"startDay\":");
            j.num(e.start_day);
            j.push(",\"startMin\":");
            j.num(e.start_min as i64);
            j.push(",\"endDay\":");
            j.num(e.end_day);
            j.push(",\"endMin\":");
            j.num(e.end_min as i64);
            j.push(",\"kind\":");
            j.num(e.kind as i64);
            j.push(",\"color\":");
            j.num(e.color as i64);
            j.push(",\"rrule\":");
            j.string(&e.rrule);
            j.push(",\"title\":");
            j.string(&e.title);
            j.push(",\"notes\":");
            j.string(&e.notes);
            j.push(",\"location\":");
            j.string(&e.location);
            j.push("}");
        }
        j.push("],\"courses\":[");
        for (i, c) in self.courses.iter().enumerate() {
            if i > 0 {
                j.push(",");
            }
            j.push("{\"id\":");
            j.string(&c.id);
            j.push(",\"day\":");
            j.num(c.day as i64);
            j.push(",\"period\":");
            j.num(c.period as i64);
            j.push(",\"week\":");
            j.num(c.week as i64);
            j.push(",\"color\":");
            j.num(c.color as i64);
            j.push(",\"title\":");
            j.string(&c.title);
            j.push(",\"teacher\":");
            j.string(&c.teacher);
            j.push(",\"room\":");
            j.string(&c.room);
            j.push("}");
        }
        j.push("]}");
        j.finish()
    }

    pub fn day_json(&self, day: i64) -> String {
        let mut j = Json::with_capacity(512);
        j.push("{\"day\":");
        j.num(day);
        j.push(",\"weekday\":");
        j.num(date::weekday_mon0(day) + 1);
        j.push(",\"items\":[");
        write_items(&mut j, &self.items_for_day(day));
        j.push("]}");
        j.finish()
    }

    pub fn range_json(&self, from: i64, to: i64) -> String {
        let (from, to) = if from <= to { (from, to) } else { (to, from) };
        let mut j = Json::with_capacity(2048);
        j.push("{\"from\":");
        j.num(from);
        j.push(",\"to\":");
        j.num(to);
        j.push(",\"days\":[");
        let mut first = true;
        let mut day = from;
        while day <= to {
            let items = self.items_for_day(day);
            if !items.is_empty() {
                if !first {
                    j.push(",");
                }
                first = false;
                j.push("{\"day\":");
                j.num(day);
                j.push(",\"weekday\":");
                j.num(date::weekday_mon0(day) + 1);
                j.push(",\"items\":[");
                write_items(&mut j, &items);
                j.push("]}");
            }
            day += 1;
        }
        j.push("]}");
        j.finish()
    }

    pub fn month_grid_json(&self, year: i64, month: i64) -> String {
        let year = year.clamp(1900, 2200);
        let month = month.clamp(1, 12);
        let first = date::days_from_civil(year, month, 1);
        let lead = date::weekday_mon0(first);
        let grid_start = first - lead;
        let dim = date::days_in_month(year, month);
        let weeks = ((lead + dim + 6) / 7).clamp(4, 6);
        let mut j = Json::with_capacity(1024);
        j.push("{\"year\":");
        j.num(year);
        j.push(",\"month\":");
        j.num(month);
        j.push(",\"firstDay\":");
        j.num(first);
        j.push(",\"lead\":");
        j.num(lead);
        j.push(",\"weeks\":");
        j.num(weeks);
        j.push(",\"days\":[");
        for i in 0..(weeks * 7) {
            if i > 0 {
                j.push(",");
            }
            let day = grid_start + i;
            let (_, m, d) = date::civil_from_days(day);
            j.push("{\"day\":");
            j.num(day);
            j.push(",\"d\":");
            j.num(d);
            j.push(",\"inMonth\":");
            j.bool(m == month);
            j.push("}");
        }
        j.push("]}");
        j.finish()
    }

    /// What is happening at `day`/`minute`, plus what comes next.
    pub fn now_json(&self, day: i64, minute: i32) -> String {
        let items = self.items_for_day(day);
        let minute = minute.clamp(0, 1439);
        let current = items.iter().find(|i| i.start_min <= minute && minute < i.end_min);
        let next = items.iter().find(|i| i.start_min > minute);
        let phase = if current.is_some() {
            "in"
        } else if next.is_some() {
            if items.is_empty() {
                "empty"
            } else {
                "free"
            }
        } else if items.is_empty() {
            "empty"
        } else {
            "done"
        };
        let mut j = Json::with_capacity(384);
        j.push("{\"day\":");
        j.num(day);
        j.push(",\"minute\":");
        j.num(minute as i64);
        j.push(",\"phase\":");
        j.string(phase);
        j.push(",\"count\":");
        j.num(items.len() as i64);
        j.push(",\"current\":");
        match current {
            Some(it) => {
                write_item(&mut j, it);
            }
            None => {
                j.null();
            }
        }
        j.push(",\"next\":");
        match next {
            Some(it) => {
                write_item(&mut j, it);
            }
            None => {
                j.null();
            }
        }
        j.push("}");
        j.finish()
    }

    pub fn stats_json(&self) -> String {
        let mut j = Json::new();
        j.push("{\"events\":");
        j.num(self.events.len() as i64);
        j.push(",\"recurring\":");
        j.num(self.recurring.len() as i64);
        j.push(",\"courses\":");
        j.num(self.courses.len() as i64);
        j.push(",\"periods\":");
        j.num(self.school.periods.len() as i64);
        j.push(",\"bytes\":");
        j.num(fs::metadata(self.file()).map(|m| m.len() as i64).unwrap_or(0));
        j.push("}");
        j.finish()
    }
}

fn write_items(j: &mut Json, items: &[Item]) {
    for (i, it) in items.iter().enumerate() {
        if i > 0 {
            j.push(",");
        }
        write_item(j, it);
    }
}

fn write_item(j: &mut Json, it: &Item) {
    j.push("{\"id\":");
    j.string(&it.id);
    j.push(",\"src\":");
    j.num(it.src as i64);
    j.push(",\"title\":");
    j.string(&it.title);
    j.push(",\"sub\":");
    j.string(&it.sub);
    j.push(",\"note\":");
    j.string(&it.note);
    j.push(",\"day\":");
    j.num(it.day);
    j.push(",\"start\":");
    j.num(it.start_min as i64);
    j.push(",\"end\":");
    j.num(it.end_min as i64);
    j.push(",\"color\":");
    j.num(it.color as i64);
    j.push(",\"kind\":");
    j.num(it.kind as i64);
    j.push(",\"period\":");
    j.num(it.period as i64);
    j.push("}");
}

/// Cheap unique-ish id; the UI only needs local uniqueness.
pub fn new_id(prefix: &str) -> String {
    use std::sync::atomic::{AtomicU32, Ordering};
    static SEQ: AtomicU32 = AtomicU32::new(1);
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos() as u64)
        .unwrap_or(0);
    format!(
        "{}_{:x}{:x}",
        prefix,
        nanos & 0xffff_ffff,
        SEQ.fetch_add(1, Ordering::Relaxed)
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Instant;

    fn temp_store(tag: &str) -> Store {
        let dir = std::env::temp_dir().join(format!("chalk_test_{}_{}", tag, new_id("d")));
        let _ = fs::remove_dir_all(&dir);
        Store::open(dir)
    }

    fn ev(title: &str, day: i64, start: i32, end: i32) -> Event {
        Event {
            title: title.into(),
            start_day: day,
            end_day: day,
            start_min: start,
            end_min: end,
            ..Default::default()
        }
    }

    #[test]
    fn persists_across_reopen() {
        let store = temp_store("persist");
        let dir = store.dir.clone();
        let mut store = store;
        store.upsert_event(ev("Maths revision", 20791, 540, 600)).unwrap();
        store
            .upsert_course(Course {
                title: "Physics".into(),
                day: 6, // Saturday
                period: 0,
                week: 0,
                color: 2,
                room: "Lab 1".into(),
                teacher: "Ms Ito".into(),
                ..Default::default()
            })
            .unwrap();
        store.set_school(2, 20770, Vec::new()).unwrap();
        drop(store);

        let reopened = Store::open(&dir);
        assert_eq!(reopened.events.len(), 1);
        assert_eq!(reopened.courses.len(), 1);
        assert_eq!(reopened.school.cycle_weeks, 2);
        assert_eq!(reopened.school.periods.len(), 6);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn sorted_agenda_merges_classes_and_events() {
        let mut store = temp_store("agenda");
        // 2026-12-14 is a Monday.
        let monday = date::days_from_civil(2026, 12, 14);
        store.upsert_course(Course {
            title: "Chemistry".into(),
            day: 1,
            period: 1, // 09:35-10:25
            week: 0,
            color: 1,
            room: "Lab 2".into(),
            teacher: "Dr Reid".into(),
            ..Default::default()
        })
        .unwrap();
        store.upsert_event(ev("Lunch with Sam", monday, 12 * 60, 13 * 60)).unwrap();
        store.upsert_event(ev("Homeroom", monday, 8 * 60, 8 * 60 + 20)).unwrap();

        let items = store.items_for_day(monday);
        assert_eq!(items.len(), 3);
        assert_eq!(items[0].title, "Homeroom");
        assert_eq!(items[1].title, "Chemistry");
        assert_eq!(items[1].start_min, 575);
        assert_eq!(items[1].src, SRC_CLASS);
        assert_eq!(items[2].title, "Lunch with Sam");
        // Sunday has nothing.
        assert!(store.items_for_day(monday + 6).is_empty());
        let _ = fs::remove_dir_all(&store.dir);
    }

    #[test]
    fn recurring_events_expand_per_day() {
        let mut store = temp_store("recur");
        let start = date::days_from_civil(2026, 9, 7); // Monday
        let mut e = ev("Band practice", start, 16 * 60, 17 * 60);
        e.rrule = "FREQ=WEEKLY;BYDAY=MO,TH".into();
        store.upsert_event(e).unwrap();

        assert_eq!(store.items_for_day(start).len(), 1);
        assert_eq!(store.items_for_day(start + 1).len(), 0);
        assert_eq!(store.items_for_day(start + 3).len(), 1);
        let days = store.days_with_items(start, start + 13);
        assert_eq!(days.len(), 4);
        assert_eq!(store.range_json(start, start + 13).matches("\"items\":[{").count(), 4);
        let _ = fs::remove_dir_all(&store.dir);
    }

    #[test]
    fn now_reports_current_class() {
        let mut store = temp_store("now");
        let monday = date::days_from_civil(2026, 12, 14);
        store.upsert_course(Course {
            title: "History".into(),
            day: 1,
            period: 0, // 08:30-09:20
            week: 0,
            color: 4,
            ..Default::default()
        })
        .unwrap();
        let json = store.now_json(monday, 8 * 60 + 45);
        assert!(json.contains("\"phase\":\"in\""));
        assert!(json.contains("History"));
        let json = store.now_json(monday, 8 * 60);
        assert!(json.contains("\"phase\":\"free\""));
        assert!(json.contains("\"next\":{"));
        let _ = fs::remove_dir_all(&store.dir);
    }

    #[test]
    fn month_grid_covers_the_month() {
        let store = temp_store("grid");
        let json = store.month_grid_json(2026, 12);
        assert_eq!(json.matches("\"inMonth\":true").count(), 31);
        // 2026-12-01 is a Tuesday, so the grid starts on Monday 30 Nov.
        assert!(json.contains("\"firstDay\":20788"));
        let _ = fs::remove_dir_all(&store.dir);
    }

    #[test]
    fn rejects_bad_events() {
        let mut store = temp_store("bad");
        let mut e = ev("Time traveller", 20791, 600, 500);
        e.title = "Time travel".into();
        assert!(store.upsert_event(e).is_err());
        let mut e = ev("", 20791, 100, 200);
        e.title.clear();
        assert!(store.upsert_event(e).is_err());
        assert!(store.events.is_empty());
        let _ = fs::remove_dir_all(&store.dir);
    }

    #[test]
    fn delete_removes_from_disk() {
        let store = temp_store("delete");
        let dir = store.dir.clone();
        let mut store = store;
        store.upsert_event(ev("Temp", 20791, 100, 200)).unwrap();
        let uid = store.events[0].uid.clone();
        assert!(store.delete_event(&uid).unwrap());
        assert!(!store.delete_event(&uid).unwrap());
        drop(store);
        assert!(Store::open(&dir).events.is_empty());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn query_latency_is_small() {
        let mut store = temp_store("perf");
        for i in 0..5_000 {
            store
                .events
                .push(ev("filler", 20000 + (i % 1000), 540, 600));
        }
        store.reindex();
        let start = Instant::now();
        let mut total = 0usize;
        for d in 0..2_000 {
            total += store.items_for_day(20000 + (d % 1000)).len();
        }
        let elapsed = start.elapsed();
        assert!(total > 0);
        // Generous bound: this is ~2k day queries over 5k events.
        assert!(
            elapsed.as_millis() < 400,
            "day queries too slow: {:?}",
            elapsed
        );
        let _ = fs::remove_dir_all(&store.dir);
    }
}
