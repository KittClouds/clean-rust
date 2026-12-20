//! FFQ-04 addendum: the two residuals FFQ-03 assigned to this work package.
//!
//!   search   R-SEARCH. Duration of `search` at base 200,000, and how long one writer waits when
//!            it starts while a search is running. Reported, with no threshold.
//!   stream   R-STREAM. Heap held by one retained stream, with no pending entries, 9,999 pending
//!            additions, and 9,999 pending tombstones. Reported, with no threshold.
//!
//! Release profile only. The counting allocator is the same design as `ff04_qualification.rs`.
//! That harness is kept unchanged so its recorded hash stays valid.

use incremental_fst::fst::automaton::Automaton;
use incremental_fst::IncrementalFstSet;
use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::HashSet;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

struct Counting;

static LIVE: AtomicUsize = AtomicUsize::new(0);

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let ptr = unsafe { System.alloc(layout) };
        if !ptr.is_null() {
            LIVE.fetch_add(layout.size(), Ordering::Relaxed);
        }
        ptr
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) };
        LIVE.fetch_sub(layout.size(), Ordering::Relaxed);
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

const BASE: usize = 200_000;

/// SplitMix64: a fixed-seed generator, so every run sees the same keys.
struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    fn below(&mut self, bound: u64) -> u64 {
        self.next() % bound
    }
}

/// Lowercase ASCII, 8 to 32 bytes.
fn random_key(rng: &mut Rng) -> Vec<u8> {
    let len = 8 + rng.below(25) as usize;
    (0..len).map(|_| b'a' + rng.below(26) as u8).collect()
}

fn live_mib() -> f64 {
    LIVE.load(Ordering::Relaxed) as f64 / (1024.0 * 1024.0)
}

/// Builds a set holding exactly `BASE` distinct keys in its persisted FST, with an empty buffer.
fn build_base(seed: u64) -> (IncrementalFstSet, Vec<Vec<u8>>) {
    let mut rng = Rng(seed);
    let set = IncrementalFstSet::new(None).unwrap();
    let mut keys: Vec<Vec<u8>> = Vec::with_capacity(BASE);
    let mut seen = HashSet::with_capacity(BASE);
    while keys.len() < BASE {
        let key = random_key(&mut rng);
        if seen.insert(key.clone()) {
            set.insert(&key).unwrap();
            keys.push(key);
        }
    }
    set.force_rebuild().unwrap();
    (set, keys)
}

/// Matches keys that start with a fixed prefix.
#[derive(Clone)]
struct Prefix(Vec<u8>);

impl Automaton for Prefix {
    type State = Option<usize>;

    fn start(&self) -> Option<usize> {
        Some(0)
    }

    fn is_match(&self, state: &Option<usize>) -> bool {
        matches!(state, Some(n) if *n == self.0.len())
    }

    fn can_match(&self, state: &Option<usize>) -> bool {
        state.is_some()
    }

    fn will_always_match(&self, state: &Option<usize>) -> bool {
        self.is_match(state)
    }

    fn accept(&self, state: &Option<usize>, byte: u8) -> Option<usize> {
        match *state {
            Some(n) if n < self.0.len() && self.0[n] == byte => Some(n + 1),
            Some(n) if n == self.0.len() => Some(n),
            _ => None,
        }
    }
}

/// Matches every key, so `search` returns the whole base and the whole buffer.
#[derive(Clone)]
struct Everything;

impl Automaton for Everything {
    type State = ();

    fn start(&self) {}

    fn is_match(&self, _: &()) -> bool {
        true
    }

    fn can_match(&self, _: &()) -> bool {
        true
    }

    fn will_always_match(&self, _: &()) -> bool {
        true
    }

    fn accept(&self, _: &(), _: u8) {}
}

/// Runs `search` on a worker thread and starts one writer while it runs. Returns the search
/// duration, the writer's wait, the number of hits, and whether the writer really overlapped
/// the search.
fn measure_search_with_writer<A>(
    set: &Arc<IncrementalFstSet>,
    aut: A,
    writer_key: &[u8],
) -> (f64, f64, usize, bool)
where
    A: Automaton + Clone + Send + 'static,
{
    let started = Arc::new(AtomicBool::new(false));
    let worker_set = Arc::clone(set);
    let worker_started = Arc::clone(&started);
    let worker = thread::spawn(move || {
        let t = Instant::now();
        worker_started.store(true, Ordering::SeqCst);
        let hits = worker_set.search(aut).unwrap().len();
        (t, Instant::now(), hits)
    });

    while !started.load(Ordering::SeqCst) {
        std::hint::spin_loop();
    }
    thread::sleep(Duration::from_millis(1));

    let writer_start = Instant::now();
    set.insert(writer_key).unwrap();
    let writer_wait = writer_start.elapsed();

    let (search_start, search_end, hits) = worker.join().unwrap();
    let search = search_end.duration_since(search_start);
    let overlapped = writer_start < search_end;
    (
        search.as_secs_f64() * 1e3,
        writer_wait.as_secs_f64() * 1e3,
        hits,
        overlapped,
    )
}

fn mode_search() {
    let (set, _keys) = build_base(1);
    let set = Arc::new(set);
    println!("SEARCH base_len={}", set.len().unwrap());

    // Uncontended writer latency, for comparison. Each insert is a fresh key, so it adds to the
    // buffer exactly as the writers below do.
    let mut solo: Vec<f64> = Vec::new();
    for i in 0..200 {
        let key = format!("solo-{i:05}");
        let t = Instant::now();
        set.insert(key.as_bytes()).unwrap();
        solo.push(t.elapsed().as_secs_f64() * 1e6);
    }
    solo.sort_by(|a, b| a.partial_cmp(b).unwrap());
    println!(
        "SEARCH solo_insert_us p50={:.1} max={:.1} n={}",
        solo[solo.len() / 2],
        solo[solo.len() - 1],
        solo.len()
    );

    for rep in 0..5 {
        let key = format!("writer-everything-{rep}");
        let (search_ms, wait_ms, hits, overlapped) =
            measure_search_with_writer(&set, Everything, key.as_bytes());
        println!(
            "SEARCH everything rep={rep} hits={hits} search_ms={search_ms:.2} writer_wait_ms={wait_ms:.2} overlapped={overlapped}"
        );
    }

    for rep in 0..5 {
        let key = format!("writer-prefix-{rep}");
        let (search_ms, wait_ms, hits, overlapped) =
            measure_search_with_writer(&set, Prefix(b"ab".to_vec()), key.as_bytes());
        println!(
            "SEARCH prefix_ab rep={rep} hits={hits} search_ms={search_ms:.3} writer_wait_ms={wait_ms:.3} overlapped={overlapped}"
        );
    }
}

fn mode_stream() {
    let scenarios: [(&str, usize, usize); 3] = [
        ("empty_buffer", 0, 0),
        ("additions_9999", 9_999, 0),
        ("tombstones_9999", 0, 9_999),
    ];

    for (label, pending_adds, pending_removes) in scenarios {
        let (set, base) = build_base(7);
        let mut rng = Rng(11);

        let rebuilds_before = set.get_metrics().unwrap().num_rebuilds;
        for _ in 0..pending_adds {
            set.insert(random_key(&mut rng)).unwrap();
        }
        for key in base.iter().take(pending_removes) {
            set.remove(key).unwrap();
        }
        let rebuilds_during_setup = set.get_metrics().unwrap().num_rebuilds - rebuilds_before;

        let buffer_entries = {
            let snapshot = set.buffers_snapshot();
            let buffer = snapshot.buffer();
            buffer.len_raw()
        };

        let before = LIVE.load(Ordering::Relaxed);
        let stream = set.stream().unwrap();
        let held = LIVE.load(Ordering::Relaxed).saturating_sub(before);
        drop(stream);

        let per_entry = if buffer_entries == 0 {
            0.0
        } else {
            held as f64 / buffer_entries as f64
        };
        println!(
            "STREAM {label} buffer_entries={buffer_entries} rebuilds_during_setup={rebuilds_during_setup} held_bytes={held} held_mib={:.3} bytes_per_buffer_entry={per_entry:.1} live_mib={:.2}",
            held as f64 / (1024.0 * 1024.0),
            live_mib(),
        );
    }
}

fn main() {
    match std::env::args().nth(1).as_deref() {
        Some("search") => mode_search(),
        Some("stream") => mode_stream(),
        _ => {
            eprintln!("usage: ff04_search_stream search|stream");
            std::process::exit(2);
        }
    }
}
