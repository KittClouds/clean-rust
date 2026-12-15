//! Standalone consumer: one minimal, self-contained use of the native numerical organ.
//!
//! The consumer depends only on the organ and the BC1 store. It constructs a generation over a
//! small synthetic population, publishes it, activates it compactly and with exact backing,
//! acquires, refines, resolves sources, inspects, releases and restores. It does not read the
//! historical campaign and needs no lexical or structural organ. Every behaviour is recorded with
//! the evidence it was judged on.

use std::collections::HashSet;
use std::fs;
use std::path::Path;

use memory_ascent_bc1::{ChangeSet, Database, ResourceMutation, RevisionInput, RevisionRef};
use memory_ascent_vector::{
    build_generation, publish_generation, AcquisitionMode, AcquisitionRequest, Completeness,
    GenerationInput, Metric, NativeVectorOrgan, Normalization, NumericalSpace, OccurrenceInput,
    OrganError, Profile, ReadPolicy, Retention, Role, ValidityState,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

use crate::corpus::hex;

const SOURCES: usize = 4;
const SPANS_PER_SOURCE: usize = 3;
const SPAN_BYTES: u64 = 24;
const SPAN_STRIDE: u64 = 40;
const DIM: usize = 16;
const TOP_K: usize = 3;
const DEPTH: usize = 8;
const QUERY_ROW: usize = 2;
const TOLERANCE: f32 = 1.0e-5;

fn s(error: impl std::fmt::Display) -> String {
    error.to_string()
}

fn text(index: usize) -> String {
    let mut out = String::new();
    let mut sentence = 0;
    while out.len() < 160 {
        out.push_str(&format!(
            "Consumer source {index} sentence {sentence} names a stable span. "
        ));
        sentence += 1;
    }
    out
}

/// Row-major occurrence layout: (source index, start, end).
fn spans() -> Vec<(usize, u64, u64)> {
    let mut rows = Vec::with_capacity(SOURCES * SPANS_PER_SOURCE);
    for source in 0..SOURCES {
        for span in 0..SPANS_PER_SOURCE {
            let start = span as u64 * SPAN_STRIDE;
            rows.push((source, start, start + SPAN_BYTES));
        }
    }
    rows
}

/// Deterministic uniform unit vectors from a xorshift stream. Synthetic geometry, no model.
fn unit_rows(seed: u64, rows: usize, dimension: usize) -> Vec<f32> {
    let mut state = seed | 1;
    let mut next = move || {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        state
    };
    let mut out = Vec::with_capacity(rows * dimension);
    for _ in 0..rows {
        let row: Vec<f64> = (0..dimension)
            .map(|_| ((next() >> 11) as f64 / (1_u64 << 53) as f64) * 2.0 - 1.0)
            .collect();
        let norm = row.iter().map(|value| value * value).sum::<f64>().sqrt();
        out.extend(row.into_iter().map(|value| (value / norm) as f32));
    }
    out
}

fn dot(left: &[f32], right: &[f32]) -> f32 {
    left.iter().zip(right).map(|(a, b)| a * b).sum()
}

fn space() -> NumericalSpace {
    NumericalSpace {
        producer_id: "first-breath-standalone-consumer-v01".into(),
        configuration_sha256: hex(&Sha256::digest(
            b"first-breath-standalone-consumer-configuration-v01",
        )),
        dimension: DIM as u32,
        metric: Metric::InnerProductF32,
        normalization: Normalization::UnitL2,
        role: Role::Symmetric,
    }
}

fn create_sources(db: &mut Database, texts: &[String]) -> Result<Vec<RevisionRef>, String> {
    let mut refs = Vec::with_capacity(texts.len());
    for (index, body) in texts.iter().enumerate() {
        let resource = format!("consumer:source-{index}");
        let revision = format!("{resource}:r1");
        let change = ChangeSet {
            commit_id: format!("consumer:source-{index}:r1"),
            idempotency_key: format!("consumer:source-{index}:r1:v1"),
            resources: vec![ResourceMutation {
                resource_id: resource.clone(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: revision.clone(),
                    format_id: "text/utf-8".into(),
                    schema_id: "first-breath.consumer.source.v1".into(),
                    payload: body.clone().into_bytes(),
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

fn input(
    label: &str,
    sources: &[RevisionRef],
    vectors: &[f32],
    retention: Retention,
) -> GenerationInput {
    let occurrences = spans()
        .into_iter()
        .enumerate()
        .map(|(row, (source, start, end))| OccurrenceInput {
            occurrence_id: format!("consumer-occ-{row:02}"),
            kind: "span".into(),
            source: sources[source].clone(),
            start,
            end,
        })
        .collect();
    GenerationInput {
        label: label.into(),
        space: space(),
        bits: 4,
        retention,
        occurrences,
        vectors: vectors.to_vec(),
    }
}

fn note(behaviours: &mut Vec<Value>, behaviour: &str, passed: bool, evidence: Value) {
    behaviours.push(json!({"behaviour": behaviour, "passed": passed, "evidence": evidence}));
}

/// Resolves each ordinal to its stored interval and checks the evidence against the source text.
fn resolve_all(
    organ: &NativeVectorOrgan,
    generation: &RevisionRef,
    ordinals: &[u32],
    sources: &[RevisionRef],
    texts: &[String],
) -> Result<(bool, Vec<Value>), String> {
    let layout = spans();
    let mut all_match = true;
    let mut items = Vec::with_capacity(ordinals.len());
    for ordinal in ordinals {
        let resolved = organ
            .resolve(
                generation,
                *ordinal,
                ReadPolicy::RequireCurrent,
                &HashSet::new(),
            )
            .map_err(s)?;
        let (source, start, end) = layout[*ordinal as usize];
        let expected = &texts[source][start as usize..end as usize];
        all_match &= resolved.evidence == expected && resolved.source == sources[source];
        items.push(json!({
            "ordinal": ordinal,
            "occurrence_id": resolved.occurrence_id,
            "source": resolved.source.resource_id,
            "evidence_sha256": resolved.evidence_sha256,
            "matches_stored_source_text": resolved.evidence == expected,
        }));
    }
    Ok((all_match, items))
}

/// Runs the standalone consumer in `work` (recreated) and returns its behaviour record.
pub fn run(work: &Path) -> Result<Value, String> {
    if work.exists() {
        fs::remove_dir_all(work).map_err(s)?;
    }
    fs::create_dir_all(work).map_err(s)?;
    let scratch = work.join("scratch");
    let mut organ = NativeVectorOrgan::open(work.join("consumer.sqlite")).map_err(s)?;
    let texts: Vec<String> = (0..SOURCES).map(text).collect();
    let sources = create_sources(organ.database_mut(), &texts)?;
    let rows = SOURCES * SPANS_PER_SOURCE;
    let vectors = unit_rows(0xC0FF_EE15_1BAD_F00D, rows, DIM);
    let query = vectors[QUERY_ROW * DIM..(QUERY_ROW + 1) * DIM].to_vec();
    let space_id = space().id().map_err(s)?;
    let mut behaviours: Vec<Value> = Vec::new();

    // Construction and publication of the compressed-only generation.
    let compact_built = build_generation(
        organ.database(),
        &input(
            "consumer-compact",
            &sources,
            &vectors,
            Retention::CompressedOnly,
        ),
        &scratch,
    )
    .map_err(s)?;
    let compact_receipt = publish_generation(organ.database_mut(), &compact_built).map_err(s)?;
    let compact_gen = compact_receipt.generation.clone();
    let compact_state = organ.inspect(&compact_gen).map_err(s)?.state;
    note(
        &mut behaviours,
        "construction_and_publication",
        compact_state == ValidityState::Current
            && compact_receipt.generation == compact_built.generation,
        json!({
            "occurrences": rows,
            "dimension": DIM,
            "retention": "compressed_only",
            "generation_state": format!("{compact_state:?}"),
        }),
    );

    // Compact activation and approximate acquisition.
    let activation = organ
        .activate(&compact_gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .map_err(s)?;
    note(
        &mut behaviours,
        "compact_activation",
        activation.profile == "compact"
            && !activation.historical
            && organ.describe().residency == "activated",
        json!({"profile": activation.profile, "estimated_bytes": activation.estimated_bytes}),
    );
    let request = AcquisitionRequest {
        space: space_id,
        query: query.clone(),
        top_k: TOP_K,
        mode: AcquisitionMode::Approximate,
        policy: ReadPolicy::RequireCurrent,
        denied_sources: HashSet::new(),
    };
    let approximate = organ.acquire(&request).map_err(s)?;
    let approximate_ok = approximate.hits.len() == TOP_K
        && approximate.completeness == Completeness::ApproximateFullPopulation;
    note(
        &mut behaviours,
        "approximate_acquisition",
        approximate_ok,
        json!({
            "returned": approximate.hits.len(),
            "completeness": format!("{:?}", approximate.completeness),
            "currentness": format!("{:?}", approximate.currentness.state),
        }),
    );
    let approximate_ordinals: Vec<u32> = approximate.hits.iter().map(|hit| hit.ordinal).collect();
    let (approximate_resolves, approximate_items) = resolve_all(
        &organ,
        &compact_gen,
        &approximate_ordinals,
        &sources,
        &texts,
    )?;
    note(
        &mut behaviours,
        "source_resolution_compact",
        approximate_resolves,
        json!({"items": approximate_items}),
    );

    // Typed refusals without exact backing.
    let refined_on_compact =
        organ.activate(&compact_gen, Profile::Refined, ReadPolicy::RequireCurrent);
    let refusal_typed = matches!(
        refined_on_compact,
        Err(OrganError::ExactBackingUnavailable(_))
    );
    let still_compact = organ.active_generation() == Some(&compact_gen);
    note(
        &mut behaviours,
        "typed_refusal_without_exact_backing",
        refusal_typed && still_compact,
        json!({"refused_as": "EXACT_BACKING_UNAVAILABLE", "active_generation_unchanged": still_compact}),
    );
    let refinement = AcquisitionRequest {
        mode: AcquisitionMode::ShortlistExactRefined { depth: DEPTH },
        ..request.clone()
    };
    let refinement_refused = matches!(
        organ.acquire(&refinement),
        Err(OrganError::RefinementNotActivated(_))
    );
    note(
        &mut behaviours,
        "refinement_refused_without_refined_activation",
        refinement_refused,
        json!({"refused_as": "REFINEMENT_NOT_ACTIVATED"}),
    );

    // Explicit release of the compact activation. The store is untouched.
    let released = organ.release();
    let dormant = organ.describe().residency == "dormant";
    let state_after_release = organ.inspect(&compact_gen).map_err(s)?.state;
    note(
        &mut behaviours,
        "explicit_release",
        released.released
            && !released.database_changed
            && dormant
            && state_after_release == ValidityState::Current,
        json!({"released": released.released, "database_changed": released.database_changed, "residency": organ.describe().residency}),
    );

    // Exact-backed generation. Publishing it supersedes the compressed one, which becomes STALE.
    let exact_built = build_generation(
        organ.database(),
        &input("consumer-exact", &sources, &vectors, Retention::ExactBacked),
        &scratch,
    )
    .map_err(s)?;
    let exact_receipt = publish_generation(organ.database_mut(), &exact_built).map_err(s)?;
    let exact_gen = exact_receipt.generation.clone();
    let exact_state = organ.inspect(&exact_gen).map_err(s)?.state;
    let superseded_state = organ.inspect(&compact_gen).map_err(s)?.state;
    note(
        &mut behaviours,
        "generation_inspection_and_supersession",
        exact_state == ValidityState::Current && superseded_state == ValidityState::Stale,
        json!({
            "exact_generation_state": format!("{exact_state:?}"),
            "superseded_compressed_generation_state": format!("{superseded_state:?}"),
        }),
    );

    // Exact-backed activation and shortlist refinement against brute force.
    let exact_activation = organ
        .activate(&exact_gen, Profile::Refined, ReadPolicy::RequireCurrent)
        .map_err(s)?;
    let exact_resident = organ
        .describe()
        .active
        .map(|active| active.exact_backing_resident)
        .unwrap_or(false);
    note(
        &mut behaviours,
        "exact_backed_activation",
        exact_activation.profile == "refined" && exact_resident,
        json!({"profile": exact_activation.profile, "exact_backing_resident": exact_resident, "estimated_bytes": exact_activation.estimated_bytes}),
    );
    let refined_request = AcquisitionRequest {
        mode: AcquisitionMode::ShortlistExactRefined { depth: DEPTH },
        ..request.clone()
    };
    let refined = organ.acquire(&refined_request).map_err(s)?;
    let max_error = refined
        .hits
        .iter()
        .map(|hit| {
            let start = hit.ordinal as usize * DIM;
            (hit.score - dot(&query, &vectors[start..start + DIM])).abs()
        })
        .fold(0.0_f32, f32::max);
    let refined_ok = refined.hits.len() == TOP_K
        && max_error < TOLERANCE
        && refined.completeness == Completeness::RefinedGlobalShortlist { depth: DEPTH };
    note(
        &mut behaviours,
        "shortlist_refinement",
        refined_ok,
        json!({
            "returned": refined.hits.len(),
            "completeness": format!("{:?}", refined.completeness),
            "max_abs_score_error_vs_brute_force": max_error,
            "tolerance": TOLERANCE,
        }),
    );
    let refined_ordinals: Vec<u32> = refined.hits.iter().map(|hit| hit.ordinal).collect();
    let (refined_resolves, refined_items) =
        resolve_all(&organ, &exact_gen, &refined_ordinals, &sources, &texts)?;
    note(
        &mut behaviours,
        "source_resolution_exact",
        refined_resolves,
        json!({"items": refined_items}),
    );

    // Backup, release, and restoration into a separate organ. The restored answers must match bit for bit.
    let before: Vec<(u32, u32)> = refined
        .hits
        .iter()
        .map(|hit| (hit.ordinal, hit.score_bits))
        .collect();
    let backup = work.join("consumer-backup.sqlite");
    organ.database().create_backup(&backup).map_err(s)?;
    let final_release = organ.release();
    let mut restored = NativeVectorOrgan::open(&backup).map_err(s)?;
    let restored_state = restored.inspect(&exact_gen).map_err(s)?.state;
    restored
        .activate(&exact_gen, Profile::Refined, ReadPolicy::RequireCurrent)
        .map_err(s)?;
    let after_response = restored.acquire(&refined_request).map_err(s)?;
    let after: Vec<(u32, u32)> = after_response
        .hits
        .iter()
        .map(|hit| (hit.ordinal, hit.score_bits))
        .collect();
    let restored_release = restored.release();
    note(
        &mut behaviours,
        "restoration",
        restored_state == ValidityState::Current && before == after && final_release.released,
        json!({
            "restored_generation_state": format!("{restored_state:?}"),
            "bitwise_identical_hits": before == after,
            "hits_compared": before.len(),
            "restored_release_database_changed": restored_release.database_changed,
        }),
    );

    let all_passed = behaviours
        .iter()
        .all(|behaviour| behaviour["passed"] == Value::Bool(true));
    Ok(json!({
        "consumer": "first-breath-standalone-consumer",
        "contract": "II-02D First Breath standalone consumer v01",
        "store": "consumer.sqlite (SQLite, one store)",
        "space_id": space_id.to_hex(),
        "population": {"sources": SOURCES, "occurrences": rows, "dimension": DIM, "bits": 4, "top_k": TOP_K, "shortlist_depth": DEPTH},
        "section_38_mapping": {
            "construction_or_import": "construction_and_publication",
            "publication": "construction_and_publication",
            "compact_activation": "compact_activation",
            "exact_backed_activation": "exact_backed_activation",
            "approximate_acquisition": "approximate_acquisition",
            "shortlist_refinement": "shortlist_refinement",
            "typed_refusal_without_exact_backing": "typed_refusal_without_exact_backing",
            "source_resolution": ["source_resolution_compact", "source_resolution_exact"],
            "generation_inspection": "generation_inspection_and_supersession",
            "explicit_release": "explicit_release",
            "restoration": "restoration",
        },
        "behaviours": behaviours,
        "all_passed": all_passed,
        "limitations": [
            "synthetic population of 12 occurrences over 4 sources; no semantic claim",
            "the consumer restores from a SQLite backup in the same process; no cross-machine restore is claimed",
            "the consumer exposes no lexical or structural acquisition; see the three-organ exercise for cooperation",
        ],
    }))
}
