//! GEN-V4-SCALE-S0-B measurement-only anatomy probe.
//!
//! Reports Rust layout of the search-state types, the resident allocation of the per-query dense
//! scratch at several document counts (logical length, capacity, element size, formula bytes) and
//! the requested live bytes of `DenseScratch::with_capacity`, measured by a counting global allocator.
//! It reads no retrieval state and builds no index.
//! Usage: s0_anatomy <out.json>

use std::alloc::{GlobalAlloc, Layout, System};
use std::fs;
use std::sync::atomic::{AtomicI64, Ordering};

use gen_engine::direct_runtime::{s0_type_layouts, DenseScratch};
use serde_json::{json, Value};

static CUR: AtomicI64 = AtomicI64::new(0);

struct Counting;
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        CUR.fetch_add(l.size() as i64, Ordering::Relaxed);
        System.alloc(l)
    }
    unsafe fn alloc_zeroed(&self, l: Layout) -> *mut u8 {
        CUR.fetch_add(l.size() as i64, Ordering::Relaxed);
        System.alloc_zeroed(l)
    }
    unsafe fn realloc(&self, p: *mut u8, l: Layout, new_size: usize) -> *mut u8 {
        CUR.fetch_add(new_size as i64 - l.size() as i64, Ordering::Relaxed);
        System.realloc(p, l, new_size)
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        CUR.fetch_sub(l.size() as i64, Ordering::Relaxed);
        System.dealloc(p, l)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

fn main() -> anyhow::Result<()> {
    let out = std::env::args().nth(1).ok_or_else(|| anyhow::anyhow!("out path"))?;
    let layouts: Vec<Value> = s0_type_layouts()
        .into_iter()
        .map(|(name, size, align)| json!({"type": name, "size_bytes": size, "align_bytes": align}))
        .collect();

    let mut regimes = Vec::new();
    for &n in &[200usize, 10_000, 100_000] {
        let before = CUR.load(Ordering::SeqCst);
        let scratch = DenseScratch::with_capacity(n, 1);
        let after = CUR.load(Ordering::SeqCst);
        let report = scratch.s0_allocation_report();
        let mut formula_total: u64 = 0;
        let mut cap_total: u64 = 0;
        let arrays: Vec<Value> = report
            .iter()
            .map(|(name, len, cap, elem)| {
                let formula = (*cap as u64) * (*elem as u64);
                formula_total += formula;
                cap_total += formula;
                json!({"name": name, "len": len, "capacity": cap, "element_bytes": elem,
                       "capacity_bytes": formula})
            })
            .collect();
        let requested = (after - before).max(0) as u64;
        regimes.push(json!({
            "n_docs": n,
            "max_groups": 32,
            "requested_live_bytes_counting_allocator": requested,
            "sum_capacity_times_element_bytes": cap_total,
            "difference_requested_minus_capacity_sum": requested as i64 - cap_total as i64,
            "per_doc_bytes_all_arrays": cap_total as f64 / n as f64,
            "arrays": arrays,
        }));
        drop(scratch);
    }
    let doc = json!({
        "schema": "genesis_v4_scale_s0.anatomy_probe/v1",
        "classification": "MEASUREMENT_ONLY_DIAGNOSTIC",
        "layouts": layouts,
        "dense_scratch_regimes": regimes,
    });
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {out}");
    Ok(())
}
