//! Civil date math on plain integers.
//!
//! Everything in the core is expressed in "epoch days" (days since 1970-01-01)
//! and "minutes since midnight". No allocations, no time zones, no calendar
//! object -- just integer math (Howard Hinnant's civil algorithms).

/// Monday = 0 ... Sunday = 6.
pub type Weekday = i64;

pub const MINUTES_PER_DAY: i64 = 1440;

#[inline]
pub fn is_leap(y: i64) -> bool {
    (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
}

#[inline]
pub fn days_in_month(y: i64, m: i64) -> i64 {
    match m {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 => {
            if is_leap(y) {
                29
            } else {
                28
            }
        }
        _ => 30,
    }
}

/// Days since 1970-01-01 for a civil date.
#[inline]
pub fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400; // [0, 399]
    let mp = (m + 9) % 12; // [0, 11]
    let doy = (153 * mp + 2) / 5 + d - 1; // [0, 365]
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy; // [0, 146096]
    era * 146097 + doe - 719468
}

/// (year, month, day) for days since 1970-01-01.
#[inline]
pub fn civil_from_days(z: i64) -> (i64, i64, i64) {
    let z = z + 719468;
    let era = if z >= 0 { z } else { z - 146096 } / 146097;
    let doe = z - era * 146097; // [0, 146096]
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365; // [0, 399]
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100); // [0, 365]
    let mp = (5 * doy + 2) / 153; // [0, 11]
    let d = doy - (153 * mp + 2) / 5 + 1; // [1, 31]
    let m = if mp < 10 { mp + 3 } else { mp - 9 }; // [1, 12]
    (if m <= 2 { y + 1 } else { y }, m, d)
}

/// Monday-based weekday (0..6) for an epoch day. 1970-01-01 was a Thursday.
#[inline]
pub fn weekday_mon0(z: i64) -> Weekday {
    (z + 3).rem_euclid(7)
}

/// Sunday-based weekday (0..6), handy for month grids.
#[inline]
pub fn weekday_sun0(z: i64) -> Weekday {
    (z + 4).rem_euclid(7)
}

#[inline]
pub fn start_of_week(z: i64) -> i64 {
    z - weekday_mon0(z)
}

pub fn add_months(y: i64, m: i64, add: i64) -> (i64, i64) {
    let mi = y * 12 + (m - 1) + add;
    (mi.div_euclid(12), mi.rem_euclid(12) + 1)
}

#[inline]
fn pad2(n: i64) -> String {
    if n < 10 {
        format!("0{}", n)
    } else {
        n.to_string()
    }
}

/// ISO-ish date stamp used by the RRULE `UNTIL` field: `20261231`.
pub fn stamp(y: i64, m: i64, d: i64) -> String {
    format!("{}{}{}", y, pad2(m), pad2(d))
}

/// Parses `20261231` (or an iCal `20261231T235900Z`) back to an epoch day.
pub fn parse_stamp(s: &str) -> Option<i64> {
    if s.len() < 8 {
        return None;
    }
    let ys: i64 = s.get(0..4)?.parse().ok()?;
    let ms: i64 = s.get(4..6)?.parse().ok()?;
    let ds: i64 = s.get(6..8)?.parse().ok()?;
    if !(1..=12).contains(&ms) || !(1..=31).contains(&ds) {
        return None;
    }
    Some(days_from_civil(ys, ms, ds.min(days_in_month(ys, ms))))
}

pub const MONTHS: [&str; 12] = [
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December",
];

pub const WEEKDAYS_SHORT: [&str; 7] = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip_civil() {
        for z in -200_000..200_000 {
            let (y, m, d) = civil_from_days(z);
            assert_eq!(days_from_civil(y, m, d), z, "z={z} -> {y}-{m}-{d}");
        }
    }

    #[test]
    fn known_dates() {
        assert_eq!(days_from_civil(1970, 1, 1), 0);
        assert_eq!(days_from_civil(2026, 12, 12), 20799);
        assert_eq!(civil_from_days(20799), (2026, 12, 12));
        assert_eq!(weekday_mon0(days_from_civil(2026, 12, 12)), 5); // Saturday
        assert_eq!(weekday_mon0(days_from_civil(2026, 12, 14)), 0); // Monday
        assert_eq!(days_in_month(2024, 2), 29);
        assert_eq!(days_in_month(2026, 2), 28);
        assert_eq!(days_from_civil(2024, 2, 29), 19782);
    }

    #[test]
    fn week_anchoring() {
        let mon = days_from_civil(2026, 12, 14);
        for i in 0..7 {
            assert_eq!(start_of_week(mon + i), mon);
        }
        assert_eq!(start_of_week(mon - 1), mon - 7);
    }

    #[test]
    fn month_math() {
        assert_eq!(add_months(2026, 12, 1), (2027, 1));
        assert_eq!(add_months(2026, 1, -1), (2025, 12));
        assert_eq!(add_months(2026, 6, 30), (2028, 12));
        assert_eq!(parse_stamp("20261231"), Some(days_from_civil(2026, 12, 31)));
        assert_eq!(parse_stamp("bogus"), None);
    }
}
