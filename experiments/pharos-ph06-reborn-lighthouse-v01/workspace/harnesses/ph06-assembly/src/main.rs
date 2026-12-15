//! PH-06 Representative Integrated Assembly & Determinism Verification (`PH06`)
//!
//! Executes one representative multi-organ assembly over shared BC1-03 + Pharos + GENESIS +
//! Memory Ascent Graph + isolated First Breath worker under strict live organ pins & final
//! read-set revalidation, verifies deterministic reproducibility across clean repeated passes,
//! and captures Win32 host + companion worker memory metrics within the 900.0 s ceiling.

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
    execute_confluence, resolve_verified_interval_authorized, ComparisonArm, ConfluenceContext,
    ConfluenceEnvironment, ConfluenceReport, ConfluenceRequest, NumericalOccurrenceSpec,
    NumericalSpaceSpec, NumericalWorkerSession, ObligationKind, SchedulerBudget,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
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

struct AssemblyAccess(BTreeSet<String>);

impl SourceAccessContext for AssemblyAccess {
    fn authorize_source(
        &self,
        _store_namespace: &str,
        resource_id: &str,
        _stage: PermissionCheckStage,
    ) -> std::result::Result<(), String> {
        if self.0.contains(resource_id) {
            Err(format!("denied:{resource_id}"))
        } else {
            Ok(())
        }
    }

    fn context_digest(&self) -> [u8; 32] {
        [0x6A; 32]
    }

    fn allow_identity(&self, _id: &IdentityRef) -> bool {
        true
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
struct DeterministicSnapshot {
    composed_keys: Vec<(String, String)>,
    witness_ids: Vec<String>,
    digests_hex: Vec<String>,
    graph_reached: Vec<String>,
    superset_resources: Vec<String>,
    genesis_pin_checks: usize,
    graph_pin_checks: usize,
    numerical_pin_checks: usize,
    final_read_set_checks: usize,
    resolved_slices: Vec<String>,
}

fn snapshot_report(
    rep: &ConfluenceReport,
    env: &ConfluenceEnvironment,
    lex: &PharosLexicon,
    pgen: &pharos_lexicon::LexicalGeneration,
    provider: &Bc1SourceProvider<'_>,
    authorities: &[&dyn pharos_lexicon::IdentityAuthority],
    access: &dyn SourceAccessContext,
) -> DeterministicSnapshot {
    let mut resolved_slices = Vec::new();
    let mut digests_hex = Vec::new();
    let mut witness_ids = Vec::new();
    for w in &rep.raw_witnesses {
        witness_ids.push(w.witness_id.clone());
        digests_hex.push(
            w.source_binding
                .content_digest
                .iter()
                .map(|b| format!("{b:02x}"))
                .collect(),
        );
        let s = resolve_verified_interval_authorized(
            env,
            lex,
            pgen,
            provider,
            &w.source_binding,
            authorities,
            access,
        )
        .expect("authorized resolved interval");
        resolved_slices.push(s);
    }
    DeterministicSnapshot {
        composed_keys: rep.composed.iter().map(|c| c.item_key.clone()).collect(),
        witness_ids,
        digests_hex,
        graph_reached: rep
            .graph_reached
            .iter()
            .map(|r| r.resource_id.clone())
            .collect(),
        superset_resources: rep
            .candidate_superset
            .as_ref()
            .map(|s| s.candidate_resources.iter().cloned().collect())
            .unwrap_or_default(),
        genesis_pin_checks: rep.integrity_ledger.genesis_pin_checks,
        graph_pin_checks: rep.integrity_ledger.graph_pin_checks,
        numerical_pin_checks: rep.integrity_ledger.numerical_pin_checks,
        final_read_set_checks: rep.integrity_ledger.final_read_set_checks,
        resolved_slices,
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

    let host_pid = std::process::id();
    let baseline_host = measure_os_process(host_pid);

    // Representative integrated multi-organ assembly corpus (128 identities, 48 sources,
    // 48 numerical 16-D rows, multi-hop DependsOn graph, Three Eyes structural+OSA).
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("ph06_assembly.sqlite");
    let scratch = dir.path().join("scratch");
    fs::create_dir_all(&scratch).unwrap();

    let mut docs: Vec<(String, String, String)> = vec![
        (
            "doc://seed-beacon".into(),
            "rev-000".into(),
            "Port authority logged Reborn Lighthouse signal; balm said hold berth.".into(),
        ),
        (
            "doc://alias-bridge".into(),
            "rev-001".into(),
            "Protocol Annex IEEE-802.1Q-2022 §12 transferred via Northern Lantern.".into(),
        ),
        (
            "doc://graph-stage-1".into(),
            "rev-002".into(),
            "Dependency Stage One: calibration checklist pending checksum.".into(),
        ),
        (
            "doc://graph-stage-2".into(),
            "rev-003".into(),
            "Dependency Stage Two: signed harbor clearance ledger verified.".into(),
        ),
        (
            "doc://num-acoustic".into(),
            "rev-004".into(),
            "Subsurface sonar drift reflection correlated near breakwater.".into(),
        ),
        (
            "doc://decoy-contradicts".into(),
            "rev-005".into(),
            "Unverified contradiction note targeting neutral buoy.".into(),
        ),
        (
            "doc://denied-classified".into(),
            "rev-006".into(),
            "RESTRICTED Reborn Lighthouse Northern Lantern dispatch order.".into(),
        ),
    ];
    for i in 7..48 {
        docs.push((
            format!("doc://stream-{i:03}"),
            format!("rev-{i:03}"),
            format!("Routine sector station log #{i:03} nominal weather."),
        ));
    }

    let mut bc103 = Bc103Database::open(&db_path).unwrap();
    let revs: Vec<RevisionRef> = docs
        .iter()
        .map(|(r, v, _)| RevisionRef::new(r, v))
        .collect();
    bc103
        .apply_change(&ChangeSet {
            commit_id: "asm-init".into(),
            idempotency_key: "ik-asm-init".into(),
            resources: docs
                .iter()
                .map(|(r, v, txt)| ResourceMutation {
                    resource_id: r.clone(),
                    expected_current: None,
                    revision: RevisionInput {
                        revision_id: v.clone(),
                        format_id: "text/utf-8".into(),
                        schema_id: "ph06/asm/v1".into(),
                        payload: txt.as_bytes().to_vec(),
                    },
                })
                .collect(),
            relations: vec![
                RelationInput {
                    relation_id: "asm-e1".into(),
                    kind: RelationKind::DependsOn,
                    from: RevisionRef::new("doc://seed-beacon", "rev-000"),
                    to: RevisionRef::new("doc://graph-stage-1", "rev-002"),
                },
                RelationInput {
                    relation_id: "asm-e2".into(),
                    kind: RelationKind::DependsOn,
                    from: RevisionRef::new("doc://graph-stage-1", "rev-002"),
                    to: RevisionRef::new("doc://graph-stage-2", "rev-003"),
                },
                RelationInput {
                    relation_id: "asm-e-prop".into(),
                    kind: RelationKind::Contradicts,
                    from: RevisionRef::new("doc://seed-beacon", "rev-000"),
                    to: RevisionRef::new("doc://decoy-contradicts", "rev-005"),
                },
            ],
        })
        .unwrap();

    let mut worker = NumericalWorkerSession::open(&db_path).unwrap();
    let worker_pid = worker.child_pid();
    let space = NumericalSpaceSpec {
        producer_id: "ph06-asm-enc".into(),
        configuration_sha256: "7".repeat(64),
        dimension: 16,
        metric: "inner_product_f32".into(),
        normalization: "unit_l2".into(),
        role: "symmetric".into(),
    };
    let mut occs = Vec::with_capacity(docs.len());
    let mut vecs = Vec::with_capacity(docs.len() * 16);
    for (i, (r, v, txt)) in docs.iter().enumerate() {
        occs.push(NumericalOccurrenceSpec {
            occurrence_id: format!("asm-occ-{i:03}"),
            kind: "doc".into(),
            resource_id: r.clone(),
            revision_id: v.clone(),
            start: 0,
            end: txt.len() as u64,
        });
        let row = match r.as_str() {
            "doc://seed-beacon" => unit_vec(16, &[(0, 0.8), (1, 0.6)]),
            "doc://num-acoustic" => unit_vec(16, &[(0, 0.995), (1, 0.09)]),
            _ => unit_vec(16, &[((i % 14) + 2, 1.0)]),
        };
        vecs.extend(row);
    }
    let build = worker
        .build_and_publish("asm48", &space, 4, true, &occs, &vecs, &scratch)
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

    let inst = AuthorityInstance::new("asm-auth", "pharos.asm/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    let mut changes = vec![
        Change::Upsert(entry(
            1,
            "Reborn Lighthouse",
            vec!["Northern Lantern", "IEEE-802.1Q-2022 §12"],
        )),
        Change::Upsert(entry(2, "calm", vec![])),
        Change::Upsert(entry(3, "palm", vec![])),
    ];
    for id in 4..=128u64 {
        changes.push(Change::Upsert(entry(
            id,
            &format!("Station Registry Entry {id}"),
            vec![&format!("Station Alias {id}")],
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
    let pgen = lex.build_generation().unwrap();

    // Assembly runs on an explicitly authorized population (strictly excluding denied resource from
    // being leaked AND testing full live pins across every participating organ!).
    let denied = BTreeSet::from(["doc://denied-classified".to_owned()]);
    let provider = Bc1SourceProvider::new(&bc103, "bc1-asm", "ns-asm");
    let pop = AuthorizedSourcePopulation::new(
        "bc1-asm",
        "ns-asm",
        docs.iter()
            .filter(|(r, _, _)| !denied.contains(r.as_str()))
            .map(|(r, _, _)| r.clone())
            .collect(),
    );
    let access = AssemblyAccess(denied.clone());
    let env = ConfluenceEnvironment::pin(
        &provider,
        &pop,
        &lex,
        &pgen,
        &[&auth],
        &access,
        ReadPolicy::RequireCurrent,
        Some("ma-graph-exercise-v01".into()),
        None,
        None,
        Some((
            build.space_id.clone(),
            build.generation_id.clone(),
            build.representation_id.clone(),
        )),
    )
    .unwrap()
    .with_live_organ_pins(&bc102, &universe, &denied, &BTreeMap::new())
    .unwrap();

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
    let req = ConfluenceRequest {
        arm: ComparisonArm::SelectiveTyped,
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
        lexical_query: Some("authority".into()),
        target_identities: BTreeSet::from([IdentityRef::of(&inst, 1)]),
        alias_expansion_terms: vec!["northern lantern".into()],
        reverse_interpretation: ReverseInterpretation::ObservedIdentity,
        population_mode: PopulationMode::SelectedPopulation,
        three_eyes_policy: Some(three_eyes),
        allow_registered_graph_identity: false,
        graph_identity_overlay: BTreeMap::new(),
        denied_resources: denied,
        numerical_space_id: Some(build.space_id),
        numerical_query: Some(unit_vec(16, &[(0, 1.0)])),
        scope: ScopeKey::default(),
        budget: SchedulerBudget {
            numerical_top_k: 2,
            numerical_shortlist_depth: Some(8),
            ..Default::default()
        },
        sham_shuffle_hints: false,
    };

    // Execute two completely independent runs for deterministic reproducibility proof!
    let t_run_a = Instant::now();
    let mut ctx_a = ConfluenceContext::new(
        &env,
        &lex,
        &pgen,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        32,
        1024 * 1024,
    );
    let rep_a =
        execute_confluence(&mut ctx_a, Some(&genesis), Some(&mut worker), &req, None).unwrap();
    let run_a_us = t_run_a.elapsed().as_nanos() as f64 / 1000.0;
    let snap_a = snapshot_report(&rep_a, &env, &lex, &pgen, &provider, &[&auth], &access);

    let peak_host = measure_os_process(host_pid);
    let peak_worker = measure_os_process(worker_pid);

    let t_run_b = Instant::now();
    let mut ctx_b = ConfluenceContext::new(
        &env,
        &lex,
        &pgen,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        32,
        1024 * 1024,
    );
    let rep_b =
        execute_confluence(&mut ctx_b, Some(&genesis), Some(&mut worker), &req, None).unwrap();
    let run_b_us = t_run_b.elapsed().as_nanos() as f64 / 1000.0;
    let snap_b = snapshot_report(&rep_b, &env, &lex, &pgen, &provider, &[&auth], &access);

    assert_eq!(
        snap_a, snap_b,
        "reproducibility mismatch between clean run A and run B"
    );
    assert_eq!(
        snap_a
            .composed_keys
            .iter()
            .map(|(r, _)| r.as_str())
            .collect::<BTreeSet<_>>(),
        BTreeSet::from([
            "doc://seed-beacon",
            "doc://alias-bridge",
            "doc://graph-stage-1",
            "doc://graph-stage-2",
            "doc://num-acoustic",
        ])
    );

    let cache_stats = ctx_a.cache.stats();
    let _ = worker.release();
    let post_release_worker = measure_os_process(worker_pid);
    let post_release_host = measure_os_process(host_pid);

    let combined_peak_ws = peak_host.as_ref().map_or(0, |p| p.peak_working_set_bytes)
        + peak_worker.as_ref().map_or(0, |p| p.peak_working_set_bytes);

    let elapsed_s = outer_clock.elapsed().as_secs_f64();
    assert!(elapsed_s <= HARD_CEILING_SECONDS);

    let asm_receipt = json!({
        "receipt_id": "PH06-ASSEMBLY-RECEIPT-V01",
        "campaign": "pharos-ph06-reborn-lighthouse-v01",
        "corpus": {
            "identities": 128,
            "sources": docs.len(),
            "numerical_rows": docs.len(),
            "numerical_dimension": 16,
            "numerical_bits": 4
        },
        "run_a_us": run_a_us,
        "run_b_us": run_b_us,
        "composed_items": snap_a.composed_keys.len(),
        "raw_witnesses": snap_a.witness_ids.len(),
        "integrity_checks": {
            "genesis_pin_checks": snap_a.genesis_pin_checks,
            "graph_pin_checks": snap_a.graph_pin_checks,
            "numerical_pin_checks": snap_a.numerical_pin_checks,
            "final_read_set_checks": snap_a.final_read_set_checks,
            "digest_agreements_verified": rep_a.integrity_ledger.digest_agreements_verified
        },
        "elapsed_wall_seconds": elapsed_s
    });

    let repro_receipt = json!({
        "receipt_id": "PH06-REPRODUCIBILITY-RECEIPT-V01",
        "campaign": "pharos-ph06-reborn-lighthouse-v01",
        "deterministic_exact_match_run_a_vs_run_b": snap_a == snap_b,
        "composed_keys": snap_a.composed_keys,
        "witness_ids": snap_a.witness_ids,
        "graph_reached": snap_a.graph_reached,
        "superset_resources": snap_a.superset_resources
    });

    let res_receipt = json!({
        "receipt_id": "PH06-RESOURCE-RECEIPT-V01",
        "campaign": "pharos-ph06-reborn-lighthouse-v01",
        "host_process_os_memory": {
            "baseline": baseline_host,
            "peak_active": peak_host,
            "post_release": post_release_host
        },
        "numerical_worker_os_memory": {
            "peak_active": peak_worker,
            "post_release": post_release_worker
        },
        "combined_peak_working_set_bytes": combined_peak_ws,
        "ephemeral_occurrence_cache": {
            "hits": cache_stats.hits,
            "misses": cache_stats.misses,
            "invalidations": cache_stats.invalidations,
            "estimated_bytes": cache_stats.estimated_bytes
        },
        "discovery_virus_lane": {
            "status": "Omitted",
            "reason": "HOLD preserved; omitted cleanly"
        }
    });

    let budget_ledger = json!({
        "receipt_id": "PH06-BUDGET-LEDGER-V01",
        "campaign": "pharos-ph06-reborn-lighthouse-v01",
        "hard_ceiling_seconds": HARD_CEILING_SECONDS,
        "measured_total_wall_seconds": elapsed_s,
        "remaining_budget_seconds": (HARD_CEILING_SECONDS - elapsed_s).max(0.0),
        "budget_utilized_percent": (elapsed_s / HARD_CEILING_SECONDS) * 100.0,
        "within_ceiling": elapsed_s <= HARD_CEILING_SECONDS,
        "measured_inside_single_outer_monotonic_clock": true
    });

    fs::write(
        out_dir.join("PH06-ASSEMBLY-RECEIPT-V01.json"),
        serde_json::to_string_pretty(&asm_receipt).unwrap(),
    )
    .unwrap();
    fs::write(
        out_dir.join("PH06-REPRODUCIBILITY-RECEIPT-V01.json"),
        serde_json::to_string_pretty(&repro_receipt).unwrap(),
    )
    .unwrap();
    fs::write(
        out_dir.join("PH06-RESOURCE-RECEIPT-V01.json"),
        serde_json::to_string_pretty(&res_receipt).unwrap(),
    )
    .unwrap();
    fs::write(
        out_dir.join("PH06-BUDGET-LEDGER-V01.json"),
        serde_json::to_string_pretty(&budget_ledger).unwrap(),
    )
    .unwrap();

    println!(
        "PH06 representative assembly + determinism verified in {:.3} s -> {}",
        elapsed_s,
        out_dir.display()
    );
}
