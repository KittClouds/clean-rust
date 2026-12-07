//! Contract tests. They live inside the crate so they can reach the authority helpers and check
//! acquisition bitwise against the numerical engine. Every fixture is synthetic: unit vectors from
//! a fixed seed over ASCII source text. No model, no external store and no real source is used.

use std::collections::HashSet;
use std::path::PathBuf;

use memory_ascent_bc1::{ChangeSet, Database, ResourceMutation, RevisionInput, RevisionRef};
use phoenix_turboquant_owned::{
    exact_rerank_candidates_into, ExactSearchScratch, SearchKernel, SearchScratch,
    VerifiedQuantizedIndex,
};
use serde_json::{json, Value};
use tempfile::TempDir;

use crate::acquire::{AcquisitionMode, AcquisitionRequest, AcquisitionResponse, Completeness};
use crate::admission::MAX_TOP_K;
use crate::build::{
    authority_from_passport, build_generation, generation_identity, quantized_authority,
    representation_identity, BuiltGeneration, GenerationInput, OccurrenceInput, Retention,
};
use crate::error::{OrganError, Result};
use crate::identity::{hex, Metric, Normalization, NumericalSpace, Role};
use crate::inspect::ValidityState;
use crate::organ::{NativeVectorOrgan, Profile, ReadPolicy};
use crate::passport::{sha256, EXACT_FORMAT, QUANTIZED_FORMAT};
use crate::publish::{publish_generation, retire_active};
use crate::wire::{handle_frame, MAX_FRAME_BYTES};

const ROWS: usize = 64;
const DIM: usize = 16;
const SOURCES: usize = 4;

fn space(dimension: u32) -> NumericalSpace {
    NumericalSpace {
        producer_id: "synthetic-producer-v1".into(),
        configuration_sha256: hex(&sha256(b"synthetic-configuration-v1")),
        dimension,
        metric: Metric::InnerProductF32,
        normalization: Normalization::UnitL2,
        role: Role::Symmetric,
    }
}

fn source_text(index: usize) -> String {
    let mut text = String::new();
    let mut sentence = 0;
    while text.len() < 260 {
        text.push_str(&format!(
            "Source {index} sentence {sentence} records alpha beta gamma delta. "
        ));
        sentence += 1;
    }
    text
}

fn create_source(
    db: &mut Database,
    index: usize,
    revision: u32,
    text: &str,
    expected: Option<RevisionRef>,
) -> RevisionRef {
    let resource = format!("source:doc-{index}");
    let revision_id = format!("{resource}:r{revision}");
    let change = ChangeSet {
        commit_id: format!("source:{index}:r{revision}"),
        idempotency_key: format!("source:{index}:r{revision}:v1"),
        resources: vec![ResourceMutation {
            resource_id: resource.clone(),
            expected_current: expected,
            revision: RevisionInput {
                revision_id: revision_id.clone(),
                format_id: "text/utf-8".into(),
                schema_id: "test.source.v1".into(),
                payload: text.as_bytes().to_vec(),
            },
        }],
        relations: Vec::new(),
    };
    db.apply_change(&change).expect("source commit");
    RevisionRef::new(resource, revision_id)
}

/// Deterministic unit-norm rows from a fixed seed.
fn unit_vectors(seed: u64, rows: usize, dimension: usize) -> Vec<f32> {
    let mut state = seed
        .wrapping_mul(6_364_136_223_846_793_005)
        .wrapping_add(1_442_695_040_888_963_407);
    let mut out = Vec::with_capacity(rows * dimension);
    for _ in 0..rows {
        let mut row = Vec::with_capacity(dimension);
        for _ in 0..dimension {
            state = state
                .wrapping_mul(6_364_136_223_846_793_005)
                .wrapping_add(1_442_695_040_888_963_407);
            let unit = ((state >> 40) as f32) / ((1_u64 << 24) as f32);
            row.push(unit * 2.0 - 1.0);
        }
        let norm = row
            .iter()
            .map(|value| f64::from(*value * *value))
            .sum::<f64>()
            .sqrt() as f32;
        out.extend(row.into_iter().map(|value| value / norm));
    }
    out
}

fn dot(left: &[f32], right: &[f32]) -> f32 {
    left.iter().zip(right).map(|(a, b)| a * b).sum()
}

#[cfg(feature = "test-fault-injection")]
const CRASH_CHILD_ENV: &str = "MA_VECTOR_CRASH_CHILD_DB";
/// Written by the child immediately before it calls the BC1-02 crash hook. The parent compares the
/// marker's content, so a stale or unrelated file cannot pass as proof that the hook was reached.
#[cfg(feature = "test-fault-injection")]
const CRASH_HOOK_MARKER: &str = "publish_generation_crash_before_commit";

/// A child that aborted inside the transaction does not finish normally: either a signal ends it,
/// or its exit code is neither success nor the panic code 101 that a failing assertion would give.
#[cfg(feature = "test-fault-injection")]
fn is_abnormal_termination(status: &std::process::ExitStatus) -> bool {
    match status.code() {
        None => true,
        Some(code) => code != 0 && code != 101,
    }
}

#[cfg(feature = "test-fault-injection")]
fn source_refs() -> Vec<RevisionRef> {
    (0..SOURCES)
        .map(|index| {
            let resource = format!("source:doc-{index}");
            RevisionRef::new(resource.clone(), format!("{resource}:r1"))
        })
        .collect()
}

fn occurrences_for(sources: &[RevisionRef]) -> Vec<OccurrenceInput> {
    (0..ROWS)
        .map(|row| {
            let start = (row * 13) % 120;
            OccurrenceInput {
                occurrence_id: format!("occ-{row:04}"),
                kind: "mention".into(),
                source: sources[row % SOURCES].clone(),
                start: start as u64,
                end: (start + 24) as u64,
            }
        })
        .collect()
}

struct Harness {
    scratch: PathBuf,
    db_path: PathBuf,
    organ: NativeVectorOrgan,
    space: NumericalSpace,
    sources: Vec<RevisionRef>,
    texts: Vec<String>,
    occurrences: Vec<OccurrenceInput>,
    vectors: Vec<f32>,
    _dir: Option<TempDir>,
}

impl Harness {
    /// Attaches to a store that already holds the synthetic sources. Used by the crash child.
    #[cfg(feature = "test-fault-injection")]
    fn at(db_path: PathBuf) -> Self {
        let organ = NativeVectorOrgan::open(&db_path).expect("open existing store");
        let sources = source_refs();
        let occurrences = occurrences_for(&sources);
        Self {
            scratch: db_path.with_file_name("child-scratch"),
            db_path,
            organ,
            space: space(DIM as u32),
            sources,
            texts: (0..SOURCES).map(source_text).collect(),
            occurrences,
            vectors: unit_vectors(7, ROWS, DIM),
            _dir: None,
        }
    }

    fn new() -> Self {
        let dir = TempDir::new().expect("temporary directory");
        let db_path = dir.path().join("memory-ascent.sqlite");
        let mut organ = NativeVectorOrgan::open(&db_path).expect("open store");
        let texts: Vec<String> = (0..SOURCES).map(source_text).collect();
        let sources: Vec<RevisionRef> = texts
            .iter()
            .enumerate()
            .map(|(index, text)| create_source(organ.database_mut(), index, 1, text, None))
            .collect();
        let occurrences = occurrences_for(&sources);
        Self {
            scratch: dir.path().join("scratch"),
            db_path,
            organ,
            space: space(DIM as u32),
            sources,
            texts,
            occurrences,
            vectors: unit_vectors(7, ROWS, DIM),
            _dir: Some(dir),
        }
    }

    fn input(&self, label: &str, retention: Retention, bits: u8) -> GenerationInput {
        GenerationInput {
            label: label.into(),
            space: self.space.clone(),
            bits,
            retention,
            occurrences: self.occurrences.clone(),
            vectors: self.vectors.clone(),
        }
    }

    fn try_build(&self, input: &GenerationInput) -> Result<BuiltGeneration> {
        build_generation(self.organ.database(), input, &self.scratch)
    }

    fn publish(&mut self, label: &str, retention: Retention, bits: u8) -> RevisionRef {
        let input = self.input(label, retention, bits);
        let built = self.try_build(&input).expect("build");
        publish_generation(self.organ.database_mut(), &built)
            .expect("publish")
            .generation
    }

    /// Commits a new revision of one source. Occurrences keep their original revision.
    fn replace_source(&mut self, index: usize, revision: u32, text: &str) -> RevisionRef {
        let previous = self.sources[index].clone();
        create_source(
            self.organ.database_mut(),
            index,
            revision,
            text,
            Some(previous),
        )
    }

    fn request(
        &self,
        row: usize,
        top_k: usize,
        mode: AcquisitionMode,
        policy: ReadPolicy,
        denied: &[RevisionRef],
    ) -> AcquisitionRequest {
        AcquisitionRequest {
            space: self.space.id().expect("space id"),
            query: self.vectors[row * DIM..(row + 1) * DIM].to_vec(),
            top_k,
            mode,
            policy,
            denied_sources: denied.iter().cloned().collect(),
        }
    }
}

fn decode(bytes: &[u8]) -> Value {
    serde_json::from_slice(bytes).expect("response is JSON")
}

#[test]
fn identity_is_content_addressed() {
    let base = space(16).id().expect("space id");
    assert_eq!(base, space(16).id().expect("space id"));
    let mut other_producer = space(16);
    other_producer.producer_id = "other-producer".into();
    assert_ne!(base, other_producer.id().expect("space id"));
    assert_ne!(base, space(24).id().expect("space id"));

    let population = sha256(b"population");
    let vectors = sha256(b"vectors");
    let generation = generation_identity(
        &base,
        &population,
        &vectors,
        4,
        Retention::CompressedOnly,
        "gen-a",
    );
    assert_eq!(
        generation,
        generation_identity(
            &base,
            &population,
            &vectors,
            4,
            Retention::CompressedOnly,
            "gen-a"
        )
    );
    assert_ne!(
        generation,
        generation_identity(
            &base,
            &population,
            &vectors,
            4,
            Retention::CompressedOnly,
            "gen-b"
        )
    );
    assert_ne!(
        generation,
        generation_identity(
            &base,
            &population,
            &vectors,
            2,
            Retention::CompressedOnly,
            "gen-a"
        )
    );
    assert_ne!(
        generation,
        generation_identity(
            &base,
            &population,
            &vectors,
            4,
            Retention::ExactBacked,
            "gen-a"
        )
    );

    let representation = representation_identity(QUANTIZED_FORMAT, 4, 16, ROWS, &base, &vectors);
    assert_ne!(
        representation,
        representation_identity(EXACT_FORMAT, 4, 16, ROWS, &base, &vectors)
    );
    assert_ne!(
        representation,
        representation_identity(QUANTIZED_FORMAT, 4, 16, ROWS, &base, &population)
    );
}

#[test]
fn admission_refuses_out_of_envelope_inputs() {
    let h = Harness::new();
    let base = h.input("gen-admission", Retention::CompressedOnly, 4);

    let mut bits = base.clone();
    bits.bits = 3;
    assert!(matches!(h.try_build(&bits), Err(OrganError::Admission(_))));

    let mut dimension = base.clone();
    dimension.space = space(12);
    assert!(matches!(
        h.try_build(&dimension),
        Err(OrganError::Admission(_))
    ));

    let mut label = base.clone();
    label.label = "has a space".into();
    assert!(matches!(h.try_build(&label), Err(OrganError::Admission(_))));

    let mut scaled = base.clone();
    scaled.vectors[0] *= 2.0;
    assert!(matches!(
        h.try_build(&scaled),
        Err(OrganError::Admission(_))
    ));

    let mut duplicate = base.clone();
    duplicate.occurrences[1].occurrence_id = duplicate.occurrences[0].occurrence_id.clone();
    assert!(matches!(
        h.try_build(&duplicate),
        Err(OrganError::Admission(_))
    ));

    let mut outside = base.clone();
    outside.occurrences[0].end = 10_000;
    assert!(matches!(
        h.try_build(&outside),
        Err(OrganError::Admission(_))
    ));

    let mut reversed = base.clone();
    reversed.occurrences[0].start = reversed.occurrences[0].end;
    assert!(matches!(
        h.try_build(&reversed),
        Err(OrganError::Admission(_))
    ));
}

#[test]
fn acquisition_admission_is_checked_before_any_work() {
    let mut h = Harness::new();
    let gen = h.publish("gen-acq-admission", Retention::CompressedOnly, 4);
    h.organ
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate");

    let zero = h.request(
        0,
        0,
        AcquisitionMode::Approximate,
        ReadPolicy::RequireCurrent,
        &[],
    );
    assert!(matches!(
        h.organ.acquire(&zero),
        Err(OrganError::Admission(_))
    ));
    let too_many = h.request(
        0,
        MAX_TOP_K + 1,
        AcquisitionMode::Approximate,
        ReadPolicy::RequireCurrent,
        &[],
    );
    assert!(matches!(
        h.organ.acquire(&too_many),
        Err(OrganError::Admission(_))
    ));
    let mut short_query = h.request(
        0,
        3,
        AcquisitionMode::Approximate,
        ReadPolicy::RequireCurrent,
        &[],
    );
    short_query.query.truncate(DIM - 1);
    assert!(matches!(
        h.organ.acquire(&short_query),
        Err(OrganError::Admission(_))
    ));
    let mut other_space = h.request(
        0,
        3,
        AcquisitionMode::Approximate,
        ReadPolicy::RequireCurrent,
        &[],
    );
    other_space.space = space(24).id().expect("space id");
    assert!(matches!(
        h.organ.acquire(&other_space),
        Err(OrganError::IncompatibleSpace(_))
    ));
    let refined = h.request(
        0,
        3,
        AcquisitionMode::ShortlistExactRefined { depth: 16 },
        ReadPolicy::RequireCurrent,
        &[],
    );
    assert!(matches!(
        h.organ.acquire(&refined),
        Err(OrganError::RefinementNotActivated(_))
    ));
}

#[test]
fn compact_round_trip_resolves_every_hit_to_a_stored_interval() {
    let mut h = Harness::new();
    let gen = h.publish("gen-compact", Retention::CompressedOnly, 4);
    let inspection = h.organ.inspect(&gen).expect("inspect");
    assert_eq!(
        inspection.state,
        ValidityState::Current,
        "{:?}",
        inspection.reasons
    );
    let activation = h
        .organ
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate");
    assert!(!activation.historical);
    assert!(!activation.replaced_previous);

    let response = h
        .organ
        .acquire(&h.request(
            7,
            5,
            AcquisitionMode::Approximate,
            ReadPolicy::RequireCurrent,
            &[],
        ))
        .expect("acquire");
    assert_eq!(response.hits.len(), 5);
    assert_eq!(
        response.completeness,
        Completeness::ApproximateFullPopulation
    );
    assert_eq!(response.currentness.state, ValidityState::Current);
    assert_eq!(response.integrity_scope, crate::acquire::INTEGRITY_SCOPE);
    for pair in response.hits.windows(2) {
        assert!(pair[0].score >= pair[1].score, "scores are non-increasing");
    }
    for hit in &response.hits {
        let resolved = h
            .organ
            .resolve(
                &gen,
                hit.ordinal,
                ReadPolicy::RequireCurrent,
                &HashSet::new(),
            )
            .expect("resolve");
        assert_eq!(resolved.occurrence_id, hit.occurrence_id);
        assert_eq!(resolved.source, hit.source);
    }
}

#[test]
fn approximate_acquisition_is_bit_identical_to_the_engine() {
    let mut h = Harness::new();
    let gen = h.publish("gen-parity", Retention::CompressedOnly, 4);
    h.organ
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate");
    let query_row = 11;
    let response = h
        .organ
        .acquire(&h.request(
            query_row,
            8,
            AcquisitionMode::Approximate,
            ReadPolicy::RequireCurrent,
            &[],
        ))
        .expect("acquire");

    let passport = h
        .organ
        .inspect(&gen)
        .expect("inspect")
        .passport
        .expect("passport");
    let payload = h
        .organ
        .database()
        .get_revision(&passport.quantized.representation)
        .expect("representation")
        .payload;
    let authority = quantized_authority(&authority_from_passport(&passport).expect("authority"));
    let engine =
        VerifiedQuantizedIndex::open_owned_bytes(&payload, Some(authority)).expect("engine open");
    let mut scratch = SearchScratch::new(DIM, 8);
    let mut direct = Vec::new();
    engine
        .search_into(
            &h.vectors[query_row * DIM..(query_row + 1) * DIM],
            8,
            SearchKernel::Auto,
            &mut scratch,
            &mut direct,
        )
        .expect("engine search");
    assert_eq!(direct.len(), response.hits.len());
    for (hit, expected) in response.hits.iter().zip(&direct) {
        assert_eq!(u64::from(hit.ordinal) + 1, expected.subject_id);
        assert_eq!(hit.score_bits, expected.score.to_bits());
    }
}

#[test]
fn stored_representation_is_refused_under_a_foreign_authority_or_after_tampering() {
    let mut h = Harness::new();
    let gen = h.publish("gen-integrity", Retention::CompressedOnly, 4);
    let passport = h
        .organ
        .inspect(&gen)
        .expect("inspect")
        .passport
        .expect("passport");
    let payload = h
        .organ
        .database()
        .get_revision(&passport.quantized.representation)
        .expect("representation")
        .payload;
    let authority = quantized_authority(&authority_from_passport(&passport).expect("authority"));

    // Positive control: the genuine bytes open under their own authority.
    assert!(
        VerifiedQuantizedIndex::open_owned_bytes(&payload, Some(authority)).is_ok(),
        "the genuine representation must open under its own authority"
    );

    // Refusal 1: the same bytes presented under an authority for another generation.
    let mut foreign = authority;
    foreign.generation_hash = [0xAB; 32];
    assert!(
        VerifiedQuantizedIndex::open_owned_bytes(&payload, Some(foreign)).is_err(),
        "a foreign generation authority must be refused"
    );

    // Refusal 2: one flipped byte in the stored payload.
    let mut tampered = payload.clone();
    let last = tampered.len() - 1;
    tampered[last] ^= 0x01;
    assert!(
        VerifiedQuantizedIndex::open_owned_bytes(&tampered, Some(authority)).is_err(),
        "a single flipped payload byte must be refused"
    );
}

#[test]
fn refined_scores_are_exact_f32_inner_products_over_the_shortlist() {
    let mut h = Harness::new();
    let gen = h.publish("gen-refined", Retention::ExactBacked, 4);
    h.organ
        .activate(&gen, Profile::Refined, ReadPolicy::RequireCurrent)
        .expect("activate refined");
    let row = 9;
    let depth = 32;
    let response = h
        .organ
        .acquire(&h.request(
            row,
            5,
            AcquisitionMode::ShortlistExactRefined { depth },
            ReadPolicy::RequireCurrent,
            &[],
        ))
        .expect("refined acquire");
    assert_eq!(
        response.completeness,
        Completeness::RefinedGlobalShortlist { depth }
    );
    assert_eq!(response.hits.len(), 5);
    let query = &h.vectors[row * DIM..(row + 1) * DIM];
    for hit in &response.hits {
        let start = hit.ordinal as usize * DIM;
        let brute = dot(query, &h.vectors[start..start + DIM]);
        assert!(
            (hit.score - brute).abs() < 1e-5,
            "ordinal {} engine {} brute {}",
            hit.ordinal,
            hit.score,
            brute
        );
    }
    for pair in response.hits.windows(2) {
        assert!(pair[0].score >= pair[1].score);
    }

    let too_shallow = h.organ.acquire(&h.request(
        row,
        5,
        AcquisitionMode::ShortlistExactRefined { depth: 3 },
        ReadPolicy::RequireCurrent,
        &[],
    ));
    assert!(matches!(too_shallow, Err(OrganError::Admission(_))));
    let too_deep = h.organ.acquire(&h.request(
        row,
        5,
        AcquisitionMode::ShortlistExactRefined { depth: 1000 },
        ReadPolicy::RequireCurrent,
        &[],
    ));
    assert!(matches!(too_deep, Err(OrganError::Admission(_))));
}

#[test]
fn profile_requirements_are_enforced_without_fallback() {
    let mut h = Harness::new();
    let plain = h.publish("gen-plain", Retention::CompressedOnly, 4);
    assert!(matches!(
        h.organ
            .activate(&plain, Profile::Refined, ReadPolicy::RequireCurrent),
        Err(OrganError::ExactBackingUnavailable(_))
    ));
    let exact = h.publish("gen-exact", Retention::ExactBacked, 4);
    h.organ
        .activate(&exact, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("compact activation");
    let refused = h.organ.acquire(&h.request(
        0,
        5,
        AcquisitionMode::ShortlistExactRefined { depth: 16 },
        ReadPolicy::RequireCurrent,
        &[],
    ));
    assert!(matches!(
        refused,
        Err(OrganError::RefinementNotActivated(_))
    ));
    // Refusal does not change the active generation.
    assert_eq!(h.organ.active_generation(), Some(&exact));
}

#[test]
fn permission_removes_denied_occurrences_before_scores_leave_the_organ() {
    let mut h = Harness::new();
    let gen = h.publish("gen-permission", Retention::CompressedOnly, 4);
    h.organ
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate");
    let denied = vec![h.sources[0].clone()];
    let response = h
        .organ
        .acquire(&h.request(
            4,
            10,
            AcquisitionMode::Approximate,
            ReadPolicy::RequireCurrent,
            &denied,
        ))
        .expect("acquire");
    assert_eq!(response.hits.len(), 10);
    assert_eq!(
        response.completeness,
        Completeness::ApproximateAuthorizedPopulation
    );
    for hit in &response.hits {
        assert_ne!(
            hit.source, h.sources[0],
            "a denied source must never be returned"
        );
    }
    let denied_set: HashSet<RevisionRef> = denied.iter().cloned().collect();
    let refused = h
        .organ
        .resolve(&gen, 0, ReadPolicy::RequireCurrent, &denied_set);
    assert!(matches!(refused, Err(OrganError::PermissionDenied)));
}

#[test]
fn acquisition_rechecks_currentness_on_every_call() {
    let mut h = Harness::new();
    let gen = h.publish("gen-warm", Retention::CompressedOnly, 4);
    h.organ
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate");
    h.replace_source(1, 2, "Source 1 was revised after the generation was built.");

    assert_eq!(
        h.organ.inspect(&gen).expect("inspect").state,
        ValidityState::Stale
    );
    match h.organ.acquire(&h.request(
        0,
        5,
        AcquisitionMode::Approximate,
        ReadPolicy::RequireCurrent,
        &[],
    )) {
        Err(OrganError::NotReadable(message)) => assert!(message.contains("STALE"), "{message}"),
        other => panic!("expected NotReadable, got {other:?}"),
    }
    let historical = h
        .organ
        .acquire(&h.request(
            0,
            5,
            AcquisitionMode::Approximate,
            ReadPolicy::AllowHistorical,
            &[],
        ))
        .expect("explicit historical read");
    assert!(historical.historical_read);
    assert_eq!(historical.currentness.state, ValidityState::Stale);
}

#[test]
fn revision_replacement_keeps_previous_attempts_readable() {
    let mut h = Harness::new();
    let first = h.publish("gen-first", Retention::CompressedOnly, 4);
    h.organ
        .activate(&first, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate first");
    let second = h.publish("gen-second", Retention::CompressedOnly, 4);

    let stale = h.organ.inspect(&first).expect("inspect");
    assert_eq!(stale.state, ValidityState::Stale);
    assert!(stale
        .reasons
        .iter()
        .any(|reason| reason.contains("another generation")));
    assert!(
        h.organ.database().get_revision(&first).is_ok(),
        "the earlier passport is kept"
    );
    assert!(matches!(
        h.organ
            .activate(&first, Profile::Compact, ReadPolicy::RequireCurrent),
        Err(OrganError::NotReadable(_))
    ));

    let report = h
        .organ
        .activate(&first, Profile::Compact, ReadPolicy::AllowHistorical)
        .expect("historical");
    assert!(report.historical);
    assert!(report.replaced_previous);

    let current = h
        .organ
        .activate(&second, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("current");
    assert!(!current.historical);
    assert_eq!(
        h.organ.inspect(&second).expect("inspect").state,
        ValidityState::Current
    );
}

#[test]
fn failed_activation_leaves_the_previous_activation_intact() {
    let mut h = Harness::new();
    let gen = h.publish("gen-keep", Retention::CompressedOnly, 4);
    h.organ
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate");
    let missing = RevisionRef::new("vector:gen:absent", "vector:gen:absent:r1");
    assert!(h
        .organ
        .activate(&missing, Profile::Compact, ReadPolicy::AllowHistorical)
        .is_err());
    assert_eq!(h.organ.active_generation(), Some(&gen));
    assert!(h
        .organ
        .acquire(&h.request(
            0,
            3,
            AcquisitionMode::Approximate,
            ReadPolicy::RequireCurrent,
            &[]
        ))
        .is_ok());
}

#[test]
fn release_returns_to_dormancy_without_touching_the_store() {
    let mut h = Harness::new();
    let gen = h.publish("gen-release", Retention::CompressedOnly, 4);
    h.organ
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate");
    let released = h.organ.release();
    assert!(released.released);
    assert!(!released.database_changed);
    assert_eq!(released.generation, Some(gen.clone()));
    assert!(!h.organ.release().released);
    assert!(matches!(
        h.organ.acquire(&h.request(
            0,
            3,
            AcquisitionMode::Approximate,
            ReadPolicy::RequireCurrent,
            &[]
        )),
        Err(OrganError::NotActivated)
    ));
    assert_eq!(
        h.organ.inspect(&gen).expect("inspect").state,
        ValidityState::Current
    );
    assert_eq!(h.organ.describe().residency, "dormant");
}

#[test]
fn resolve_returns_the_stored_interval_and_its_digest() {
    let mut h = Harness::new();
    let gen = h.publish("gen-resolve", Retention::CompressedOnly, 4);
    let resolved = h
        .organ
        .resolve(&gen, 5, ReadPolicy::RequireCurrent, &HashSet::new())
        .expect("resolve");
    let occurrence = &h.occurrences[5];
    let text = &h.texts[5 % SOURCES];
    let expected = &text[occurrence.start as usize..occurrence.end as usize];
    assert_eq!(resolved.evidence, expected);
    assert_eq!(resolved.evidence_sha256, hex(&sha256(expected.as_bytes())));
    assert!(matches!(
        h.organ
            .resolve(&gen, 9_999, ReadPolicy::RequireCurrent, &HashSet::new()),
        Err(OrganError::OrdinalNotFound(9_999))
    ));
}

#[test]
fn retirement_makes_generations_stale_and_keeps_history() {
    let mut h = Harness::new();
    let gen = h.publish("gen-retire", Retention::CompressedOnly, 4);
    h.organ
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate");
    let space_id = h.space.id().expect("space id");
    retire_active(h.organ.database_mut(), &space_id).expect("retire");

    let inspection = h.organ.inspect(&gen).expect("inspect");
    assert_eq!(inspection.state, ValidityState::Stale);
    assert!(inspection
        .reasons
        .iter()
        .any(|reason| reason.contains("retired")));
    assert!(matches!(
        h.organ
            .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent),
        Err(OrganError::NotReadable(_))
    ));
    assert!(h
        .organ
        .activate(&gen, Profile::Compact, ReadPolicy::AllowHistorical)
        .is_ok());
}

#[test]
fn refused_publication_leaves_the_store_and_active_pointer_unchanged() {
    let mut h = Harness::new();
    let first = h.publish("gen-kept", Retention::CompressedOnly, 4);
    let input = h.input("gen-refused", Retention::CompressedOnly, 4);
    let built = h.try_build(&input).expect("build");
    h.replace_source(
        0,
        2,
        "Source 0 changed between construction and publication.",
    );

    let refused = publish_generation(h.organ.database_mut(), &built);
    assert!(matches!(refused, Err(OrganError::PublicationRefused(_))));
    assert_eq!(
        h.organ.inspect(&built.generation).expect("inspect").state,
        ValidityState::Unavailable
    );
    assert_eq!(
        h.organ.inspect(&first).expect("inspect").active_generation,
        Some(first.clone())
    );
}

#[test]
fn reopened_store_and_backup_restore_the_same_numerical_answers() {
    let mut h = Harness::new();
    let gen = h.publish("gen-durable", Retention::CompressedOnly, 4);
    h.organ
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate");
    let before = h
        .organ
        .acquire(&h.request(
            3,
            5,
            AcquisitionMode::Approximate,
            ReadPolicy::RequireCurrent,
            &[],
        ))
        .expect("acquire");

    h.organ.release();
    h.organ = NativeVectorOrgan::open(&h.db_path).expect("reopen");
    assert_eq!(
        h.organ.inspect(&gen).expect("inspect").state,
        ValidityState::Current
    );
    h.organ
        .database()
        .integrity_check()
        .expect("integrity after reopen");

    let backup = h.db_path.with_file_name("backup.sqlite");
    h.organ.database().create_backup(&backup).expect("backup");
    let mut restored = NativeVectorOrgan::open(&backup).expect("open backup");
    assert_eq!(
        restored.inspect(&gen).expect("inspect").state,
        ValidityState::Current
    );
    restored
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate backup");
    let after = restored
        .acquire(&h.request(
            3,
            5,
            AcquisitionMode::Approximate,
            ReadPolicy::RequireCurrent,
            &[],
        ))
        .expect("acquire backup");
    let pairs = |response: &crate::acquire::AcquisitionResponse| -> Vec<(u32, u32)> {
        response
            .hits
            .iter()
            .map(|hit| (hit.ordinal, hit.score_bits))
            .collect()
    };
    assert_eq!(pairs(&before), pairs(&after));
}

#[cfg(feature = "test-fault-injection")]
#[test]
fn interrupted_publication_leaves_no_partial_state_and_replays_cleanly() {
    if let Ok(db_path) = std::env::var(CRASH_CHILD_ENV) {
        // Child mode. The BC1-02 crash hook aborts the process inside the publication transaction,
        // so this process must not survive the call. The marker proves the call was reached.
        let db_path = PathBuf::from(db_path);
        let mut child = Harness::at(db_path.clone());
        let input = child.input("gen-interrupted", Retention::CompressedOnly, 4);
        let built = child.try_build(&input).expect("child build");
        std::fs::write(
            db_path.with_file_name("crash-child-armed"),
            CRASH_HOOK_MARKER.as_bytes(),
        )
        .expect("write marker");
        let _ = crate::publish::publish_generation_crash_before_commit(
            child.organ.database_mut(),
            &built,
        );
        panic!("the crash hook returned, so the interruption did not occur");
    }

    let mut h = Harness::new();
    let input = h.input("gen-interrupted", Retention::CompressedOnly, 4);
    let built = h.try_build(&input).expect("build");
    let marker = h.db_path.with_file_name("crash-child-armed");
    // Durable state before the child runs. An interrupted publication must leave all of it as it was.
    let counts_before = h
        .organ
        .database()
        .counts()
        .expect("counts before the interruption");
    let integrity_before = h
        .organ
        .database()
        .integrity_check()
        .expect("integrity before the interruption");
    assert!(
        integrity_before.is_ok(),
        "the store is sound before the interruption"
    );

    let status = std::process::Command::new(std::env::current_exe().expect("test binary path"))
        .args([
            "--exact",
            "tests::interrupted_publication_leaves_no_partial_state_and_replays_cleanly",
            "--test-threads=1",
        ])
        .env(CRASH_CHILD_ENV, &h.db_path)
        .status()
        .expect("spawn the crash child");

    // Hook marker: the child wrote the hook's name immediately before the publication call.
    let marker_text = std::fs::read_to_string(&marker).expect("the child wrote its hook marker");
    assert_eq!(
        marker_text, CRASH_HOOK_MARKER,
        "the marker names the crash hook the child armed"
    );
    // Abnormal termination: no success, no panic code, and no normal return from the child.
    assert!(
        !status.success(),
        "the child must abort inside the publication transaction"
    );
    assert_ne!(
        status.code(),
        Some(101),
        "a panic in the child is not an interruption"
    );
    assert!(
        is_abnormal_termination(&status),
        "the child ended abnormally: {status:?}"
    );

    h.organ = NativeVectorOrgan::open(&h.db_path).expect("reopen after interruption");
    // Durable state after the child: identical counts and integrity report, so nothing partial persisted.
    assert_eq!(
        h.organ
            .database()
            .counts()
            .expect("counts after the interruption"),
        counts_before,
        "the interrupted transaction left no durable change"
    );
    let integrity_after = h
        .organ
        .database()
        .integrity_check()
        .expect("integrity after the interruption");
    assert_eq!(
        integrity_after, integrity_before,
        "the integrity report is unchanged by the interruption"
    );
    let inspection = h.organ.inspect(&built.generation).expect("inspect");
    assert_eq!(
        inspection.state,
        ValidityState::Unavailable,
        "no partial generation is visible"
    );
    assert!(
        inspection.active_generation.is_none(),
        "the active pointer was not moved"
    );

    let receipt = publish_generation(h.organ.database_mut(), &built)
        .expect("clean publish after interruption");
    assert_eq!(
        h.organ.inspect(&receipt.generation).expect("inspect").state,
        ValidityState::Current
    );
}

#[test]
fn oversized_responses_are_refused_with_a_structured_error() {
    let oversized = crate::wire::encode_response(json!({
        "ok": true,
        "result": {"blob": "a".repeat(crate::wire::MAX_RESPONSE_BYTES)}
    }));
    assert_eq!(decode(&oversized)["error"]["code"], "RESPONSE_TOO_LARGE");
    let small = crate::wire::encode_response(json!({"ok": true, "result": {"blob": "a"}}));
    assert_eq!(decode(&small)["ok"], true);
}

#[test]
fn wire_frames_are_bounded_and_structured() {
    let mut h = Harness::new();
    let describe = decode(&handle_frame(&mut h.organ, br#"{"op":"describe"}"#));
    assert_eq!(describe["ok"], true);
    assert_eq!(
        decode(&handle_frame(&mut h.organ, b"not json"))["error"]["code"],
        "MALFORMED_REQUEST"
    );
    assert_eq!(
        decode(&handle_frame(&mut h.organ, br#"{"op":"unknown"}"#))["error"]["code"],
        "MALFORMED_REQUEST"
    );
    let oversize = vec![b' '; MAX_FRAME_BYTES + 1];
    assert_eq!(
        decode(&handle_frame(&mut h.organ, &oversize))["error"]["code"],
        "FRAME_TOO_LARGE"
    );

    let space_hex = hex(&h.space.id().expect("space id").0);
    let query: Vec<f32> = h.vectors[..DIM].to_vec();
    let acquire = json!({"op": "acquire", "space_id": space_hex, "query": query, "top_k": 3, "mode": "approximate"});
    assert_eq!(
        decode(&handle_frame(&mut h.organ, acquire.to_string().as_bytes()))["error"]["code"],
        "NOT_ACTIVATED"
    );

    let gen = h.publish("gen-wire", Retention::CompressedOnly, 4);
    let activate = json!({"op": "activate", "generation": gen, "profile": "compact"});
    let activated = decode(&handle_frame(&mut h.organ, activate.to_string().as_bytes()));
    assert_eq!(activated["ok"], true, "{activated}");

    let acquired = decode(&handle_frame(&mut h.organ, acquire.to_string().as_bytes()));
    assert_eq!(acquired["ok"], true, "{acquired}");
    assert_eq!(acquired["result"]["hits"].as_array().map(Vec::len), Some(3));

    let no_depth = json!({"op": "acquire", "space_id": space_hex, "query": h.vectors[..DIM].to_vec(), "top_k": 3, "mode": "shortlist_exact_refined"});
    assert_eq!(
        decode(&handle_frame(&mut h.organ, no_depth.to_string().as_bytes()))["error"]["code"],
        "ADMISSION_REFUSED"
    );
    let bad_mode = json!({"op": "acquire", "space_id": space_hex, "query": h.vectors[..DIM].to_vec(), "top_k": 3, "mode": "global_exact"});
    assert_eq!(
        decode(&handle_frame(&mut h.organ, bad_mode.to_string().as_bytes()))["error"]["code"],
        "ADMISSION_REFUSED"
    );
}

#[test]
fn nonfinite_and_overflow_inputs_are_refused_before_any_work() {
    let mut h = Harness::new();
    let base = h.input("gen-nonfinite", Retention::CompressedOnly, 4);
    for poison in [f32::NAN, f32::INFINITY, f32::NEG_INFINITY, 1.0e20_f32] {
        let mut population = base.clone();
        population.vectors[3 * DIM + 2] = poison;
        assert!(
            matches!(h.try_build(&population), Err(OrganError::Admission(_))),
            "a population value of {poison} must be refused"
        );
    }

    let gen = h.publish("gen-nonfinite-ok", Retention::CompressedOnly, 4);
    h.organ
        .activate(&gen, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("activate");
    for poison in [f32::NAN, f32::INFINITY, -1.0e20_f32] {
        let mut request = h.request(
            0,
            3,
            AcquisitionMode::Approximate,
            ReadPolicy::RequireCurrent,
            &[],
        );
        request.query[1] = poison;
        assert!(
            matches!(h.organ.acquire(&request), Err(OrganError::Admission(_))),
            "a query value of {poison} must be refused"
        );
    }
    // A refused request leaves the activation intact and the organ still answers well-formed queries.
    assert_eq!(h.organ.active_generation(), Some(&gen));
    assert!(h
        .organ
        .acquire(&h.request(
            0,
            3,
            AcquisitionMode::Approximate,
            ReadPolicy::RequireCurrent,
            &[]
        ))
        .is_ok());

    // The wire surface turns a value outside f32 range into a structured refusal, never a panic.
    let space_hex = hex(&h.space.id().expect("space id").0);
    let mut query = vec![0.0_f64; DIM];
    query[0] = 1.0e39;
    let frame = json!({"op": "acquire", "space_id": space_hex, "query": query, "top_k": 3, "mode": "approximate"});
    let response = decode(&handle_frame(&mut h.organ, frame.to_string().as_bytes()));
    assert_eq!(response["ok"], false, "{response}");
    let code = response["error"]["code"].as_str().unwrap_or_default();
    assert!(
        code == "MALFORMED_REQUEST" || code == "ADMISSION_REFUSED",
        "{response}"
    );
}

#[test]
fn tied_scores_are_ordered_by_ascending_row_and_repeat_exactly() {
    let mut h = Harness::new();
    let mut input = h.input("gen-ties", Retention::ExactBacked, 4);
    // Rows 5 and 6 are bit-identical, so their scores against the same query are exactly tied.
    let twin: Vec<f32> = input.vectors[5 * DIM..6 * DIM].to_vec();
    input.vectors[6 * DIM..7 * DIM].copy_from_slice(&twin);
    let built = h.try_build(&input).expect("build with an exact tie");
    let gen = publish_generation(h.organ.database_mut(), &built)
        .expect("publish")
        .generation;
    h.organ
        .activate(&gen, Profile::Refined, ReadPolicy::RequireCurrent)
        .expect("activate");

    let key = |response: &AcquisitionResponse| -> Vec<(u32, u32)> {
        response
            .hits
            .iter()
            .map(|hit| (hit.ordinal, hit.score_bits))
            .collect()
    };
    let modes = [
        ("approximate", AcquisitionMode::Approximate),
        (
            "refined",
            AcquisitionMode::ShortlistExactRefined { depth: 24 },
        ),
    ];
    for (label, mode) in modes {
        let request = h.request(5, 4, mode, ReadPolicy::RequireCurrent, &[]);
        let first = h.organ.acquire(&request).expect("acquire");
        let second = h.organ.acquire(&request).expect("acquire again");
        assert_eq!(
            key(&first),
            key(&second),
            "{label}: repeated acquisition is identical"
        );

        let position_5 = first
            .hits
            .iter()
            .position(|hit| hit.ordinal == 5)
            .expect("row 5 is returned");
        let position_6 = first
            .hits
            .iter()
            .position(|hit| hit.ordinal == 6)
            .expect("row 6 is returned");
        assert_eq!(
            first.hits[position_5].score_bits, first.hits[position_6].score_bits,
            "{label}: the twin rows carry bit-identical scores"
        );
        assert!(
            position_5 < position_6,
            "{label}: the engine breaks exact ties by ascending row"
        );
    }
}

#[test]
fn refined_rerank_is_bitwise_identical_to_the_engine_rerank() {
    let mut h = Harness::new();
    let gen = h.publish("gen-rerank", Retention::ExactBacked, 4);
    h.organ
        .activate(&gen, Profile::Refined, ReadPolicy::RequireCurrent)
        .expect("activate");
    let row = 21;
    let depth = 24;
    let top_k = 6;
    let query = h.vectors[row * DIM..(row + 1) * DIM].to_vec();
    let response = h
        .organ
        .acquire(&h.request(
            row,
            top_k,
            AcquisitionMode::ShortlistExactRefined { depth },
            ReadPolicy::RequireCurrent,
            &[],
        ))
        .expect("refined acquire");

    // Reproduce the same two engine steps directly, without the organ.
    let passport = h
        .organ
        .inspect(&gen)
        .expect("inspect")
        .passport
        .expect("passport");
    let quantized = h
        .organ
        .database()
        .get_revision(&passport.quantized.representation)
        .expect("quantized")
        .payload;
    let authority = quantized_authority(&authority_from_passport(&passport).expect("authority"));
    let engine =
        VerifiedQuantizedIndex::open_owned_bytes(&quantized, Some(authority)).expect("engine open");
    let mut scratch = SearchScratch::new(DIM, depth);
    let mut shortlist = Vec::new();
    engine
        .search_into(
            &query,
            depth,
            SearchKernel::Auto,
            &mut scratch,
            &mut shortlist,
        )
        .expect("shortlist");
    let exact_reference = passport.exact.as_ref().expect("exact backing");
    let exact_payload = h
        .organ
        .database()
        .get_revision(&exact_reference.representation)
        .expect("exact")
        .payload;
    let (_header, values) =
        crate::exact::parse_exact_payload(&exact_payload, ROWS, DIM as u32).expect("exact page");
    let subject_ids: Vec<u64> = (1..=ROWS as u64).collect();
    let mut exact_scratch = ExactSearchScratch::new(top_k);
    let mut direct = Vec::new();
    exact_rerank_candidates_into(
        &values,
        &subject_ids,
        DIM,
        &query,
        &shortlist,
        top_k,
        &mut exact_scratch,
        &mut direct,
    )
    .expect("engine rerank");

    assert_eq!(direct.len(), response.hits.len());
    for (hit, expected) in response.hits.iter().zip(&direct) {
        assert_eq!(
            u64::from(hit.ordinal) + 1,
            expected.subject_id,
            "the organ maps the same engine row"
        );
        assert_eq!(
            hit.score_bits,
            expected.score.to_bits(),
            "the refined score is the engine's, bit for bit"
        );
    }
}

#[test]
fn wire_answers_match_native_answers_bitwise() {
    let mut h = Harness::new();
    let gen = h.publish("gen-wire-native", Retention::ExactBacked, 4);
    h.organ
        .activate(&gen, Profile::Refined, ReadPolicy::RequireCurrent)
        .expect("activate");
    let space_hex = hex(&h.space.id().expect("space id").0);
    let row = 30;
    let query: Vec<f32> = h.vectors[row * DIM..(row + 1) * DIM].to_vec();

    let cases = [
        (
            "approximate",
            AcquisitionMode::Approximate,
            json!({"op": "acquire", "space_id": space_hex, "query": query, "top_k": 6, "mode": "approximate"}),
        ),
        (
            "refined",
            AcquisitionMode::ShortlistExactRefined { depth: 24 },
            json!({"op": "acquire", "space_id": space_hex, "query": query, "top_k": 6, "mode": "shortlist_exact_refined", "depth": 24}),
        ),
    ];
    for (label, mode, frame) in cases {
        let native = h
            .organ
            .acquire(&h.request(row, 6, mode, ReadPolicy::RequireCurrent, &[]))
            .expect("native acquire");
        let wire = decode(&handle_frame(&mut h.organ, frame.to_string().as_bytes()));
        assert_eq!(wire["ok"], true, "{label}: {wire}");
        let wire_hits: Vec<(u64, u64)> = wire["result"]["hits"]
            .as_array()
            .expect("hits")
            .iter()
            .map(|hit| {
                (
                    hit["ordinal"].as_u64().expect("ordinal"),
                    hit["score_bits"].as_u64().expect("score bits"),
                )
            })
            .collect();
        let native_hits: Vec<(u64, u64)> = native
            .hits
            .iter()
            .map(|hit| (u64::from(hit.ordinal), u64::from(hit.score_bits)))
            .collect();
        assert_eq!(
            wire_hits, native_hits,
            "{label}: the wire answer equals the native answer bit for bit"
        );
    }
}

#[test]
fn rebuilding_is_deterministic_and_republication_leaves_the_store_unchanged() {
    let mut h = Harness::new();
    let input = h.input("gen-determinism", Retention::CompressedOnly, 4);
    let first = h.try_build(&input).expect("first build");
    let second = h
        .try_build(&input)
        .expect("second build of the identical input");
    assert_eq!(
        first.generation, second.generation,
        "identical input yields the identical generation identity"
    );
    assert_eq!(first.active, second.active);

    let receipt = publish_generation(h.organ.database_mut(), &first).expect("publish");
    // The identical publication is recognized by its idempotency key: it replays the original commit
    // and creates no second generation, pointer move or revision.
    let replay =
        publish_generation(h.organ.database_mut(), &second).expect("identical publication replays");
    assert!(replay.replayed, "an identical publication is a replay");
    assert_eq!(replay.generation, receipt.generation);
    assert_eq!(
        replay.commit_id, receipt.commit_id,
        "the replay names the original commit"
    );
    assert_eq!(
        h.organ.inspect(&receipt.generation).expect("inspect").state,
        ValidityState::Current
    );
    h.organ
        .database()
        .integrity_check()
        .expect("integrity after republication");
}

// G2-1: organ-level store tamper controls. Each test corrupts one stored representation in place
// and requires that the organ refuse activation with a typed error, that the prior activation and
// its answers survive unchanged, and that the store's integrity check name exactly the damaged
// payload while SQLite's own structural check still reports ok.

/// The BC1-02 immutability trigger on payload rows, restored verbatim after the one tamper write.
const PAYLOAD_IMMUTABLE_UPDATE: &str = "CREATE TRIGGER IF NOT EXISTS payload_immutable_update \
    BEFORE UPDATE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;";

fn publish_seeded(
    h: &mut Harness,
    label: &str,
    retention: Retention,
    bits: u8,
    seed: u64,
) -> RevisionRef {
    let mut input = h.input(label, retention, bits);
    input.vectors = unit_vectors(seed, ROWS, DIM);
    let built = h.try_build(&input).expect("build");
    publish_generation(h.organ.database_mut(), &built)
        .expect("publish")
        .generation
}

/// Corrupts one stored payload in place, as damaged media would. Length and recorded digest are
/// unchanged, so only the verification that recomputes the digest can notice the damage.
fn corrupt_stored_payload(db_path: &std::path::Path, reference: &RevisionRef) -> i64 {
    let connection = rusqlite::Connection::open(db_path).expect("open the store for corruption");
    let (payload_id, mut bytes): (i64, Vec<u8>) = connection
        .query_row(
            "SELECT p.payload_id, p.bytes FROM revision r \
             JOIN payload p ON p.payload_id = r.payload_id \
             WHERE r.resource_id = ?1 AND r.revision_id = ?2",
            rusqlite::params![reference.resource_id, reference.revision_id],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )
        .expect("the representation has a stored payload");
    let last = bytes.len() - 1;
    bytes[last] ^= 0x01;
    connection
        .execute_batch("DROP TRIGGER payload_immutable_update;")
        .expect("lift the immutability trigger for one write");
    let changed = connection
        .execute(
            "UPDATE payload SET bytes = ?1 WHERE payload_id = ?2",
            rusqlite::params![bytes, payload_id],
        )
        .expect("corrupt the payload");
    connection
        .execute_batch(PAYLOAD_IMMUTABLE_UPDATE)
        .expect("restore the immutability trigger");
    assert_eq!(changed, 1, "exactly one payload row is corrupted");
    payload_id
}

fn passport_of(h: &Harness, generation: &RevisionRef) -> crate::passport::VectorPassport {
    h.organ
        .inspect(generation)
        .expect("inspect")
        .passport
        .expect("a passport is readable before tampering")
}

fn answers(h: &Harness, mode: AcquisitionMode, policy: ReadPolicy) -> Vec<(u32, u32)> {
    h.organ
        .acquire(&h.request(0, 5, mode, policy, &[]))
        .expect("the active generation answers")
        .hits
        .iter()
        .map(|hit| (hit.ordinal, hit.score_bits))
        .collect()
}

#[test]
fn a_corrupted_quantized_payload_is_refused_at_activation_and_the_prior_activation_survives() {
    let mut h = Harness::new();
    let prior = publish_seeded(&mut h, "gen-g2-prior", Retention::CompressedOnly, 4, 7);
    let tampered = publish_seeded(&mut h, "gen-g2-tampered", Retention::CompressedOnly, 2, 11);

    // Control: the untampered successor activates, and the store verifies cleanly.
    h.organ
        .activate(&tampered, Profile::Compact, ReadPolicy::RequireCurrent)
        .expect("the untampered successor activates");
    h.organ
        .activate(&prior, Profile::Compact, ReadPolicy::AllowHistorical)
        .expect("the prior generation becomes the active one");
    let before = answers(
        &h,
        AcquisitionMode::Approximate,
        ReadPolicy::AllowHistorical,
    );
    assert!(h
        .organ
        .database()
        .integrity_check()
        .expect("integrity")
        .is_ok());

    let reference = passport_of(&h, &tampered).quantized.representation;
    let payload_id = corrupt_stored_payload(&h.db_path, &reference);

    let error = h
        .organ
        .activate(&tampered, Profile::Compact, ReadPolicy::AllowHistorical)
        .expect_err("a corrupted quantized payload is refused");
    assert_eq!(error.code(), "GENERATION_NOT_READABLE", "refusal: {error}");
    assert_eq!(
        h.organ.active_generation(),
        Some(&prior),
        "the prior activation is preserved"
    );
    assert_eq!(
        answers(
            &h,
            AcquisitionMode::Approximate,
            ReadPolicy::AllowHistorical
        ),
        before,
        "the prior activation answers exactly as before the tamper"
    );

    let report = h
        .organ
        .database()
        .integrity_check()
        .expect("the integrity check still runs");
    assert_eq!(
        report.sqlite_messages,
        vec!["ok".to_owned()],
        "SQLite structure is intact"
    );
    assert!(report.foreign_key_violations.is_empty());
    assert_eq!(
        report.payload_digest_mismatches,
        vec![payload_id],
        "the store names exactly the corrupted payload"
    );
}

#[test]
fn a_corrupted_exact_page_is_refused_at_refined_activation_and_the_prior_activation_survives() {
    let mut h = Harness::new();
    let prior = publish_seeded(&mut h, "gen-g2-exact-prior", Retention::ExactBacked, 4, 7);
    let tampered = publish_seeded(
        &mut h,
        "gen-g2-exact-tampered",
        Retention::ExactBacked,
        2,
        11,
    );
    let refined = AcquisitionMode::ShortlistExactRefined { depth: 16 };

    // Control: the untampered refined successor activates.
    h.organ
        .activate(&tampered, Profile::Refined, ReadPolicy::RequireCurrent)
        .expect("the untampered refined successor activates");
    h.organ
        .activate(&prior, Profile::Refined, ReadPolicy::AllowHistorical)
        .expect("the prior refined generation becomes the active one");
    let before = answers(&h, refined, ReadPolicy::AllowHistorical);
    assert!(h
        .organ
        .database()
        .integrity_check()
        .expect("integrity")
        .is_ok());

    let reference = passport_of(&h, &tampered)
        .exact
        .expect("the tampered generation records exact backing")
        .representation;
    let payload_id = corrupt_stored_payload(&h.db_path, &reference);

    let error = h
        .organ
        .activate(&tampered, Profile::Refined, ReadPolicy::AllowHistorical)
        .expect_err("a corrupted exact page is refused");
    assert_eq!(error.code(), "GENERATION_NOT_READABLE", "refusal: {error}");
    assert_eq!(
        h.organ.active_generation(),
        Some(&prior),
        "the prior activation is preserved"
    );
    assert_eq!(
        answers(&h, refined, ReadPolicy::AllowHistorical),
        before,
        "the prior refined activation answers exactly as before the tamper"
    );

    let report = h
        .organ
        .database()
        .integrity_check()
        .expect("the integrity check still runs");
    assert_eq!(
        report.sqlite_messages,
        vec!["ok".to_owned()],
        "SQLite structure is intact"
    );
    assert_eq!(
        report.payload_digest_mismatches,
        vec![payload_id],
        "the store names exactly the corrupted exact page"
    );
}

#[test]
fn measured_acquisition_answers_exactly_as_acquire_with_consistent_phases() {
    let mut h = Harness::new();
    let gen = h.publish("gen-phase-answers", Retention::ExactBacked, 4);
    h.organ
        .activate(&gen, Profile::Refined, ReadPolicy::RequireCurrent)
        .expect("activate");
    let sources = h.sources.clone();
    let cases: [(AcquisitionMode, Vec<RevisionRef>); 4] = [
        (AcquisitionMode::Approximate, Vec::new()),
        (AcquisitionMode::Approximate, vec![sources[0].clone()]),
        (
            AcquisitionMode::ShortlistExactRefined { depth: 16 },
            Vec::new(),
        ),
        (
            AcquisitionMode::ShortlistExactRefined { depth: 16 },
            vec![sources[1].clone()],
        ),
    ];
    for row in [0_usize, 9, 33] {
        for (mode, denied) in &cases {
            let request = h.request(row, 5, *mode, ReadPolicy::RequireCurrent, denied);
            let plain = h.organ.acquire(&request).expect("acquire");
            let (measured, phases) = h
                .organ
                .acquire_measured(&request)
                .expect("acquire_measured");
            assert_eq!(
                serde_json::to_vec(&plain).expect("encode"),
                serde_json::to_vec(&measured).expect("encode"),
                "the measured path must answer exactly as acquire does"
            );
            assert!(phases.total_ns > 0, "the whole call is timed");
            let parts = phases.metadata_integrity_ns
                + phases.currentness_read_set_ns
                + phases.search_ns
                + phases.refinement_ns;
            assert!(
                parts <= phases.total_ns,
                "the named phases do not exceed the whole call"
            );
            match mode {
                AcquisitionMode::Approximate => {
                    assert_eq!(
                        phases.refinement_ns, 0,
                        "approximate acquisition never refines"
                    )
                }
                AcquisitionMode::ShortlistExactRefined { .. } => {
                    assert!(
                        phases.refinement_ns > 0,
                        "refined acquisition times the rescoring"
                    )
                }
            }
        }
    }
}
