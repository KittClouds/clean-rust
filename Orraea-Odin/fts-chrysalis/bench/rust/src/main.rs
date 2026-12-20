use incremental_fst::fst::automaton::Automaton;
use incremental_fst::{FstConfigOptions, IncrementalFstMap, IncrementalFstSet};
use std::time::Instant;

const N: usize = 50_000;
const SCALE_N: usize = 200_000;

struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }
}

#[derive(Clone)]
struct Prefix(Vec<u8>);

impl Automaton for Prefix {
    type State = usize;

    fn start(&self) -> usize {
        0
    }

    fn is_match(&self, state: &usize) -> bool {
        *state == self.0.len()
    }

    fn can_match(&self, state: &usize) -> bool {
        *state != usize::MAX
    }

    fn will_always_match(&self, state: &usize) -> bool {
        *state == self.0.len()
    }

    fn accept(&self, state: &usize, byte: u8) -> usize {
        if *state == usize::MAX || *state == self.0.len() {
            return *state;
        }
        if self.0[*state] == byte {
            *state + 1
        } else {
            usize::MAX
        }
    }
}

#[derive(Clone)]
struct ContainsByte(u8);

impl Automaton for ContainsByte {
    type State = bool;

    fn start(&self) -> bool {
        false
    }

    fn is_match(&self, state: &bool) -> bool {
        *state
    }

    fn can_match(&self, _: &bool) -> bool {
        true
    }

    fn will_always_match(&self, state: &bool) -> bool {
        *state
    }

    fn accept(&self, state: &bool, byte: u8) -> bool {
        *state || byte == self.0
    }
}

#[derive(Clone)]
struct MatchAll;

impl Automaton for MatchAll {
    type State = ();
    fn start(&self) {}
    fn is_match(&self, _: &()) -> bool { true }
    fn can_match(&self, _: &()) -> bool { true }
    fn will_always_match(&self, _: &()) -> bool { true }
    fn accept(&self, _: &(), _: u8) {}
}

#[derive(Clone)]
struct MatchNone;

impl Automaton for MatchNone {
    type State = ();
    fn start(&self) {}
    fn is_match(&self, _: &()) -> bool { false }
    fn can_match(&self, _: &()) -> bool { false }
    fn will_always_match(&self, _: &()) -> bool { false }
    fn accept(&self, _: &(), _: u8) {}
}

fn key_pool(count: usize) -> Vec<[u8; 8]> {
    (0..count)
        .map(|id| {
            let mut key = [0u8; 8];
            key.copy_from_slice(&(id as u64).to_le_bytes());
            key
        })
        .collect()
}

fn base_set(keys: &[[u8; 8]]) -> IncrementalFstSet {
    let set = IncrementalFstSet::new(Some(FstConfigOptions::new())).unwrap();
    for key in keys {
        set.insert(key.as_slice()).unwrap();
    }
    set.force_rebuild().unwrap();
    set
}

fn base_map(keys: &[[u8; 8]]) -> IncrementalFstMap {
    let map = IncrementalFstMap::new(Some(FstConfigOptions::new())).unwrap();
    for (id, key) in keys.iter().enumerate() {
        map.insert(key.as_slice(), id as u64 * 3 + 7).unwrap();
    }
    map.force_rebuild().unwrap();
    map
}

fn emit(
    scenario: &str,
    elapsed_ns: u128,
    count: usize,
    checksum: u64,
    len: usize,
    rebuilds: usize,
    base_bytes: usize,
) {
    println!(
        "engine=rust scenario={scenario} elapsed_ns={elapsed_ns} count={count} checksum={checksum} final_len={len} rebuilds={rebuilds} base_bytes={base_bytes}"
    );
}

fn run_build() {
    let keys = key_pool(N);
    let set = IncrementalFstSet::new(Some(FstConfigOptions::new())).unwrap();
    let started = Instant::now();
    for key in &keys {
        set.insert(key.as_slice()).unwrap();
    }
    set.force_rebuild().unwrap();
    let elapsed = started.elapsed().as_nanos();
    let metrics = set.get_metrics().unwrap();
    emit("build", elapsed, N, 0, set.len().unwrap(), metrics.num_rebuilds, set.persisted_fst_as_bytes().len());
}

fn run_lookup() {
    let keys = key_pool(N * 2);
    let set = base_set(&keys[..N]);
    let mut rng = Rng(0x9E37_79B9_7F4A_7C15);
    let started = Instant::now();
    let mut hits = 0u64;
    for _ in 0..500_000 {
        hits += u64::from(set.contains(&keys[(rng.next() as usize) % keys.len()]).unwrap());
    }
    let elapsed = started.elapsed().as_nanos();
    let metrics = set.get_metrics().unwrap();
    emit("lookup", elapsed, 500_000, hits, set.len().unwrap(), metrics.num_rebuilds, set.persisted_fst_as_bytes().len());
}

fn run_mixed() {
    let keys = key_pool(25_000);
    let set = IncrementalFstSet::new(Some(FstConfigOptions::new())).unwrap();
    let mut rng = Rng(0xD1B5_4A32_D192_ED03);
    let started = Instant::now();
    let mut hits = 0u64;
    for _ in 0..100_000 {
        let key = &keys[(rng.next() as usize) % keys.len()];
        match rng.next() % 10 {
            0..=3 => {
                set.insert(key.as_slice()).unwrap();
            }
            4..=7 => {
                set.remove(key.as_slice()).unwrap();
            }
            _ => hits += u64::from(set.contains(key.as_slice()).unwrap()),
        }
    }
    let elapsed = started.elapsed().as_nanos();
    let metrics = set.get_metrics().unwrap();
    emit("mixed", elapsed, 100_000, hits, set.len().unwrap(), metrics.num_rebuilds, set.persisted_fst_as_bytes().len());
}

fn run_map_mixed() {
    let keys = key_pool(N);
    let map = base_map(&keys);
    let mut rng = Rng(0xE703_7ED1_A0B4_28DB);
    let mut hits = 0usize;
    let mut checksum = 0u64;
    let started = Instant::now();
    for _ in 0..100_000 {
        let key = &keys[(rng.next() as usize) % keys.len()];
        match rng.next() % 10 {
            0..=3 => { map.insert(key.as_slice(), rng.next()).unwrap(); }
            4..=7 => { map.remove(key.as_slice()).unwrap(); }
            _ => {
                if let Some(value) = map.get(key.as_slice()).unwrap() {
                    hits += 1;
                    checksum = checksum.wrapping_add(value);
                }
            }
        }
    }
    let elapsed = started.elapsed().as_nanos();
    let metrics = map.get_metrics().unwrap();
    emit("map_mixed", elapsed, hits, checksum, map.len().unwrap(), metrics.num_rebuilds, map.persisted_fst_as_bytes().len());
}

fn run_map() {
    let keys = key_pool(N);
    let map = base_map(&keys);
    let mut rng = Rng(0xA076_1D64_78BD_642F);
    let started = Instant::now();
    let mut checksum = 0u64;
    for _ in 0..500_000 {
        let key = &keys[(rng.next() as usize) % keys.len()];
        if let Some(value) = map.get(key.as_slice()).unwrap() {
            checksum = checksum.wrapping_add(value);
        }
    }
    let elapsed = started.elapsed().as_nanos();
    let metrics = map.get_metrics().unwrap();
    emit("map_lookup", elapsed, 500_000, checksum, map.len().unwrap(), metrics.num_rebuilds, map.persisted_fst_as_bytes().len());
}

fn run_prefix() {
    let keys = key_pool(N);
    let set = base_set(&keys);
    let prefix = Prefix(vec![0]);
    let started = Instant::now();
    let mut count = 0usize;
    let mut checksum = 0u64;
    for _ in 0..100 {
        let hits = set.search(prefix.clone()).unwrap();
        count += hits.len();
        for key in hits {
            for byte in key {
                checksum = checksum.wrapping_add(byte as u64);
            }
        }
    }
    let elapsed = started.elapsed().as_nanos();
    let metrics = set.get_metrics().unwrap();
    emit("prefix", elapsed, count, checksum, set.len().unwrap(), metrics.num_rebuilds, set.persisted_fst_as_bytes().len());
}

fn run_substring() {
    let keys = key_pool(N);
    let set = base_set(&keys);
    let started = Instant::now();
    let mut count = 0usize;
    let mut checksum = 0u64;
    for _ in 0..20 {
        let hits = set.search(ContainsByte(42)).unwrap();
        count += hits.len();
        for key in hits {
            for byte in key {
                checksum = checksum.wrapping_add(byte as u64);
            }
        }
    }
    let elapsed = started.elapsed().as_nanos();
    let metrics = set.get_metrics().unwrap();
    emit("substring", elapsed, count, checksum, set.len().unwrap(), metrics.num_rebuilds, set.persisted_fst_as_bytes().len());
}

fn run_match_all() {
    let keys = key_pool(N);
    let set = base_set(&keys);
    let started = Instant::now();
    let hits = set.search(MatchAll).unwrap();
    let elapsed = started.elapsed().as_nanos();
    let checksum = hits.iter().flatten().fold(0u64, |sum, byte| sum.wrapping_add(*byte as u64));
    let metrics = set.get_metrics().unwrap();
    emit("match_all", elapsed, hits.len(), checksum, set.len().unwrap(), metrics.num_rebuilds, set.persisted_fst_as_bytes().len());
}

fn run_match_none() {
    let keys = key_pool(N);
    let set = base_set(&keys);
    let started = Instant::now();
    let hits = set.search(MatchNone).unwrap();
    let elapsed = started.elapsed().as_nanos();
    let metrics = set.get_metrics().unwrap();
    emit("match_none", elapsed, hits.len(), 0, set.len().unwrap(), metrics.num_rebuilds, set.persisted_fst_as_bytes().len());
}

fn run_stream() {
    let keys = key_pool(N);
    let set = base_set(&keys);
    let started = Instant::now();
    let mut count = 0usize;
    let mut checksum = 0u64;
    for key in set.stream().unwrap() {
        count += 1;
        for byte in key {
            checksum = checksum.wrapping_add(byte as u64);
        }
    }
    let elapsed = started.elapsed().as_nanos();
    let metrics = set.get_metrics().unwrap();
    emit("stream", elapsed, count, checksum, set.len().unwrap(), metrics.num_rebuilds, set.persisted_fst_as_bytes().len());
}

fn run_bulk() {
    let keys = key_pool(N + 4_096);
    let set = base_set(&keys[..N]);
    let started = Instant::now();
    set.bulk_insert(keys[N..].iter().map(|key| key.as_slice())).unwrap();
    let bulk_ns = started.elapsed().as_nanos();
    let finish_started = Instant::now();
    set.finish_bulk_operations_and_rebuild_if_needed().unwrap();
    let finish_ns = finish_started.elapsed().as_nanos();
    let metrics = set.get_metrics().unwrap();
    println!(
        "engine=rust scenario=bulk elapsed_ns={bulk_ns} finish_ns={finish_ns} count=4096 checksum=0 final_len={} rebuilds={} base_bytes={}",
        set.len().unwrap(),
        metrics.num_rebuilds,
        set.persisted_fst_as_bytes().len()
    );
}

fn run_rebuild() {
    let keys = key_pool(N + 10_000);
    let set = base_set(&keys[..N]);
    for key in &keys[N..N + 9_999] {
        set.insert(key.as_slice()).unwrap();
    }
    let started = Instant::now();
    let result = set.insert(keys[N + 9_999].as_slice()).unwrap();
    let elapsed = started.elapsed().as_nanos();
    assert_eq!(result.change_type, incremental_fst::FstChangeType::FstRebuilt);
    let metrics = set.get_metrics().unwrap();
    emit("rebuild", elapsed, 1, 0, set.len().unwrap(), metrics.num_rebuilds, set.persisted_fst_as_bytes().len());
}

fn run_scale_200k() {
    let keys = key_pool(SCALE_N);
    let set = IncrementalFstSet::new(Some(FstConfigOptions::new())).unwrap();
    let set_started = Instant::now();
    for key in &keys { set.insert(key.as_slice()).unwrap(); }
    set.force_rebuild().unwrap();
    let set_ns = set_started.elapsed().as_nanos();
    let set_bytes = set.persisted_fst_as_bytes().len();
    let set_rebuilds = set.get_metrics().unwrap().num_rebuilds;
    assert_eq!(set.len().unwrap(), SCALE_N);
    drop(set);

    let map = IncrementalFstMap::new(Some(FstConfigOptions::new())).unwrap();
    let map_started = Instant::now();
    for (id, key) in keys.iter().enumerate() {
        map.insert(key.as_slice(), id as u64 * 3 + 7).unwrap();
    }
    map.force_rebuild().unwrap();
    let map_ns = map_started.elapsed().as_nanos();
    let map_bytes = map.persisted_fst_as_bytes().len();
    let map_rebuilds = map.get_metrics().unwrap().num_rebuilds;
    assert_eq!(map.len().unwrap(), SCALE_N);
    let mut checksum = 0u64;
    for id in (0..SCALE_N).step_by(997) {
        let value = map.get(keys[id].as_slice()).unwrap().unwrap();
        assert_eq!(value, id as u64 * 3 + 7);
        checksum = checksum.wrapping_add(value);
    }
    println!("engine=rust scenario=scale200 elapsed_ns={} set_build_ns={set_ns} map_build_ns={map_ns} count={} checksum={checksum} final_len={} rebuilds={} base_bytes={} set_base_bytes={set_bytes} map_base_bytes={map_bytes}", set_ns + map_ns, SCALE_N * 2, map.len().unwrap(), set_rebuilds + map_rebuilds, set_bytes + map_bytes);
}

fn main() {
    let scenario = std::env::args().nth(1).unwrap_or_else(|| "build".to_string());
    match scenario.as_str() {
        "build" => run_build(),
        "lookup" => run_lookup(),
        "mixed" => run_mixed(),
        "map_mixed" => run_map_mixed(),
        "map_lookup" => run_map(),
        "prefix" => run_prefix(),
        "substring" => run_substring(),
        "match_all" => run_match_all(),
        "match_none" => run_match_none(),
        "stream" => run_stream(),
        "bulk" => run_bulk(),
        "rebuild" => run_rebuild(),
        "scale200" => run_scale_200k(),
        _ => panic!("unknown scenario: {scenario}"),
    }
}
