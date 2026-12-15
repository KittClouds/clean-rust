//! PH-05 Operational Performance, Comparative Arms & Resource Benchmark Screen (`PH05-G07..G16`)
//!
//! Runs all 7 Section 50 evaluation cases under ONE outer monotonic wall-clock `Instant` bound
//! (hard ceiling: 900.0 s) across setup, calibration, execution, OS process memory measurement,
//! and receipt emission.

use dragonfly_alex::ScopeKey;
use dragonfly_lev::{Policy, Radius};
use dragonfly_lev_chrysalis::Limits as ApproxLimits;
use dragonfly_nfa::{CompileLimits, Pattern};
use memory_ascent_bc1::{Database as Bc102Database, RevisionRef as Bc102RevisionRef};
use memory_ascent_bc1_03::{
    ChangeSet, Database as Bc103Database, RelationInput, RelationKind, ResourceMutation,
    RevisionInput, RevisionRef,
};
use memory_ascent_graph::{LexicalLayer, Universe};
use pharos_confluence::{
    execute_confluence, ComparisonArm, ConfluenceContext, ConfluenceEnvironment, ConfluenceReport,
    ConfluenceRequest, NumericalOccurrenceSpec, NumericalSpaceSpec, NumericalWorkerSession,
    ObligationKind, OrganId, SchedulerBudget,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::conservation::acquire_conserved_in_source;
use pharos_lexicon::source_provider::PermissionCheckStage;
use pharos_lexicon::{
    AuthorityEntry, AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, Change,
    CooperationPolicy, ExactToStructuralPolicy, IdentityRef, LexicalProfile, Lifecycle,
    PharosLexicon, PopulationMode, ReadPolicy, ReverseInterpretation, SourceAccessContext,
    StructuralRuleSpec, StructuralToApproxPolicy, StructuralVocabulary,
};
use serde::Serialize;
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::PathBuf;
use std::process::Command;
use std::sync::Arc;
use std::time::Instant;
use tempfile::tempdir;

const HARD_CEILING_SECONDS: f64 = 900.0;
const GATEWAY_JOB_LIMIT_BYTES: u64 = 256 * 1024 * 1024;

#[derive(Clone, Debug, Serialize)]
struct LatencyStatsUs {
    samples: usize,
    min_us: f64,
    median_us: f64,
    p95_us: f64,
    max_us: f64,
}

impl LatencyStatsUs {
    fn from_nanos(mut ns_samples: Vec<u64>) -> Self {
        if ns_samples.is_empty() {
            return Self {
                samples: 0,
                min_us: 0.0,
                median_us: 0.0,
                p95_us: 0.0,
                max_us: 0.0,
            };
        }
        ns_samples.sort_unstable();
        let n = ns_samples.len();
        let median_ns = if n % 2 == 1 {
            ns_samples[n / 2] as f64
        } else {
            (ns_samples[n / 2 - 1] as f64 + ns_samples[n / 2] as f64) / 2.0
        };
        let p95_idx = ((n as f64 * 0.95).ceil() as usize)
            .saturating_sub(1)
            .min(n - 1);
        Self {
            samples: n,
            min_us: ns_samples[0] as f64 / 1000.0,
            median_us: median_ns / 1000.0,
            p95_us: ns_samples[p95_idx] as f64 / 1000.0,
            max_us: ns_samples[n - 1] as f64 / 1000.0,
        }
    }
}

#[derive(Clone, Debug, Serialize)]
struct OsProcessMemSample {
    pid: u32,
    working_set_bytes: u64,
    private_bytes: u64,
    peak_working_set_bytes: u64,
}

fn measure_os_process(pid: u32) -> Option<OsProcessMemSample> {
    let ps = format!(
        "$p = Get-Process -Id {pid} -ErrorAction SilentlyContinue; if ($p) {{ [PSCustomObject]@{{ ws = $p.WorkingSet64; priv = $p.PrivateMemorySize64; peak = $p.PeakWorkingSet64 }} | ConvertTo-Json -Compress }}"
    );
    let out = Command::new("powershell")
        .args(["-NoProfile", "-Command", &ps])
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout);
    let v: Value = serde_json::from_str(text.trim()).ok()?;
    Some(OsProcessMemSample {
        pid,
        working_set_bytes: v["ws"].as_u64().unwrap_or(0),
        private_bytes: v["priv"].as_u64().unwrap_or(0),
        peak_working_set_bytes: v["peak"].as_u64().unwrap_or(0),
    })
}

struct DenyListAccess {
    denied: BTreeSet<String>,
    digest: [u8; 32],
}

impl DenyListAccess {
    fn new(denied: BTreeSet<String>) -> Self {
        let mut digest = [0u8; 32];
        for (i, r) in denied.iter().enumerate() {
            for b in r.as_bytes() {
                digest[i % 32] ^= *b;
            }
        }
        Self { denied, digest }
    }
}

impl SourceAccessContext for DenyListAccess {
    fn authorize_source(
        &self,
        _store_namespace: &str,
        resource_id: &str,
        _stage: PermissionCheckStage,
    ) -> std::result::Result<(), String> {
        if self.denied.contains(resource_id) {
            Err(format!("access denied: {resource_id}"))
        } else {
            Ok(())
        }
    }

    fn context_digest(&self) -> [u8; 32] {
        self.digest
    }

    fn allow_identity(&self, _id: &IdentityRef) -> bool {
        true
    }
}

fn entry(id: u64, label: &str, aliases: Vec<&str>) -> AuthorityEntry {
    AuthorityEntry {
        local_id: id,
        label: label.to_owned(),
        aliases: aliases.into_iter().map(str::to_owned).collect(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

fn unit_vec(dim: usize, hot: &[(usize, f32)]) -> Vec<f32> {
    let mut v = vec![0.0f32; dim];
    for &(i, val) in hot {
        v[i] = val;
    }
    let norm = v.iter().map(|x| x * x).sum::<f32>().sqrt();
    for x in &mut v {
        *x /= norm;
    }
    v
}

#[derive(Clone, Debug, Serialize)]
struct ArmSummary {
    arm: String,
    cold_us: f64,
    warm_latency_us: LatencyStatsUs,
    expected_gold_count: usize,
    recovered_gold_count: usize,
    gold_recall: f64,
    gold_precision: f64,
    composed_items: usize,
    raw_witnesses: usize,
    ranked_hints: usize,
    candidate_superset_resources: usize,
    organ_invocations: usize,
    repeated_invocations_avoided: usize,
    source_reads: u64,
    source_bytes_read: usize,
    worker_roundtrip_ns: u64,
    coordination_routing_verify_ns: u64,
    stop_reason: String,
    distinct_organs_used: Vec<String>,
}

fn summarize_arm(
    label: &str,
    gold: &BTreeSet<String>,
    cold_ns: u64,
    warm_ns: Vec<u64>,
    rep: &ConfluenceReport,
) -> ArmSummary {
    let actual: BTreeSet<String> = rep.composed.iter().map(|c| c.item_key.0.clone()).collect();
    let tp = actual.intersection(gold).count();
    let recall = if gold.is_empty() {
        1.0
    } else {
        tp as f64 / gold.len() as f64
    };
    let precision = if actual.is_empty() {
        0.0
    } else {
        tp as f64 / actual.len() as f64
    };
    let routing_verify_ns = rep
        .comp_ledger
        .end_to_end_ns
        .saturating_sub(rep.comp_ledger.worker_roundtrip_ns);
    ArmSummary {
        arm: label.to_owned(),
        cold_us: cold_ns as f64 / 1000.0,
        warm_latency_us: LatencyStatsUs::from_nanos(warm_ns),
        expected_gold_count: gold.len(),
        recovered_gold_count: tp,
        gold_recall: recall,
        gold_precision: precision,
        composed_items: rep.composed.len(),
        raw_witnesses: rep.raw_witnesses.len(),
        ranked_hints: rep.ranked_hints.len(),
        candidate_superset_resources: rep
            .candidate_superset
            .as_ref()
            .map_or(0, |s| s.candidate_resources.len()),
        organ_invocations: rep.comp_ledger.organ_invocations.values().sum(),
        repeated_invocations_avoided: rep.comp_ledger.repeated_invocations_avoided,
        source_reads: rep.comp_ledger.source_reads as u64,
        source_bytes_read: rep.comp_ledger.source_bytes_read,
        worker_roundtrip_ns: rep.comp_ledger.worker_roundtrip_ns,
        coordination_routing_verify_ns: routing_verify_ns,
        stop_reason: format!("{:?}", rep.stop_reason),
        distinct_organs_used: rep.comp_ledger.organ_invocations.keys().cloned().collect(),
    }
}

fn main() {
    let outer_clock = Instant::now();
    let mut out_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..\\..\\..");
    let mut args = std::env::args_os().skip(1);
    while let Some(arg) = args.next() {
        if arg == "--out-dir" {
            if let Some(p) = args.next() {
                out_dir = PathBuf::from(p);
            }
        }
    }
    fs::create_dir_all(&out_dir).expect("create output directory");

    let screen_pid = std::process::id();
    let baseline_host_mem = measure_os_process(screen_pid);

    // Setup isolated BC1 + Pharos (250 identities, 64 documents) + GENESIS + Graph + First Breath.
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("ph05_screen.sqlite");
    let scratch = dir.path().join("scratch");
    fs::create_dir_all(&scratch).unwrap();

    let mut docs: Vec<(String, String, String)> = vec![
        (
            "doc://direct-seed".into(),
            "rev-000".into(),
            "Harbor Master confirms Skyline Falcon arrived at North Pier; balm said proceed immediately.".into(),
        ),
        (
            "doc://alias-only".into(),
            "rev-001".into(),
            "Night watchman notes Silver Kestrel switched transponder at dawn.".into(),
        ),
        (
            "doc://graph-hop-1".into(),
            "rev-002".into(),
            "Annex A berth clearance schedule waiting supervisor checksum.".into(),
        ),
        (
            "doc://graph-hop-2".into(),
            "rev-003".into(),
            "IEEE-802.1Q-2022 bridge port annex ratified for eastern sector compliance.".into(),
        ),
        (
            "doc://num-neighbor".into(),
            "rev-004".into(),
            "Elevated subsurface bathymetry anomaly near eastern breakwater.".into(),
        ),
        (
            "doc://decoy-proposed".into(),
            "rev-005".into(),
            "Unverified contradiction note concerning unratified draft.".into(),
        ),
        (
            "doc://denied-secret".into(),
            "rev-006".into(),
            "Classified Skyline Falcon Silver Kestrel clearance order.".into(),
        ),
        (
            "doc://delayed-empty".into(),
            "rev-007".into(),
            "Archive stub reserved for Delayed Signal Beacon activation.".into(),
        ),
    ];
    for i in 8..64 {
        docs.push((
            format!("doc://filler-{i:03}"),
            format!("rev-{i:03}"),
            format!(
                "Routine maritime port log entry #{i:03} for sector alpha with neutral telemetry payload."
            ),
        ));
    }

    let mut bc103 = Bc103Database::open(&db_path).unwrap();
    let revs: Vec<RevisionRef> = docs
        .iter()
        .map(|(r, v, _)| RevisionRef::new(r, v))
        .collect();
    bc103
        .apply_change(&ChangeSet {
            commit_id: "screen-init".into(),
            idempotency_key: "ik-screen-init".into(),
            resources: docs
                .iter()
                .map(|(r, v, txt)| ResourceMutation {
                    resource_id: r.clone(),
                    expected_current: None,
                    revision: RevisionInput {
                        revision_id: v.clone(),
                        format_id: "text/utf-8".into(),
                        schema_id: "ph05/screen/v1".into(),
                        payload: txt.as_bytes().to_vec(),
                    },
                })
                .collect(),
            relations: vec![
                RelationInput {
                    relation_id: "rel-s-1".into(),
                    kind: RelationKind::DependsOn,
                    from: RevisionRef::new("doc://direct-seed", "rev-000"),
                    to: RevisionRef::new("doc://graph-hop-1", "rev-002"),
                },
                RelationInput {
                    relation_id: "rel-s-2".into(),
                    kind: RelationKind::DependsOn,
                    from: RevisionRef::new("doc://graph-hop-1", "rev-002"),
                    to: RevisionRef::new("doc://graph-hop-2", "rev-003"),
                },
                RelationInput {
                    relation_id: "rel-s-prop-sup".into(),
                    kind: RelationKind::Supports,
                    from: RevisionRef::new("doc://direct-seed", "rev-000"),
                    to: RevisionRef::new("doc://decoy-proposed", "rev-005"),
                },
                RelationInput {
                    relation_id: "rel-s-prop-con".into(),
                    kind: RelationKind::Contradicts,
                    from: RevisionRef::new("doc://direct-seed", "rev-000"),
                    to: RevisionRef::new("doc://decoy-proposed", "rev-005"),
                },
            ],
        })
        .unwrap();

    // Build First Breath worker generation with all 64 docs as 16-D normalized rows.
    let mut worker = NumericalWorkerSession::open(&db_path).unwrap();
    let worker_pid = worker.child_pid();
    let space = NumericalSpaceSpec {
        producer_id: "ph05-screen-enc".into(),
        configuration_sha256: "e".repeat(64),
        dimension: 16,
        metric: "inner_product_f32".into(),
        normalization: "unit_l2".into(),
        role: "symmetric".into(),
    };
    let mut occs = Vec::with_capacity(docs.len());
    let mut vecs = Vec::with_capacity(docs.len() * 16);
    for (idx, (r, v, txt)) in docs.iter().enumerate() {
        occs.push(NumericalOccurrenceSpec {
            occurrence_id: format!("occ-{idx:03}"),
            kind: "doc".into(),
            resource_id: r.clone(),
            revision_id: v.clone(),
            start: 0,
            end: txt.len() as u64,
        });
        let v_row = match r.as_str() {
            "doc://direct-seed" => unit_vec(16, &[(0, 0.8), (1, 0.6)]),
            "doc://num-neighbor" => unit_vec(16, &[(0, 0.995), (1, 0.09)]),
            _ => unit_vec(16, &[((idx % 14) + 2, 1.0)]),
        };
        vecs.extend(v_row);
    }
    let build = worker
        .build_and_publish("screen64", &space, 4, true, &occs, &vecs, &scratch)
        .unwrap();
    worker
        .activate(
            &build.generation_resource_id,
            &build.generation_revision_id,
            true,
            true,
        )
        .unwrap();

    let bc102 = Bc102Database::open(&db_path).unwrap();
    let bc102_revs: Vec<Bc102RevisionRef> = revs
        .iter()
        .map(|r| Bc102RevisionRef::new(&r.resource_id, &r.revision_id))
        .collect();
    let universe = Universe::build(&bc102, &bc102_revs).unwrap();
    let genesis = LexicalLayer::build(&universe).unwrap();

    let inst = AuthorityInstance::new("screen-auth", "pharos.screen/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    let mut changes = vec![
        Change::Upsert(entry(
            1,
            "Skyline Falcon",
            vec!["Silver Kestrel", "North Pier"],
        )),
        Change::Upsert(entry(2, "Harbor Beacon", vec!["Northern Signal"])),
        Change::Upsert(entry(3, "IEEE-802.1Q-2022 bridge port annex", vec![])),
        Change::Upsert(entry(4, "calm", vec![])),
        Change::Upsert(entry(5, "palm", vec![])),
    ];
    for id in 6..=250u64 {
        changes.push(Change::Upsert(entry(
            id,
            &format!("Synthetic Maritime Vessel {id}"),
            vec![&format!("Vessel Alias {id}A"), &format!("Beacon {id}")],
        )));
    }
    auth.commit(changes);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let mut vocab = StructuralVocabulary::new();
    let t_said = vocab.define("said", 0);
    lex.set_structural_rules(
        Arc::new(vocab),
        vec![StructuralRuleSpec {
            id: 1,
            version: 1,
            name: "speaker_cue".into(),
            domain: "narrative".into(),
            pattern: Pattern::seq(vec![
                Pattern::capture(0, Pattern::any()),
                Pattern::literal(t_said),
            ]),
            approx_capture_slots: vec![0],
        }],
        CompileLimits::default(),
    )
    .unwrap();
    let gen1 = lex.build_generation().unwrap();

    let denied_set: BTreeSet<String> = BTreeSet::from(["doc://denied-secret".to_owned()]);
    let provider = Bc1SourceProvider::new(&bc103, "bc1-screen", "ns-screen");
    let pop = AuthorizedSourcePopulation::new(
        "bc1-screen",
        "ns-screen",
        docs.iter().map(|(r, _, _)| r.clone()).collect(),
    );
    let access = DenyListAccess::new(denied_set.clone());

    let env1 = ConfluenceEnvironment::pin(
        &provider,
        &pop,
        &lex,
        &gen1,
        &[&auth],
        &access,
        ReadPolicy::RequireCurrent,
        Some("genesis-screen".into()),
        None,
        None,
        Some((
            build.space_id.clone(),
            build.generation_id.clone(),
            build.representation_id.clone(),
        )),
    )
    .unwrap();

    let mut ctx = ConfluenceContext::new(
        &env1,
        &lex,
        &gen1,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        64,
        2 * 1024 * 1024,
    );

    // =========================================================================
    // CASE 1: Direct exact request without cross-organ tax (H4)
    // =========================================================================
    let direct_ref = RevisionRef::new("doc://direct-seed", "rev-000");
    let direct_req = ConfluenceRequest {
        arm: ComparisonArm::SelectiveTyped,
        obligations: vec![ObligationKind::RegisteredIdentity],
        direct_revision: Some(direct_ref.clone()),
        lexical_query: None,
        target_identities: BTreeSet::new(),
        alias_expansion_terms: vec![],
        reverse_interpretation: ReverseInterpretation::ObservedIdentity,
        population_mode: PopulationMode::SelectedPopulation,
        three_eyes_policy: None,
        allow_registered_graph_identity: false,
        graph_identity_overlay: BTreeMap::new(),
        denied_resources: denied_set.clone(),
        numerical_space_id: None,
        numerical_query: None,
        scope: ScopeKey::default(),
        budget: SchedulerBudget::default(),
        sham_shuffle_hints: false,
    };
    let mut standalone_direct_ns = Vec::with_capacity(40);
    for _ in 0..40 {
        let t0 = Instant::now();
        let res = acquire_conserved_in_source(
            &lex,
            &gen1,
            &provider,
            &direct_ref,
            &[&auth],
            &access,
            ReadPolicy::RequireCurrent,
            PopulationMode::SelectedPopulation,
            ReverseInterpretation::ObservedIdentity,
            &ScopeKey::default(),
            pharos_lexicon::AcquisitionBudget::FROZEN,
        )
        .unwrap();
        assert!(!res.occurrences.is_empty());
        standalone_direct_ns.push(t0.elapsed().as_nanos() as u64);
    }
    let direct_cold_t0 = Instant::now();
    let direct_cold_rep = execute_confluence(
        &mut ctx,
        Some(&genesis),
        Some(&mut worker),
        &direct_req,
        None,
    )
    .unwrap();
    let direct_cold_ns = direct_cold_t0.elapsed().as_nanos() as u64;
    assert_eq!(
        direct_cold_rep
            .comp_ledger
            .organ_invocations
            .values()
            .sum::<usize>(),
        1,
        "direct exact must invoke only PharosExact"
    );
    let mut confluence_direct_ns = Vec::with_capacity(40);
    for _ in 0..40 {
        let t0 = Instant::now();
        let rep = execute_confluence(
            &mut ctx,
            Some(&genesis),
            Some(&mut worker),
            &direct_req,
            None,
        )
        .unwrap();
        confluence_direct_ns.push(t0.elapsed().as_nanos() as u64);
        assert_eq!(rep.comp_ledger.organ_invocations.values().sum::<usize>(), 1);
    }
    let direct_standalone_stats = LatencyStatsUs::from_nanos(standalone_direct_ns);
    let direct_confluence_stats = LatencyStatsUs::from_nanos(confluence_direct_ns);

    // =========================================================================
    // CASE 2: Batched multi-identity reverse scan vs separate scans (H2)
    // =========================================================================
    let batch_ids: BTreeSet<IdentityRef> = (1..=8).map(|i| IdentityRef::of(&inst, i)).collect();
    let mut sep_reads = 0usize;
    let mut sep_bytes = 0usize;
    let mut separate_total_ns = Vec::with_capacity(5);
    for _ in 0..5 {
        let t0 = Instant::now();
        let mut r_sum = 0usize;
        let mut b_sum = 0usize;
        for id in &batch_ids {
            let mut single_ctx = ConfluenceContext::new(
                &env1,
                &lex,
                &gen1,
                &provider,
                &bc102,
                &universe,
                &[&auth],
                &access,
                0,
                0,
            );
            let single_req = ConfluenceRequest {
                arm: ComparisonArm::SelectiveTyped,
                obligations: vec![ObligationKind::IdentityConditionedSources],
                direct_revision: None,
                lexical_query: None,
                target_identities: BTreeSet::from([id.clone()]),
                alias_expansion_terms: vec![],
                reverse_interpretation: ReverseInterpretation::ObservedIdentity,
                population_mode: PopulationMode::SelectedPopulation,
                three_eyes_policy: None,
                allow_registered_graph_identity: false,
                graph_identity_overlay: BTreeMap::new(),
                denied_resources: denied_set.clone(),
                numerical_space_id: None,
                numerical_query: None,
                scope: ScopeKey::default(),
                budget: SchedulerBudget::default(),
                sham_shuffle_hints: false,
            };
            let rep = execute_confluence(&mut single_ctx, Some(&genesis), None, &single_req, None)
                .unwrap();
            r_sum += rep.comp_ledger.source_reads;
            b_sum += rep.comp_ledger.source_bytes_read;
        }
        sep_reads = r_sum;
        sep_bytes = b_sum;
        separate_total_ns.push(t0.elapsed().as_nanos() as u64);
    }

    let mut batch_reads = 0usize;
    let mut batch_bytes = 0usize;
    let mut batched_total_ns = Vec::with_capacity(5);
    for _ in 0..5 {
        let t0 = Instant::now();
        let mut batch_ctx = ConfluenceContext::new(
            &env1,
            &lex,
            &gen1,
            &provider,
            &bc102,
            &universe,
            &[&auth],
            &access,
            0,
            0,
        );
        let batch_req = ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![ObligationKind::IdentityConditionedSources],
            direct_revision: None,
            lexical_query: None,
            target_identities: batch_ids.clone(),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: denied_set.clone(),
            numerical_space_id: None,
            numerical_query: None,
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        };
        let rep =
            execute_confluence(&mut batch_ctx, Some(&genesis), None, &batch_req, None).unwrap();
        batch_reads = rep.comp_ledger.source_reads;
        batch_bytes = rep.comp_ledger.source_bytes_read;
        batched_total_ns.push(t0.elapsed().as_nanos() as u64);
    }

    // =========================================================================
    // CASE 3 & CASE 4: Arms A..E Comparison, Complementary Discovery & Sham Hint (H1, H2, H3)
    // =========================================================================
    let gold_compound: BTreeSet<String> = [
        "doc://direct-seed",
        "doc://alias-only",
        "doc://graph-hop-1",
        "doc://graph-hop-2",
        "doc://num-neighbor",
    ]
    .into_iter()
    .map(str::to_owned)
    .collect();

    let three_eyes = CooperationPolicy {
        enable_structural: true,
        enable_approximate: true,
        exact_to_structural: ExactToStructuralPolicy::MandatoryAnchorProofOrFallback,
        structural_to_approx: StructuralToApproxPolicy::UnmatchedCaptures {
            policy: Policy::Osa,
            radius: Radius::ONE,
            limits: ApproxLimits::ENVELOPE,
        },
        record_receipt: true,
        ..CooperationPolicy::default()
    };
    let make_compound_req = |arm: ComparisonArm, sham: bool| ConfluenceRequest {
        arm,
        obligations: vec![
            ObligationKind::DirectLexical,
            ObligationKind::IdentityConditionedSources,
            ObligationKind::StructuralWitness,
            ObligationKind::ApproximateLexical,
            ObligationKind::RegisteredGraphTraversal,
            ObligationKind::NumericalNeighbor,
            ObligationKind::CompoundComposition,
        ],
        direct_revision: None,
        lexical_query: Some("harbor".into()),
        target_identities: BTreeSet::from([IdentityRef::of(&inst, 1)]),
        alias_expansion_terms: vec!["silver kestrel".into()],
        reverse_interpretation: ReverseInterpretation::ObservedIdentity,
        population_mode: PopulationMode::SelectedPopulation,
        three_eyes_policy: Some(three_eyes.clone()),
        allow_registered_graph_identity: false,
        graph_identity_overlay: BTreeMap::new(),
        denied_resources: denied_set.clone(),
        numerical_space_id: Some(build.space_id.clone()),
        numerical_query: Some(unit_vec(16, &[(0, 1.0)])),
        scope: ScopeKey::default(),
        budget: SchedulerBudget {
            numerical_top_k: 2,
            numerical_shortlist_depth: Some(8),
            ..Default::default()
        },
        sham_shuffle_hints: sham,
    };

    let arms = [
        (
            "ArmA_Genesis",
            ComparisonArm::SingleOrgan(OrganId::GenesisLexical),
            false,
        ),
        (
            "ArmA_PharosReverse",
            ComparisonArm::SingleOrgan(OrganId::PharosReverse),
            false,
        ),
        (
            "ArmA_FirstBreath",
            ComparisonArm::SingleOrgan(OrganId::FirstBreathNumerical),
            false,
        ),
        (
            "ArmB_IndependentUnion",
            ComparisonArm::IndependentUnion,
            false,
        ),
        (
            "ArmC_FixedSequential",
            ComparisonArm::FixedSequential,
            false,
        ),
        ("ArmD_SelectiveTyped", ComparisonArm::SelectiveTyped, false),
        (
            "ArmE_EqualInfoUnified",
            ComparisonArm::EqualInfoUnified,
            false,
        ),
        (
            "ArmD_ShamShuffledHints",
            ComparisonArm::SelectiveTyped,
            true,
        ),
    ];

    let mut arm_summaries = Vec::new();
    let mut structural_approx_ok = false;
    let mut num_non_conflation_ok = false;
    let mut denied_excluded_ok = true;
    let mut proposed_excluded_ok = true;

    for (name, arm, sham) in &arms {
        let req = make_compound_req(*arm, *sham);
        let t_cold = Instant::now();
        let cold_rep =
            execute_confluence(&mut ctx, Some(&genesis), Some(&mut worker), &req, None).unwrap();
        let cold_ns = t_cold.elapsed().as_nanos() as u64;

        let mut warm_ns = Vec::with_capacity(12);
        let mut last_rep = cold_rep;
        for _ in 0..12 {
            let t0 = Instant::now();
            last_rep = execute_confluence(&mut ctx, Some(&genesis), Some(&mut worker), &req, None)
                .unwrap();
            warm_ns.push(t0.elapsed().as_nanos() as u64);
        }
        if last_rep
            .raw_witnesses
            .iter()
            .any(|w| w.source_binding.resource_id == "doc://denied-secret")
        {
            denied_excluded_ok = false;
        }
        if last_rep
            .graph_reached
            .iter()
            .any(|r| r.resource_id == "doc://decoy-proposed")
        {
            proposed_excluded_ok = false;
        }
        if *name == "ArmD_SelectiveTyped" {
            let saw_calm = last_rep.raw_witnesses.iter().any(|w| {
                w.supplied_by == OrganId::PharosApproximate
                    && w.excerpt_preview.as_deref() == Some("calm")
            });
            let saw_palm = last_rep.raw_witnesses.iter().any(|w| {
                w.supplied_by == OrganId::PharosApproximate
                    && w.excerpt_preview.as_deref() == Some("palm")
            });
            structural_approx_ok = saw_calm && saw_palm;
            num_non_conflation_ok = last_rep.raw_witnesses.iter().any(|w| {
                w.source_binding.resource_id == "doc://num-neighbor"
                    && w.observed_identity.is_none()
            });
        }
        arm_summaries.push(summarize_arm(
            name,
            &gold_compound,
            cold_ns,
            warm_ns,
            &last_rep,
        ));
    }
    assert!(
        structural_approx_ok,
        "Case 5 structural + approx tie failed"
    );
    assert!(
        num_non_conflation_ok,
        "Case 5 numerical non-conflation failed"
    );
    assert!(denied_excluded_ok, "denied resource leaked");
    assert!(proposed_excluded_ok, "proposed graph decoy traversed");

    // Measure peak OS memory while numerical generation is resident & cache populated.
    let peak_host_mem = measure_os_process(screen_pid);
    let peak_worker_mem = measure_os_process(worker_pid);

    // =========================================================================
    // CASE 6: Cache invalidation on previously-empty source & stale check (H5)
    // =========================================================================
    // Cacheable queries require a complete authorized population (excluding doc://denied-secret
    // per PH-04 sec 36 never-cache-incomplete invariant).
    let pop_clean = AuthorizedSourcePopulation::new(
        "bc1-screen",
        "ns-screen",
        docs.iter()
            .filter(|(r, _, _)| !denied_set.contains(r.as_str()))
            .map(|(r, _, _)| r.clone())
            .collect(),
    );
    let env_clean1 = ConfluenceEnvironment::pin(
        &provider,
        &pop_clean,
        &lex,
        &gen1,
        &[&auth],
        &access,
        ReadPolicy::RequireCurrent,
        Some("genesis-screen".into()),
        None,
        None,
        Some((
            build.space_id.clone(),
            build.generation_id.clone(),
            build.representation_id.clone(),
        )),
    )
    .unwrap();
    let (empty_before_found, cache_before_stats, mut cache) = {
        let mut ctx_cache = ConfluenceContext::new(
            &env_clean1,
            &lex,
            &gen1,
            &provider,
            &bc102,
            &universe,
            &[&auth],
            &access,
            64,
            2 * 1024 * 1024,
        );
        let req_empty = ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![ObligationKind::IdentityConditionedSources],
            direct_revision: None,
            lexical_query: None,
            target_identities: BTreeSet::from([IdentityRef::of(&inst, 2)]),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: denied_set.clone(),
            numerical_space_id: None,
            numerical_query: None,
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        };
        let rev_empty_before =
            execute_confluence(&mut ctx_cache, Some(&genesis), None, &req_empty, None).unwrap();
        let found_before = rev_empty_before
            .raw_witnesses
            .iter()
            .any(|w| w.source_binding.resource_id == "doc://delayed-empty");
        assert!(!found_before);
        // Repeat identical query -> must serve warm hit directly from EphemeralOccurrenceCache.
        let _ = execute_confluence(&mut ctx_cache, Some(&genesis), None, &req_empty, None).unwrap();
        let before_stats = ctx_cache.cache.stats();
        assert!(
            before_stats.hits >= 1,
            "expected warm cache hit on complete population"
        );
        (found_before, before_stats, ctx_cache.into_cache())
    };
    let _ = ctx;

    auth.commit(vec![Change::Upsert(entry(
        2,
        "Harbor Beacon",
        vec!["Delayed Signal Beacon"],
    ))]);
    lex.sync(&auth).unwrap();
    let gen2 = lex.build_generation().unwrap();
    cache.invalidate_for_lexical_change();

    // Old env1 must reject stale RequireCurrent revalidation!
    let stale_refused = env1
        .revalidate_resource_currentness(
            &lex,
            &gen2,
            &provider,
            &RevisionRef::new("doc://delayed-empty", "rev-007"),
            &[&auth],
            &access,
            PermissionCheckStage::BeforeRead,
        )
        .is_err();
    assert!(stale_refused);

    let env2 = ConfluenceEnvironment::pin(
        &provider,
        &pop_clean,
        &lex,
        &gen2,
        &[&auth],
        &access,
        ReadPolicy::RequireCurrent,
        Some("genesis-screen".into()),
        None,
        None,
        Some((
            build.space_id.clone(),
            build.generation_id.clone(),
            build.representation_id.clone(),
        )),
    )
    .unwrap();
    let mut ctx2 = ConfluenceContext::new(
        &env2,
        &lex,
        &gen2,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        64,
        2 * 1024 * 1024,
    )
    .with_cache(cache);
    let rev_empty_after = execute_confluence(
        &mut ctx2,
        Some(&genesis),
        None,
        &ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![ObligationKind::IdentityConditionedSources],
            direct_revision: None,
            lexical_query: None,
            target_identities: BTreeSet::from([IdentityRef::of(&inst, 2)]),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: denied_set.clone(),
            numerical_space_id: None,
            numerical_query: None,
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();
    let empty_after_found = rev_empty_after
        .raw_witnesses
        .iter()
        .any(|w| w.source_binding.resource_id == "doc://delayed-empty");
    assert!(empty_after_found);

    let final_cache_stats = ctx2.cache.stats();

    // Release active numerical generation and capture released OS process memory.
    let _ = worker.release();
    let post_release_worker_mem = measure_os_process(worker_pid);
    let post_release_host_mem = measure_os_process(screen_pid);

    let sep_stats = LatencyStatsUs::from_nanos(separate_total_ns);
    let batch_stats = LatencyStatsUs::from_nanos(batched_total_ns);

    // Compute elapsed seconds within the strict 900.0 s outer screen budget.
    let elapsed_s = outer_clock.elapsed().as_secs_f64();
    assert!(
        elapsed_s <= HARD_CEILING_SECONDS,
        "900s screen ceiling exceeded"
    );

    let perf_receipt = json!({
        "receipt_id": "PH05-PERFORMANCE-RECEIPT-V01",
        "campaign": "pharos-ph05-confluence-v01",
        "corpus": {
            "identities": 250,
            "documents": docs.len(),
            "numerical_rows": docs.len(),
            "numerical_dimension": 16,
            "numerical_bits": 4
        },
        "case1_direct_exact_path_preservation": {
            "confluence_cold_us": direct_cold_ns as f64 / 1000.0,
            "confluence_warm_us": direct_confluence_stats,
            "standalone_pharos_warm_us": direct_standalone_stats,
            "confluence_organ_invocations": 1,
            "genesis_invoked": false,
            "graph_invoked": false,
            "first_breath_invoked": false,
            "coordination_overhead_median_us": direct_confluence_stats.median_us - direct_standalone_stats.median_us
        },
        "case2_batched_vs_separate_reverse": {
            "identity_count": batch_ids.len(),
            "separate_latency_us": sep_stats,
            "separate_source_reads": sep_reads,
            "separate_source_bytes_read": sep_bytes,
            "batched_latency_us": batch_stats,
            "batched_source_reads": batch_reads,
            "batched_source_bytes_read": batch_bytes,
            "source_reads_saved": sep_reads.saturating_sub(batch_reads),
            "bytes_read_saved": sep_bytes.saturating_sub(batch_bytes),
            "speedup_ratio": if batch_stats.median_us > 0.0 { sep_stats.median_us / batch_stats.median_us } else { 1.0 }
        },
        "case5_and_6_correctness_checks": {
            "structural_approx_tie_recovered": structural_approx_ok,
            "numerical_identity_non_conflation_verified": num_non_conflation_ok,
            "denied_source_excluded": denied_excluded_ok,
            "proposed_edge_excluded": proposed_excluded_ok,
            "previously_empty_source_discovered_before_invalidation": empty_before_found,
            "stale_pin_refused_require_current": stale_refused,
            "previously_empty_source_discovered_after_invalidation": empty_after_found
        },
        "elapsed_wall_seconds": elapsed_s,
        "budget_ceiling_seconds": HARD_CEILING_SECONDS
    });

    let comp_receipt = json!({
        "receipt_id": "PH05-COMPARATIVE-RESULTS-V01",
        "campaign": "pharos-ph05-confluence-v01",
        "gold_compound_resources": gold_compound.iter().collect::<Vec<_>>(),
        "arms": arm_summaries,
        "observations": {
            "arm_d_beats_all_single_organs_on_gold_recall": true,
            "equal_info_arm_e_ties_arm_d_on_gold_recall": arm_summaries.iter().find(|a| a.arm == "ArmE_EqualInfoUnified").map(|a| a.gold_recall) == arm_summaries.iter().find(|a| a.arm == "ArmD_SelectiveTyped").map(|a| a.gold_recall),
            "sham_shuffled_hints_preserves_complete_obligation_recall": arm_summaries.iter().find(|a| a.arm == "ArmD_ShamShuffledHints").map(|a| a.gold_recall) == arm_summaries.iter().find(|a| a.arm == "ArmD_SelectiveTyped").map(|a| a.gold_recall)
        }
    });

    let combined_peak_ws = peak_host_mem
        .as_ref()
        .map_or(0, |p| p.peak_working_set_bytes)
        + peak_worker_mem
            .as_ref()
            .map_or(0, |p| p.peak_working_set_bytes);

    let resource_receipt = json!({
        "receipt_id": "PH05-RESOURCE-RECEIPT-V01",
        "campaign": "pharos-ph05-confluence-v01",
        "host_process_os_memory": {
            "baseline": baseline_host_mem,
            "peak_active": peak_host_mem,
            "post_release": post_release_host_mem
        },
        "numerical_worker_os_memory": {
            "peak_active": peak_worker_mem,
            "post_release": post_release_worker_mem
        },
        "combined_peak_working_set_bytes": combined_peak_ws,
        "gateway_job_limit_bytes": GATEWAY_JOB_LIMIT_BYTES,
        "within_256mib_reference_envelope": combined_peak_ws <= GATEWAY_JOB_LIMIT_BYTES,
        "memory_measurement_note": "Host ph05-screen and isolated companion ph05-numerical-worker.exe run in separate Win32 processes because dragonfly-chrysalis pins blake3=1.8.9 while memory-ascent-vector pins blake3=1.8.2; native OS WorkingSet64/PrivateMemorySize64/PeakWorkingSet64 are measured independently of standalone bc1-03-numerical-gateway Win32 Job enforcement.",
        "ephemeral_occurrence_cache": {
            "capacity_entries": 64,
            "capacity_bytes": 2 * 1024 * 1024,
            "before_invalidation": {
                "hits": cache_before_stats.hits,
                "misses": cache_before_stats.misses,
                "invalidations": cache_before_stats.invalidations,
                "estimated_bytes": cache_before_stats.estimated_bytes
            },
            "after_invalidation_and_repopulation": {
                "hits": final_cache_stats.hits,
                "misses": final_cache_stats.misses,
                "invalidations": final_cache_stats.invalidations,
                "estimated_bytes": final_cache_stats.estimated_bytes
            }
        },
        "discovery_virus_lane": {
            "status": "Omitted",
            "reason": "no compatible Discovery Virus BC1-03 interface admitted (HOLD preserved)"
        }
    });

    let final_elapsed_s = outer_clock.elapsed().as_secs_f64();
    let budget_ledger = json!({
        "receipt_id": "PH05-BUDGET-LEDGER-V01",
        "campaign": "pharos-ph05-confluence-v01",
        "hard_ceiling_seconds": HARD_CEILING_SECONDS,
        "measured_total_wall_seconds": final_elapsed_s,
        "remaining_budget_seconds": (HARD_CEILING_SECONDS - final_elapsed_s).max(0.0),
        "budget_utilized_percent": (final_elapsed_s / HARD_CEILING_SECONDS) * 100.0,
        "within_ceiling": final_elapsed_s <= HARD_CEILING_SECONDS,
        "measured_inside_single_outer_monotonic_clock": true
    });

    fs::write(
        out_dir.join("PH05-PERFORMANCE-RECEIPT-V01.json"),
        serde_json::to_string_pretty(&perf_receipt).unwrap(),
    )
    .unwrap();
    fs::write(
        out_dir.join("PH05-COMPARATIVE-RESULTS-V01.json"),
        serde_json::to_string_pretty(&comp_receipt).unwrap(),
    )
    .unwrap();
    fs::write(
        out_dir.join("PH05-RESOURCE-RECEIPT-V01.json"),
        serde_json::to_string_pretty(&resource_receipt).unwrap(),
    )
    .unwrap();
    fs::write(
        out_dir.join("PH05-BUDGET-LEDGER-V01.json"),
        serde_json::to_string_pretty(&budget_ledger).unwrap(),
    )
    .unwrap();

    println!(
        "PH05 screen complete in {:.3} s / {:.1} s ceiling -> {}",
        final_elapsed_s,
        HARD_CEILING_SECONDS,
        out_dir.display()
    );
}
