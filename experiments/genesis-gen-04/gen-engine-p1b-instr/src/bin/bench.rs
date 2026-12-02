use std::alloc::{GlobalAlloc, Layout, System};
use std::hint::black_box;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

use gen_engine::telemetry::{TraceEvent, TraceTelemetrySink};
use gen_engine::CandidatePoolPolicy;
use gen_engine::{
    DeliveryBudget, FrozenProfile, GenEngine, MechanismId, PassageRecord, QueryPlan,
    StageTelemetry, TelemetryOff,
};

static COUNTING: AtomicBool = AtomicBool::new(false);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);
const ITERATIONS_PER_REPEAT: usize = 10_000;
const TOTAL_PER_MODE: u64 = 70_000;

struct CountingAllocator;

unsafe impl GlobalAlloc for CountingAllocator {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        }
        System.alloc(layout)
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        }
        System.alloc_zeroed(layout)
    }

    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(new_size as u64, Ordering::Relaxed);
        }
        System.realloc(ptr, layout, new_size)
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout)
    }
}

#[global_allocator]
static GLOBAL: CountingAllocator = CountingAllocator;

fn measure<S: gen_engine::telemetry::TelemetrySink, R: FnMut(&mut S)>(
    engine: &GenEngine,
    plan: QueryPlan<'_>,
    workspace: &mut gen_engine::QueryWorkspace,
    sink: &mut S,
    mut reset: R,
    iterations: usize,
) -> Result<(u128, u64, u64), Box<dyn std::error::Error>> {
    ALLOC_CALLS.store(0, Ordering::Relaxed);
    ALLOC_BYTES.store(0, Ordering::Relaxed);
    COUNTING.store(true, Ordering::SeqCst);
    let started = Instant::now();
    for _ in 0..iterations {
        reset(sink);
        let result = engine.run(plan, workspace, &[], &[], sink)?;
        black_box((result.packed_ids(), result.summary.complete));
    }
    let elapsed = started.elapsed().as_nanos();
    COUNTING.store(false, Ordering::SeqCst);
    Ok((
        elapsed,
        ALLOC_CALLS.load(Ordering::Relaxed),
        ALLOC_BYTES.load(Ordering::Relaxed),
    ))
}

fn median(mut values: [u128; 7]) -> u128 {
    values.sort_unstable();
    values[3]
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let passages: Vec<PassageRecord> = (0..512_u64)
        .map(|id| PassageRecord {
            id: id + 1,
            title: if id % 4 == 0 { "Checkpoint timeout" } else { "Operations record" }.to_owned(),
            text: if id % 4 == 0 {
                format!("The checkpoint timeout is 120 seconds; record {id} describes the previous verification.")
            } else {
                format!("Routine service observation number {id} with no timeout decision.")
            },
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect();
    let engine = GenEngine::build(&passages, false, FrozenProfile::Gen);
    let plan = QueryPlan {
        query: "checkpoint timeout",
        pool: CandidatePoolPolicy::LegacyForMenuDepth(24),
        menu_depth: 24,
        budget: DeliveryBudget {
            items: 24,
            bytes: 32_768,
            tokens: Some(1_500),
        },
    };
    let mut workspace = engine.workspace();
    let mut off = TelemetryOff;
    for _ in 0..200 {
        let result = engine.run(plan, &mut workspace, &[], &[], &mut off)?;
        black_box(result.packed_ids());
    }
    let warm_capacity = workspace.buffer_capacity_snapshot();

    let mut observed = StageTelemetry::default();
    let mut trace_aggregate = StageTelemetry::default();
    let mut trace_storage = [TraceEvent::default(); 1_024];
    let mut trace_sink = TraceTelemetrySink::new(&mut trace_aggregate, &mut trace_storage);
    let mut off_times = [0_u128; 7];
    let mut telemetry_times = [0_u128; 7];
    let mut trace_times = [0_u128; 7];
    let (mut off_calls, mut off_bytes) = (0_u64, 0_u64);
    let (mut telemetry_calls, mut telemetry_bytes) = (0_u64, 0_u64);
    let (mut trace_calls, mut trace_bytes) = (0_u64, 0_u64);
    for repeat in 0..7 {
        let record = |measurement: Result<(u128, u64, u64), Box<dyn std::error::Error>>,
                      times: &mut [u128; 7],
                      calls: &mut u64,
                      bytes: &mut u64|
         -> Result<(), Box<dyn std::error::Error>> {
            let (ns, allocs, allocated_bytes) = measurement?;
            times[repeat] = ns;
            *calls += allocs;
            *bytes += allocated_bytes;
            Ok(())
        };
        match repeat % 3 {
            0 => {
                record(
                    measure(
                        &engine,
                        plan,
                        &mut workspace,
                        &mut off,
                        |_| {},
                        ITERATIONS_PER_REPEAT,
                    ),
                    &mut off_times,
                    &mut off_calls,
                    &mut off_bytes,
                )?;
                record(
                    measure(
                        &engine,
                        plan,
                        &mut workspace,
                        &mut observed,
                        StageTelemetry::reset,
                        ITERATIONS_PER_REPEAT,
                    ),
                    &mut telemetry_times,
                    &mut telemetry_calls,
                    &mut telemetry_bytes,
                )?;
                record(
                    measure(
                        &engine,
                        plan,
                        &mut workspace,
                        &mut trace_sink,
                        TraceTelemetrySink::reset,
                        ITERATIONS_PER_REPEAT,
                    ),
                    &mut trace_times,
                    &mut trace_calls,
                    &mut trace_bytes,
                )?;
            }
            1 => {
                record(
                    measure(
                        &engine,
                        plan,
                        &mut workspace,
                        &mut observed,
                        StageTelemetry::reset,
                        ITERATIONS_PER_REPEAT,
                    ),
                    &mut telemetry_times,
                    &mut telemetry_calls,
                    &mut telemetry_bytes,
                )?;
                record(
                    measure(
                        &engine,
                        plan,
                        &mut workspace,
                        &mut trace_sink,
                        TraceTelemetrySink::reset,
                        ITERATIONS_PER_REPEAT,
                    ),
                    &mut trace_times,
                    &mut trace_calls,
                    &mut trace_bytes,
                )?;
                record(
                    measure(
                        &engine,
                        plan,
                        &mut workspace,
                        &mut off,
                        |_| {},
                        ITERATIONS_PER_REPEAT,
                    ),
                    &mut off_times,
                    &mut off_calls,
                    &mut off_bytes,
                )?;
            }
            _ => {
                record(
                    measure(
                        &engine,
                        plan,
                        &mut workspace,
                        &mut trace_sink,
                        TraceTelemetrySink::reset,
                        ITERATIONS_PER_REPEAT,
                    ),
                    &mut trace_times,
                    &mut trace_calls,
                    &mut trace_bytes,
                )?;
                record(
                    measure(
                        &engine,
                        plan,
                        &mut workspace,
                        &mut off,
                        |_| {},
                        ITERATIONS_PER_REPEAT,
                    ),
                    &mut off_times,
                    &mut off_calls,
                    &mut off_bytes,
                )?;
                record(
                    measure(
                        &engine,
                        plan,
                        &mut workspace,
                        &mut observed,
                        StageTelemetry::reset,
                        ITERATIONS_PER_REPEAT,
                    ),
                    &mut telemetry_times,
                    &mut telemetry_calls,
                    &mut telemetry_bytes,
                )?;
            }
        }
    }
    let off_median_ns = median(off_times);
    let telemetry_median_ns = median(telemetry_times);
    let trace_median_ns = median(trace_times);
    let total_per_mode = TOTAL_PER_MODE;
    let final_capacity = workspace.buffer_capacity_snapshot();

    let pack_capacity_before = workspace.buffer_capacity_snapshot();
    ALLOC_CALLS.store(0, Ordering::Relaxed);
    ALLOC_BYTES.store(0, Ordering::Relaxed);
    let mut pack_elapsed = std::time::Duration::ZERO;
    for _ in 0..2_000 {
        let scored = engine.acquire_score(plan, &mut workspace, &mut off)?;
        let selected = scored.select_menu(&mut off);
        let pack_started = Instant::now();
        COUNTING.store(true, Ordering::SeqCst);
        let outcome = selected.pack(&[], &[], &mut off);
        COUNTING.store(false, Ordering::SeqCst);
        pack_elapsed += pack_started.elapsed();
        black_box((outcome.packed_ids(), outcome.summary.complete));
    }
    let pack_alloc_calls = ALLOC_CALLS.load(Ordering::Relaxed);
    let pack_alloc_bytes = ALLOC_BYTES.load(Ordering::Relaxed);
    let pack_capacity_after = workspace.buffer_capacity_snapshot();

    ALLOC_CALLS.store(0, Ordering::Relaxed);
    COUNTING.store(true, Ordering::SeqCst);
    let _positive_control = Vec::<u64>::with_capacity(8);
    COUNTING.store(false, Ordering::SeqCst);
    let positive_control_calls = ALLOC_CALLS.load(Ordering::Relaxed);

    ALLOC_CALLS.store(0, Ordering::Relaxed);
    COUNTING.store(true, Ordering::SeqCst);
    black_box(17_u64);
    COUNTING.store(false, Ordering::SeqCst);
    let allocation_free_control_calls = ALLOC_CALLS.load(Ordering::Relaxed);

    assert!(
        positive_control_calls > 0,
        "allocation-positive control was not detected"
    );
    assert_eq!(
        allocation_free_control_calls, 0,
        "allocation-free control was misclassified"
    );
    assert_eq!(
        warm_capacity, final_capacity,
        "warm scratch capacity grew during repeated queries"
    );
    assert_eq!(observed.returned_menu_size as usize, 24);

    let telemetry_overhead_pct = (telemetry_median_ns as f64 / off_median_ns as f64 - 1.0) * 100.0;
    let trace_overhead_pct = (trace_median_ns as f64 / off_median_ns as f64 - 1.0) * 100.0;
    println!(
        "{{\"record\":\"gen_engine_smoke_benchmark_v05\",\"profile\":\"GEN\",\"docs\":512,\"repeats_per_mode\":7,\"iterations_per_repeat\":10000,\"off_median_us\":{},\"aggregate_telemetry_median_us\":{},\"aggregate_overhead_pct\":{:.3},\"bounded_trace_median_us\":{},\"bounded_trace_overhead_pct\":{:.3},\"off_alloc_calls_per_query\":{:.3},\"off_alloc_bytes_per_query\":{:.3},\"aggregate_alloc_calls_per_query\":{:.3},\"aggregate_alloc_bytes_per_query\":{:.3},\"trace_alloc_calls_per_query\":{:.3},\"trace_alloc_bytes_per_query\":{:.3},\"trace_buffer_capacity\":1024,\"last_trace_events\":{},\"last_trace_dropped\":{},\"direct_pack_elapsed_us\":{},\"direct_pack_alloc_calls\":{},\"direct_pack_alloc_bytes\":{},\"direct_pack_scratch_stable\":{},\"warm_scratch_stable\":true,\"allocation_positive_control_calls\":{},\"allocation_free_control_calls\":{},\"telemetry_size_bytes\":{},\"last_pool\":{},\"last_menu\":{},\"last_packed\":{},\"last_query_m05_trigger_events\":{},\"last_query_m05_score_changes\":{}}}",
        off_median_ns / 1_000, telemetry_median_ns / 1_000, telemetry_overhead_pct,
        trace_median_ns / 1_000, trace_overhead_pct,
        off_calls as f64 / total_per_mode as f64, off_bytes as f64 / total_per_mode as f64,
        telemetry_calls as f64 / total_per_mode as f64, telemetry_bytes as f64 / total_per_mode as f64,
        trace_calls as f64 / total_per_mode as f64, trace_bytes as f64 / total_per_mode as f64,
        trace_sink.events().len(), trace_sink.dropped_events(),
        pack_elapsed.as_micros(), pack_alloc_calls, pack_alloc_bytes,
        pack_capacity_before == pack_capacity_after,
        positive_control_calls, allocation_free_control_calls,
        StageTelemetry::byte_size(), observed.candidate_pool_size,
        observed.returned_menu_size, observed.used_items,
        observed.activity(MechanismId::M05_2Passive).triggered,
        observed.activity(MechanismId::M05_2Passive).output_changes,
    );
    Ok(())
}
