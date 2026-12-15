use std::alloc::{GlobalAlloc, Layout, System};
use std::env;
use std::ffi::c_void;
use std::mem::size_of;
use std::path::Path;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use hashbrown::HashMap;
use kammi_hybrid_runtime::binary_persist::Wild02RuntimeState;
use kammi_hybrid_runtime::binary_persist::{
    read_versioned_bin, PersistedQpsFeedV1, PersistedWild02V1, BIN_FORMAT_VERSION, MAGIC_QPS_FEED,
    MAGIC_WILD02, QPS_FEED_BIN_FILE, WILD02_BIN_FILE,
};
use kammi_hybrid_runtime::generation::build_qps_from_feed;
use phoenix_wild_02::discourse::{DiscourseAnalysis, Precondition};
use phoenix_wild_02::proof_graph::{NodeProfile, TypedEdge};
use phoenix_wild_02::schema::Passage;
use phoenix_wild_02::schema::Validity;

static LIVE: AtomicUsize = AtomicUsize::new(0);
static PEAK: AtomicUsize = AtomicUsize::new(0);
static TOTAL: AtomicUsize = AtomicUsize::new(0);
static ALLOCATIONS: AtomicUsize = AtomicUsize::new(0);

struct CountingSystem;

unsafe impl GlobalAlloc for CountingSystem {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let ptr = System.alloc(layout);
        if !ptr.is_null() {
            account_add(layout.size());
        }
        ptr
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout);
        LIVE.fetch_sub(layout.size(), Ordering::Relaxed);
    }

    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let out = System.realloc(ptr, layout, new_size);
        if !out.is_null() {
            LIVE.fetch_sub(layout.size(), Ordering::Relaxed);
            account_add(new_size);
        }
        out
    }
}

#[global_allocator]
static GLOBAL: CountingSystem = CountingSystem;

fn account_add(bytes: usize) {
    let live = LIVE
        .fetch_add(bytes, Ordering::Relaxed)
        .saturating_add(bytes);
    TOTAL.fetch_add(bytes, Ordering::Relaxed);
    ALLOCATIONS.fetch_add(1, Ordering::Relaxed);
    PEAK.fetch_max(live, Ordering::Relaxed);
}

#[repr(C)]
struct ProcessMemoryCountersEx {
    cb: u32,
    page_fault_count: u32,
    peak_working_set_size: usize,
    working_set_size: usize,
    quota_peak_paged_pool_usage: usize,
    quota_paged_pool_usage: usize,
    quota_peak_non_paged_pool_usage: usize,
    quota_non_paged_pool_usage: usize,
    pagefile_usage: usize,
    peak_pagefile_usage: usize,
    private_usage: usize,
}

#[link(name = "kernel32")]
extern "system" {
    fn GetCurrentProcess() -> *mut c_void;
}

#[link(name = "psapi")]
extern "system" {
    fn GetProcessMemoryInfo(
        process: *mut c_void,
        counters: *mut ProcessMemoryCountersEx,
        cb: u32,
    ) -> i32;
}

fn process_bytes() -> (usize, usize, usize, usize) {
    let mut counters = ProcessMemoryCountersEx {
        cb: size_of::<ProcessMemoryCountersEx>() as u32,
        page_fault_count: 0,
        peak_working_set_size: 0,
        working_set_size: 0,
        quota_peak_paged_pool_usage: 0,
        quota_paged_pool_usage: 0,
        quota_peak_non_paged_pool_usage: 0,
        quota_non_paged_pool_usage: 0,
        pagefile_usage: 0,
        peak_pagefile_usage: 0,
        private_usage: 0,
    };
    let ok = unsafe {
        GetProcessMemoryInfo(
            GetCurrentProcess(),
            &mut counters,
            size_of::<ProcessMemoryCountersEx>() as u32,
        )
    };
    if ok == 0 {
        return (0, 0, 0, 0);
    }
    (
        counters.working_set_size,
        counters.private_usage,
        counters.peak_working_set_size,
        counters.peak_pagefile_usage,
    )
}

fn checkpoint(label: &str) {
    let (ws, private, peak_ws, peak_private) = process_bytes();
    eprintln!(
        "phase={label} live_requested={} peak_requested={} cumulative_requested={} alloc_calls={} ws={} private={} process_peak_ws={} process_peak_private={}",
        LIVE.load(Ordering::Relaxed),
        PEAK.load(Ordering::Relaxed),
        TOTAL.load(Ordering::Relaxed),
        ALLOCATIONS.load(Ordering::Relaxed),
        ws,
        private,
        peak_ws,
        peak_private,
    );
}

fn reset_phase() {
    PEAK.store(LIVE.load(Ordering::Relaxed), Ordering::Relaxed);
    TOTAL.store(0, Ordering::Relaxed);
    ALLOCATIONS.store(0, Ordering::Relaxed);
}

fn qps(path: &Path) -> Result<()> {
    reset_phase();
    let started = Instant::now();
    let feed: PersistedQpsFeedV1 = read_versioned_bin(
        &path.join(QPS_FEED_BIN_FILE),
        MAGIC_QPS_FEED,
        BIN_FORMAT_VERSION,
    )?;
    checkpoint("qps_feed_decoded");
    let text_capacity: usize = feed
        .docs
        .iter()
        .map(|(_, t, b)| t.capacity() + b.capacity())
        .sum();
    eprintln!(
        "qps_feed_docs={} qps_feed_doc_vec_capacity={} qps_feed_string_capacity={text_capacity}",
        feed.docs.len(),
        feed.docs.capacity()
    );

    reset_phase();
    let (index, build_ms) = build_qps_from_feed(&feed.docs)?;
    let stats = index.stats();
    checkpoint("qps_index_built_feed_retained");
    eprintln!("qps_stats_documents={} qps_stats_terms={} qps_estimated_bytes={} qps_build_ms={build_ms:.3} qps_total_ms={:.3}", stats.documents, stats.terms, stats.estimated_bytes, started.elapsed().as_secs_f64() * 1000.0);

    drop(feed);
    checkpoint("qps_feed_dropped_index_retained");
    drop(index);
    checkpoint("qps_index_dropped");
    Ok(())
}

fn add_strings<'a>(items: impl Iterator<Item = &'a String>) -> usize {
    items.map(|s| s.capacity()).sum()
}

fn precondition_capacity(p: &Precondition) -> usize {
    p.key.capacity() + p.value.capacity()
}

fn discourse_owned_capacity(d: &DiscourseAnalysis) -> usize {
    d.asserted_clauses.capacity() * size_of::<String>()
        + add_strings(d.asserted_clauses.iter())
        + d.refuted_or_quoted_clauses.capacity() * size_of::<String>()
        + add_strings(d.refuted_or_quoted_clauses.iter())
        + d.aliases.capacity() * size_of::<(String, String)>()
        + d.aliases
            .iter()
            .map(|(a, b)| a.capacity() + b.capacity())
            .sum::<usize>()
        + d.preconditions.capacity() * size_of::<Precondition>()
        + d.preconditions
            .iter()
            .map(precondition_capacity)
            .sum::<usize>()
        + d.concept_ngrams.capacity() * size_of::<String>()
        + add_strings(d.concept_ngrams.iter())
}

fn validity_capacity(_: &Option<Validity>) -> usize {
    0
}

fn string_map_capacity(map: &HashMap<String, Vec<u64>>) -> usize {
    map.capacity() * size_of::<(String, Vec<u64>)>()
        + map
            .iter()
            .map(|(k, v)| k.capacity() + v.capacity() * size_of::<u64>())
            .sum::<usize>()
}

fn runtime_capacity(state: &Wild02RuntimeState) {
    let passage_bytes = state.passages.capacity() * size_of::<Passage>()
        + state
            .passages
            .iter()
            .map(|p| {
                p.text.capacity()
                    + p.locator.source.capacity()
                    + p.locator.version.capacity()
                    + p.locator.session.as_ref().map_or(0, String::capacity)
                    + p.runtime.entities.capacity() * size_of::<String>()
                    + add_strings(p.runtime.entities.iter())
                    + p.development.entities.capacity() * size_of::<String>()
                    + add_strings(p.development.entities.iter())
                    + validity_capacity(&p.runtime.validity)
                    + validity_capacity(&p.development.validity)
            })
            .sum::<usize>();
    let lower_bytes = state.lower_texts.capacity() * size_of::<(u64, String)>()
        + state
            .lower_texts
            .values()
            .map(String::capacity)
            .sum::<usize>();
    let discourse_bytes = state.discourse.capacity() * size_of::<(u64, DiscourseAnalysis)>()
        + state
            .discourse
            .values()
            .map(discourse_owned_capacity)
            .sum::<usize>();
    let idf_bytes = state.idf.capacity() * size_of::<(String, f64)>()
        + state.idf.keys().map(String::capacity).sum::<usize>();

    let g = &state.graph;
    let node_bytes = g.nodes.capacity() * size_of::<(u64, NodeProfile)>()
        + g.nodes
            .values()
            .map(|n| {
                n.org_namespace.capacity()
                    + n.source_bucket.capacity()
                    + n.domain_sig.capacity() * size_of::<String>()
                    + add_strings(n.domain_sig.iter())
                    + n.codes.capacity() * size_of::<String>()
                    + add_strings(n.codes.iter())
                    + n.entities.capacity() * size_of::<String>()
                    + add_strings(n.entities.iter())
                    + discourse_owned_capacity(&n.discourse)
            })
            .sum::<usize>();
    let adj_bytes = g.adj.capacity() * size_of::<(u64, Vec<TypedEdge>)>()
        + g.adj
            .values()
            .map(|v| {
                v.capacity() * size_of::<TypedEdge>()
                    + v.iter()
                        .map(|e| e.reject_reasons.capacity() * size_of::<&'static str>())
                        .sum::<usize>()
            })
            .sum::<usize>();
    let all_edges_bytes = g.all_edges.capacity() * size_of::<TypedEdge>()
        + g.all_edges
            .iter()
            .map(|e| e.reject_reasons.capacity() * size_of::<&'static str>())
            .sum::<usize>();
    let counter_bytes = g.counterevidence_by_target.capacity() * size_of::<(u64, Vec<u64>)>()
        + g.counterevidence_by_target
            .values()
            .map(|v| v.capacity() * size_of::<u64>())
            .sum::<usize>();

    eprintln!(
        "wild_passages_len={} cap={} cap_bytes={passage_bytes}",
        state.passages.len(),
        state.passages.capacity()
    );
    eprintln!(
        "wild_lower_len={} cap={} owned_capacity_bytes={lower_bytes}",
        state.lower_texts.len(),
        state.lower_texts.capacity()
    );
    eprintln!(
        "wild_discourse_len={} cap={} owned_capacity_bytes={discourse_bytes}",
        state.discourse.len(),
        state.discourse.capacity()
    );
    eprintln!(
        "wild_idf_len={} cap={} owned_capacity_bytes={idf_bytes}",
        state.idf.len(),
        state.idf.capacity()
    );
    eprintln!(
        "wild_graph_nodes_len={} cap={} owned_capacity_bytes={node_bytes}",
        g.nodes.len(),
        g.nodes.capacity()
    );
    eprintln!(
        "wild_graph_adj_len={} cap={} owned_capacity_bytes={adj_bytes}",
        g.adj.len(),
        g.adj.capacity()
    );
    let edge_slot_bytes = g.all_edges.capacity() * size_of::<TypedEdge>();
    let edge_live_slot_bytes = g.all_edges.len() * size_of::<TypedEdge>();
    eprintln!("wild_graph_edges_len={} cap={} typed_edge_size={} slot_capacity_bytes={} live_slot_bytes={} spare_slot_bytes={} owned_capacity_bytes={all_edges_bytes}", g.all_edges.len(), g.all_edges.capacity(), size_of::<TypedEdge>(), edge_slot_bytes, edge_live_slot_bytes, edge_slot_bytes - edge_live_slot_bytes);
    eprintln!(
        "wild_graph_counterevidence_len={} cap={} owned_capacity_bytes={counter_bytes}",
        g.counterevidence_by_target.len(),
        g.counterevidence_by_target.capacity()
    );
    eprintln!("wild_graph_code_index_bytes={} alias_index_bytes={} concept_index_bytes={} entity_index_bytes={} graph_estimated_bytes={}", string_map_capacity(&g.code_to_nodes), string_map_capacity(&g.alias_to_nodes), string_map_capacity(&g.concept_to_nodes), string_map_capacity(&g.entity_to_nodes), g.estimated_memory_bytes);
}

fn wild(path: &Path) -> Result<()> {
    reset_phase();
    let started = Instant::now();
    let persisted: PersistedWild02V1 = read_versioned_bin(
        &path.join(WILD02_BIN_FILE),
        MAGIC_WILD02,
        BIN_FORMAT_VERSION,
    )?;
    checkpoint("wild02_persisted_decoded");

    reset_phase();
    let state = persisted.into_runtime();
    checkpoint("wild02_runtime_converted");
    eprintln!(
        "wild02_total_ms={:.3}",
        started.elapsed().as_secs_f64() * 1000.0
    );
    runtime_capacity(&state);
    drop(state);
    checkpoint("wild02_runtime_dropped");
    Ok(())
}

fn main() -> Result<()> {
    let mut args = env::args_os().skip(1);
    let mode = args
        .next()
        .context("usage: probe <qps|wild> <generation-dir>")?;
    let path = args.next().context("missing generation directory")?;
    if args.next().is_some() {
        bail!("unexpected extra argument");
    }
    let path = Path::new(&path);
    match mode.to_string_lossy().as_ref() {
        "qps" => qps(path),
        "wild" => wild(path),
        _ => bail!("mode must be qps or wild"),
    }
}
