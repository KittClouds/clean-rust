//! Envelope probe. Builds one generation of the requested shape over synthetic uniform unit
//! vectors, then measures residency, latency, per-call currentness cost and recall against an
//! exact brute-force reference. The results describe this machine and this synthetic
//! distribution. They are not a universal latency, memory or recall claim.

use std::collections::HashSet;
use std::fs;
use std::path::Path;
use std::time::Instant;

use memory_ascent_bc1::RevisionRef;
use memory_ascent_vector::{
    build_generation, publish_generation, AcquisitionMode, AcquisitionRequest, GenerationInput,
    NativeVectorOrgan, OccurrenceInput, Profile, ReadPolicy, Retention,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

use crate::corpus::{FORMAT_ID, SCHEMA_ID};
use crate::resources::{snapshot, Snapshot};

const SOURCE_COUNT: usize = 64;
const SOURCE_BYTES: usize = 4096;
const SPAN_BYTES: usize = 16;

fn s(error: impl std::fmt::Display) -> String {
    error.to_string()
}

fn micros(started: Instant) -> u64 {
    u64::try_from(started.elapsed().as_micros()).unwrap_or(u64::MAX)
}

fn percentile(mut values: Vec<u64>, fraction: f64) -> u64 {
    if values.is_empty() {
        return 0;
    }
    values.sort_unstable();
    values[((values.len() - 1) as f64 * fraction).round() as usize]
}

/// Deterministic uniform unit vectors from a xorshift stream.
fn unit_rows(seed: u64, rows: usize, dimension: usize) -> Vec<f32> {
    let mut state = seed | 1;
    let mut next = || {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        state
    };
    let mut out = Vec::with_capacity(rows * dimension);
    for _ in 0..rows {
        let mut row: Vec<f64> = (0..dimension)
            .map(|_| ((next() >> 11) as f64 / (1_u64 << 53) as f64) * 2.0 - 1.0)
            .collect();
        let norm = row.iter().map(|value| value * value).sum::<f64>().sqrt();
        for value in &mut row {
            *value /= norm;
        }
        out.extend(row.into_iter().map(|value| value as f32));
    }
    out
}

fn dot(left: &[f32], right: &[f32]) -> f32 {
    left.iter().zip(right).map(|(a, b)| a * b).sum()
}

/// Runs the probe in `work` (recreated) and returns the measurements.
pub fn run(
    work: &Path,
    rows: usize,
    dimension: u32,
    bits: u8,
    retention: Retention,
    queries: usize,
) -> Result<Value, String> {
    if work.exists() {
        fs::remove_dir_all(work).map_err(s)?;
    }
    fs::create_dir_all(work).map_err(s)?;
    let started = Instant::now();
    let mut phases: Vec<Snapshot> = vec![snapshot("start", started)];

    let mut organ = NativeVectorOrgan::open(work.join("memory-ascent.sqlite")).map_err(s)?;
    let mut sources: Vec<RevisionRef> = Vec::with_capacity(SOURCE_COUNT);
    for index in 0..SOURCE_COUNT {
        let resource = format!("scale-src-{index:02}");
        let revision = format!("{resource}:r1");
        let mut text = String::new();
        while text.len() < SOURCE_BYTES {
            text.push_str(&format!("Scale source {index:02} line {:06}. ", text.len()));
        }
        text.truncate(SOURCE_BYTES);
        let change = memory_ascent_bc1::ChangeSet {
            commit_id: format!("scale-src-{index:02}"),
            idempotency_key: format!("scale-src-{index:02}:v1"),
            resources: vec![memory_ascent_bc1::ResourceMutation {
                resource_id: resource.clone(),
                expected_current: None,
                revision: memory_ascent_bc1::RevisionInput {
                    revision_id: revision.clone(),
                    format_id: FORMAT_ID.into(),
                    schema_id: SCHEMA_ID.into(),
                    payload: text.into_bytes(),
                },
            }],
            relations: Vec::new(),
        };
        organ
            .database_mut()
            .apply_change(&change)
            .map_err(|error| format!("{error:?}"))?;
        sources.push(RevisionRef::new(resource, revision));
    }
    phases.push(snapshot("sources_committed", started));

    let space = memory_ascent_vector::NumericalSpace {
        producer_id: "first-breath-scale-probe-v01".into(),
        configuration_sha256: crate::corpus::hex(&Sha256::digest(
            b"first-breath-scale-probe-configuration-v01",
        )),
        dimension,
        metric: memory_ascent_vector::Metric::InnerProductF32,
        normalization: memory_ascent_vector::Normalization::UnitL2,
        role: memory_ascent_vector::Role::Symmetric,
    };
    let space_id = space.id().map_err(s)?;
    let dim = dimension as usize;
    let vectors = unit_rows(0x9E37_79B9_7F4A_7C15, rows, dim);
    let occurrences: Vec<OccurrenceInput> = (0..rows)
        .map(|row| {
            let start = (row * 37) % (SOURCE_BYTES - SPAN_BYTES);
            OccurrenceInput {
                occurrence_id: format!("scale-occ-{row:05}"),
                kind: "scale-span".into(),
                source: sources[row % SOURCE_COUNT].clone(),
                start: start as u64,
                end: (start + SPAN_BYTES) as u64,
            }
        })
        .collect();

    let input = GenerationInput {
        label: format!("scale-{rows}x{dimension}-b{bits}"),
        space,
        bits,
        retention,
        occurrences,
        vectors: vectors.clone(),
    };
    let scratch = work.join("scratch");
    let build_started = Instant::now();
    let built = build_generation(organ.database(), &input, &scratch).map_err(s)?;
    let build_micros = micros(build_started);
    phases.push(snapshot("built", started));

    let publish_started = Instant::now();
    let receipt = publish_generation(organ.database_mut(), &built).map_err(s)?;
    let publish_micros = micros(publish_started);
    let generation = receipt.generation.clone();
    phases.push(snapshot("published", started));

    let profile = if retention == Retention::ExactBacked {
        Profile::Refined
    } else {
        Profile::Compact
    };
    let activation = organ
        .activate(&generation, profile, ReadPolicy::RequireCurrent)
        .map_err(s)?;
    phases.push(snapshot("activated", started));

    let inspect_started = Instant::now();
    let inspection = organ.inspect(&generation).map_err(s)?;
    let inspect_micros = micros(inspect_started);
    let inspect_state = format!("{:?}", inspection.state);
    drop(inspection);

    let query_rows = unit_rows(0xD1B5_4A32_D192_ED03, queries, dim);
    let depth = 128.min(rows);
    let top_k = 10_usize;
    let mut approx_latency = Vec::with_capacity(queries);
    let mut refined_latency = Vec::with_capacity(queries);
    let mut approx_recall_sum = 0.0_f64;
    let mut refined_recall_sum = 0.0_f64;
    let mut refined_max_abs_error = 0.0_f32;
    for query_index in 0..queries {
        let query = &query_rows[query_index * dim..(query_index + 1) * dim];
        let mut exact: Vec<(f32, usize)> = (0..rows)
            .map(|row| (dot(query, &vectors[row * dim..(row + 1) * dim]), row))
            .collect();
        exact.sort_by(|left, right| right.0.total_cmp(&left.0).then(left.1.cmp(&right.1)));
        let truth: HashSet<usize> = exact.iter().take(top_k).map(|(_, row)| *row).collect();

        let approximate = AcquisitionRequest {
            space: space_id,
            query: query.to_vec(),
            top_k,
            mode: AcquisitionMode::Approximate,
            policy: ReadPolicy::RequireCurrent,
            denied_sources: HashSet::new(),
        };
        let approx_started = Instant::now();
        let approx = organ.acquire(&approximate).map_err(s)?;
        approx_latency.push(micros(approx_started));
        let approx_hits: HashSet<usize> =
            approx.hits.iter().map(|hit| hit.ordinal as usize).collect();
        approx_recall_sum += approx_hits.intersection(&truth).count() as f64 / top_k as f64;

        if retention == Retention::ExactBacked {
            let refined_request = AcquisitionRequest {
                mode: AcquisitionMode::ShortlistExactRefined { depth },
                ..approximate.clone()
            };
            let refined_started = Instant::now();
            let refined = organ.acquire(&refined_request).map_err(s)?;
            refined_latency.push(micros(refined_started));
            let refined_hits: HashSet<usize> = refined
                .hits
                .iter()
                .map(|hit| hit.ordinal as usize)
                .collect();
            refined_recall_sum += refined_hits.intersection(&truth).count() as f64 / top_k as f64;
            for hit in &refined.hits {
                let row = hit.ordinal as usize;
                let brute = dot(query, &vectors[row * dim..(row + 1) * dim]);
                refined_max_abs_error = refined_max_abs_error.max((hit.score - brute).abs());
            }
        }
    }
    phases.push(snapshot("acquisitions_measured", started));

    let released = organ.release();
    phases.push(snapshot("released", started));

    Ok(json!({
        "shape": {
            "rows": rows,
            "dimension": dimension,
            "bits": bits,
            "retention": retention.as_str(),
            "profile": profile.as_str(),
            "space_id": space_id.to_hex(),
            "queries": queries,
            "top_k": top_k,
            "shortlist_depth": depth,
            "distribution": "uniform unit vectors from a fixed xorshift seed; no model",
        },
        "envelope": {
            "estimated_activation_bytes": activation.estimated_bytes,
            "activation_budget_bytes": memory_ascent_vector::admission::ACTIVATION_BUDGET_BYTES,
            "within_budget": activation.estimated_bytes <= memory_ascent_vector::admission::ACTIVATION_BUDGET_BYTES,
        },
        "timings_micros": {
            "build": build_micros,
            "publish": publish_micros,
            "activate": activation.activation_micros,
            "inspect_single_call": inspect_micros,
            "inspect_state": inspect_state,
            "approximate_acquire_p50": percentile(approx_latency.clone(), 0.5),
            "approximate_acquire_p95": percentile(approx_latency, 0.95),
            "refined_acquire_p50": percentile(refined_latency.clone(), 0.5),
            "refined_acquire_p95": percentile(refined_latency, 0.95),
        },
        "recall_at_10_against_exact_bruteforce": {
            "approximate_mean": approx_recall_sum / queries.max(1) as f64,
            "refined_shortlist_mean": if retention == Retention::ExactBacked {
                json!(refined_recall_sum / queries.max(1) as f64)
            } else {
                Value::Null
            },
            "refined_max_abs_score_error_vs_f32_dot": if retention == Retention::ExactBacked {
                json!(refined_max_abs_error)
            } else {
                Value::Null
            },
        },
        "residency": phases,
        "release_database_changed": released.database_changed,
        "limitations": [
            "one synthetic distribution (uniform unit vectors) on one machine; recall and latency do not transfer to real embeddings",
            "wall-clock timings on a shared machine; medians and tails over a small query set",
            "refined recall is measured against exact brute force over the whole population, not a global-exact claim by the organ",
            "working-set counters are process-wide and include the harness, its scratch buffers and the brute-force reference",
        ],
    }))
}
