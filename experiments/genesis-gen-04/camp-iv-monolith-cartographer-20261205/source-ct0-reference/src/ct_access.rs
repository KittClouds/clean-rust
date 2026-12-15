//! CT-01 diagnostic-only description of native document-identifier traversal.
//! This module is excluded from clean timing builds.

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};

use serde_json::{json, Value};

#[derive(Clone, Copy)]
struct Event {
    query: u64,
    channel: u8,
    term: u32,
    list_len: usize,
    universe: usize,
}

static QUERY: AtomicU64 = AtomicU64::new(0);
static EVENTS: OnceLock<Mutex<Vec<Event>>> = OnceLock::new();

fn events() -> &'static Mutex<Vec<Event>> {
    EVENTS.get_or_init(|| Mutex::new(Vec::with_capacity(4096)))
}

pub fn reset() {
    QUERY.store(0, Ordering::Relaxed);
    events().lock().expect("CT access mutex poisoned").clear();
}

pub fn begin_query(query: u64) {
    QUERY.store(query, Ordering::Relaxed);
}

pub fn record_list(channel: u8, term: u32, list_len: usize, universe: usize) {
    events().lock().expect("CT access mutex poisoned").push(Event {
        query: QUERY.load(Ordering::Relaxed),
        channel,
        term,
        list_len,
        universe,
    });
}

pub fn snapshot() -> Value {
    let events = events().lock().expect("CT access mutex poisoned");
    let rows: Vec<Value> = events
        .iter()
        .map(|event| {
            json!({
                "query": event.query,
                "channel": event.channel,
                "term": event.term,
                "list_len": event.list_len,
                "universe": event.universe,
                "operation": "full_ordered_scan",
                "identifiers_visited": event.list_len,
            })
        })
        .collect();
    json!({
        "schema": "genesis.cartographer.native-id-access/v1",
        "native_select_calls": 0,
        "native_seek_calls": 0,
        "native_membership_calls": 0,
        "list_openings": rows.len(),
        "events": rows,
    })
}
