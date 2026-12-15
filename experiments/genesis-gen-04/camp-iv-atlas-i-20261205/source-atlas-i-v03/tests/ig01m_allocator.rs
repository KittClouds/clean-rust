use std::alloc::{GlobalAlloc, Layout, System};
use std::hint::black_box;
use std::sync::atomic::{AtomicU64, Ordering};

struct CountingSystem;

static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static REALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static FREE_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOCATED_BYTES: AtomicU64 = AtomicU64::new(0);
static FREED_BYTES: AtomicU64 = AtomicU64::new(0);
static LIVE_BYTES: AtomicU64 = AtomicU64::new(0);
static PEAK_LIVE_BYTES: AtomicU64 = AtomicU64::new(0);

#[global_allocator]
static GLOBAL: CountingSystem = CountingSystem;

fn update_peak(live: u64) {
    let mut old = PEAK_LIVE_BYTES.load(Ordering::Relaxed);
    while live > old {
        match PEAK_LIVE_BYTES.compare_exchange_weak(old, live, Ordering::Relaxed, Ordering::Relaxed) {
            Ok(_) => break,
            Err(now) => old = now,
        }
    }
}

unsafe impl GlobalAlloc for CountingSystem {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let ptr = unsafe { System.alloc(layout) };
        if !ptr.is_null() {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOCATED_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
            let live = LIVE_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed) + layout.size() as u64;
            update_peak(live);
        }
        ptr
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        let ptr = unsafe { System.alloc_zeroed(layout) };
        if !ptr.is_null() {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOCATED_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
            let live = LIVE_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed) + layout.size() as u64;
            update_peak(live);
        }
        ptr
    }

    unsafe fn realloc(&self, ptr: *mut u8, old: Layout, new_size: usize) -> *mut u8 {
        let next = unsafe { System.realloc(ptr, old, new_size) };
        if !next.is_null() {
            REALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            if new_size >= old.size() {
                let delta = (new_size - old.size()) as u64;
                ALLOCATED_BYTES.fetch_add(delta, Ordering::Relaxed);
                let live = LIVE_BYTES.fetch_add(delta, Ordering::Relaxed) + delta;
                update_peak(live);
            } else {
                let delta = (old.size() - new_size) as u64;
                FREED_BYTES.fetch_add(delta, Ordering::Relaxed);
                LIVE_BYTES.fetch_sub(delta, Ordering::Relaxed);
            }
        }
        next
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) };
        FREE_CALLS.fetch_add(1, Ordering::Relaxed);
        FREED_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        LIVE_BYTES.fetch_sub(layout.size() as u64, Ordering::Relaxed);
    }
}

#[derive(Clone, Copy)]
struct Snapshot {
    allocs: u64,
    reallocs: u64,
    frees: u64,
    allocated: u64,
    freed: u64,
    live: u64,
    peak: u64,
}

fn snapshot() -> Snapshot {
    Snapshot {
        allocs: ALLOC_CALLS.load(Ordering::Relaxed),
        reallocs: REALLOC_CALLS.load(Ordering::Relaxed),
        frees: FREE_CALLS.load(Ordering::Relaxed),
        allocated: ALLOCATED_BYTES.load(Ordering::Relaxed),
        freed: FREED_BYTES.load(Ordering::Relaxed),
        live: LIVE_BYTES.load(Ordering::Relaxed),
        peak: PEAK_LIVE_BYTES.load(Ordering::Relaxed),
    }
}

#[test]
fn ig01m_allocator_positive_reallocation_free_and_allocation_free_controls() {
    let no_alloc_before = snapshot();
    let value = black_box(19_u64.wrapping_mul(23).wrapping_add(5));
    let no_alloc_after = snapshot();
    assert_eq!(value, 442);
    assert_eq!(no_alloc_after.allocs - no_alloc_before.allocs, 0);
    assert_eq!(no_alloc_after.reallocs - no_alloc_before.reallocs, 0);
    assert_eq!(no_alloc_after.frees - no_alloc_before.frees, 0);
    assert_eq!(no_alloc_after.live, no_alloc_before.live);

    let old_layout = Layout::from_size_align(64, 8).unwrap();
    let new_layout = Layout::from_size_align(256, 8).unwrap();
    let before_alloc = snapshot();
    let ptr = unsafe { std::alloc::alloc(old_layout) };
    assert!(!ptr.is_null());
    let after_alloc = snapshot();
    assert_eq!(after_alloc.allocs - before_alloc.allocs, 1);
    assert_eq!(after_alloc.allocated - before_alloc.allocated, 64);
    assert_eq!(after_alloc.live - before_alloc.live, 64);

    let ptr = unsafe { std::alloc::realloc(ptr, old_layout, new_layout.size()) };
    assert!(!ptr.is_null());
    let after_realloc = snapshot();
    assert_eq!(after_realloc.reallocs - after_alloc.reallocs, 1);
    assert_eq!(after_realloc.allocated - after_alloc.allocated, 192);
    assert_eq!(after_realloc.live - before_alloc.live, 256);
    assert!(after_realloc.peak >= after_realloc.live);

    unsafe { std::alloc::dealloc(ptr, new_layout) };
    let after_free = snapshot();
    assert_eq!(after_free.frees - after_realloc.frees, 1);
    assert_eq!(after_free.freed - after_realloc.freed, 256);
    assert_eq!(after_free.live, before_alloc.live);
}
