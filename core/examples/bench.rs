//! Throughput probe: build a store with a realistic amount of data, then time
//! loads and the queries the UI actually issues.
//!
//!     cargo run --release --example bench

use std::time::Instant;

use cal_core::date;
use cal_core::model::Course;
use cal_core::{Event, Store};

fn main() {
    let dir = std::env::temp_dir().join("chalk_bench");
    let _ = std::fs::remove_dir_all(&dir);
    let mut store = Store::open(&dir);

    const N: i64 = 20_000;
    let base = date::days_from_civil(2026, 1, 1);
    let t0 = Instant::now();
    for i in 0..N {
        store
            .events
            .push(Event {
                uid: format!("e{i}"),
                start_day: base + (i % 3650),
                start_min: 480 + (i % 600) as i32,
                end_day: base + (i % 3650),
                end_min: 480 + (i % 600) as i32 + 45,
                title: format!("Event {i}"),
                location: "Room 12".into(),
                ..Default::default()
            });
    }
    for i in 0..120 {
        let _ = store.upsert_course(Course {
            title: format!("Subject {i}"),
            day: (i % 5) as i32 + 1,
            period: (i % 6) as i32,
            ..Default::default()
        });
    }
    store.reindex();
    let build = t0.elapsed();
    store.save().unwrap();

    let t1 = Instant::now();
    let reopened = Store::open(&dir);
    let load = t1.elapsed();
    assert_eq!(reopened.events.len(), N as usize);

    let t2 = Instant::now();
    let mut n = 0usize;
    for i in 0..10_000 {
        n += reopened.items_for_day(base + (i % 3650)).len();
    }
    let day_q = t2.elapsed();

    let t3 = Instant::now();
    let mut bytes = 0usize;
    for i in 0..1_000 {
        bytes += reopened.range_json(base + (i * 30) % 3650, base + (i * 30) % 3650 + 41).len();
    }
    let month_q = t3.elapsed();

    let t4 = Instant::now();
    let mut total = 0usize;
    for _ in 0..200 {
        total += reopened.state_json().len();
    }
    let state_q = t4.elapsed();

    println!("events              {N}");
    println!("build               {:.1} ms", build.as_secs_f64() * 1e3);
    println!("save + cold load    {:?}", load);
    println!(
        "day query x10k      {:?}  ({:.2} us each, {n} items)",
        day_q,
        day_q.as_secs_f64() * 1e6 / 10_000.0
    );
    println!(
        "month query x1k     {:?}  ({:.0} us each, {:.0} KB of JSON)",
        month_q,
        month_q.as_secs_f64() * 1e6 / 1_000.0,
        bytes as f64 / 1_000.0 / 1024.0
    );
    println!(
        "state snapshot x200 {:?}  ({:.2} ms each, {:.0} KB)",
        state_q,
        state_q.as_secs_f64() * 1e3 / 200.0,
        total as f64 / 200.0 / 1024.0
    );

    let _ = std::fs::remove_dir_all(&dir);
}
