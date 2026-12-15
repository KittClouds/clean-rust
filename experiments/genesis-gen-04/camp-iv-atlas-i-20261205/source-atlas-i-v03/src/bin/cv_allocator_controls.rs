use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);
static DEALLOC_CALLS: AtomicU64 = AtomicU64::new(0);

struct Counting;

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let pointer = System.alloc(layout);
        if !pointer.is_null() {
            ALLOC_CALLS.fetch_add(1, Relaxed);
            ALLOC_BYTES.fetch_add(layout.size() as u64, Relaxed);
        }
        pointer
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        let pointer = System.alloc_zeroed(layout);
        if !pointer.is_null() {
            ALLOC_CALLS.fetch_add(1, Relaxed);
            ALLOC_BYTES.fetch_add(layout.size() as u64, Relaxed);
        }
        pointer
    }

    unsafe fn realloc(&self, pointer: *mut u8, old: Layout, new_size: usize) -> *mut u8 {
        let result = System.realloc(pointer, old, new_size);
        if !result.is_null() {
            ALLOC_CALLS.fetch_add(1, Relaxed);
            ALLOC_BYTES.fetch_add(new_size as u64, Relaxed);
        }
        result
    }

    unsafe fn dealloc(&self, pointer: *mut u8, layout: Layout) {
        DEALLOC_CALLS.fetch_add(1, Relaxed);
        System.dealloc(pointer, layout);
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

#[derive(Clone, Copy)]
struct Snapshot {
    calls: u64,
    bytes: u64,
    deallocs: u64,
}

fn snapshot() -> Snapshot {
    Snapshot {
        calls: ALLOC_CALLS.load(Relaxed),
        bytes: ALLOC_BYTES.load(Relaxed),
        deallocs: DEALLOC_CALLS.load(Relaxed),
    }
}

fn delta(before: Snapshot, after: Snapshot) -> Snapshot {
    Snapshot {
        calls: after.calls - before.calls,
        bytes: after.bytes - before.bytes,
        deallocs: after.deallocs - before.deallocs,
    }
}

fn allocation_free_control() -> u64 {
    let mut values = [0_u64; 64];
    for (index, value) in values.iter_mut().enumerate() {
        *value = (index as u64).wrapping_mul(0x9e37_79b9);
    }
    std::hint::black_box(values).iter().fold(0_u64, |sum, value| sum ^ value)
}

fn allocation_positive_control() -> (usize, u64) {
    let mut values = Vec::with_capacity(257);
    values.extend(0_u64..257);
    let capacity = values.capacity();
    let checksum = values.iter().copied().fold(0_u64, u64::wrapping_add);
    std::hint::black_box(values.as_ptr());
    std::hint::black_box(&values);
    (capacity, checksum)
}

fn main() {
    let free_before = snapshot();
    let free_checksum = allocation_free_control();
    let free_after = snapshot();
    let free = delta(free_before, free_after);

    let positive_before = snapshot();
    let (capacity, positive_checksum) = allocation_positive_control();
    let positive_after = snapshot();
    let positive = delta(positive_before, positive_after);

    println!(
        "{{\"schema\":\"genesis.convergence.allocator-controls/v1\",\
         \"allocation_free\":{{\"alloc_calls\":{},\"requested_bytes\":{},\"dealloc_calls\":{},\"checksum\":{}}},\
         \"allocation_positive\":{{\"alloc_calls\":{},\"requested_bytes\":{},\"dealloc_calls\":{},\"capacity\":{},\"checksum\":{}}}}}",
        free.calls,
        free.bytes,
        free.deallocs,
        free_checksum,
        positive.calls,
        positive.bytes,
        positive.deallocs,
        capacity,
        positive_checksum
    );

    assert_eq!(free.calls, 0, "fixed-array control unexpectedly allocated");
    assert_eq!(free.bytes, 0, "fixed-array control requested heap bytes");
    assert!(positive.calls >= 1, "Vec control did not trigger an allocation");
    assert!(positive.bytes >= 257 * std::mem::size_of::<u64>() as u64);
    assert!(positive.deallocs >= 1, "Vec control did not release its allocation");
}
