//! A deliberately small RFC-5545-ish recurrence engine.
//!
//! Supported: `FREQ`, `INTERVAL`, `BYDAY`, `COUNT`, `UNTIL` for
//! DAILY / WEEKLY / MONTHLY / YEARLY. That covers everything a school or
//! personal calendar realistically needs, and it expands occurrences lazily
//! for a requested window instead of materialising series up front.

use crate::date;

pub const MON: u8 = 1 << 0;
pub const TUE: u8 = 1 << 1;
pub const WED: u8 = 1 << 2;
pub const THU: u8 = 1 << 3;
pub const FRI: u8 = 1 << 4;
pub const SAT: u8 = 1 << 5;
pub const SUN: u8 = 1 << 6;
pub const WEEKDAYS: u8 = MON | TUE | WED | THU | FRI;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Freq {
    Daily,
    Weekly,
    Monthly,
    Yearly,
}

#[derive(Clone, Debug)]
pub struct RRule {
    pub freq: Freq,
    pub interval: i32,
    pub byday: u8,
    pub count: i32,
    pub until: Option<i64>,
}

impl RRule {
    pub fn weekly(&self) -> Self {
        RRule {
            freq: Freq::Weekly,
            interval: self.interval.max(1),
            byday: self.byday,
            count: self.count,
            until: self.until,
        }
    }
}

fn day_code(s: &str) -> u8 {
    match &s[..2.min(s.len())] {
        "MO" => MON,
        "TU" => TUE,
        "WE" => WED,
        "TH" => THU,
        "FR" => FRI,
        "SA" => SAT,
        "SU" => SUN,
        _ => 0,
    }
}

/// `None` for an empty or unparseable rule (treated as a single event).
pub fn parse(spec: &str) -> Option<RRule> {
    if spec.trim().is_empty() {
        return None;
    }
    let mut rule = RRule {
        freq: Freq::Weekly,
        interval: 1,
        byday: 0,
        count: 0,
        until: None,
    };
    let mut saw_freq = false;
    for part in spec.split(';') {
        let part = part.trim();
        if part.is_empty() {
            continue;
        }
        let (key, value) = match part.split_once('=') {
            Some(kv) => kv,
            None => continue,
        };
        let key = key.trim().to_ascii_uppercase();
        let value = value.trim();
        match key.as_str() {
            "FREQ" => {
                rule.freq = match value.to_ascii_uppercase().as_str() {
                    "DAILY" => Freq::Daily,
                    "WEEKLY" => Freq::Weekly,
                    "MONTHLY" => Freq::Monthly,
                    "YEARLY" => Freq::Yearly,
                    _ => return None,
                };
                saw_freq = true;
            }
            "INTERVAL" => {
                if let Ok(n) = value.parse::<i32>() {
                    rule.interval = n.clamp(1, 366);
                }
            }
            "COUNT" => {
                if let Ok(n) = value.parse::<i32>() {
                    rule.count = n.clamp(0, 10_000);
                }
            }
            "UNTIL" => {
                rule.until = date::parse_stamp(value);
            }
            "BYDAY" => {
                let mut mask = 0u8;
                for token in value.split(',') {
                    mask |= day_code(token.trim().to_ascii_uppercase().as_str());
                }
                rule.byday = mask;
            }
            _ => {}
        }
    }
    if !saw_freq {
        return None;
    }
    // A weekly rule with no BYDAY simply repeats on the start weekday.
    Some(rule)
}

/// Echoes a normalised rule string (used when a UI hands us loose options).
pub fn weekly_spec(interval: i32, byday: u8, count: i32, until: Option<i64>) -> String {
    let mut s = format!("FREQ=WEEKLY;INTERVAL={}", interval.max(1));
    if byday != 0 {
        let names = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"];
        let picked: Vec<&str> = (0..7)
            .filter(|b| byday & (1 << b) != 0)
            .map(|b| names[b])
            .collect();
        if !picked.is_empty() {
            s.push_str(";BYDAY=");
            s.push_str(&picked.join(","));
        }
    }
    if count > 0 {
        s.push_str(&format!(";COUNT={count}"));
    }
    if let Some(u) = until {
        let (y, m, d) = date::civil_from_days(u);
        s.push_str(&format!(";UNTIL={}", date::stamp(y, m, d)));
    }
    s
}

/// Every occurrence (epoch day) of `rule` inside `[lo, hi]`, ascending.
pub fn occurrences(rule: &RRule, dtstart: i64, lo: i64, hi: i64) -> Vec<i64> {
    let mut out = Vec::new();
    if hi < dtstart || hi < lo {
        return out;
    }
    let interval = rule.interval.max(1) as i64;
    let mut seen: i32 = 0;
    // With COUNT we have to walk from the beginning to know the index; without
    // it we jump straight to the window, so long series stay O(window).
    let mut k = if rule.count > 0 {
        0
    } else {
        estimate_bucket(rule, dtstart, lo, interval)
    };

    // Generous guard so a malformed rule can never spin forever.
    let guard = k + 100_000;
    while k < guard {
        let days = bucket_days(rule, dtstart, k, interval);
        if days.is_empty() {
            break;
        }
        if days[0] > hi {
            break;
        }
        for &d in days.iter() {
            if d < dtstart {
                continue;
            }
            if let Some(until) = rule.until {
                if d > until {
                    return out;
                }
            }
            seen += 1;
            if rule.count > 0 && seen > rule.count {
                return out;
            }
            if d >= lo && d <= hi {
                out.push(d);
            }
        }
        k += 1;
    }
    out
}

fn estimate_bucket(rule: &RRule, dtstart: i64, lo: i64, interval: i64) -> i64 {
    if lo <= dtstart {
        return 0;
    }
    let n = match rule.freq {
        Freq::Daily => (lo - dtstart) / interval,
        Freq::Weekly => (lo - date::start_of_week(dtstart)) / (7 * interval),
        Freq::Monthly => {
            let (y1, m1, _) = date::civil_from_days(dtstart);
            let (y2, m2, _) = date::civil_from_days(lo);
            ((y2 * 12 + m2 - 1) - (y1 * 12 + m1 - 1)) / interval
        }
        Freq::Yearly => {
            let (y1, m1, _) = date::civil_from_days(dtstart);
            let (y2, m2, _) = date::civil_from_days(lo);
            ((y2 * 12 + m2 - 1) - (y1 * 12 + m1 - 1)) / (12 * interval)
        }
    };
    (n - 1).max(0)
}

fn bucket_days(rule: &RRule, dtstart: i64, k: i64, interval: i64) -> Vec<i64> {
    match rule.freq {
        Freq::Daily => vec![dtstart + k * interval],
        Freq::Weekly => {
            if rule.byday == 0 {
                vec![dtstart + 7 * interval * k]
            } else {
                let base = date::start_of_week(dtstart) + 7 * interval * k;
                let mut v = Vec::with_capacity(7);
                for b in 0..7 {
                    if rule.byday & (1 << b) != 0 {
                        v.push(base + b as i64);
                    }
                }
                v
            }
        }
        Freq::Monthly | Freq::Yearly => {
            let (y, m, d) = date::civil_from_days(dtstart);
            let step = if rule.freq == Freq::Yearly {
                12 * interval
            } else {
                interval
            };
            let mi = y * 12 + (m - 1) + k * step;
            let ty = mi.div_euclid(12);
            let tm = mi.rem_euclid(12) + 1;
            let dd = d.min(date::days_in_month(ty, tm));
            vec![date::days_from_civil(ty, tm, dd)]
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn d(y: i64, m: i64, day: i64) -> i64 {
        date::days_from_civil(y, m, day)
    }

    #[test]
    fn parses_and_normalises() {
        let r = parse("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE;COUNT=10").unwrap();
        assert_eq!(r.freq, Freq::Weekly);
        assert_eq!(r.interval, 2);
        assert_eq!(r.byday, MON | WED);
        assert_eq!(r.count, 10);
        assert!(parse("").is_none());
        assert!(parse("INTERVAL=3").is_none());
        assert_eq!(
            weekly_spec(1, MON | FRI, 0, Some(d(2027, 3, 1))),
            "FREQ=WEEKLY;INTERVAL=1;BYDAY=MO,FR;UNTIL=20270301"
        );
    }

    #[test]
    fn weekly_byday() {
        let start = d(2026, 12, 14); // Monday
        let rule = parse("FREQ=WEEKLY;BYDAY=MO,WE,FR").unwrap();
        let days = occurrences(&rule, start, d(2026, 12, 1), d(2026, 12, 31));
        assert_eq!(
            days,
            vec![
                d(2026, 12, 14),
                d(2026, 12, 16),
                d(2026, 12, 18),
                d(2026, 12, 21),
                d(2026, 12, 23),
                d(2026, 12, 25),
                d(2026, 12, 28),
                d(2026, 12, 30),
            ]
        );
    }

    #[test]
    fn every_two_weeks_and_count() {
        let start = d(2026, 1, 6); // Tuesday
        let rule = parse("FREQ=WEEKLY;INTERVAL=2").unwrap();
        let days = occurrences(&rule, start, d(2026, 1, 1), d(2026, 2, 28));
        assert_eq!(days.len(), 4);
        assert_eq!(days[0], start);
        assert_eq!(days[1] - days[0], 14);

        let capped = parse("FREQ=WEEKLY;COUNT=3").unwrap();
        let days = occurrences(&capped, start, d(2026, 1, 1), d(2027, 1, 1));
        assert_eq!(days.len(), 3);
        assert_eq!(days[2], start + 14);
    }

    #[test]
    fn until_and_monthly_clamp() {
        let start = d(2026, 1, 31);
        let rule = parse("FREQ=MONTHLY;UNTIL=20260430").unwrap();
        let days = occurrences(&rule, start, d(2026, 1, 1), d(2027, 1, 1));
        assert_eq!(
            days,
            vec![d(2026, 1, 31), d(2026, 2, 28), d(2026, 3, 31), d(2026, 4, 30)]
        );
    }

    #[test]
    fn far_future_window_is_cheap() {
        let start = d(2026, 1, 1);
        let rule = parse("FREQ=DAILY").unwrap();
        let days = occurrences(&rule, start, d(2036, 6, 1), d(2036, 6, 3));
        assert_eq!(days.len(), 3);
        assert_eq!(days[0], d(2036, 6, 1));
    }
}
