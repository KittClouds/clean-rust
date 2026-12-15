pub mod fixtures;
pub mod bench;
pub mod lifecycle;
pub mod phases;
pub mod verify;
#[cfg(feature = "alloc-census")]
pub mod alloc;

use anyhow::{bail, Result};
use blake3::Hasher;
use rayon::ThreadPool;
use serde::Serialize;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(rename_all = "kebab-case")]
pub enum Treatment {
    Baseline,
    Direct,
}

impl Treatment {
    pub const ALL: [Self; 2] = [Self::Baseline, Self::Direct];

    pub fn id(self) -> &'static str {
        match self {
            Self::Baseline => "ENC-BASELINE",
            Self::Direct => "ENC-DIRECT",
        }
    }
}

pub enum Encoded {
    Baseline(phoenix_turboquant::EncodedVectors),
    Direct(phoenix_turboquant_candidate::EncodedVectors),
}

#[derive(Clone, Debug, Serialize)]
pub struct Fingerprint {
    pub treatment: &'static str,
    pub dimension: usize,
    pub row_count: usize,
    pub padded_count: usize,
    pub bits: u8,
    pub codes_len: usize,
    pub scales_len: usize,
    pub codes_blake3: String,
    pub scales_bits_blake3: String,
    pub rotation_blake3: String,
    pub codebook_blake3: String,
    pub state_blake3: String,
}

pub fn encode(
    treatment: Treatment,
    vectors: &[f32],
    rows: usize,
    dimension: usize,
    bits: u8,
) -> Result<Encoded> {
    match treatment {
        Treatment::Baseline => Ok(Encoded::Baseline(phoenix_turboquant::encode_vectors(
            vectors, rows, dimension, bits,
        )?)),
        Treatment::Direct => Ok(Encoded::Direct(
            phoenix_turboquant_candidate::encode_vectors_direct(vectors, rows, dimension, bits)?,
        )),
    }
}

pub fn fingerprint(treatment: Treatment, encoded: &Encoded) -> Fingerprint {
    match encoded {
        Encoded::Baseline(value) => fingerprint_parts(
            treatment,
            value.dimension,
            value.row_count,
            value.padded_count,
            value.format.bits(),
            &value.codes,
            &value.scales,
            &value.rotation.contract_hash(),
            &value.codebook.hash(),
        ),
        Encoded::Direct(value) => fingerprint_parts(
            treatment,
            value.dimension,
            value.row_count,
            value.padded_count,
            value.format.bits(),
            &value.codes,
            &value.scales,
            &value.rotation.contract_hash(),
            &value.codebook.hash(),
        ),
    }
}

fn fingerprint_parts(
    treatment: Treatment,
    dimension: usize,
    row_count: usize,
    padded_count: usize,
    bits: u8,
    codes: &[u8],
    scales: &[f32],
    rotation_hash: &[u8; 32],
    codebook_hash: &[u8; 32],
) -> Fingerprint {
    let codes_hash = blake3::hash(codes).to_hex().to_string();
    let mut scale_hasher = Hasher::new();
    for scale in scales {
        scale_hasher.update(&scale.to_bits().to_le_bytes());
    }
    let scales_hash = scale_hasher.finalize().to_hex().to_string();
    let rotation = encode_hex(rotation_hash);
    let codebook = encode_hex(codebook_hash);
    let mut state = Hasher::new();
    state.update(&(dimension as u64).to_le_bytes());
    state.update(&(row_count as u64).to_le_bytes());
    state.update(&(padded_count as u64).to_le_bytes());
    state.update(&[bits]);
    state.update(codes);
    for scale in scales {
        state.update(&scale.to_bits().to_le_bytes());
    }
    state.update(rotation_hash);
    state.update(codebook_hash);
    Fingerprint {
        treatment: treatment.id(),
        dimension,
        row_count,
        padded_count,
        bits,
        codes_len: codes.len(),
        scales_len: scales.len(),
        codes_blake3: codes_hash,
        scales_bits_blake3: scales_hash,
        rotation_blake3: rotation,
        codebook_blake3: codebook,
        state_blake3: state.finalize().to_hex().to_string(),
    }
}

fn encode_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        output.push(HEX[(byte >> 4) as usize] as char);
        output.push(HEX[(byte & 0x0f) as usize] as char);
    }
    output
}

pub fn assert_equivalent(left: &Encoded, right: &Encoded) -> Result<()> {
    let (left_codes, left_scales, left_meta) = parts(left);
    let (right_codes, right_scales, right_meta) = parts(right);
    if left_codes != right_codes {
        bail!("packed codes differ")
    }
    if left_scales.len() != right_scales.len()
        || !left_scales
            .iter()
            .zip(right_scales)
            .all(|(a, b)| a.to_bits() == b.to_bits())
    {
        bail!("scale bit patterns differ")
    }
    if left_meta != right_meta {
        bail!("format, row, rotation, or codebook metadata differs")
    }
    Ok(())
}

fn parts(encoded: &Encoded) -> (&[u8], &[f32], (usize, usize, usize, u8, [u8; 32], [u8; 32])) {
    match encoded {
        Encoded::Baseline(value) => (
            &value.codes,
            &value.scales,
            (
                value.dimension,
                value.row_count,
                value.padded_count,
                value.format.bits(),
                value.rotation.contract_hash(),
                value.codebook.hash(),
            ),
        ),
        Encoded::Direct(value) => (
            &value.codes,
            &value.scales,
            (
                value.dimension,
                value.row_count,
                value.padded_count,
                value.format.bits(),
                value.rotation.contract_hash(),
                value.codebook.hash(),
            ),
        ),
    }
}

pub fn make_pool(workers: usize) -> Result<ThreadPool> {
    Ok(rayon::ThreadPoolBuilder::new()
        .num_threads(workers)
        .build()?)
}

pub fn warm_pool(pool: &ThreadPool) {
    pool.install(|| rayon::current_num_threads());
}

#[cfg(feature = "alloc-census")]
pub mod alloc_census {
    use std::alloc::{GlobalAlloc, Layout, System};
    use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
    use serde::Serialize;

    pub struct CountingAllocator;

    static TRACK: AtomicBool = AtomicBool::new(false);
    static LIVE: AtomicU64 = AtomicU64::new(0);
    static PEAK: AtomicU64 = AtomicU64::new(0);
    static COUNT: AtomicU64 = AtomicU64::new(0);
    static REQUESTED: AtomicU64 = AtomicU64::new(0);

    #[derive(Clone, Copy, Debug, Serialize)]
    pub struct AllocationSample {
        pub live_at_entry: u64,
        pub live_at_return: u64,
        pub peak_live_during_call: u64,
        pub peak_increment: u64,
        pub retained_delta: i128,
        pub transient_above_retained: u64,
        pub allocation_calls: u64,
        pub requested_bytes: u64,
    }

    unsafe impl GlobalAlloc for CountingAllocator {
        unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
            let pointer = unsafe { System.alloc(layout) };
            if !pointer.is_null() {
                record_new(layout.size());
            }
            pointer
        }

        unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
            let pointer = unsafe { System.alloc_zeroed(layout) };
            if !pointer.is_null() {
                record_new(layout.size());
            }
            pointer
        }

        unsafe fn realloc(&self, pointer: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
            let new_pointer = unsafe { System.realloc(pointer, layout, new_size) };
            if !new_pointer.is_null() {
                let old = layout.size() as u64;
                let new = new_size as u64;
                if new >= old {
                    let current = LIVE.fetch_add(new - old, Ordering::Relaxed) + (new - old);
                    update_peak(current);
                } else {
                    LIVE.fetch_sub(old - new, Ordering::Relaxed);
                }
                if TRACK.load(Ordering::Relaxed) {
                    COUNT.fetch_add(1, Ordering::Relaxed);
                    REQUESTED.fetch_add(new, Ordering::Relaxed);
                }
            }
            new_pointer
        }

        unsafe fn dealloc(&self, pointer: *mut u8, layout: Layout) {
            LIVE.fetch_sub(layout.size() as u64, Ordering::Relaxed);
            unsafe { System.dealloc(pointer, layout) };
        }
    }

    fn record_new(size: usize) {
        let live = LIVE.fetch_add(size as u64, Ordering::Relaxed) + size as u64;
        update_peak(live);
        if TRACK.load(Ordering::Relaxed) {
            COUNT.fetch_add(1, Ordering::Relaxed);
            REQUESTED.fetch_add(size as u64, Ordering::Relaxed);
        }
    }

    fn update_peak(value: u64) {
        let mut old = PEAK.load(Ordering::Relaxed);
        while value > old {
            match PEAK.compare_exchange_weak(old, value, Ordering::Relaxed, Ordering::Relaxed) {
                Ok(_) => break,
                Err(actual) => old = actual,
            }
        }
    }

    pub fn begin() -> u64 {
        let live = LIVE.load(Ordering::SeqCst);
        COUNT.store(0, Ordering::SeqCst);
        REQUESTED.store(0, Ordering::SeqCst);
        PEAK.store(live, Ordering::SeqCst);
        TRACK.store(true, Ordering::SeqCst);
        live
    }

    pub fn end(live_at_entry: u64) -> AllocationSample {
        TRACK.store(false, Ordering::SeqCst);
        let live_at_return = LIVE.load(Ordering::SeqCst);
        let peak_live_during_call = PEAK.load(Ordering::SeqCst);
        AllocationSample {
            live_at_entry,
            live_at_return,
            peak_live_during_call,
            peak_increment: peak_live_during_call.saturating_sub(live_at_entry),
            retained_delta: i128::from(live_at_return) - i128::from(live_at_entry),
            transient_above_retained: peak_live_during_call
                .saturating_sub(live_at_entry.max(live_at_return)),
            allocation_calls: COUNT.load(Ordering::SeqCst),
            requested_bytes: REQUESTED.load(Ordering::SeqCst),
        }
    }
}

#[cfg(feature = "alloc-census")]
#[global_allocator]
static GLOBAL_ALLOCATOR: alloc_census::CountingAllocator = alloc_census::CountingAllocator;
