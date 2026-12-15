//! Organ run over the inherited II-02B population: 4,096 rows of 768 dimensions, 16 queries.
//!
//! For each of four configurations (compressed-only or exact-backed, at 2 and 4 bits) the probe
//! builds, publishes and activates one generation over the population, then answers the queries
//! approximately and, where exact backing exists, by shortlist refinement. Every answer is compared
//! with an f64 brute-force reference over the same rows, and every returned hit is resolved and
//! compared with its stored byte interval.

use std::collections::HashSet;
use std::fs;
use std::path::Path;
use std::time::Instant;

use memory_ascent_bc1::{ChangeSet, Database, ResourceMutation, RevisionInput, RevisionRef};
use memory_ascent_vector::{
    build_generation, publish_generation, AcquisitionMode, AcquisitionRequest, GenerationInput,
    Metric, NativeVectorOrgan, Normalization, NumericalSpace, NumericalSpaceId, OccurrenceInput,
    Profile, ReadPolicy, Retention, Role, ValidityState,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

use crate::inherited::{self, DIMENSION, QUERY_COUNT, ROWS, SOURCE_COUNT};
use crate::resources::{snapshot, Snapshot};

pub const TOP_K: usize = 10;
pub const DEPTH: usize = 64;
/// Absolute score tolerance for refined scores against the f64 reference. Scores are f32 inner
/// products over unit rows, so this bounds rounding, not approximation error.
pub const SCORE_TOLERANCE: f32 = 1.0e-5;

struct Config {
    name: &'static str,
    exact: bool,
    bits: u8,
}

const CONFIGS: [Config; 4] = [
    Config {
        name: "compressed-b2",
        exact: false,
        bits: 2,
    },
    Config {
        name: "compressed-b4",
        exact: false,
        bits: 4,
    },
    Config {
        name: "exact-b2",
        exact: true,
        bits: 2,
    },
    Config {
        name: "exact-b4",
        exact: true,
        bits: 4,
    },
];

struct Population<'a> {
    work: &'a Path,
    bytes: &'a [u8],
    spans: &'a [(u64, u64)],
    vectors: &'a [f32],
    queries: &'a [Vec<f32>],
    brute: &'a [Vec<f64>],
    brute_top: &'a [Vec<usize>],
    space: NumericalSpaceId,
}

fn s(error: impl std::fmt::Display) -> String {
    error.to_string()
}

fn sha_hex(bytes: &[u8]) -> String {
    Sha256::digest(bytes)
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

fn space_contract() -> NumericalSpace {
    NumericalSpace {
        producer_id: "deterministic-synthetic-vector-generator/v1".into(),
        configuration_sha256: sha_hex(b"unit-f32-inner-product-d768"),
        dimension: DIMENSION as u32,
        metric: Metric::InnerProductF32,
        normalization: Normalization::UnitL2,
        role: Role::Symmetric,
    }
}

fn micros(started: Instant) -> u64 {
    u64::try_from(started.elapsed().as_micros()).unwrap_or(u64::MAX)
}

fn percentile(mut values: Vec<u64>, fraction: f64) -> u64 {
    if values.is_empty() {
        return 0;
    }
    values.sort_unstable();
    let index = ((values.len() - 1) as f64 * fraction).round() as usize;
    values[index]
}

/// f64 inner products of one query against every row, in row order.
fn brute_scores(vectors: &[f32], query: &[f32]) -> Vec<f64> {
    vectors
        .chunks_exact(DIMENSION)
        .map(|row| {
            row.iter()
                .zip(query)
                .map(|(a, b)| f64::from(*a) * f64::from(*b))
                .sum()
        })
        .collect()
}

/// The `k` best rows: score descending, then ascending row, the same tie rule as the engine.
fn brute_top(scores: &[f64], k: usize) -> Vec<usize> {
    let mut order: Vec<usize> = (0..scores.len()).collect();
    order.sort_by(|&a, &b| scores[b].total_cmp(&scores[a]).then(a.cmp(&b)));
    order.truncate(k);
    order
}

fn create_sources(db: &mut Database, bytes: &[u8]) -> Result<Vec<RevisionRef>, String> {
    let mut refs = Vec::with_capacity(SOURCE_COUNT);
    for index in 0..SOURCE_COUNT {
        let resource = format!("ii02b-inherited:source-{index:04}");
        let revision = format!("{resource}:r1");
        let change = ChangeSet {
            commit_id: format!("{resource}:r1"),
            idempotency_key: format!("{resource}:r1:v1"),
            resources: vec![ResourceMutation {
                resource_id: resource.clone(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: revision.clone(),
                    format_id: "text/utf-8".into(),
                    schema_id: "first-breath.ii02b-inherited.source.v1".into(),
                    payload: bytes.to_vec(),
                },
            }],
            relations: Vec::new(),
        };
        db.apply_change(&change)
            .map_err(|error| format!("{error:?}"))?;
        refs.push(RevisionRef::new(resource, revision));
    }
    Ok(refs)
}

fn occurrences(sources: &[RevisionRef], spans: &[(u64, u64)]) -> Vec<OccurrenceInput> {
    (0..ROWS)
        .map(|row| OccurrenceInput {
            occurrence_id: format!("ii02b-occ-{row:04}"),
            kind: "evidence_line".into(),
            source: sources[inherited::source_index(row)].clone(),
            start: spans[row].0,
            end: spans[row].1,
        })
        .collect()
}

/// Checks that a hit's stored interval and its resolved evidence are the predecessor's line bytes.
fn resolution_matches(
    organ: &NativeVectorOrgan,
    generation: &RevisionRef,
    ordinal: u32,
    start: u64,
    end: u64,
    population: &Population<'_>,
) -> Result<bool, String> {
    let row = ordinal as usize;
    let resolved = organ
        .resolve(
            generation,
            ordinal,
            ReadPolicy::RequireCurrent,
            &HashSet::new(),
        )
        .map_err(s)?;
    let expected =
        &population.bytes[population.spans[row].0 as usize..population.spans[row].1 as usize];
    Ok(start == population.spans[row].0
        && end == population.spans[row].1
        && resolved.evidence.as_bytes() == expected)
}

fn run_config(config: &Config, population: &Population<'_>) -> Result<Value, String> {
    let started = Instant::now();
    let mut samples: Vec<Snapshot> = vec![snapshot("dormant", started)];
    let store = population.work.join(format!("{}.sqlite", config.name));
    let mut organ = NativeVectorOrgan::open(&store).map_err(s)?;
    let sources = create_sources(organ.database_mut(), population.bytes)?;
    samples.push(snapshot("sources_written", started));

    let retention = if config.exact {
        Retention::ExactBacked
    } else {
        Retention::CompressedOnly
    };
    let input = GenerationInput {
        label: format!("ii02b-{}", config.name),
        space: space_contract(),
        bits: config.bits,
        retention,
        occurrences: occurrences(&sources, population.spans),
        vectors: population.vectors.to_vec(),
    };
    let build_started = Instant::now();
    let built =
        build_generation(organ.database(), &input, &population.work.join("scratch")).map_err(s)?;
    let build_micros = micros(build_started);
    let publish_started = Instant::now();
    let receipt = publish_generation(organ.database_mut(), &built).map_err(s)?;
    let publish_micros = micros(publish_started);
    let generation = receipt.generation.clone();
    samples.push(snapshot("built_and_published", started));

    let profile = if config.exact {
        Profile::Refined
    } else {
        Profile::Compact
    };
    let activate_started = Instant::now();
    let activation = organ
        .activate(&generation, profile, ReadPolicy::RequireCurrent)
        .map_err(s)?;
    let activate_micros = micros(activate_started);
    samples.push(snapshot("activated", started));

    // Approximate acquisition over every query, against the brute-force top-k.
    let mut approximate_latency = Vec::with_capacity(QUERY_COUNT);
    let mut recalls = Vec::with_capacity(QUERY_COUNT);
    let mut approximate_resolved = 0_usize;
    let mut approximate_resolved_matches = 0_usize;
    for (query_index, query) in population.queries.iter().enumerate() {
        let request = AcquisitionRequest {
            space: population.space,
            query: query.clone(),
            top_k: TOP_K,
            mode: AcquisitionMode::Approximate,
            policy: ReadPolicy::RequireCurrent,
            denied_sources: HashSet::new(),
        };
        let query_started = Instant::now();
        let response = organ.acquire(&request).map_err(s)?;
        approximate_latency.push(micros(query_started));
        let got: HashSet<usize> = response
            .hits
            .iter()
            .map(|hit| hit.ordinal as usize)
            .collect();
        let exact: HashSet<usize> = population.brute_top[query_index].iter().copied().collect();
        recalls.push(got.intersection(&exact).count() as f64 / TOP_K as f64);
        for hit in &response.hits {
            approximate_resolved += 1;
            if resolution_matches(
                &organ,
                &generation,
                hit.ordinal,
                hit.start,
                hit.end,
                population,
            )? {
                approximate_resolved_matches += 1;
            }
        }
    }
    samples.push(snapshot("approximate_done", started));

    // Shortlist refinement, exact-backed generations only.
    let mut refined_latency = Vec::new();
    let mut max_error = 0.0_f32;
    let mut top_k_equal_queries = 0_usize;
    let mut refined_resolved = 0_usize;
    let mut refined_resolved_matches = 0_usize;
    if config.exact {
        for (query_index, query) in population.queries.iter().enumerate() {
            let request = AcquisitionRequest {
                space: population.space,
                query: query.clone(),
                top_k: TOP_K,
                mode: AcquisitionMode::ShortlistExactRefined { depth: DEPTH },
                policy: ReadPolicy::RequireCurrent,
                denied_sources: HashSet::new(),
            };
            let query_started = Instant::now();
            let response = organ.acquire(&request).map_err(s)?;
            refined_latency.push(micros(query_started));
            let reference = &population.brute[query_index];
            let mut returned: HashSet<usize> = HashSet::new();
            for hit in &response.hits {
                let row = hit.ordinal as usize;
                returned.insert(row);
                let error = (hit.score - reference[row] as f32).abs();
                max_error = max_error.max(error);
                refined_resolved += 1;
                if resolution_matches(
                    &organ,
                    &generation,
                    hit.ordinal,
                    hit.start,
                    hit.end,
                    population,
                )? {
                    refined_resolved_matches += 1;
                }
            }
            let exact: HashSet<usize> = population.brute_top[query_index].iter().copied().collect();
            if returned == exact {
                top_k_equal_queries += 1;
            }
        }
        samples.push(snapshot("refined_done", started));
    }

    let inspected = organ.inspect(&generation).map_err(s)?.state;
    let released = organ.release();
    samples.push(snapshot("released", started));

    let resolution_all_match = approximate_resolved_matches == approximate_resolved
        && refined_resolved_matches == refined_resolved;
    let refined_within_tolerance = !config.exact || max_error < SCORE_TOLERANCE;
    let passed = resolution_all_match
        && refined_within_tolerance
        && inspected == ValidityState::Current
        && released.released
        && !released.database_changed;

    Ok(json!({
        "configuration": config.name,
        "bits": config.bits,
        "retention": if config.exact { "exact_backed" } else { "compressed_only" },
        "profile": activation.profile,
        "estimated_activation_bytes": activation.estimated_bytes,
        "generation_state_after_activation": format!("{inspected:?}"),
        "timings_micros": {
            "build": build_micros,
            "publish": publish_micros,
            "activate": activate_micros,
        },
        "approximate": {
            "queries": QUERY_COUNT,
            "top_k": TOP_K,
            "latency_p50": percentile(approximate_latency.clone(), 0.5),
            "latency_p95": percentile(approximate_latency, 0.95),
            "recall_at_10_mean": recalls.iter().sum::<f64>() / recalls.len() as f64,
            "recall_at_10_min": recalls.iter().cloned().fold(f64::INFINITY, f64::min),
            "hits_resolved": approximate_resolved,
            "hits_matching_stored_interval_and_bytes": approximate_resolved_matches,
        },
        "refined": if config.exact {
            json!({
                "depth": DEPTH,
                "latency_p50": percentile(refined_latency.clone(), 0.5),
                "latency_p95": percentile(refined_latency, 0.95),
                "max_abs_score_error_vs_f64_reference": max_error,
                "score_tolerance": SCORE_TOLERANCE,
                "queries_whose_top_k_equals_exact_top_k": top_k_equal_queries,
                "queries": QUERY_COUNT,
                "hits_resolved": refined_resolved,
                "hits_matching_stored_interval_and_bytes": refined_resolved_matches,
            })
        } else {
            Value::Null
        },
        "release": {
            "released": released.released,
            "database_changed": released.database_changed,
        },
        "resources": samples,
        "passed": passed,
    }))
}

/// Runs every configuration over the inherited population in `work` (recreated) and returns the
/// measurement record. `all_passed` is mechanical: resolution, score tolerance, currentness and
/// release. Recall and top-k agreement are measured and reported, not gated.
pub fn run(work: &Path) -> Result<Value, String> {
    if work.exists() {
        fs::remove_dir_all(work).map_err(s)?;
    }
    fs::create_dir_all(work).map_err(s)?;
    let bytes = inherited::source_bytes();
    let spans = inherited::intervals(&bytes);
    let vectors = inherited::vectors();
    let queries = inherited::queries();
    let vector_bytes: Vec<u8> = vectors
        .iter()
        .flat_map(|value| value.to_le_bytes())
        .collect();
    let brute: Vec<Vec<f64>> = queries
        .iter()
        .map(|query| brute_scores(&vectors, query))
        .collect();
    let brute_top_rows: Vec<Vec<usize>> = brute
        .iter()
        .map(|scores| brute_top(scores, TOP_K))
        .collect();
    let space = space_contract().id().map_err(s)?;
    let population = Population {
        work,
        bytes: &bytes,
        spans: &spans,
        vectors: &vectors,
        queries: &queries,
        brute: &brute,
        brute_top: &brute_top_rows,
        space,
    };
    let mut configurations = Vec::with_capacity(CONFIGS.len());
    for config in &CONFIGS {
        configurations.push(run_config(config, &population)?);
    }
    let all_passed = configurations
        .iter()
        .all(|record| record["passed"] == Value::Bool(true));
    Ok(json!({
        "probe": "first-breath-inherited-population",
        "contract": "II-02D First Breath inherited numerical fixture v01",
        "population": {
            "rows": ROWS,
            "dimension": DIMENSION,
            "sources": SOURCE_COUNT,
            "rows_per_source": inherited::ROWS_PER_SOURCE,
            "queries": QUERY_COUNT,
            "vector_values_sha256": sha_hex(&vector_bytes),
            "space_id": space.to_hex(),
            "provenance": "algorithmic port of II-02B src/fixture.rs (synthetic_vectors, synthetic_sources, normalize, SplitMix64); no predecessor digest recorded to compare against",
        },
        "configurations": configurations,
        "all_passed": all_passed,
        "limitations": [
            "the population is the II-02B deterministic synthetic generator; no semantic claim",
            "refined results are exact over the depth-64 shortlist only; top-k agreement with the brute-force top-10 is reported per query",
            "timings are single-machine wall-clock on a shared host; see the operating envelope",
            "resource samples are process-wide working set and private bytes only",
        ],
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn brute_top_orders_by_score_then_row() {
        let scores = vec![0.5, 0.9, 0.9, 0.1];
        assert_eq!(brute_top(&scores, 3), vec![1, 2, 0]);
    }

    #[test]
    fn percentile_picks_the_expected_rank() {
        assert_eq!(percentile(vec![5, 1, 3], 0.5), 3);
        assert_eq!(percentile(Vec::new(), 0.5), 0);
    }
}
