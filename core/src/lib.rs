//! Chalk core: calendar + school timetable engine.
//!
//! The crate is dependency free on purpose: it loads, queries and expands
//! recurrences in microseconds, and links into the SwiftUI app as a static
//! library through `api.rs`.

pub mod api;
pub mod date;
pub mod json;
pub mod model;
pub mod rrule;
pub mod store;

pub use model::{Course, Event, Item, Period, School};
pub use store::Store;

/// Version of the on-disk format understood by this build.
pub const FORMAT: &str = "CAL1";
