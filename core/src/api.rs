//! The C ABI the SwiftUI app talks to.
//!
//! Every function returns a heap `char *` JSON payload that the caller must
//! hand back to `cal_free`. Mutations return the whole (small) state so the
//! app can re-render from one source of truth.

use std::ffi::{c_char, CStr, CString};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Instant;

use crate::date;
use crate::model::{Course, Event, Period};
use crate::store::Store;

static STORE: OnceLock<Mutex<Store>> = OnceLock::new();
static LOAD_NS: AtomicU64 = AtomicU64::new(0);
static QUERY_NS: AtomicU64 = AtomicU64::new(0);

#[repr(C)]
pub struct CalEventInput {
    pub uid: *const c_char,
    pub start_day: i64,
    pub start_min: i32,
    pub end_day: i64,
    pub end_min: i32,
    pub kind: i32,
    pub color: i32,
    pub rrule: *const c_char,
    pub title: *const c_char,
    pub notes: *const c_char,
    pub location: *const c_char,
}

#[repr(C)]
pub struct CalCourseInput {
    pub id: *const c_char,
    pub day: i32,
    pub period: i32,
    pub week: i32,
    pub color: i32,
    pub title: *const c_char,
    pub teacher: *const c_char,
    pub room: *const c_char,
}

fn read_str(p: *const c_char) -> String {
    if p.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()
}

fn out(s: String) -> *mut c_char {
    let clean = if s.contains('\0') {
        s.replace('\0', "")
    } else {
        s
    };
    match CString::new(clean) {
        Ok(c) => c.into_raw(),
        Err(_) => CString::new("{\"ok\":false}").unwrap().into_raw(),
    }
}

fn err(msg: &str) -> *mut c_char {
    let mut escaped = String::from("{\"ok\":false,\"error\":\"");
    for c in msg.chars() {
        match c {
            '"' => escaped.push_str("\\\""),
            '\\' => escaped.push_str("\\\\"),
            '\n' => escaped.push_str(" "),
            c => escaped.push(c),
        }
    }
    escaped.push_str("\"}");
    out(escaped)
}

fn store() -> Option<std::sync::MutexGuard<'static, Store>> {
    STORE.get().and_then(|m| m.lock().ok())
}

fn default_dir() -> String {
    match std::env::var("HOME") {
        Ok(home) => format!("{home}/Library/Application Support/Chalk"),
        Err(_) => std::env::temp_dir().join("Chalk").to_string_lossy().into_owned(),
    }
}

fn timed<T>(f: impl FnOnce() -> T) -> T {
    let t0 = Instant::now();
    let value = f();
    QUERY_NS.store(t0.elapsed().as_nanos() as u64, Ordering::Relaxed);
    value
}

/// Opens the store and returns the full state. `dir` may be NULL for the
/// default Application Support location.
#[no_mangle]
pub extern "C" fn cal_init(dir: *const c_char) -> *mut c_char {
    let path = if dir.is_null() {
        default_dir()
    } else {
        let s = read_str(dir);
        if s.is_empty() {
            default_dir()
        } else {
            s
        }
    };
    let t0 = Instant::now();
    let opened = Store::open(path);
    LOAD_NS.store(t0.elapsed().as_nanos() as u64, Ordering::Relaxed);
    let payload = opened.state_json();
    // Re-opening simply swaps the live store, so repeated calls are safe.
    match STORE.get() {
        Some(existing) => {
            if let Ok(mut guard) = existing.lock() {
                *guard = opened;
            }
        }
        None => {
            let _ = STORE.set(Mutex::new(opened));
        }
    }
    out(payload)
}

#[no_mangle]
pub extern "C" fn cal_state() -> *mut c_char {
    match store() {
        Some(s) => out(s.state_json()),
        None => err("core not initialised"),
    }
}

#[no_mangle]
pub extern "C" fn cal_day(day: i64) -> *mut c_char {
    match store() {
        Some(s) => out(timed(|| s.day_json(day))),
        None => err("core not initialised"),
    }
}

#[no_mangle]
pub extern "C" fn cal_range(from: i64, to: i64) -> *mut c_char {
    match store() {
        Some(s) => out(timed(|| s.range_json(from, to))),
        None => err("core not initialised"),
    }
}

#[no_mangle]
pub extern "C" fn cal_month_grid(year: i64, month: i64) -> *mut c_char {
    match store() {
        Some(s) => out(timed(|| s.month_grid_json(year, month))),
        None => err("core not initialised"),
    }
}

#[no_mangle]
pub extern "C" fn cal_now(day: i64, minute: i32) -> *mut c_char {
    match store() {
        Some(s) => out(timed(|| s.now_json(day, minute))),
        None => err("core not initialised"),
    }
}

#[no_mangle]
pub extern "C" fn cal_add_event(input: *const CalEventInput) -> *mut c_char {
    if input.is_null() {
        return err("null event");
    }
    let input = unsafe { &*input };
    let ev = Event {
        uid: read_str(input.uid),
        start_day: input.start_day,
        start_min: input.start_min,
        end_day: input.end_day,
        end_min: input.end_min,
        kind: input.kind,
        color: input.color,
        rrule: read_str(input.rrule),
        title: read_str(input.title),
        notes: read_str(input.notes),
        location: read_str(input.location),
    };
    match store() {
        Some(mut s) => match s.upsert_event(ev) {
            Ok(()) => out(s.state_json()),
            Err(e) => err(&e),
        },
        None => err("core not initialised"),
    }
}

#[no_mangle]
pub extern "C" fn cal_delete_event(uid: *const c_char) -> *mut c_char {
    let uid = read_str(uid);
    match store() {
        Some(mut s) => match s.delete_event(&uid) {
            Ok(_) => out(s.state_json()),
            Err(e) => err(&e),
        },
        None => err("core not initialised"),
    }
}

#[no_mangle]
pub extern "C" fn cal_add_course(input: *const CalCourseInput) -> *mut c_char {
    if input.is_null() {
        return err("null course");
    }
    let input = unsafe { &*input };
    let c = Course {
        id: read_str(input.id),
        day: input.day,
        period: input.period,
        week: input.week,
        color: input.color,
        title: read_str(input.title),
        teacher: read_str(input.teacher),
        room: read_str(input.room),
    };
    match store() {
        Some(mut s) => match s.upsert_course(c) {
            Ok(()) => out(s.state_json()),
            Err(e) => err(&e),
        },
        None => err("core not initialised"),
    }
}

#[no_mangle]
pub extern "C" fn cal_delete_course(id: *const c_char) -> *mut c_char {
    let id = read_str(id);
    match store() {
        Some(mut s) => match s.delete_course(&id) {
            Ok(_) => out(s.state_json()),
            Err(e) => err(&e),
        },
        None => err("core not initialised"),
    }
}

/// `periods_tsv` is one `name\tstart\tend` row per line; NULL or empty keeps
/// the existing bell schedule.
#[no_mangle]
pub extern "C" fn cal_set_school(
    cycle_weeks: i32,
    term_start: i64,
    periods_tsv: *const c_char,
) -> *mut c_char {
    let raw = read_str(periods_tsv);
    let mut periods = Vec::new();
    for line in raw.lines() {
        let f: Vec<&str> = line.split('\t').collect();
        if f.len() < 3 {
            continue;
        }
        if let (Ok(start), Ok(end)) = (f[1].parse::<i32>(), f[2].parse::<i32>()) {
            periods.push(Period {
                name: if f[0].trim().is_empty() {
                    format!("P{}", periods.len() + 1)
                } else {
                    f[0].to_string()
                },
                start: start.clamp(0, 1439),
                end: end.clamp(0, 1440),
            });
        }
    }
    match store() {
        Some(mut s) => match s.set_school(cycle_weeks, term_start, periods) {
            Ok(()) => out(s.state_json()),
            Err(e) => err(&e),
        },
        None => err("core not initialised"),
    }
}

/// Diagnostics for the app's "About" panel and for benchmarks.
#[no_mangle]
pub extern "C" fn cal_perf() -> *mut c_char {
    let stats = match store() {
        Some(s) => s.stats_json(),
        None => "{}".to_string(),
    };
    let mut payload = stats;
    payload.pop(); // trailing '}'
    payload.push_str(&format!(
        ",\"loadMicros\":{},\"lastQueryMicros\":{}}}",
        LOAD_NS.load(Ordering::Relaxed) / 1000,
        QUERY_NS.load(Ordering::Relaxed) / 1000
    ));
    out(payload)
}

/// Does the arithmetic the UI needs, so Swift never touches date math.
#[no_mangle]
pub extern "C" fn cal_today_hint() -> *mut c_char {
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default();
    let secs = now.as_secs() as i64;
    let day = secs.div_euclid(86_400);
    let (y, m, d) = date::civil_from_days(day);
    out(format!(
        "{{\"epochDay\":{day},\"d\":{d},\"m\":{m},\"y\":{y},\"weekday\":{}}}",
        date::weekday_mon0(day) + 1
    ))
}

#[no_mangle]
pub extern "C" fn cal_free(p: *mut c_char) {
    if !p.is_null() {
        unsafe {
            drop(CString::from_raw(p));
        }
    }
}
