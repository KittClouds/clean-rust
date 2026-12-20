use kammi_hybrid_runtime::generation::GenerationStore;
use serde_json::json;
use std::alloc::{GlobalAlloc, Layout, System};
use std::fs;
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

struct CountingSystem;

static LIVE_BYTES: AtomicU64 = AtomicU64::new(0);
static PEAK_BYTES: AtomicU64 = AtomicU64::new(0);
static ALLOCATED_BYTES: AtomicU64 = AtomicU64::new(0);
static FREED_BYTES: AtomicU64 = AtomicU64::new(0);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static FREE_CALLS: AtomicU64 = AtomicU64::new(0);
static REALLOC_CALLS: AtomicU64 = AtomicU64::new(0);

#[global_allocator]
static ALLOCATOR: CountingSystem = CountingSystem;

fn add_live(bytes: u64) {
    ALLOCATED_BYTES.fetch_add(bytes, Ordering::Relaxed);
    let live = LIVE_BYTES.fetch_add(bytes, Ordering::Relaxed) + bytes;
    let mut peak = PEAK_BYTES.load(Ordering::Relaxed);
    while live > peak {
        match PEAK_BYTES.compare_exchange_weak(peak, live, Ordering::Relaxed, Ordering::Relaxed) {
            Ok(_) => break,
            Err(observed) => peak = observed,
        }
    }
}

fn remove_live(bytes: u64) {
    FREED_BYTES.fetch_add(bytes, Ordering::Relaxed);
    LIVE_BYTES.fetch_sub(bytes, Ordering::Relaxed);
}

unsafe impl GlobalAlloc for CountingSystem {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let ptr = System.alloc(layout);
        if !ptr.is_null() {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            add_live(layout.size() as u64);
        }
        ptr
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        let ptr = System.alloc_zeroed(layout);
        if !ptr.is_null() {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            add_live(layout.size() as u64);
        }
        ptr
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        FREE_CALLS.fetch_add(1, Ordering::Relaxed);
        remove_live(layout.size() as u64);
        System.dealloc(ptr, layout);
    }

    unsafe fn realloc(&self, ptr: *mut u8, old: Layout, new_size: usize) -> *mut u8 {
        let result = System.realloc(ptr, old, new_size);
        if !result.is_null() {
            REALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            match new_size.cmp(&old.size()) {
                std::cmp::Ordering::Greater => {
                    add_live((new_size - old.size()) as u64);
                }
                std::cmp::Ordering::Less => {
                    remove_live((old.size() - new_size) as u64);
                }
                std::cmp::Ordering::Equal => {}
            }
        }
        result
    }
}

fn phase(path: &Path, name: &str) {
    let elapsed_ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    let _ = fs::write(path, format!("{elapsed_ms}\t{name}"));
}

fn metrics() -> serde_json::Value {
    json!({
        "live_requested_bytes": LIVE_BYTES.load(Ordering::Relaxed),
        "peak_requested_bytes": PEAK_BYTES.load(Ordering::Relaxed),
        "allocated_requested_bytes": ALLOCATED_BYTES.load(Ordering::Relaxed),
        "freed_requested_bytes": FREED_BYTES.load(Ordering::Relaxed),
        "alloc_calls": ALLOC_CALLS.load(Ordering::Relaxed),
        "free_calls": FREE_CALLS.load(Ordering::Relaxed),
        "realloc_calls": REALLOC_CALLS.load(Ordering::Relaxed),
    })
}

fn main() -> anyhow::Result<()> {
    let mut args = std::env::args().skip(1);
    let store_dir = args
        .next()
        .ok_or_else(|| anyhow::anyhow!("missing store directory"))?;
    let generation_id = args
        .next()
        .ok_or_else(|| anyhow::anyhow!("missing generation id"))?;
    let marker = args
        .next()
        .ok_or_else(|| anyhow::anyhow!("missing phase marker path"))?;
    let marker = Path::new(&marker);

    std::thread::sleep(Duration::from_millis(500));
    let baseline_live = LIVE_BYTES.load(Ordering::Relaxed);
    PEAK_BYTES.store(baseline_live, Ordering::Relaxed);
    ALLOCATED_BYTES.store(0, Ordering::Relaxed);
    FREED_BYTES.store(0, Ordering::Relaxed);
    ALLOC_CALLS.store(0, Ordering::Relaxed);
    FREE_CALLS.store(0, Ordering::Relaxed);
    REALLOC_CALLS.store(0, Ordering::Relaxed);
    phase(marker, "before_open");

    let started = Instant::now();
    phase(marker, "open_generation");
    let loaded = GenerationStore::new(store_dir).open_generation(&generation_id)?;
    let open_ms = started.elapsed().as_secs_f64() * 1000.0;
    let open_timings = loaded.open_timings.clone();
    let after_open = metrics();
    phase(marker, "generation_held");
    std::thread::sleep(Duration::from_secs(2));
    phase(marker, "generation_drop");
    drop(loaded);
    let after_drop = metrics();
    phase(marker, "generation_dropped");
    std::thread::sleep(Duration::from_secs(3));

    let report = json!({
        "schema": "kammi-stage0-open-generation-allocation/v1",
        "generation_id": generation_id,
        "open_ms": open_ms,
        "open_timings": open_timings,
        "baseline_live_requested_bytes": baseline_live,
        "after_open": after_open,
        "after_drop": after_drop,
        "method_limit": "Counts requested Rust global-allocator bytes only; excludes allocator metadata, native allocations and OS page residency."
    });
    println!("{}", serde_json::to_string(&report)?);
    phase(marker, "complete");
    Ok(())
}
