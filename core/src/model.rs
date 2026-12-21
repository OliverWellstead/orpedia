//! Calendar events and the school timetable data model, including their
//! tab-separated on-disk form.

use std::fmt;

/// Event kinds shown as chips in the UI.
pub const KIND_EVENT: i32 = 0;
pub const KIND_EXAM: i32 = 1;
pub const KIND_ASSIGNMENT: i32 = 2;
pub const KIND_HOLIDAY: i32 = 3;
pub const KIND_CLASS: i32 = 4; // synthesised from the timetable

pub const SRC_EVENT: i32 = 0;
pub const SRC_CLASS: i32 = 1;

#[derive(Clone, Debug, Default)]
pub struct Event {
    pub uid: String,
    pub start_day: i64,
    pub start_min: i32,
    pub end_day: i64,
    pub end_min: i32,
    pub kind: i32,
    pub color: i32,
    pub rrule: String,
    pub title: String,
    pub notes: String,
    pub location: String,
}

impl Event {
    pub fn span_days(&self) -> i64 {
        (self.end_day - self.start_day).max(0)
    }

    pub fn to_tsv(&self) -> String {
        format!(
            "E\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}",
            clean(&self.uid),
            self.start_day,
            self.start_min,
            self.end_day,
            self.end_min,
            self.kind,
            self.color,
            clean(&self.rrule),
            clean(&self.title),
            clean(&self.notes),
            clean(&self.location),
        )
    }

    pub fn from_tsv(f: &[&str]) -> Option<Event> {
        if f.len() < 12 {
            return None;
        }
        Some(Event {
            uid: f[1].to_string(),
            start_day: f[2].parse().ok()?,
            start_min: f[3].parse().ok()?,
            end_day: f[4].parse().ok()?,
            end_min: f[5].parse().ok()?,
            kind: f[6].parse().unwrap_or(0),
            color: f[7].parse().unwrap_or(0),
            rrule: f[8].to_string(),
            title: f[9].to_string(),
            notes: f[10].to_string(),
            location: f[11].to_string(),
        })
    }
}

#[derive(Clone, Debug, Default)]
pub struct Course {
    pub id: String,
    /// 1 = Monday ... 7 = Sunday.
    pub day: i32,
    /// Index into `School::periods`.
    pub period: i32,
    /// 0 = every week, 1 = A week, 2 = B week.
    pub week: i32,
    pub color: i32,
    pub title: String,
    pub teacher: String,
    pub room: String,
}

impl Course {
    pub fn to_tsv(&self) -> String {
        format!(
            "C\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}",
            clean(&self.id),
            self.day,
            self.period,
            self.week,
            self.color,
            clean(&self.title),
            clean(&self.teacher),
            clean(&self.room),
        )
    }

    pub fn from_tsv(f: &[&str]) -> Option<Course> {
        if f.len() < 9 {
            return None;
        }
        Some(Course {
            id: f[1].to_string(),
            day: f[2].parse().ok()?,
            period: f[3].parse().ok()?,
            week: f[4].parse().ok()?,
            color: f[5].parse().unwrap_or(0),
            title: f[6].to_string(),
            teacher: f[7].to_string(),
            room: f[8].to_string(),
        })
    }
}

#[derive(Clone, Debug)]
pub struct Period {
    pub name: String,
    pub start: i32,
    pub end: i32,
}

impl Period {
    pub fn to_tsv(&self) -> String {
        format!("P\t{}\t{}\t{}", clean(&self.name), self.start, self.end)
    }
}

#[derive(Clone, Debug)]
pub struct School {
    /// 1 = plain weekly timetable, 2 = A/B week rotation.
    pub cycle_weeks: i32,
    /// Epoch day where "A week" (week index 0) begins.
    pub term_start: i64,
    pub periods: Vec<Period>,
}

impl Default for School {
    fn default() -> Self {
        School {
            cycle_weeks: 1,
            term_start: crate::date::days_from_civil(2026, 9, 1),
            periods: default_periods(),
        }
    }
}

/// A sane starting bell schedule: six ~50 minute periods from 08:30.
pub fn default_periods() -> Vec<Period> {
    let mut out = Vec::with_capacity(6);
    let mut start = 8 * 60 + 30;
    for i in 0..6 {
        let end = start + 50;
        out.push(Period {
            name: format!("P{}", i + 1),
            start,
            end,
        });
        start = end + 15;
    }
    out
}

impl School {
    pub fn period_len(&self, idx: i32) -> i32 {
        self.periods
            .get(idx as usize)
            .map(|p| (p.end - p.start).max(0))
            .unwrap_or(0)
    }

    /// Which rotation week a given day falls in (0-based).
    pub fn week_index(&self, day: i64) -> i64 {
        if self.cycle_weeks <= 1 {
            return 0;
        }
        let weeks = (day - crate::date::start_of_week(self.term_start)).div_euclid(7);
        weeks.rem_euclid(self.cycle_weeks as i64)
    }
}

/// One row of an agenda: either a calendar event or a timetabled class.
#[derive(Clone, Debug)]
pub struct Item {
    pub src: i32,
    pub id: String,
    pub title: String,
    pub sub: String,
    pub note: String,
    pub day: i64,
    pub start_min: i32,
    pub end_min: i32,
    pub color: i32,
    pub kind: i32,
    pub period: i32,
}

impl fmt::Display for Item {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} ({}:{})", self.title, self.start_min, self.end_min)
    }
}

/// Tabs and newlines never survive a round trip through the store, so squash
/// them on the way in -- keeps fields honestly single-line.
pub fn clean(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '\t' | '\n' | '\r' => out.push(' '),
            '\0' => {}
            c => out.push(c),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tsv_roundtrip() {
        let mut e = Event {
            uid: "e1".into(),
            start_day: 20791,
            start_min: 540,
            end_day: 20791,
            end_min: 600,
            kind: KIND_EXAM,
            color: 3,
            rrule: "FREQ=WEEKLY;BYDAY=FR".into(),
            title: "Chemistry revision".into(),
            notes: "Chapter 4\tand 5".into(),
            location: "Lab 2".into(),
        };
        let line = e.to_tsv();
        let fields: Vec<&str> = line.split('\t').collect();
        assert_eq!(fields.len(), 12);
        let back = Event::from_tsv(&fields).unwrap();
        assert_eq!(back.uid, e.uid);
        assert_eq!(back.rrule, e.rrule);
        assert_eq!(back.notes, "Chapter 4 and 5");
        e.notes = back.notes.clone();
        assert_eq!(back.title, e.title);
    }

    #[test]
    fn default_bells() {
        let s = School::default();
        assert_eq!(s.periods.len(), 6);
        assert_eq!(s.periods[0].start, 510);
        assert_eq!(s.periods[0].end, 560);
        assert_eq!(s.periods[5].start, 510 + 5 * 65);
    }

    #[test]
    fn rotation_weeks() {
        let s = School {
            cycle_weeks: 2,
            term_start: crate::date::days_from_civil(2026, 9, 1),
            periods: default_periods(),
        };
        let start = s.term_start;
        assert_eq!(s.week_index(start), 0);
        assert_eq!(s.week_index(start + 7), 1);
        assert_eq!(s.week_index(start + 14), 0);
        assert_eq!(s.week_index(start - 7), 1);
    }
}
