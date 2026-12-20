use abyss_chiasma_folded_eye_f01_r::fixed::{Edit, Fixed};
use abyss_chiasma_folded_eye_f01_r::cert::{endpoint_factorized_interval, EndpointResult};
use chiasma_f01r_phase_h_a003::{
    certify_producer_receipt, checkpoint_encode, checkpoint_verify,
    consume_certified_transition, issue_receipt, scalar_path_bound, Channel, ChannelBody,
    FieldSummary, HistoricalAnchor, Invalidation, SummaryEpochGate,
};
use chiasma_f01r_phase_h_a003::CertifiedTransition;
use chiasma_f01r_phase_h_a003_a002::{
    after_score, apply_edits, decode_wire, encode_wire, hex, load_metadata, sha256,
    sparse_delta, stage_fixture, write_checkpoint, CaseMeta, Source, WireReceipt,
    BRANCH, GENERATION, MAX_DIM, RECORD_BYTES, RESIDUAL, STREAM,
};
use hashbrown::HashMap;
use std::alloc::{GlobalAlloc, Layout, System};
use std::env;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{mpsc, Arc};
use std::thread;
use std::time::{Duration, Instant};

struct CountingAllocator;
static LIVE: AtomicU64 = AtomicU64::new(0);
static PEAK: AtomicU64 = AtomicU64::new(0);
static ALLOCS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);

unsafe impl GlobalAlloc for CountingAllocator {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let p = System.alloc(layout);
        if !p.is_null() { record_alloc(layout.size() as u64); }
        p
    }
    unsafe fn dealloc(&self, p: *mut u8, layout: Layout) {
        if !p.is_null() { LIVE.fetch_sub(layout.size() as u64, Ordering::Relaxed); }
        System.dealloc(p, layout)
    }
    unsafe fn realloc(&self, p: *mut u8, old: Layout, new_size: usize) -> *mut u8 {
        let q = System.realloc(p, old, new_size);
        if !q.is_null() {
            let old_size = old.size() as i64;
            let new = new_size as i64;
            if new >= old_size { record_alloc((new - old_size) as u64); }
            else { LIVE.fetch_sub((old_size - new) as u64, Ordering::Relaxed); }
        }
        q
    }
}

#[global_allocator]
static GLOBAL: CountingAllocator = CountingAllocator;

fn record_alloc(bytes: u64) {
    ALLOCS.fetch_add(1, Ordering::Relaxed);
    ALLOC_BYTES.fetch_add(bytes, Ordering::Relaxed);
    let live = LIVE.fetch_add(bytes, Ordering::Relaxed) + bytes;
    let mut peak = PEAK.load(Ordering::Relaxed);
    while live > peak {
        match PEAK.compare_exchange_weak(peak, live, Ordering::Relaxed, Ordering::Relaxed) {
            Ok(_) => break,
            Err(current) => peak = current,
        }
    }
}

#[derive(Clone, Copy)]
struct AllocSnapshot { live: u64, peak: u64, allocations: u64, bytes: u64 }
fn alloc_snapshot() -> AllocSnapshot {
    AllocSnapshot { live: LIVE.load(Ordering::Relaxed), peak: PEAK.load(Ordering::Relaxed),
        allocations: ALLOCS.load(Ordering::Relaxed), bytes: ALLOC_BYTES.load(Ordering::Relaxed) }
}

struct Envelope {
    row: usize,
    meta: CaseMeta,
    q: Arc<[u32]>,
    x: Arc<[u32]>,
    before: Fixed<20>,
    after: Fixed<20>,
    certificate: Arc<CertifiedTransition>,
    frame: Arc<[u8]>,
    digest: [u8; 32],
    producer_ns: u128,
}

#[derive(Clone, Copy, Default)]
struct Stages { delivery: u128, invalidation: u128, consumer: u128, fallback: u128, emission: u128 }

struct ArmOutput {
    line: String,
    stage: Stages,
    fallback: bool,
    direct_reads: usize,
}

const ARMS: [&str; 6] = [
    "E0_DIRECT_EXACT", "E1_SCALAR_ALLOWANCE", "E2_ASYNC_RELATIONAL",
    "E3_SIGNED_SPARSE_640", "E4_HYBRID_PORTFOLIO", "E5_ADAPTIVE_REBASE",
];

fn produce_all(cases: Vec<CaseMeta>, slab: PathBuf, cold: bool, measure: bool) -> Result<Vec<Envelope>, String> {
    let (tx, rx) = mpsc::sync_channel::<Result<Envelope, String>>(1);
    let producer = thread::Builder::new().name("a002-stream-producer".into()).spawn(move || {
        let mut source = match Source::open(&slab, cold) { Ok(v) => v, Err(e) => { let _ = tx.send(Err(e)); return; } };
        for (row, meta) in cases.into_iter().enumerate() {
            let started = measure.then(Instant::now);
            let result = (|| -> Result<Envelope, String> {
                let (q, x) = source.old_vectors(row, meta.dimension)?;
                let q2 = apply_edits(&q, &meta.q_edits)?;
                let x2 = apply_edits(&x, &meta.x_edits)?;
                let before = Fixed::<20>::recompute(&q, &x).map_err(|e| format!("producer before: {e:?}"))?;
                let after = Fixed::<20>::recompute(&q2, &x2).map_err(|e| format!("producer after: {e:?}"))?;
                let receipt = issue_receipt(STREAM, BRANCH, GENERATION, 0, &q, &x, &q2, &x2, vec![0, 0], RESIDUAL)
                    .map_err(|e| format!("receipt issue: {e:?}"))?;
                let certificate = certify_producer_receipt(&receipt, STREAM, BRANCH, GENERATION, 0,
                    &q, &x, &q2, &x2, &[0, 0], RESIDUAL).map_err(|e| format!("receipt admission: {e:?}"))?;
                let wire = WireReceipt { row: row as u32, id: meta.id, dimension: meta.dimension as u32,
                    from_epoch: receipt.from_epoch, to_epoch: receipt.to_epoch,
                    q_edits: meta.q_edits.clone(), x_edits: meta.x_edits.clone(), after_bits: after.round_to_f32_bits() };
                let frame = encode_wire(&wire);
                let digest = sha256(&frame);
                Ok(Envelope { row, meta, q: Arc::from(q), x: Arc::from(x), before, after,
                    certificate: Arc::new(certificate), frame: Arc::from(frame), digest, producer_ns: 0 })
            })();
            match result {
                Ok(mut envelope) => { envelope.producer_ns = started.map_or(0, |t| t.elapsed().as_nanos()); if tx.send(Ok(envelope)).is_err() { return; } }
                Err(error) => { let _ = tx.send(Err(error)); return; }
            }
        }
    }).map_err(|e| format!("producer thread: {e}"))?;
    let mut out = Vec::new();
    while let Ok(message) = rx.recv() { out.push(message?); }
    producer.join().map_err(|_| "producer panic".to_string())?;
    Ok(out)
}

fn make_json_line(env: &Envelope, arm: usize, score: Fixed<20>, fallback: bool, selected: &'static str, deliveries: usize) -> String {
    let winner = if score.cmp_signed(&env.before).is_gt() { 1 } else { 0 };
    let status = if fallback || arm == 0 || arm == 5 && selected == "E0_DIRECT_EXACT" { "CERTIFIED_DIRECT" } else { "CERTIFIED_SELECTIVE" };
    format!("{{\"schema\":\"CHIASMA-A003-A002-RESULT-V01\",\"population\":\"{}\",\"case\":{},\"row\":{},\"dimension\":{},\"arm\":\"{}\",\"status\":\"{}\",\"before_bits\":\"{:08x}\",\"after_bits\":\"{:08x}\",\"before_fixed\":\"{}\",\"after_fixed\":\"{}\",\"winner_id\":{},\"tie_rule\":\"lower_id_wins\",\"fallback\":{},\"selected_path\":\"{}\",\"fanout_outputs\":{},\"receipt_sha256\":\"{}\"}}",
        env.meta.population, env.meta.id, env.row, env.meta.dimension, ARMS[arm], status,
        env.before.round_to_f32_bits(), score.round_to_f32_bits(), env.before.to_hex(), score.to_hex(), winner,
        fallback, selected, deliveries, hex(&env.digest))
}

fn direct_scores(env: &Envelope, source: &mut Source, override_after: Option<(&[u32], &[u32])>) -> Result<(Fixed<20>, Fixed<20>), String> {
    if let Some((q2, x2)) = override_after {
        let before = Fixed::<20>::recompute(&env.q, &env.x).map_err(|e| format!("direct before: {e:?}"))?;
        let after = Fixed::<20>::recompute(q2, x2).map_err(|e| format!("direct after: {e:?}"))?;
        Ok((before, after))
    } else { source.direct_scores(env.row, env.meta.dimension) }
}

fn consume_arm(arm: usize, env: &Envelope, source: &mut Source, fanout: usize,
    override_after: Option<(&[u32], &[u32])>, measure: bool) -> Result<ArmOutput, String> {
    let (tx, rx) = mpsc::sync_channel::<Vec<u8>>(1);
    let mut stages = Stages::default();
    let mut expected_score = None;
    let mut any_fallback = false;
    let mut direct_reads = 0usize;
    let mut emission_ns = 0u128;
    let mut selected = if arm == 5 { "E4_HYBRID_PORTFOLIO" } else { ARMS[arm] };
    let mut state_index = HashMap::with_capacity(1);
    state_index.insert(env.meta.id, env.row);
    let _stable_row = *state_index.get(&env.meta.id).ok_or("stable identity index missing")?;

    for _eye in 0..fanout {
        let started = measure.then(Instant::now);
        let frame = env.frame.to_vec();
        tx.send(frame).map_err(|e| format!("consumer transport send: {e}"))?;
        let received = rx.recv().map_err(|e| format!("consumer transport receive: {e}"))?;
        if sha256(&received) != env.digest { return Err("receipt digest mismatch".into()); }
        let wire = decode_wire(&received)?;
        if wire.row as usize != env.row || wire.id != env.meta.id || wire.dimension as usize != env.meta.dimension
            || wire.q_edits.as_slice() != env.meta.q_edits.as_slice() || wire.x_edits.as_slice() != env.meta.x_edits.as_slice()
            || wire.after_bits != env.after.round_to_f32_bits() {
            return Err("delivered receipt identity mismatch".into());
        }
        stages.delivery += started.map_or(0, |t| t.elapsed().as_nanos());

        let started = measure.then(Instant::now);
        let anchors: Vec<usize> = wire.q_edits.iter().chain(&wire.x_edits).map(|e| e.index).collect();
        let mut summaries: Vec<_> = [2usize, 4, 8, 16, 32].iter().map(|&m| FieldSummary::compile(m, wire.from_epoch, BRANCH, GENERATION, RESIDUAL as u128, &anchors)).collect();
        let mut gate = SummaryEpochGate { epoch: wire.from_epoch, branch: BRANCH, generation: GENERATION };
        if !gate.observe_transition(&mut summaries, wire.from_epoch, wire.to_epoch, BRANCH, GENERATION)
            || summaries.iter().any(|s| s.query(wire.to_epoch, BRANCH, GENERATION).is_some()) {
            return Err("stale summary or conflicting epoch".into());
        }
        stages.invalidation += started.map_or(0, |t| t.elapsed().as_nanos());

        let mut fallback = false;
        let mut path_selected = selected;
        let started = measure.then(Instant::now);
        let mut score = match arm {
            0 => {
                let (before, after) = direct_scores(env, source, override_after)?;
                direct_reads += 1;
                if before != env.before { return Err("direct baseline score mismatch".into()); }
                after
            }
            1 => {
                let q2 = apply_edits(&env.q, &wire.q_edits)?;
                let x2 = apply_edits(&env.x, &wire.x_edits)?;
                let bound = scalar_path_bound(&env.q, &env.x, &q2, &x2).map_err(|e| format!("E1 bound: {e:?}"))?;
                if bound.is_zero() { env.before } else { fallback = true; env.before }
            }
            2 => {
                let delta = sparse_delta(&env.q, &env.x, &wire.q_edits, &wire.x_edits)?;
                after_score(env.before, delta)?
            }
            3 => {
                let (_, _, exact) = consume_certified_transition(&env.certificate, STREAM, BRANCH, GENERATION,
                    wire.from_epoch, &env.q, &env.x, env.before).map_err(|e| format!("E3 sparse fold: {e:?}"))?;
                exact
            }
            4 => {
                // The frozen fixtures carry no admitted multianchor lineage. The
                // hybrid arm therefore refuses certification and uses exact fallback.
                let mut body = ChannelBody { live: Vec::new(), private_residual: RESIDUAL as u128 };
                body.promote(Channel { id: 1, weights: Vec::new(), amplitude: 0 });
                body.condense(1).map_err(|e| format!("E4 residual condensation: {e}"))?;
                let _radius = body.live_residual_bound(1).map_err(|e| format!("E4 residual: {e}"))?;
                let _anchor = HistoricalAnchor { id: 0, branch: BRANCH, epoch: 0, latent_b: None, revoked: true };
                fallback = true;
                env.before
            }
            _ => {
                let sparse_work = 4 * (wire.q_edits.len() + wire.x_edits.len()) + wire.q_edits.len() + wire.x_edits.len();
                let direct_work = 2 * env.meta.dimension;
                if direct_work <= sparse_work || env.meta.dimension > MAX_DIM {
                    selected = "E0_DIRECT_EXACT"; path_selected = selected;
                    let (before, after) = direct_scores(env, source, override_after)?;
                    direct_reads += 1;
                    if before != env.before { return Err("E5 bypass baseline mismatch".into()); }
                    after
                } else {
                    // The operation-count guard admitted the hybrid, but this
                    // frozen population has no two-anchor witness. Rebase falls
                    // back to exact source acquisition.
                    selected = "E4_HYBRID_PORTFOLIO"; path_selected = selected;
                    let mut body = ChannelBody { live: Vec::new(), private_residual: RESIDUAL as u128 };
                    body.promote(Channel { id: 1, weights: Vec::new(), amplitude: 0 });
                    body.condense(1).map_err(|e| format!("E5 condensation: {e}"))?;
                    let _rebase = body.should_rebase(wire.q_edits.len() + wire.x_edits.len(), 0, 1, 5,
                        env.meta.dimension, 1, 1).map_err(|e| format!("E5 rebase gate: {e}"))?;
                    fallback = true;
                    env.before
                }
            }
        };
        if arm == 1 && !fallback { score = env.before; }
        if fallback { any_fallback = true; }
        stages.consumer += started.map_or(0, |t| t.elapsed().as_nanos());

        if fallback {
            let started = measure.then(Instant::now);
            let (before, after) = direct_scores(env, source, override_after)?;
            direct_reads += 1;
            if before != env.before { return Err("fallback baseline score mismatch".into()); }
            score = after;
            stages.fallback += started.map_or(0, |t| t.elapsed().as_nanos());
        }
        if score != env.after || score.round_to_f32_bits() != wire.after_bits { return Err(format!("{} output mismatch", ARMS[arm])); }
        if let Some(prior) = expected_score { if prior != score { return Err("fanout result disagreement".into()); } }
        expected_score = Some(score);
        if arm == 5 { selected = path_selected; }
        let started = measure.then(Instant::now);
        let eye_certificate = make_json_line(env, arm, score, fallback, path_selected, 1);
        std::hint::black_box(eye_certificate.as_bytes());
        emission_ns += started.map_or(0, |t| t.elapsed().as_nanos());
    }
    let score = expected_score.ok_or("empty fanout")?;
    let started = measure.then(Instant::now);
    let line = make_json_line(env, arm, score, any_fallback, selected, fanout);
    std::hint::black_box(line.as_bytes());
    stages.emission = emission_ns + started.map_or(0, |t| t.elapsed().as_nanos());
    Ok(ArmOutput { line, stage: stages, fallback: any_fallback, direct_reads })
}

fn percentile(v: &mut [u128], p: usize) -> u128 {
    if v.is_empty() { return 0; }
    v.sort_unstable();
    let rank = (v.len() * p + 99) / 100;
    v[rank.saturating_sub(1).min(v.len() - 1)]
}

fn run_cell(fixture: &Path, slab: &Path, population: &str, cold: bool, fanout: usize, replicate: usize, rounds: usize) -> Result<(), String> {
    if ![1, 4, 16, 64].contains(&fanout) { return Err("fanout outside frozen matrix".into()); }
    let cases: Vec<_> = load_metadata(fixture)?.into_iter().filter(|c| c.population == population).collect();
    if cases.is_empty() { return Err("population has no cases".into()); }
    let envelope_started = Instant::now();
    let envelopes = produce_all(cases, slab.to_path_buf(), cold, true)?;
    let producer_wall_ns = envelope_started.elapsed().as_nanos();
    let producer_work_ns: u128 = envelopes.iter().map(|e| e.producer_ns).sum();
    if envelopes.len() != 48 { return Err(format!("frozen population row count {}, expected 48", envelopes.len())); }
    let checkpoint_path = slab.with_file_name(format!("checkpoint-{population}-{fanout}-{}-{replicate}.bin", if cold { "cold" } else { "warm" }));
    let checkpoint_started = Instant::now();
    let checkpoint_size = write_checkpoint(&checkpoint_path, GENERATION, BRANCH, &envelopes[0].q, &envelopes[0].x)?;
    let checkpoint_data = fs::read(&checkpoint_path).map_err(|e| format!("checkpoint readback: {e}"))?;
    let (checkpoint_generation, checkpoint_branch, checkpoint_q, checkpoint_x, _) = checkpoint_verify(&checkpoint_data)?;
    if checkpoint_generation != GENERATION || checkpoint_branch != BRANCH || checkpoint_q != envelopes[0].q.as_ref()
        || checkpoint_x != envelopes[0].x.as_ref() {
        return Err("checkpoint exact identity mismatch".into());
    }
    let checkpoint_roundtrip_ns = checkpoint_started.elapsed().as_nanos();
    let mut direct = Source::open(slab, cold)?;
    let mut samples: Vec<Vec<u128>> = (0..6).map(|_| Vec::with_capacity(rounds)).collect();
    let mut decomposed = vec![Stages::default(); 6];
    let mut fallback_counts = vec![0usize; 6];
    let mut direct_read_counts = vec![0usize; 6];
    let mut allocated_bytes = vec![0u64; 6];
    let mut allocation_counts = vec![0u64; 6];
    let mut arm_peak_bytes = vec![0u64; 6];
    let mut arm_live_growth = vec![0u64; 6];
    let mut last_outputs: HashMap<(usize, u32), ArmOutput> = HashMap::new();
    let mut rng = (0x9e37_79b9_7f4a_7c15u64 ^ replicate as u64 ^ fanout as u64 ^ population.len() as u64).max(1);

    for round in 0..rounds {
        let mut order = [0usize, 1, 2, 3, 4, 5];
        for i in (1..order.len()).rev() {
            rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17;
            order.swap(i, (rng as usize) % (i + 1));
        }
        for arm in order {
            PEAK.store(LIVE.load(Ordering::Relaxed), Ordering::Relaxed);
            let alloc_before = alloc_snapshot();
            let started = Instant::now();
            let mut per_arm = Stages::default();
            for env in &envelopes {
                let output = consume_arm(arm, env, &mut direct, fanout, None, true)?;
                per_arm.delivery += output.stage.delivery;
                per_arm.invalidation += output.stage.invalidation;
                per_arm.consumer += output.stage.consumer;
                per_arm.fallback += output.stage.fallback;
                per_arm.emission += output.stage.emission;
                fallback_counts[arm] += usize::from(output.fallback);
                direct_read_counts[arm] += output.direct_reads;
                if round + 1 == rounds { last_outputs.insert((arm, env.meta.id), output); }
            }
            samples[arm].push(started.elapsed().as_nanos());
            decomposed[arm].delivery += per_arm.delivery;
            decomposed[arm].invalidation += per_arm.invalidation;
            decomposed[arm].consumer += per_arm.consumer;
            decomposed[arm].fallback += per_arm.fallback;
            decomposed[arm].emission += per_arm.emission;
            let alloc_after = alloc_snapshot();
            allocated_bytes[arm] = allocated_bytes[arm].saturating_add(alloc_after.bytes.saturating_sub(alloc_before.bytes));
            allocation_counts[arm] = allocation_counts[arm].saturating_add(alloc_after.allocations.saturating_sub(alloc_before.allocations));
            arm_peak_bytes[arm] = arm_peak_bytes[arm].max(alloc_after.peak);
            arm_live_growth[arm] = arm_live_growth[arm].max(alloc_after.live.saturating_sub(alloc_before.live));
        }
    }

    for arm in 0..6 {
        for env in &envelopes {
            let out = last_outputs.remove(&(arm, env.meta.id)).ok_or("missing final result")?;
            let mut stdout = io::stdout().lock();
            writeln!(stdout, "A002_RESULT {}", out.line).map_err(|e| format!("stdout result: {e}"))?;
            stdout.flush().map_err(|e| format!("stdout flush: {e}"))?;
        }
        let mut times = samples[arm].clone();
        let p50 = percentile(&mut times, 50);
        let p95 = percentile(&mut times, 95);
        let p99 = percentile(&mut times, 99);
        let iqr = percentile(&mut times, 75).saturating_sub(percentile(&mut times, 25));
        let stage = decomposed[arm];
        let denom = rounds as u128 * envelopes.len() as u128 * fanout as u128;
        let serialized_bytes: usize = envelopes.iter().map(|e| e.frame.len() * fanout).sum();
        let producer_per_output = producer_wall_ns / (envelopes.len() as u128 * fanout as u128);
        let direct_bytes = (direct_read_counts[arm] as u64 / rounds as u64).saturating_mul(RECORD_BYTES as u64);
        let fallback_outputs = fallback_counts[arm] / rounds;
        let live = LIVE.load(Ordering::Relaxed);
        println!("A002_ECONOMIC {{\"schema\":\"CHIASMA-A003-A002-ECONOMIC-V04\",\"population\":\"{}\",\"replicate\":{},\"fanout\":{},\"stratum\":\"{}\",\"arm\":\"{}\",\"sample_count\":{},\"p50_ns\":{},\"p95_ns\":{},\"p99_ns\":{},\"iqr_ns\":{},\"producer_total_ns\":{},\"producer_work_ns\":{},\"producer_amortized_ns_per_eye_case\":{},\"delivery_ns_per_eye_case\":{},\"invalidation_ns_per_eye_case\":{},\"consumer_ns_per_eye_case\":{},\"fallback_ns_per_eye_case\":{},\"certificate_emission_ns_per_eye_case\":{},\"total_complete_ns_per_eye_case\":{},\"serialized_receipt_bytes_per_round\":{},\"logical_direct_bytes_per_round\":{},\"direct_file_bytes_per_round\":{},\"fallback_outputs_per_round\":{},\"allocator_live_growth_during_arm\":{},\"allocator_live_bytes_process_retained\":{},\"allocator_peak_bytes_during_arm\":{},\"allocator_alloc_count_during_arm\":{},\"allocator_bytes_during_arm\":{},\"checkpoint_bytes\":{},\"checkpoint_roundtrip_ns\":{},\"delivered_outputs\":{},\"fallback_reason\":\"{}\",\"timing_order\":\"randomized_per_round\",\"producer_wall_includes_thread_channel\":true}}",
            population, replicate, fanout, if cold { "COLD_FILE_BACKED_NO_BUFFERING" } else { "WARM_RESIDENT_MMAP" }, ARMS[arm], rounds,
            p50, p95, p99, iqr, producer_wall_ns, producer_work_ns, producer_per_output,
            stage.delivery / denom, stage.invalidation / denom, stage.consumer / denom, stage.fallback / denom,
            stage.emission / denom, (producer_per_output + stage.delivery / denom + stage.invalidation / denom + stage.consumer / denom + stage.fallback / denom + stage.emission / denom),
            serialized_bytes, direct_bytes, if cold { direct_bytes } else { 0 }, fallback_outputs, arm_live_growth[arm], live, arm_peak_bytes[arm], allocation_counts[arm], allocated_bytes[arm], checkpoint_size, checkpoint_roundtrip_ns,
            rounds * envelopes.len() * fanout, if arm == 4 || arm == 5 && fallback_outputs > 0 { "NO_ADMITTED_MULTIANCHOR_LINEAGE" } else if arm == 1 { "SCALAR_BOUND_UNRESOLVED_EXACT_FALLBACK" } else { "none" });
    }
    Ok(())
}

fn controls() -> Result<(), String> {
    let one = [0x3f80_0000u32, 0x3f80_0000];
    let q2 = [0xbf80_0000u32, 0x3f80_0000];
    let x = one;
    let good = issue_receipt(1, 1, 1, 0, &one, &x, &q2, &x, vec![1], 0).map_err(|e| format!("{e:?}"))?;
    let mut refused = 0;
    let mut bad = good.clone(); bad.q_edits.clear(); refused += certify_producer_receipt(&bad, 1, 1, 1, 0, &one, &x, &q2, &x, &[1], 0).is_err() as usize;
    let mut bad = good.clone(); bad.q_edits.push(bad.q_edits[0]); bad.complete_edit_count += 1; refused += certify_producer_receipt(&bad, 1, 1, 1, 0, &one, &x, &q2, &x, &[1], 0).is_err() as usize;
    let mut bad = good.clone(); bad.from_epoch = 1; bad.to_epoch = 2; refused += certify_producer_receipt(&bad, 1, 1, 1, 0, &one, &x, &q2, &x, &[1], 0).is_err() as usize;
    refused += certify_producer_receipt(&good, 1, 7, 1, 0, &one, &x, &q2, &x, &[1], 0).is_err() as usize;
    let mut bad = good.clone(); bad.declared_after_bits ^= 1; refused += certify_producer_receipt(&bad, 1, 1, 1, 0, &one, &x, &q2, &x, &[1], 0).is_err() as usize;

    let qz = [0u32]; let xp = [0x3f80_0000]; let qn = [0x8000_0000];
    let zr = issue_receipt(2, 1, 1, 0, &qz, &xp, &qn, &xp, vec![], 0).map_err(|e| format!("{e:?}"))?;
    let zc = certify_producer_receipt(&zr, 2, 1, 1, 0, &qz, &xp, &qn, &xp, &[], 0).map_err(|e| format!("{e:?}"))?;
    let (signed_zero, _, _) = consume_certified_transition(&zc, 2, 1, 1, 0, &qz, &xp, Fixed::<20>::zero()).map_err(|e| format!("{e:?}"))?;

    let mut invalidations = 0usize; let mut stale = 0usize;
    let mut sequence_checks = 0usize; let mut conflict_refusals = 0usize;
    for m in [2, 4, 8, 16, 32] { for why in [Invalidation::MutationCommit, Invalidation::ChannelRetirement, Invalidation::BranchSwitch, Invalidation::AnchorRevocation] {
        let mut summary = FieldSummary::compile(m, 0, 1, 1, 0, &[0, 1]);
        summary.invalidate(why);
        if summary.query(0, 1, 1).is_none() { invalidations += 1; } else { stale += 1; }
    }
        let bound = 0;
        let mut unapplied = FieldSummary::compile(m, 0, 1, 1, bound, &[0, 1]);
        unapplied.invalidate(Invalidation::MutationCommit);
        if unapplied.query(0, 1, 1).is_none() && unapplied.query(1, 1, 1).is_none() { sequence_checks += 1; } else { stale += 1; }
        let mut gate = SummaryEpochGate { epoch: 0, branch: 1, generation: 1 };
        let mut committed = vec![FieldSummary::compile(m, 0, 1, 1, bound, &[0, 1])];
        if gate.observe_transition(&mut committed, 0, 1, 1, 1) && committed[0].query(1, 1, 1).is_none() { sequence_checks += 1; } else { stale += 1; }
        let mut conflicting = vec![FieldSummary::compile(m, 1, 1, 1, bound, &[0, 1])];
        if !gate.observe_transition(&mut conflicting, 0, 1, 1, 1) && conflicting[0].query(1, 1, 1).is_none() { conflict_refusals += 1; } else { stale += 1; }
    }
    let revoked = HistoricalAnchor { id: 2, branch: 1, epoch: 0, latent_b: Some(1), revoked: true }
        .factorized_at(1, 1, true, 1, 1, (0, 0), 1).map_err(|e| e)?;
    let score_only = HistoricalAnchor { id: 3, branch: 1, epoch: 0, latent_b: None, revoked: false }
        .factorized_at(1, 0, true, 1, 1, (0, 0), 1).map_err(|e| e)?;
    let readmitted = HistoricalAnchor { id: 4, branch: 1, epoch: 1, latent_b: Some(1), revoked: false }
        .factorized_at(1, 1, true, 1, 0, (-1, 1), 1).map_err(|e| e)?;
    let oscillation = endpoint_factorized_interval(1, 0, Some(5), (-1, 1), 1).map_err(|e| format!("{e:?}"))?
        == EndpointResult::Interval { lo: 4, hi: 6 }
        && endpoint_factorized_interval(0, 0, Some(5), (-2, 2), 1).map_err(|e| format!("{e:?}"))?
        == EndpointResult::Interval { lo: 0, hi: 0 };
    let mut body = ChannelBody::default();
    body.promote(Channel { id: 8, weights: vec![1, -1], amplitude: 1 });
    body.condense(8).map_err(|e| format!("{e}"))?;
    let residual = body.private_residual;
    let bound_static = body.live_residual_bound(1).map_err(|e| format!("{e}"))?;
    let bound_live = body.live_residual_bound(10).map_err(|e| format!("{e}"))?;
    let low_rebase = body.should_rebase(1, 0, 1, 5, 100, 1, 100).map_err(|e| format!("{e}"))?;
    let high_rebase = body.should_rebase(50, 0, 1, 5, 100, 1, 100).map_err(|e| format!("{e}"))?;
    let pre_a = Fixed::<20>::recompute(&[0x3f80_0000], &[0x3300_0000]).map_err(|e| format!("{e:?}"))?;
    let pre_b = Fixed::<20>::zero();
    let post_a = Fixed::<20>::recompute(&[0x3f80_0000, 0x3f80_0000], &[0x3300_0000, 0x3f80_0000]).map_err(|e| format!("{e:?}"))?;
    let post_b = Fixed::<20>::recompute(&[0x3f80_0000, 0x3f80_0000], &[0, 0x3f80_0000]).map_err(|e| format!("{e:?}"))?;
    let binade = pre_a.cmp_signed(&pre_b).is_gt() && post_a.cmp_signed(&post_b).is_gt()
        && post_a.round_to_f32_bits() == post_b.round_to_f32_bits();
    let q = [0x3f80_0000u32]; let xx = [0x3f80_0000u32];
    let checkpoint = checkpoint_encode(4, 9, &q, &xx)?;
    let (g, b, rq, rx, rs) = checkpoint_verify(&checkpoint)?;
    let checkpoint_ok = g == 4 && b == 9 && rq == q && rx == xx && rs == Fixed::<20>::recompute(&q, &xx).map_err(|e| format!("{e:?}"))?;
    let revoked_ok = format!("{:?}", revoked).contains("RefusedAnchorUnavailable");
    let score_only_ok = format!("{:?}", score_only).contains("RefusedAnchorUnavailable");
    let readmission_ok = readmitted == EndpointResult::Interval { lo: 0, hi: 2 };
    println!("A002_CONTROL {{\"schema\":\"CHIASMA-A003-A002-CONTROLS-V02\",\"receipt_controls\":5,\"receipt_refusals\":{},\"signed_zero_preserved\":{},\"summary_invalidations\":{},\"unapplied_and_conflict_sequences\":{},\"conflicting_commit_refusals\":{},\"stale_summary_leaks\":{},\"oscillation_endpoint_zero\":{},\"query_norm_static_bound\":{},\"query_norm_live_bound\":{},\"condensed_residual\":{},\"densifying_low_rebase\":{},\"densifying_high_rebase\":{},\"binade_crossing_common_translation\":{},\"revoked_anchor_refused\":{},\"score_only_anchor_refused\":{},\"clean_readmission_pass\":{},\"checkpoint_roundtrip\":{}}}",
        refused, signed_zero[0] == 0x8000_0000, invalidations, sequence_checks, conflict_refusals, stale,
        oscillation, bound_static, bound_live, residual, low_rebase, high_rebase, binade, revoked_ok, score_only_ok, readmission_ok, checkpoint_ok);
    if refused != 5 || signed_zero[0] != 0x8000_0000 || invalidations != 20 || sequence_checks != 10
        || conflict_refusals != 5 || stale != 0 || !oscillation || bound_live != 10 * bound_static
        || low_rebase || !high_rebase || !binade || !revoked_ok || !score_only_ok || !readmission_ok || !checkpoint_ok {
        return Err("A002 controls failed".into());
    }
    Ok(())
}

fn parity(fixture: &Path, slab: &Path, population: &str, cold: bool) -> Result<(), String> {
    let cases: Vec<_> = load_metadata(fixture)?.into_iter().filter(|c| c.population == population).collect();
    let envelopes = produce_all(cases, slab.to_path_buf(), cold, false)?;
    let mut direct = Source::open(slab, cold)?;
    for arm in 0..6 { for env in &envelopes {
        let output = consume_arm(arm, env, &mut direct, 1, None, false)?;
        println!("A002_RESULT {}", output.line);
    }}
    Ok(())
}

fn overlap(fixture: &Path, slab: &Path, population: &str, cold: bool) -> Result<(), String> {
    let cases: Vec<_> = load_metadata(fixture)?.into_iter().filter(|c| c.population == population).collect();
    let (base_row, base) = cases.iter().enumerate().max_by_key(|(_, c)| c.dimension).ok_or("empty overlap population")?;
    let mut source = Source::open(slab, cold)?;
    let (q0, x0) = source.old_vectors(base_row, base.dimension)?;
    let initial_score = Fixed::<20>::recompute(&q0, &x0).map_err(|e| format!("overlap initial score: {e:?}"))?;
    #[derive(Clone)]
    struct Generation { epoch: u64, q: Arc<[u32]>, x: Arc<[u32]>, score: Fixed<20> }
    let mut retained: Vec<Arc<Generation>> = vec![Arc::new(Generation { epoch: 0, q: Arc::from(q0), x: Arc::from(x0), score: initial_score })];
    let mut pins: HashMap<(u32, u64), Arc<Generation>> = HashMap::with_capacity(8);
    let mut revoked_midstream = false;
    let mut readmitted_epoch = None;

    for from_epoch in 0..4u64 {
        let previous = Arc::clone(retained.last().ok_or("missing previous generation")?);
        let mut q2 = previous.q.to_vec();
        let mut x2 = previous.x.to_vec();
        let qi = from_epoch as usize % base.dimension;
        let xi = (from_epoch as usize + 1) % base.dimension;
        let q_new = if q2[qi] == 0x3f80_0000 { 0xbf80_0000 } else { 0x3f80_0000 };
        let x_new = if x2[xi] == 0xbf80_0000 { 0x3f80_0000 } else { 0xbf80_0000 };
        q2[qi] = q_new;
        x2[xi] = x_new;
        let mut q_edits = smallvec::SmallVec::<[Edit; 8]>::new();
        let mut x_edits = smallvec::SmallVec::<[Edit; 8]>::new();
        q_edits.push(Edit { index: qi, bits: q_new });
        x_edits.push(Edit { index: xi, bits: x_new });
        let meta = CaseMeta { population: population.to_owned(), id: base.id, dimension: base.dimension, q_edits: q_edits.clone(), x_edits: x_edits.clone() };
        let after = Fixed::<20>::recompute(&q2, &x2).map_err(|e| format!("overlap after score: {e:?}"))?;
        let row = base_row;
        let receipt = issue_receipt(STREAM, BRANCH, GENERATION, from_epoch, &previous.q, &previous.x, &q2, &x2, vec![0, 0], RESIDUAL)
            .map_err(|e| format!("overlap receipt issue: {e:?}"))?;
        let certificate = certify_producer_receipt(&receipt, STREAM, BRANCH, GENERATION, from_epoch,
            &previous.q, &previous.x, &q2, &x2, &[0, 0], RESIDUAL).map_err(|e| format!("overlap admission: {e:?}"))?;
        let wire = WireReceipt { row: row as u32, id: meta.id, dimension: meta.dimension as u32,
            from_epoch, to_epoch: from_epoch + 1, q_edits, x_edits,
            after_bits: after.round_to_f32_bits() };
        let frame = encode_wire(&wire);
        let env = Envelope { row, meta, q: Arc::clone(&previous.q), x: Arc::clone(&previous.x), before: previous.score,
            after, certificate: Arc::new(certificate), digest: sha256(&frame), frame: Arc::from(frame), producer_ns: 0 };
        let mut direct = Source::open(slab, false)?;
        for arm in 0..6 {
            let result = consume_arm(arm, &env, &mut direct, 4, Some((&q2, &x2)), false)?;
            let winner = if after.cmp_signed(&previous.score).is_gt() { 1 } else { 0 };
            println!("A002_OVERLAP_ARM {{\"schema\":\"CHIASMA-A003-A002-OVERLAP-ARM-V02\",\"population\":\"{}\",\"case\":{},\"dimension\":{},\"arm\":\"{}\",\"from_epoch\":{},\"to_epoch\":{},\"eyes\":4,\"delivered_outputs\":4,\"fallback\":{},\"before_bits\":\"{:08x}\",\"after_bits\":\"{:08x}\",\"winner_id\":{},\"receipt_sha256\":\"{}\",\"parity\":true}}",
                population, base.id, base.dimension, ARMS[arm], from_epoch, from_epoch + 1,
                result.fallback, previous.score.round_to_f32_bits(), after.round_to_f32_bits(), winner, hex(&env.digest));
        }
        let current = Arc::new(Generation { epoch: from_epoch + 1, q: Arc::from(q2), x: Arc::from(x2), score: after });
        retained.push(Arc::clone(&current));
        pins.insert((from_epoch as u32, current.epoch), Arc::clone(&current));
        if from_epoch == 2 {
            pins.remove(&(1, 2));
            revoked_midstream = true;
        }
        if from_epoch == 3 {
            pins.insert((1, current.epoch), Arc::clone(&current));
            readmitted_epoch = Some(current.epoch);
        }
    }

    let payload_bytes = |generations: &[Arc<Generation>]| generations.iter().map(|g| (g.q.len() + g.x.len()) * 4).sum::<usize>();
    let before_gc_payload = payload_bytes(&retained);
    let before_gc_live = LIVE.load(Ordering::Relaxed);
    let pinned_epochs: Vec<u64> = pins.values().map(|g| g.epoch).collect();
    let current = Arc::clone(retained.last().ok_or("missing current generation")?);
    retained.retain(|g| pinned_epochs.contains(&g.epoch) || Arc::ptr_eq(g, &current));
    let pinned_survived_gc = pins.values().all(|pin| retained.iter().any(|g| Arc::ptr_eq(g, pin)));
    if !pinned_survived_gc { return Err("overlap GC reclaimed a pinned generation".into()); }
    let pinned_payload = payload_bytes(&retained);
    pins.clear();
    retained.retain(|g| Arc::ptr_eq(g, &current));
    drop(current);
    let after_gc_payload = payload_bytes(&retained);
    let after_gc_live = LIVE.load(Ordering::Relaxed);
    println!("A002_OVERLAP_SUMMARY {{\"schema\":\"CHIASMA-A003-A002-OVERLAP-V02\",\"population\":\"{}\",\"epochs_created\":5,\"stream_receipts\":4,\"arm_consumptions\":24,\"eyes_per_receipt\":4,\"revoked_midstream\":{},\"readmitted_epoch\":{},\"pinned_epochs\":{:?},\"pinned_generations_survived_gc\":{},\"payload_bytes_before_gc\":{},\"payload_bytes_while_pinned\":{},\"payload_bytes_after_release_gc\":{},\"allocator_live_bytes_before_gc\":{},\"allocator_live_bytes_after_gc\":{},\"garbage_collection_deferred_until_release\":true}}",
        population, revoked_midstream, readmitted_epoch.unwrap_or(0), pinned_epochs, pinned_survived_gc,
        before_gc_payload, pinned_payload, after_gc_payload, before_gc_live, after_gc_live);
    if !revoked_midstream || readmitted_epoch != Some(4) || after_gc_payload >= before_gc_payload { return Err("overlap lifecycle control failed".into()); }
    Ok(())
}

fn arg(args: &HashMap<String, String>, key: &str) -> Result<String, String> { args.get(key).cloned().ok_or_else(|| format!("missing {key}")) }
fn arguments() -> HashMap<String, String> { let mut map = HashMap::new(); let mut it = env::args().skip(1); while let Some(k) = it.next() { if let Some(v) = it.next() { map.insert(k, v); } } map }
fn run() -> Result<(), String> {
    let args = arguments();
    let mode = args.get("--mode").map(String::as_str).unwrap_or("controls");
    match mode {
        "controls" => controls(),
        "stage" => { let (n, bytes, digest) = stage_fixture(Path::new(&arg(&args, "--fixture")?), Path::new(&arg(&args, "--slab")?))?; println!("A002_STAGE {{\"rows\":{},\"bytes\":{},\"sha256\":\"{}\",\"record_bytes\":{}}}", n, bytes, digest, RECORD_BYTES); Ok(()) }
        "parity" => parity(Path::new(&arg(&args, "--fixture")?), Path::new(&arg(&args, "--slab")?), &arg(&args, "--population")?, args.get("--stratum").is_some_and(|s| s == "cold")),
        "run" => {
            let timed = env::var("F01R_A002_TIMING_BLOCK").ok().as_deref() == Some("1");
            if timed { thread::sleep(Duration::from_millis(900)); }
            let result = run_cell(Path::new(&arg(&args, "--fixture")?), Path::new(&arg(&args, "--slab")?), &arg(&args, "--population")?, args.get("--stratum").is_some_and(|s| s == "cold"), arg(&args, "--fanout")?.parse().map_err(|e: std::num::ParseIntError| e.to_string())?, arg(&args, "--replicate")?.parse().map_err(|e: std::num::ParseIntError| e.to_string())?, 12);
            if timed { thread::sleep(Duration::from_millis(900)); }
            result
        }
        "overlap" => overlap(Path::new(&arg(&args, "--fixture")?), Path::new(&arg(&args, "--slab")?), &arg(&args, "--population")?, args.get("--stratum").is_some_and(|s| s == "cold")),
        "checkpoint-write" => { let slab_path = arg(&args, "--slab")?; let fixture_path = arg(&args, "--fixture")?; let out_path = arg(&args, "--out")?; let slab = Path::new(&slab_path); let fixture = Path::new(&fixture_path); let cases = load_metadata(fixture)?; let (q, x) = Source::open(slab, false)?.old_vectors(0, cases[0].dimension)?; let n = write_checkpoint(Path::new(&out_path), 4, BRANCH, &q, &x)?; println!("A002_CHECKPOINT {{\"bytes\":{},\"generation\":4,\"branch\":{}}}", n, BRANCH); Ok(()) }
        "checkpoint-verify" => { let bytes = fs::read(arg(&args, "--checkpoint")?).map_err(|e| e.to_string())?; let (generation, branch, q, x, score) = checkpoint_verify(&bytes)?; println!("A002_CHECKPOINT_VERIFY {{\"generation\":{},\"branch\":{},\"dimension\":{},\"score\":\"{}\"}}", generation, branch, q.len(), score.to_hex()); let _ = x; Ok(()) }
        other => Err(format!("unknown mode {other}")),
    }
}

fn main() {
    if let Err(error) = run() { let _ = writeln!(io::stderr(), "A002_ERROR {error}"); std::process::exit(2); }
}
