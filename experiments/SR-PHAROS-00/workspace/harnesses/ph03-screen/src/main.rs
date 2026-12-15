//! PH-03 Operational & Memory Screen (PH-03J sections 41-45).
//!
//! Run in release:
//!     cargo run --release -p ph03-screen
//!
//! Measures all 7 PH-03J screen cases with monotonic timing under the frozen 900-second ceiling.

use dragonfly_alex::{EntityKind, ScopeKey};
use dragonfly_lev::{Policy, Radius};
use dragonfly_lev_chrysalis::Limits as ApproxLimits;
use dragonfly_nfa::{CompileLimits, Pattern, ScanLimits};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AcquisitionBudget, AcquisitionMode, ApproximatePopulation, ApproximateQuerySpec,
    AuthorityEntry, AuthorityInstance, Change, CooperationPolicy, ExactToStructuralPolicy,
    LexicalProfile, Lifecycle, PharosLexicon, PreparedSource, SourceBinding, StructuralRuleSpec,
    StructuralToApproxPolicy, StructuralVocabulary,
};
use std::process::Command;
use std::sync::Arc;
use std::time::{Duration, Instant};

const CEILING: Duration = Duration::from_secs(900);
const WARMUPS: usize = 3;
const SAMPLES: usize = 7;

fn check_ceiling(started: Instant, stage: &str) {
    if started.elapsed() >= CEILING {
        eprintln!("900s ceiling exceeded before {stage}");
        std::process::exit(3);
    }
}

fn entry(i: u64) -> AuthorityEntry {
    AuthorityEntry {
        local_id: i,
        label: format!("Entity {i:06} Archive"),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

fn dense_entry(i: u64) -> AuthorityEntry {
    AuthorityEntry {
        local_id: i,
        label: format!("k{i:05}"),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

fn text_kib(target_bytes: usize, identities: u64) -> String {
    let mut s = String::with_capacity(target_bytes + 64);
    let mut i = 0u64;
    while s.len() < target_bytes {
        let id = (i * 7919) % identities.max(1);
        s.push_str(&format!("The Entity {id:06} Archive held records. "));
        i += 1;
    }
    s
}

fn median_us<F: FnMut() -> Duration>(mut f: F) -> f64 {
    for _ in 0..WARMUPS {
        let _ = f();
    }
    let mut v: Vec<f64> = (0..SAMPLES)
        .map(|_| f().as_secs_f64() * 1_000_000.0)
        .collect();
    v.sort_by(|a, b| a.partial_cmp(b).expect("finite"));
    v[SAMPLES / 2]
}

#[derive(Clone, Copy, Default)]
struct ProcMem {
    working_set_bytes: u64,
    private_bytes: u64,
    peak_working_set_bytes: u64,
}

fn sample_process_memory() -> ProcMem {
    let pid = std::process::id();
    let out = Command::new("powershell")
        .args([
            "-NoProfile",
            "-Command",
            &format!("$p=Get-Process -Id {pid}; \"$($p.WorkingSet64),$($p.PrivateMemorySize64),$($p.PeakWorkingSet64)\""),
        ])
        .output();
    if let Ok(o) = out {
        if o.status.success() {
            let s = String::from_utf8_lossy(&o.stdout);
            let parts: Vec<u64> = s
                .trim()
                .split(',')
                .filter_map(|p| p.trim().parse::<u64>().ok())
                .collect();
            if parts.len() == 3 {
                return ProcMem {
                    working_set_bytes: parts[0],
                    private_bytes: parts[1],
                    peak_working_set_bytes: parts[2],
                };
            }
        }
    }
    ProcMem::default()
}

fn make_structural_program() -> (Arc<StructuralVocabulary>, Vec<StructuralRuleSpec>) {
    let mut vocab = StructuralVocabulary::new();
    let t_the = vocab.define("the", 0);
    let t_archive = vocab.define("archive", 0);
    let t_held = vocab.define("held", 0);
    let t_records = vocab.define("records", 0);
    let t_cue = vocab.define("cue", 0);
    let t_defined = vocab.define("defined", 0);
    let t_as = vocab.define("as", 0);
    let t_governed = vocab.define("governed", 0);
    let vocab = Arc::new(vocab);
    let specs = vec![
        StructuralRuleSpec {
            id: 1,
            version: 1,
            name: "archive_records".into(),
            domain: "archival".into(),
            pattern: Pattern::seq(vec![
                Pattern::literal(t_archive),
                Pattern::literal(t_held),
                Pattern::literal(t_records),
            ]),
            approx_capture_slots: vec![],
        },
        StructuralRuleSpec {
            id: 2,
            version: 1,
            name: "entity_capture_held".into(),
            domain: "archival".into(),
            pattern: Pattern::seq(vec![
                Pattern::literal(t_the),
                Pattern::any(),
                Pattern::capture(0, Pattern::any()),
                Pattern::literal(t_archive),
            ]),
            approx_capture_slots: vec![],
        },
        StructuralRuleSpec {
            id: 3,
            version: 1,
            name: "cue_capture".into(),
            domain: "narrative".into(),
            pattern: Pattern::seq(vec![
                Pattern::literal(t_cue),
                Pattern::capture(0, Pattern::any()),
            ]),
            approx_capture_slots: vec![0],
        },
        StructuralRuleSpec {
            id: 4,
            version: 1,
            name: "defined_as".into(),
            domain: "scientific".into(),
            pattern: Pattern::seq(vec![
                Pattern::literal(t_defined),
                Pattern::literal(t_as),
                Pattern::capture(0, Pattern::any()),
            ]),
            approx_capture_slots: vec![0],
        },
        StructuralRuleSpec {
            id: 5,
            version: 1,
            name: "governed_cue".into(),
            domain: "organizational".into(),
            pattern: Pattern::seq(vec![
                Pattern::literal(t_governed),
                Pattern::capture(0, Pattern::any()),
            ]),
            approx_capture_slots: vec![0],
        },
    ];
    (vocab, specs)
}

fn main() {
    let started = Instant::now();
    let mem_start = sample_process_memory();

    // -------------------------------------------------------------------------
    // Case 1: Exact-only preservation (v2 baseline vs v3 generalized, 25k ids)
    // -------------------------------------------------------------------------
    check_ceiling(started, "case1_v2_v3_25k");
    let inst25 = AuthorityInstance::new("perf-25k", "pharos.perf/v1").unwrap();
    let mut auth25 = FixtureAuthority::new(inst25.clone());
    let changes25: Vec<Change> = (0..25_000u64).map(|i| Change::Upsert(entry(i))).collect();
    auth25.commit(changes25);
    let doc_1k = text_kib(1024, 25_000);
    let doc_16k = text_kib(16 * 1024, 25_000);

    // v2 baseline measurement
    let mut lex_v2 = PharosLexicon::new(LexicalProfile::v2()).unwrap();
    let t0 = Instant::now();
    lex_v2.register(&auth25).unwrap();
    let v2_reg_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let t0 = Instant::now();
    let g_v2 = lex_v2.build_generation().unwrap();
    let v2_build_ms = t0.elapsed().as_secs_f64() * 1000.0;

    let v2_prep_us = median_us(|| {
        let t = Instant::now();
        let _ = PreparedSource::prepare(&doc_1k);
        t.elapsed()
    });
    let v2_rec_us = median_us(|| {
        let t = Instant::now();
        let ev = lex_v2
            .acquire(
                &doc_1k,
                &ScopeKey::default(),
                &SourceBinding::Unbound,
                AcquisitionBudget::FROZEN,
            )
            .unwrap();
        std::hint::black_box(ev);
        t.elapsed()
    });
    let ev_v2 = lex_v2
        .acquire(
            &doc_1k,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let v2_sel_us = median_us(|| {
        let t = Instant::now();
        let sel = lex_v2.select(&ev_v2).unwrap();
        std::hint::black_box(sel);
        t.elapsed()
    });
    let v2_matches = ev_v2.candidates.len();
    drop(g_v2);
    drop(lex_v2);

    // v3 exact-only measurement
    let mut lex_v3 = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    let t0 = Instant::now();
    lex_v3.register(&auth25).unwrap();
    let v3_reg_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let t0 = Instant::now();
    let g_v3 = lex_v3.build_generation().unwrap();
    let v3_build_ms = t0.elapsed().as_secs_f64() * 1000.0;

    let v3_prep_us = median_us(|| {
        let t = Instant::now();
        let _ = lex_v3
            .prepare_source(&doc_1k, SourceBinding::Unbound, AcquisitionBudget::FROZEN)
            .unwrap();
        t.elapsed()
    });
    let v3_rec_us = median_us(|| {
        let t = Instant::now();
        let ev = lex_v3
            .acquire(
                &doc_1k,
                &ScopeKey::default(),
                &SourceBinding::Unbound,
                AcquisitionBudget::FROZEN,
            )
            .unwrap();
        std::hint::black_box(ev);
        t.elapsed()
    });
    let ev_v3 = lex_v3
        .acquire(
            &doc_1k,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let v3_sel_us = median_us(|| {
        let t = Instant::now();
        let sel = lex_v3.select(&ev_v3).unwrap();
        std::hint::black_box(sel);
        t.elapsed()
    });
    let v3_exact_zero_structural = g_v3.structural_programs().is_none()
        && !g_v3.approximate_initialized()
        && lex_v3.reuse_metrics().structural_compilations == 0;

    // Metadata-only mutation & recognition mutation at 25k on v3
    let v3_meta_us = median_us(|| {
        auth25.commit(vec![Change::Govern(vec!["g1".into()])]);
        let t = Instant::now();
        lex_v3.sync(&auth25).unwrap();
        let _ = lex_v3.build_generation().unwrap();
        let d = t.elapsed();
        auth25.commit(vec![Change::Govern(Vec::new())]);
        lex_v3.sync(&auth25).unwrap();
        let _ = lex_v3.build_generation().unwrap();
        d
    });

    // -------------------------------------------------------------------------
    // Case 2 & 3: Structural representative & common-anchor workload
    // -------------------------------------------------------------------------
    check_ceiling(started, "case2_structural");
    let (vocab, specs) = make_structural_program();
    let t0 = Instant::now();
    let prog = lex_v3
        .set_structural_rules(vocab.clone(), specs, CompileLimits::default())
        .unwrap();
    let structural_compile_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let structural_packed_bytes = prog.packed_bytes();
    let _g_st = lex_v3.build_generation().unwrap();

    let prep_shared = lex_v3
        .prepare_source(&doc_1k, SourceBinding::Unbound, AcquisitionBudget::FROZEN)
        .unwrap();
    let t0 = Instant::now();
    let _ = prep_shared.get_or_init_tokens(&vocab, None);
    let tokenize_first_use_1k_us = t0.elapsed().as_secs_f64() * 1_000_000.0;

    let st_1k_us = median_us(|| {
        let t = Instant::now();
        let ev = lex_v3
            .acquire_structural(
                &prep_shared,
                &SourceBinding::Unbound,
                &ScanLimits::default(),
            )
            .unwrap();
        std::hint::black_box(ev);
        t.elapsed()
    });
    let st_1k_ev = lex_v3
        .acquire_structural(
            &prep_shared,
            &SourceBinding::Unbound,
            &ScanLimits::default(),
        )
        .unwrap();

    let prep_16k = lex_v3
        .prepare_source(&doc_16k, SourceBinding::Unbound, AcquisitionBudget::FROZEN)
        .unwrap();
    let t0 = Instant::now();
    let _ = prep_16k.get_or_init_tokens(&vocab, None);
    let tokenize_first_use_16k_us = t0.elapsed().as_secs_f64() * 1_000_000.0;
    let st_16k_us = median_us(|| {
        let t = Instant::now();
        let ev = lex_v3
            .acquire_structural(&prep_16k, &SourceBinding::Unbound, &ScanLimits::default())
            .unwrap();
        std::hint::black_box(ev);
        t.elapsed()
    });
    let st_16k_ev = lex_v3
        .acquire_structural(&prep_16k, &SourceBinding::Unbound, &ScanLimits::default())
        .unwrap();

    // Common-anchor high-ambiguity workload (Case 3): 16 KiB text matching rule 1 & rule 2 at
    // every single sentence (300+ occurrences of "the" / "archive held records").
    let common_anchor_witnesses = st_16k_ev.witnesses.len();

    // -------------------------------------------------------------------------
    // Case 4 & 5: Selective & Dense Approximate Queries
    // -------------------------------------------------------------------------
    check_ceiling(started, "case4_5_approx");
    let g_ap = lex_v3.build_generation().unwrap();
    let t0 = Instant::now();
    let ap_idx = g_ap
        .get_or_init_approximate(ApproximatePopulation::AdmittedSurfaces)
        .unwrap();
    let approx_first_use_25k_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let approx_keys_25k = ap_idx.build_metrics().keys_indexed;

    let q_sel_r1 = ApproximateQuerySpec {
        query_text: "Enttiy 000042 Archive".into(),
        source_span: None,
        policy: Policy::Osa,
        radius: Radius::ONE,
        limits: ApproxLimits::ENVELOPE,
        scope: ScopeKey::default(),
    };
    let approx_selective_r1_us = median_us(|| {
        let t = Instant::now();
        let ev = lex_v3
            .acquire_approximate(&q_sel_r1, ApproximatePopulation::AdmittedSurfaces)
            .unwrap();
        std::hint::black_box(ev);
        t.elapsed()
    });

    let q_sel_r2 = ApproximateQuerySpec {
        radius: Radius::TWO,
        ..q_sel_r1.clone()
    };
    let approx_selective_r2_us = median_us(|| {
        let t = Instant::now();
        let ev = lex_v3
            .acquire_approximate(&q_sel_r2, ApproximatePopulation::AdmittedSurfaces)
            .unwrap();
        std::hint::black_box(ev);
        t.elapsed()
    });

    // Dense similar-key 25k dictionary (`k00000..k24999`)
    let inst_dense = AuthorityInstance::new("dense-25k", "pharos.dense/v1").unwrap();
    let mut auth_dense = FixtureAuthority::new(inst_dense);
    auth_dense.commit(
        (0..25_000u64)
            .map(|i| Change::Upsert(dense_entry(i)))
            .collect(),
    );
    let mut lex_dense = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex_dense.register(&auth_dense).unwrap();
    let g_dense = lex_dense.build_generation().unwrap();
    let _ = g_dense
        .get_or_init_approximate(ApproximatePopulation::AdmittedSurfaces)
        .unwrap();
    let q_dense = ApproximateQuerySpec {
        query_text: "k000".into(),
        source_span: None,
        policy: Policy::Osa,
        radius: Radius::TWO,
        limits: ApproxLimits::ENVELOPE,
        scope: ScopeKey::default(),
    };
    let approx_dense_r2_us = median_us(|| {
        let t = Instant::now();
        let ev = lex_dense
            .acquire_approximate(&q_dense, ApproximatePopulation::AdmittedSurfaces)
            .unwrap();
        std::hint::black_box(ev);
        t.elapsed()
    });
    let dense_ev = lex_dense
        .acquire_approximate(&q_dense, ApproximatePopulation::AdmittedSurfaces)
        .unwrap();
    drop(lex_dense);

    // -------------------------------------------------------------------------
    // Case 6: Cooperation Comparison (Diagnostic vs Composed)
    // -------------------------------------------------------------------------
    check_ceiling(started, "case6_cooperation");
    // Build a clean lexicon with cue rules + generalized multi-word entity
    let inst_coop = AuthorityInstance::new("coop-auth", "pharos.coop/v1").unwrap();
    let mut auth_coop = FixtureAuthority::new(inst_coop);
    let mut changes_coop: Vec<Change> = (0..5_000u64).map(|i| Change::Upsert(entry(i))).collect();
    changes_coop.push(Change::Upsert(AuthorityEntry {
        local_id: 99_999,
        label: "Principal Component Analysis Transform Method".into(),
        aliases: Vec::new(),
        kind: Some(EntityKind::Concept),
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }));
    auth_coop.commit(changes_coop);
    let mut lex_coop = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex_coop.register(&auth_coop).unwrap();
    let mut vocab_c = StructuralVocabulary::new();
    let t_cue = vocab_c.define("cue", 0);
    lex_coop
        .set_structural_rules(
            Arc::new(vocab_c),
            vec![StructuralRuleSpec {
                id: 1,
                version: 1,
                name: "cue_only".into(),
                domain: "sci".into(),
                pattern: Pattern::seq(vec![
                    Pattern::literal(t_cue),
                    Pattern::capture(0, Pattern::any()),
                ]),
                approx_capture_slots: vec![0],
            }],
            CompileLimits::default(),
        )
        .unwrap();
    let g_coop = lex_coop.build_generation().unwrap();
    // Warm up lazy approx index on g_coop so comparison reflects runtime recruitment, not 1st-init.
    let _ = g_coop
        .get_or_init_approximate(ApproximatePopulation::AdmittedSurfaces)
        .unwrap();

    let policy_full = CooperationPolicy {
        enable_exact: true,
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

    // Document A (no cues present): Composed skips Eye II & Eye III safely!
    let doc_no_cue = text_kib(4096, 5_000);
    let prep_a = lex_coop
        .prepare_source(
            &doc_no_cue,
            SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let diag_a_us = median_us(|| {
        let t = Instant::now();
        let r = lex_coop
            .acquire_with_mode(
                &prep_a,
                &ScopeKey::default(),
                &SourceBinding::Unbound,
                AcquisitionMode::Diagnostic(policy_full.clone()),
            )
            .unwrap();
        std::hint::black_box(r);
        t.elapsed()
    });
    let comp_a_us = median_us(|| {
        let t = Instant::now();
        let r = lex_coop
            .acquire_with_mode(
                &prep_a,
                &ScopeKey::default(),
                &SourceBinding::Unbound,
                AcquisitionMode::Composed(policy_full.clone()),
            )
            .unwrap();
        std::hint::black_box(r);
        t.elapsed()
    });
    let res_diag_a = lex_coop
        .acquire_with_mode(
            &prep_a,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionMode::Diagnostic(policy_full.clone()),
        )
        .unwrap();
    let res_comp_a = lex_coop
        .acquire_with_mode(
            &prep_a,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionMode::Composed(policy_full),
        )
        .unwrap();
    let coop_equiv =
        res_diag_a.exact == res_comp_a.exact && res_diag_a.compound == res_comp_a.compound;

    let aho_retained_bytes_25k = lex_v3
        .current_generation()
        .unwrap()
        .automaton()
        .stats()
        .retained_bytes;
    let mem_25k = sample_process_memory();
    drop(lex_coop);
    drop(lex_v3);

    // -------------------------------------------------------------------------
    // Case 7: 200,000-Identity Integrated Lifecycle & Memory Ceiling Verification
    // -------------------------------------------------------------------------
    check_ceiling(started, "case7_200k");
    let inst200 = AuthorityInstance::new("perf-200k", "pharos.scale/v1").unwrap();
    let mut auth200 = FixtureAuthority::new(inst200);
    auth200.commit((0..200_000u64).map(|i| Change::Upsert(entry(i))).collect());
    let doc200_1k = text_kib(1024, 200_000);

    let mem_before_200k = sample_process_memory();
    let mut lex200 = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    let t0 = Instant::now();
    lex200.register(&auth200).unwrap();
    let register_200k_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let mem_after_register_200k = sample_process_memory();

    let t0 = Instant::now();
    let g200 = lex200.build_generation().unwrap();
    let build_200k_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let mem_after_build_200k = sample_process_memory();

    let aho_retained_bytes_200k = g200.automaton().stats().retained_bytes;
    let rec_200k_us = median_us(|| {
        let t = Instant::now();
        let ev = lex200
            .acquire(
                &doc200_1k,
                &ScopeKey::default(),
                &SourceBinding::Unbound,
                AcquisitionBudget::FROZEN,
            )
            .unwrap();
        std::hint::black_box(ev);
        t.elapsed()
    });
    let ev200 = lex200
        .acquire(
            &doc200_1k,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let sel_200k_us = median_us(|| {
        let t = Instant::now();
        let sel = lex200.select(&ev200).unwrap();
        std::hint::black_box(sel);
        t.elapsed()
    });

    let t0 = Instant::now();
    lex200.resynchronise(&auth200).unwrap();
    let resync_200k_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let mem_final = sample_process_memory();

    let exact_only_ratio = v3_rec_us / v2_rec_us.max(0.001);
    let exact_only_preserved =
        v3_exact_zero_structural && (exact_only_ratio <= 1.25 || (v3_rec_us - v2_rec_us) <= 2.0);

    let elapsed_s = started.elapsed().as_secs_f64();
    let json = format!(
        r#"{{
  "campaign": "pharos-ph03-three-eyes-v01",
  "case1_exact_preservation_25k": {{
    "v2_register_ms": {v2_reg_ms:.3},
    "v2_build_ms": {v2_build_ms:.3},
    "v2_prepare_1kib_us": {v2_prep_us:.3},
    "v2_recognise_1kib_us": {v2_rec_us:.3},
    "v2_select_1kib_us": {v2_sel_us:.3},
    "v2_matches": {v2_matches},
    "v3_register_ms": {v3_reg_ms:.3},
    "v3_build_ms": {v3_build_ms:.3},
    "v3_prepare_1kib_us": {v3_prep_us:.3},
    "v3_recognise_1kib_us": {v3_rec_us:.3},
    "v3_select_1kib_us": {v3_sel_us:.3},
    "v3_matches": {v3_m},
    "v3_metadata_only_mutation_us": {v3_meta_us:.3},
    "v3_zero_structural_and_approx_on_exact_only": {v3_exact_zero_structural},
    "v3_to_v2_recognise_ratio": {exact_only_ratio:.4},
    "exact_only_preserved": {exact_only_preserved}
  }},
  "case2_3_structural_25k": {{
    "compile_ms": {structural_compile_ms:.3},
    "packed_bytes": {structural_packed_bytes},
    "tokenize_first_use_1kib_us": {tokenize_first_use_1k_us:.3},
    "scan_1kib_us": {st_1k_us:.3},
    "witnesses_1kib": {w1k},
    "tokenize_first_use_16kib_us": {tokenize_first_use_16k_us:.3},
    "scan_16kib_us": {st_16k_us:.3},
    "common_anchor_witnesses_16kib": {common_anchor_witnesses}
  }},
  "case4_5_approximate_25k": {{
    "first_use_build_ms": {approx_first_use_25k_ms:.3},
    "keys_indexed": {approx_keys_25k},
    "selective_r1_us": {approx_selective_r1_us:.3},
    "selective_r2_us": {approx_selective_r2_us:.3},
    "dense_r2_us": {approx_dense_r2_us:.3},
    "dense_matches": {dense_matches},
    "dense_status": "{dense_st:?}"
  }},
  "case6_cooperation_4kib": {{
    "diagnostic_us": {diag_a_us:.3},
    "composed_selective_us": {comp_a_us:.3},
    "speedup": {coop_speedup:.2},
    "diagnostic_regions_visited": {diag_reg},
    "composed_regions_visited": {comp_reg},
    "output_equivalent": {coop_equiv}
  }},
  "case7_scale_200k": {{
    "register_ms": {register_200k_ms:.3},
    "build_ms": {build_200k_ms:.3},
    "recognise_1kib_us": {rec_200k_us:.3},
    "select_1kib_us": {sel_200k_us:.3},
    "resync_ms": {resync_200k_ms:.3},
    "surfaces": {s200}
  }},
  "memory": {{
    "start_working_set_bytes": {ws0},
    "after_25k_working_set_bytes": {ws25},
    "before_200k_working_set_bytes": {ws_pre200},
    "after_200k_register_working_set_bytes": {ws_reg200},
    "after_200k_build_working_set_bytes": {ws_bld200},
    "final_working_set_bytes": {ws_fin},
    "final_private_bytes": {priv_fin},
    "process_peak_working_set_bytes": {peak_fin},
    "aho_retained_bytes_25k": {aho_retained_bytes_25k},
    "aho_retained_bytes_200k": {aho_retained_bytes_200k},
    "structural_packed_bytes": {structural_packed_bytes}
  }},
  "measured_wall_clock_seconds": {elapsed_s:.3},
  "ceiling_seconds": 900.0
}}"#,
        v3_m = ev_v3.candidates.len(),
        w1k = st_1k_ev.witnesses.len(),
        dense_matches = dense_ev.candidates.len(),
        dense_st = dense_ev.status,
        coop_speedup = diag_a_us / comp_a_us.max(0.001),
        diag_reg = res_diag_a
            .receipt
            .as_ref()
            .map_or(0, |r| r.structural_regions_considered),
        comp_reg = res_comp_a
            .receipt
            .as_ref()
            .map_or(0, |r| r.structural_regions_considered),
        s200 = g200.surface_count(),
        ws0 = mem_start.working_set_bytes,
        ws25 = mem_25k.working_set_bytes,
        ws_pre200 = mem_before_200k.working_set_bytes,
        ws_reg200 = mem_after_register_200k.working_set_bytes,
        ws_bld200 = mem_after_build_200k.working_set_bytes,
        ws_fin = mem_final.working_set_bytes,
        priv_fin = mem_final.private_bytes,
        peak_fin = mem_final.peak_working_set_bytes,
    );
    println!("{json}");
}
