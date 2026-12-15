use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicU64, Ordering};

static LIVE_BYTES: AtomicU64 = AtomicU64::new(0);
static PEAK_LIVE_BYTES: AtomicU64 = AtomicU64::new(0);
static CUMULATIVE_BYTES: AtomicU64 = AtomicU64::new(0);
static ALLOCATION_COUNT: AtomicU64 = AtomicU64::new(0);
static DEALLOCATION_COUNT: AtomicU64 = AtomicU64::new(0);

pub struct CountingSystem;

#[global_allocator]
static GLOBAL: CountingSystem = CountingSystem;

unsafe impl GlobalAlloc for CountingSystem {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        // SAFETY: forwarding the caller's valid layout to the system allocator.
        let pointer = unsafe { System.alloc(layout) };
        if !pointer.is_null() {
            record_alloc(layout.size());
        }
        pointer
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        // SAFETY: forwarding the caller's valid layout to the system allocator.
        let pointer = unsafe { System.alloc_zeroed(layout) };
        if !pointer.is_null() {
            record_alloc(layout.size());
        }
        pointer
    }

    unsafe fn dealloc(&self, pointer: *mut u8, layout: Layout) {
        DEALLOCATION_COUNT.fetch_add(1, Ordering::Relaxed);
        LIVE_BYTES.fetch_sub(layout.size() as u64, Ordering::Relaxed);
        // SAFETY: pointer and layout are forwarded unchanged from GlobalAlloc's contract.
        unsafe { System.dealloc(pointer, layout) };
    }

    unsafe fn realloc(&self, pointer: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        // SAFETY: pointer and old layout are forwarded unchanged from GlobalAlloc's contract.
        let replacement = unsafe { System.realloc(pointer, layout, new_size) };
        if !replacement.is_null() {
            let old_size = layout.size() as u64;
            let new_size = new_size as u64;
            if new_size >= old_size {
                record_alloc((new_size - old_size) as usize);
            } else {
                LIVE_BYTES.fetch_sub(old_size - new_size, Ordering::Relaxed);
                DEALLOCATION_COUNT.fetch_add(1, Ordering::Relaxed);
            }
        }
        replacement
    }
}

fn record_alloc(bytes: usize) {
    let bytes = bytes as u64;
    ALLOCATION_COUNT.fetch_add(1, Ordering::Relaxed);
    CUMULATIVE_BYTES.fetch_add(bytes, Ordering::Relaxed);
    let live = LIVE_BYTES
        .fetch_add(bytes, Ordering::Relaxed)
        .saturating_add(bytes);
    PEAK_LIVE_BYTES.fetch_max(live, Ordering::Relaxed);
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct AllocationSnapshot {
    pub requested_live_bytes: u64,
    pub peak_requested_live_bytes: u64,
    pub cumulative_requested_bytes: u64,
    pub allocation_calls: u64,
    pub deallocation_calls: u64,
}

pub fn snapshot() -> AllocationSnapshot {
    AllocationSnapshot {
        requested_live_bytes: LIVE_BYTES.load(Ordering::Relaxed),
        peak_requested_live_bytes: PEAK_LIVE_BYTES.load(Ordering::Relaxed),
        cumulative_requested_bytes: CUMULATIVE_BYTES.load(Ordering::Relaxed),
        allocation_calls: ALLOCATION_COUNT.load(Ordering::Relaxed),
        deallocation_calls: DEALLOCATION_COUNT.load(Ordering::Relaxed),
    }
}

/// Reset cumulative and peak counters between isolated probe phases.
/// Call only when the measured process is otherwise quiescent.
pub fn reset_phase_counters() {
    let live = LIVE_BYTES.load(Ordering::Relaxed);
    PEAK_LIVE_BYTES.store(live, Ordering::Relaxed);
    CUMULATIVE_BYTES.store(0, Ordering::Relaxed);
    ALLOCATION_COUNT.store(0, Ordering::Relaxed);
    DEALLOCATION_COUNT.store(0, Ordering::Relaxed);
}
