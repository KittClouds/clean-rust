//! GEN-V4-SCALE-S1a allocation characterization (diagnostic, allocation-only). Uses a counting global
//! allocator. Measures requested live bytes for: the historical scratch, its winner payload, the compact
//! ordinal representation alone, the authoritative-plus-shadow combination, and the inline struct sizes.
//! Allocation-only: no retrieval runs here, so nothing in this file is a performance result.
//! Usage: s1a_alloc <out.json>

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs;
use std::mem::size_of;
use std::sync::atomic::{AtomicI64, Ordering};

use gen_engine::direct_runtime::{DenseScratch, S1Stats};
use serde_json::{json, Value};

static CUR: AtomicI64 = AtomicI64::new(0);
static PEAK: AtomicI64 = AtomicI64::new(0);

struct Counting;
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        let now = CUR.fetch_add(l.size() as i64, Ordering::SeqCst) + l.size() as i64;
        PEAK.fetch_max(now, Ordering::SeqCst);
        System.alloc(l)
    }
    unsafe fn alloc_zeroed(&self, l: Layout) -> *mut u8 {
        let now = CUR.fetch_add(l.size() as i64, Ordering::SeqCst) + l.size() as i64;
        PEAK.fetch_max(now, Ordering::SeqCst);
        System.alloc_zeroed(l)
    }
    unsafe fn realloc(&self, p: *mut u8, l: Layout, new_size: usize) -> *mut u8 {
        let delta = new_size as i64 - l.size() as i64;
        let now = CUR.fetch_add(delta, Ordering::SeqCst) + delta;
        PEAK.fetch_max(now, Ordering::SeqCst);
        System.realloc(p, l, new_size)
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        CUR.fetch_sub(l.size() as i64, Ordering::SeqCst);
        System.dealloc(p, l)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

const G: usize = 32;

/// Requested bytes of an allocation closure, plus the peak reached during it.
fn measure<T>(f: impl FnOnce() -> T) -> (T, u64, u64) {
    let before = CUR.load(Ordering::SeqCst);
    PEAK.store(before, Ordering::SeqCst);
    let v = f();
    let after = CUR.load(Ordering::SeqCst);
    let peak = PEAK.load(Ordering::SeqCst);
    (v, (after - before).max(0) as u64, (peak - before).max(0) as u64)
}

fn main() -> anyhow::Result<()> {
    let out = std::env::args().nth(1).ok_or_else(|| anyhow::anyhow!("out path"))?;
    let mut regimes = Vec::new();
    for &n in &[10_000usize, 100_000] {
        // historical scratch (authoritative, unchanged): requested bytes and peak during construction
        let (hist, hist_bytes, hist_peak) = measure(|| DenseScratch::with_capacity(n, 1));
        // historical winner payload alone, allocated the same way as in with_capacity
        let (wpay, wpay_bytes, _) = measure(|| {
            (
                vec![0.0f32; n * G],
                vec![0.0f32; n * G],
                vec![[0u32; 2]; n * G], // 8-byte, align-4 stand-in with the WinnerKind footprint (measured in S0)
            )
        });
        // compact ordinal representation alone: u8 ordinal + f32 score per slot
        let (compact, compact_bytes, compact_peak) = measure(|| (vec![0u8; n * G], vec![0.0f32; n * G]));
        // authoritative plus shadow (shadow allocated through the public API)
        let (mut combined, combined_bytes, combined_peak) = measure(|| {
            let mut s = DenseScratch::with_capacity(n, 1);
            s.s1_allocate();
            s
        });
        let shadow_bytes = combined_bytes.saturating_sub(hist_bytes);
        let winners_formula = (n * G * (4 + 4 + 8)) as u64;
        let compact_formula = (n * G * 5) as u64;
        let historical_scratch_formula_per_doc_bytes = hist_bytes as f64 / n as f64;
        regimes.push(json!({
            "n_docs": n,
            "allocated_group_capacity_G": G,
            "historical_scratch_requested_bytes": hist_bytes,
            "historical_scratch_peak_bytes": hist_peak,
            "historical_winner_payload_requested_bytes": wpay_bytes,
            "winner_payload_formula_bytes": winners_formula,
            "compact_ordinal_payload_requested_bytes": compact_bytes,
            "compact_ordinal_payload_formula_bytes": compact_formula,
            "compact_peak_bytes": compact_peak,
            "authoritative_plus_shadow_requested_bytes": combined_bytes,
            "authoritative_plus_shadow_peak_bytes": combined_peak,
            "shadow_requested_bytes": shadow_bytes,
            "projected_compact_scratch_bytes_historical_minus_winners_plus_compact":
                hist_bytes as i64 - wpay_bytes as i64 + compact_bytes as i64,
            "projected_compact_scratch_formula_bytes": 54_721_256i64 - 51_200_000 + 16_000_000,
            "historical_scratch_bytes_per_doc": historical_scratch_formula_per_doc_bytes,
            "projected_saving_bytes_from_winner_payload": wpay_bytes as i64 - compact_bytes as i64,
            "retained_high_water_note": "requested live bytes; no shrink policy; peak equals requested for these constructions",
        }));
        drop(hist);
        drop(compact);
        drop(combined);
        drop(wpay);
    }
    let layouts = json!({
        "DenseScratch_inline_bytes": size_of::<DenseScratch>(),
        "S1Stats_bytes": size_of::<S1Stats>(),
        "shadow_descriptor_array_bytes_32_groups_assumed_GroupItems_136": 32 * 136,
    });
    let doc = json!({
        "schema": "genesis_v4_scale_s1a.allocation/v1",
        "classification": "ALLOCATION_ONLY_NOT_PERFORMANCE",
        "measurement": "requested live bytes under a counting GlobalAlloc; peak = maximum requested live bytes during the closure",
        "layouts": layouts,
        "regimes": regimes,
    });
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {out}");
    Ok(())
}
