use chiasma_bci01::checker::{verify, verify_compiled_runtime};
use chiasma_bci01::explicit::compile;
use chiasma_bci01::model::{Model, Population};
use chiasma_bci01::runtime::CompiledBody;
use memmap2::MmapOptions;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::fs::{File, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Instant;

const POPULATION_SHA: &str = "523c546dd196bdac3522d9963d5b95bd09fc2f9627788d94a8f4a9f7da1e1ea7";

#[derive(Clone, Debug, Serialize, Deserialize)]
struct Event {
    operation: usize,
    receipt: u8,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct Checkpoint {
    schema: String,
    model_id: String,
    population_generation_sha256: String,
    contract_sha256: String,
    initial_cell: u16,
    body_bytes: Vec<u8>,
    history: Vec<Event>,
    cursor: usize,
    expected_state: u16,
}

fn sha(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn population(root: &Path) -> Result<(Population, String), String> {
    let path = root.join("data/FROZEN-EXPLICIT-MODELS-V01.json");
    let file = File::open(&path).map_err(|e| e.to_string())?;
    // The frozen Explicit population is mapped read-only and admitted by its pinned digest.
    let map = unsafe { MmapOptions::new().map(&file) }.map_err(|e| e.to_string())?;
    let digest = sha(&map);
    if digest != POPULATION_SHA {
        return Err(format!(
            "frozen Explicit population hash mismatch: {digest}"
        ));
    }
    let value = serde_json::from_slice(&map).map_err(|e| e.to_string())?;
    Ok((value, digest))
}

fn contract_digest(model: &Model, population_digest: &str) -> Result<[u8; 32], String> {
    let encoded = serde_json::to_vec(model).map_err(|e| e.to_string())?;
    let mut h = Sha256::new();
    h.update(b"CHIASMA-BCI01-EXPLICIT-RUNTIME-CONTRACT-V01\0");
    h.update(population_digest.as_bytes());
    h.update([0]);
    h.update(encoded);
    Ok(h.finalize().into())
}

fn contract_hex(model: &Model, population_digest: &str) -> Result<String, String> {
    Ok(contract_digest(model, population_digest)?
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect())
}

fn load_checkpoint(path: &Path) -> Result<Checkpoint, String> {
    let bytes = std::fs::read(path).map_err(|e| e.to_string())?;
    serde_json::from_slice(&bytes).map_err(|e| e.to_string())
}

fn validate_checkpoint(cp: &Checkpoint, pop: &Population, pop_sha: &str) -> Result<Value, String> {
    if cp.schema != "CHIASMA-BCI01-EXPLICIT-CHECKPOINT-V01" {
        return Err("checkpoint schema mismatch".into());
    }
    if cp.population_generation_sha256 != pop_sha {
        return Err("checkpoint is bound to a stale or incompatible source generation".into());
    }
    let model = pop
        .models
        .iter()
        .find(|m| m.id == cp.model_id)
        .ok_or("checkpoint model not present in admitted source")?;
    let digest = contract_digest(model, pop_sha)?;
    if cp.contract_sha256 != contract_hex(model, pop_sha)? {
        return Err("checkpoint contract digest mismatch".into());
    }
    let body = CompiledBody::decode(&cp.body_bytes)?;
    if body.contract_digest() != digest {
        return Err("body and checkpoint contract digest differ".into());
    }
    let verified = verify_compiled_runtime(model, &body, digest)?;
    if cp.cursor != cp.history.len() {
        return Err("checkpoint cursor does not equal persisted event count".into());
    }
    let mut state = body.initialize(cp.initial_cell)?;
    for event in &cp.history {
        state = body.advance(state, event.operation, event.receipt)?;
    }
    if state != cp.expected_state {
        return Err("checkpoint state does not replay from persisted history".into());
    }
    let readout = body.readout(state)?;
    Ok(json!({
        "status": "RESTORED_AND_VERIFIED",
        "model_id": cp.model_id,
        "source_generation_sha256": pop_sha,
        "contract_sha256": cp.contract_sha256,
        "cursor": cp.cursor,
        "state_id": state,
        "readout_mask": readout,
        "full_initial_cells_checked": verified.initial_cells_checked,
        "full_transitions_checked": verified.transitions_checked,
        "history_replay_events": cp.history.len()
    }))
}

fn fresh_process_restore(root: &Path, checkpoint_path: &Path) -> Result<Value, String> {
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let output = Command::new(exe)
        .arg("--verify-checkpoint")
        .arg(root)
        .arg(checkpoint_path)
        .output()
        .map_err(|e| format!("spawn fresh restore process: {e}"))?;
    if !output.status.success() {
        return Err(format!(
            "fresh-process restore failed: {}",
            String::from_utf8_lossy(&output.stderr)
        ));
    }
    serde_json::from_slice(&output.stdout).map_err(|e| format!("parse fresh restore receipt: {e}"))
}

type Trajectory = (usize, u16, Vec<Event>);

fn replay_direct(pop: &Population, cases: &[Trajectory]) -> u64 {
    let mut checksum = 0x9e3779b97f4a7c15u64;
    let mut ordinal = 0u64;
    for (model_index, initial, events) in cases {
        let model = std::hint::black_box(&pop.models[*model_index]);
        let mut cell = *initial;
        for event in events {
            cell = model.step(cell, event.operation, event.receipt);
            let mask = model.output_mask(cell);
            checksum = checksum.rotate_left(7) ^ (u64::from(mask) << 32) ^ ordinal;
            ordinal += 1;
        }
    }
    std::hint::black_box(checksum)
}

fn replay_compiled(bodies: &[CompiledBody], cases: &[Trajectory]) -> Result<u64, String> {
    let mut checksum = 0x9e3779b97f4a7c15u64;
    let mut ordinal = 0u64;
    for (model_index, initial, events) in cases {
        let body = std::hint::black_box(&bodies[*model_index]);
        let mut state = body.initialize(*initial)?;
        for event in events {
            state = body.advance(state, event.operation, event.receipt)?;
            let mask = body.readout(state)?;
            checksum = checksum.rotate_left(7) ^ (u64::from(mask) << 32) ^ ordinal;
            ordinal += 1;
        }
    }
    Ok(std::hint::black_box(checksum))
}

fn percentile(samples: &[u128], numerator: usize, denominator: usize) -> u128 {
    let mut sorted = samples.to_vec();
    sorted.sort_unstable();
    let rank = (sorted.len() * numerator).div_ceil(denominator).max(1);
    sorted[rank - 1]
}

fn economic_sweep(
    pop: &Population,
    bodies: &[Vec<u8>],
    cases: &[Trajectory],
    construction_ns: u128,
    authoritative_source_bytes: u64,
) -> Result<Value, String> {
    let decode_clock = Instant::now();
    let decoded: Vec<CompiledBody> = bodies
        .iter()
        .map(|bytes| CompiledBody::decode(bytes))
        .collect::<Result<_, _>>()?;
    let body_decode_ns = decode_clock.elapsed().as_nanos();
    if replay_direct(pop, cases) != replay_compiled(&decoded, cases)? {
        return Err("timed exact arms produced different ordered-output checksums".into());
    }
    for _ in 0..4 {
        if replay_direct(pop, cases) != replay_compiled(&decoded, cases)? {
            return Err("untimed warm-up arm checksum mismatch".into());
        }
    }
    let mut direct_ns = Vec::with_capacity(64);
    let mut compiled_ns = Vec::with_capacity(64);
    let mut round_receipts = Vec::with_capacity(64);
    for round in 0..64 {
        if round % 2 == 0 {
            let start = Instant::now();
            let direct = replay_direct(pop, cases);
            let d = start.elapsed().as_nanos();
            let start = Instant::now();
            let compiled = replay_compiled(&decoded, cases)?;
            let c = start.elapsed().as_nanos();
            if direct != compiled {
                return Err("counterbalanced arm checksum mismatch".into());
            }
            direct_ns.push(d);
            compiled_ns.push(c);
            round_receipts.push(json!({"round": round, "order": "direct_then_compiled", "direct_ns": d, "compiled_ns": c}));
        } else {
            let start = Instant::now();
            let compiled = replay_compiled(&decoded, cases)?;
            let c = start.elapsed().as_nanos();
            let start = Instant::now();
            let direct = replay_direct(pop, cases);
            let d = start.elapsed().as_nanos();
            if direct != compiled {
                return Err("counterbalanced arm checksum mismatch".into());
            }
            direct_ns.push(d);
            compiled_ns.push(c);
            round_receipts.push(json!({"round": round, "order": "compiled_then_direct", "direct_ns": d, "compiled_ns": c}));
        }
    }
    let direct_p50 = percentile(&direct_ns, 50, 100);
    let compiled_p50 = percentile(&compiled_ns, 50, 100);
    let savings = direct_p50.saturating_sub(compiled_p50);
    let break_even_queries = if savings == 0 {
        None
    } else {
        Some(construction_ns.div_ceil(savings))
    };
    Ok(json!({
        "scope": "warm resident 128 trajectories x 32 events, identical frozen operations and receipts, exact output-mask checksum",
        "rounds": 64,
        "untimed_warmup_rounds_per_arm": 4,
        "counterbalanced_order": true,
        "events_per_round_per_arm": cases.iter().map(|x| x.2.len()).sum::<usize>(),
        "direct_ns": direct_ns,
        "compiled_ns": compiled_ns,
        "direct_p50_ns": direct_p50,
        "compiled_p50_ns": compiled_p50,
        "direct_p95_ns": percentile(&direct_ns, 95, 100),
        "compiled_p95_ns": percentile(&compiled_ns, 95, 100),
        "direct_p99_ns": percentile(&direct_ns, 99, 100),
        "compiled_p99_ns": percentile(&compiled_ns, 99, 100),
        "direct_ns_per_event_p50": direct_p50 / 4096,
        "compiled_ns_per_event_p50": compiled_p50 / 4096,
        "construction_plus_full_verification_ns": construction_ns,
        "decode_all_bodies_once_ns": body_decode_ns,
        "break_even_4096_event_queries_at_p50": break_even_queries,
        "break_even_status": if break_even_queries.is_some() { "finite_under_warm_resident_measurement" } else { "no_positive_runtime_savings_at_p50" },
        "body_bytes_for_all_models": bodies.iter().map(Vec::len).sum::<usize>(),
        "authoritative_population_bytes_retained": authoritative_source_bytes,
        "authoritative_plus_candidate_bytes": bodies.iter().map(Vec::len).sum::<usize>() as u64 + authoritative_source_bytes,
        "raw_round_receipts": round_receipts,
        "limitations": ["warm resident only", "single host", "no cold disk traffic", "no mutation/update lifecycle", "sampling counts separately reported by the Cargo guard"]
    }))
}

fn verify_mode(args: &[String]) -> Result<(), String> {
    if args.len() != 4 {
        return Err("verify mode requires root and checkpoint path".into());
    }
    let root = PathBuf::from(&args[2]);
    let checkpoint_path = PathBuf::from(&args[3]);
    let (pop, pop_sha) = population(&root)?;
    let cp = load_checkpoint(&checkpoint_path)?;
    let receipt = validate_checkpoint(&cp, &pop, &pop_sha)?;
    println!(
        "{}",
        serde_json::to_string(&receipt).map_err(|e| e.to_string())?
    );
    Ok(())
}

fn write_new(path: &Path, value: &impl Serialize) -> Result<String, String> {
    let mut bytes = serde_json::to_vec_pretty(value).map_err(|e| e.to_string())?;
    bytes.push(b'\n');
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .map_err(|e| e.to_string())?;
    file.write_all(&bytes).map_err(|e| e.to_string())?;
    Ok(sha(&bytes))
}

fn write_binary_new(path: &Path, bytes: &[u8]) -> Result<String, String> {
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .map_err(|e| e.to_string())?;
    file.write_all(bytes).map_err(|e| e.to_string())?;
    Ok(sha(bytes))
}

fn run(root: &Path, out_dir: &Path) -> Result<(), String> {
    std::fs::create_dir(out_dir).map_err(|e| format!("create new Stage E run directory: {e}"))?;
    let (pop, pop_sha) = population(root)?;
    if pop.models.len() != 64 {
        return Err("frozen Explicit population model count changed".into());
    }
    let mut model_receipts = Vec::with_capacity(pop.models.len());
    let mut body_bytes_total = 0usize;
    let mut cells_checked = 0usize;
    let mut transitions_checked = 0usize;
    let mut compiled_bodies = Vec::with_capacity(pop.models.len());
    let body_dir = out_dir.join("bodies");
    std::fs::create_dir(&body_dir).map_err(|e| e.to_string())?;
    let construction_clock = Instant::now();
    for (model_index, model) in pop.models.iter().enumerate() {
        let candidate = compile(model)?;
        let check = verify(model, &candidate)?;
        let digest = contract_digest(model, &pop_sha)?;
        let bytes = CompiledBody::encode(&candidate, model.world_count, digest)?;
        let decoded = CompiledBody::decode(&bytes)?;
        let runtime = verify_compiled_runtime(model, &decoded, digest)?;
        let body_name = format!("explicit-body-{model_index:03}.chx1");
        let body_sha256 = write_binary_new(&body_dir.join(&body_name), &bytes)?;
        body_bytes_total += bytes.len();
        cells_checked += check.cells_checked + runtime.initial_cells_checked;
        transitions_checked += check.transitions_checked + runtime.transitions_checked;
        model_receipts.push(json!({
            "model_id": model.id,
            "world_count": model.world_count,
            "source_contract_sha256": contract_hex(model, &pop_sha)?,
            "quotient_states": check.quotient_states,
            "checker_cells": check.cells_checked,
            "checker_transitions": check.transitions_checked,
            "runtime_cells": runtime.initial_cells_checked,
            "runtime_transitions": runtime.transitions_checked,
            "encoded_body_bytes": bytes.len(),
            "body_path": format!("bodies/{body_name}"),
            "body_sha256": body_sha256,
            "round_trip": true
        }));
        compiled_bodies.push(bytes);
    }
    let construction_elapsed_ns = construction_clock.elapsed().as_nanos();

    let mut trajectory_count = 0usize;
    let mut trajectory_steps = 0usize;
    let mut invalid_cells = 0usize;
    let mut established_steps = 0usize;
    let mut unknown_steps = 0usize;
    let mut trajectories = Vec::<Trajectory>::with_capacity(128);
    let runtime_clock = Instant::now();
    for (mi, model) in pop.models.iter().enumerate() {
        let body = CompiledBody::decode(&compiled_bodies[mi])?;
        for local in 0..2usize {
            let trajectory = mi * 2 + local;
            let initial = 1u16 << ((trajectory * 73 + 19) % model.world_count);
            let mut ref_cell = initial;
            let mut state = body.initialize(initial)?;
            let mut events = Vec::with_capacity(32);
            for step in 0..32usize {
                let operation = (trajectory + step) % 2;
                let op = model.operation_by_index(operation);
                let available: Vec<u8> = (0..=1)
                    .filter(|&receipt| {
                        (0..model.world_count)
                            .any(|w| ref_cell & (1 << w) != 0 && op.receipt[w] == receipt)
                    })
                    .collect();
                let receipt = if step == 31 && !available.is_empty() {
                    1 - available[0]
                } else if available.is_empty() {
                    ((trajectory + step) % 2) as u8
                } else {
                    available[(trajectory + step) % available.len()]
                };
                events.push(Event { operation, receipt });
                ref_cell = model.step(ref_cell, operation, receipt);
                state = body.advance(state, operation, receipt)?;
                if body.readout(state)? != model.output_mask(ref_cell) {
                    return Err(format!(
                        "{} trajectory {} step {} readout mismatch",
                        model.id, trajectory, step
                    ));
                }
                let readout = model.output_mask(ref_cell);
                invalid_cells += usize::from(readout == 0);
                established_steps += usize::from(readout == 1 || readout == 2);
                unknown_steps += usize::from(readout == 3);
                trajectory_steps += 1;
            }
            trajectories.push((mi, initial, events));
            trajectory_count += 1;
        }
    }
    let runtime_elapsed_ns = runtime_clock.elapsed().as_nanos();
    let source_bytes = std::fs::metadata(root.join("data/FROZEN-EXPLICIT-MODELS-V01.json"))
        .map_err(|e| e.to_string())?
        .len();
    let economics = economic_sweep(
        &pop,
        &compiled_bodies,
        &trajectories,
        construction_elapsed_ns,
        source_bytes,
    )?;

    let checkpoint_model = &pop.models[0];
    let candidate = compile(checkpoint_model)?;
    let digest = contract_digest(checkpoint_model, &pop_sha)?;
    let body_bytes = CompiledBody::encode(&candidate, checkpoint_model.world_count, digest)?;
    let initial_cell = 0x00a5u16;
    let mut state = CompiledBody::decode(&body_bytes)?.initialize(initial_cell)?;
    let history = vec![
        Event {
            operation: 0,
            receipt: 0,
        },
        Event {
            operation: 1,
            receipt: 1,
        },
        Event {
            operation: 0,
            receipt: 1,
        },
        Event {
            operation: 1,
            receipt: 0,
        },
        Event {
            operation: 0,
            receipt: 0,
        },
    ];
    let body = CompiledBody::decode(&body_bytes)?;
    for event in &history {
        state = body.advance(state, event.operation, event.receipt)?;
    }
    let checkpoint = Checkpoint {
        schema: "CHIASMA-BCI01-EXPLICIT-CHECKPOINT-V01".into(),
        model_id: checkpoint_model.id.clone(),
        population_generation_sha256: pop_sha.clone(),
        contract_sha256: contract_hex(checkpoint_model, &pop_sha)?,
        initial_cell,
        body_bytes,
        cursor: history.len(),
        history,
        expected_state: state,
    };
    let checkpoint_path = out_dir.join("EXPLICIT-CHECKPOINT-V01.json");
    let checkpoint_hash = write_new(&checkpoint_path, &checkpoint)?;
    let restore_clock = Instant::now();
    let restore = fresh_process_restore(root, &checkpoint_path)?;
    let checkpoint_restore_elapsed_ns = restore_clock.elapsed().as_nanos();
    let mut refused = Vec::new();
    let mut stale = checkpoint.clone();
    stale.population_generation_sha256 = "00".repeat(32);
    refused.push((
        "stale_generation",
        validate_checkpoint(&stale, &pop, &pop_sha).is_err(),
    ));
    let mut incompatible = checkpoint.clone();
    incompatible.contract_sha256 = "ff".repeat(32);
    refused.push((
        "wrong_contract",
        validate_checkpoint(&incompatible, &pop, &pop_sha).is_err(),
    ));
    let mut corrupt = checkpoint.clone();
    corrupt
        .body_bytes
        .truncate(corrupt.body_bytes.len().saturating_sub(1));
    refused.push((
        "truncated_body",
        validate_checkpoint(&corrupt, &pop, &pop_sha).is_err(),
    ));
    let mut wrong_cursor = checkpoint.clone();
    wrong_cursor.cursor += 1;
    refused.push((
        "cursor_history_mismatch",
        validate_checkpoint(&wrong_cursor, &pop, &pop_sha).is_err(),
    ));
    if refused.iter().any(|(_, rejected)| !rejected) {
        return Err("a malformed/stale checkpoint control was not rejected".into());
    }
    let capability = json!({
        "schema": "CHIASMA-BCI01-CAPABILITY-NEGOTIATION-V01",
        "requests": [
            {"request": "finite deterministic worlds, two binary modeled operations", "status": "CERTIFIED_DIRECT_OR_COMPILED_EXPLICIT", "reason": "exact checker and binary runtime parity established"},
            {"request": "affine GF(3) dimension 3, scalar linear receipts", "status": "RESEARCH_CANDIDATE_ONLY", "reason": "exact parity established; no persisted portable runtime adapter in this stage"},
            {"request": "bounded rational 2D polyhedral union, one affine step and halfspace receipt", "status": "RESEARCH_CANDIDATE_ONLY", "reason": "support certificates verified; no multi-step runtime or persistence contract"},
            {"request": "nonlinear, disconnected symbolic, arbitrary polyhedral transport, or unbound generation", "status": "UNSUPPORTED", "reason": "outside admitted exact representation contracts"},
            {"request": "missing lawful source observation", "status": "NEEDS_ACQUISITION", "reason": "runtime refuses; no broader observation or fallback is attempted"}
        ],
        "no_fallback_across_authority_or_generation_boundary": true
    });
    let stage_receipt = json!({
        "schema": "CHIASMA-BCI01-STAGE-E-LIFECYCLE-RECEIPT-V01",
        "source_generation_sha256": pop_sha,
        "explicit_models": pop.models.len(),
        "candidate_and_runtime_cells_checked_total": cells_checked,
        "candidate_and_runtime_transitions_checked_total": transitions_checked,
        "runtime_trajectories": trajectory_count,
        "runtime_trajectory_steps": trajectory_steps,
        "invalid_modeled_evidence_steps": invalid_cells,
        "established_output_steps": established_steps,
        "unknown_output_steps": unknown_steps,
        "runtime_encoded_body_bytes_total": body_bytes_total,
        "construction_and_verification_elapsed_ns": construction_elapsed_ns,
        "trajectory_runtime_elapsed_ns": runtime_elapsed_ns,
        "checkpoint_fresh_process_restore_elapsed_ns": checkpoint_restore_elapsed_ns,
        "matched_warm_economics": economics,
        "checkpoint_sha256": checkpoint_hash,
        "fresh_process_restore": restore,
        "checkpoint_corruption_refusals": refused.into_iter().map(|(name, rejected)| json!({"control": name, "rejected": rejected})).collect::<Vec<_>>(),
        "qualification": "HOLD"
    });
    let stage_hash = write_new(
        &out_dir.join("STAGE-E-LIFECYCLE-RECEIPT-V01.json"),
        &stage_receipt,
    )?;
    let capability_hash = write_new(
        &out_dir.join("CAPABILITY-NEGOTIATION-V01.json"),
        &capability,
    )?;
    write_new(
        &out_dir.join("EXPLICIT-MODEL-RECEIPTS-V01.json"),
        &model_receipts,
    )?;
    println!(
        "{}",
        json!({"stage_e_sha256": stage_hash, "capability_sha256": capability_hash, "stage_receipt": stage_receipt})
    );
    Ok(())
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let result = if args.get(1).is_some_and(|x| x == "--verify-checkpoint") {
        verify_mode(&args)
    } else if args.len() == 3 {
        run(Path::new(&args[1]), Path::new(&args[2]))
    } else {
        Err("usage: stage_e <workspace-root> <new-run-directory>".into())
    };
    if let Err(error) = result {
        eprintln!("stage E failed closed: {error}");
        std::process::exit(2);
    }
}
