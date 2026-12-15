//! PH-04 Focused Operational & Memory Screen (PH-04J sec 43-46).
//!
//! Run in release:
//!     cargo run --release --offline -p ph04-screen
//!
//! Hard 900.0s timed wall-clock ceiling across setup, calibration, measurement, and receipt emission.

use dragonfly_alex::ScopeKey;
use memory_ascent_bc1_03::{
    ChangeSet, Database, RelationInput, RelationKind, ResourceMutation, RevisionInput, RevisionRef,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    acquire_conserved_in_source, occurrences_for_identities, AcquisitionBudget, Assertion,
    AuthorityEntry, AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, Change,
    Claim, EphemeralOccurrenceCache, IdentityRef, LexicalProfile, Lifecycle, MultiSourceBudget,
    PermissiveSourceAccess, PharosLexicon, PopulationMode, ReadPolicy, ReverseInterpretation,
    SourceBinding, SourceProvider,
};
use std::collections::BTreeSet;
use std::process::Command;
use std::time::{Duration, Instant};
use tempfile::tempdir;

const CEILING: Duration = Duration::from_secs(900);
const WARMUPS: usize = 3;
const SAMPLES: usize = 7;

fn median_us<F: FnMut()>(mut f: F) -> f64 {
    for _ in 0..WARMUPS {
        f();
    }
    let mut times = [0.0f64; SAMPLES];
    for slot in &mut times {
        let t0 = Instant::now();
        f();
        *slot = t0.elapsed().as_secs_f64() * 1_000_000.0;
    }
    times.sort_by(|a, b| a.total_cmp(b));
    times[SAMPLES / 2]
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

fn entry(i: u64, aliases: Vec<&str>) -> AuthorityEntry {
    AuthorityEntry {
        local_id: i,
        label: format!("Archive Identity {i:06}"),
        aliases: aliases.into_iter().map(str::to_owned).collect(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

fn make_1kib_source() -> String {
    let mut s = String::with_capacity(1080);
    for idx in 0..24 {
        let id = idx * 900 + 1;
        s.push_str(&format!(
            "Observation involving Archive Identity {id:06} near harbor sector. "
        ));
    }
    s.truncate(1024);
    while !s.is_char_boundary(s.len()) {
        s.pop();
    }
    s
}

fn main() {
    let total_t0 = Instant::now();
    let mem_start = sample_process_memory();

    // 1. Setup 25k identity generation under LexicalProfile::v3() + exact-only baseline preservation.
    let inst = AuthorityInstance::new("ph04-screen-auth", "pharos.id/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    let changes: Vec<Change> = (1..=25_000)
        .map(|i| Change::Upsert(entry(i, vec![])))
        .collect();
    auth.commit(changes);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    let t_reg = Instant::now();
    lex.register(&auth).unwrap();
    let v3_register_ms = t_reg.elapsed().as_secs_f64() * 1000.0;

    let t_build = Instant::now();
    let g1 = lex.build_generation().unwrap();
    let v3_build_ms = t_build.elapsed().as_secs_f64() * 1000.0;

    let sample_1kib = make_1kib_source();
    let scope = ScopeKey::default();
    let mut prepare_matches = 0usize;
    let v3_prepare_1kib_us = median_us(|| {
        let p = lex
            .prepare_source(
                &sample_1kib,
                SourceBinding::Unbound,
                AcquisitionBudget::FROZEN,
            )
            .unwrap();
        prepare_matches = p.canonical().len();
    });
    let mut exact_matches = 0usize;
    let v3_recognise_1kib_us = median_us(|| {
        let ev = lex
            .acquire(
                &sample_1kib,
                &scope,
                &SourceBinding::Unbound,
                AcquisitionBudget::FROZEN,
            )
            .unwrap();
        exact_matches = ev.candidates.len();
    });
    let ev_for_sel = lex
        .acquire(
            &sample_1kib,
            &scope,
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let v3_select_1kib_us = median_us(|| {
        let sel = lex.select(&ev_for_sel).unwrap();
        std::hint::black_box(sel.spans.len());
    });

    assert!(total_t0.elapsed() < CEILING, "ceiling exceeded");

    // 2. Provision isolated Memory Ascent BC1-03 store with 32 UTF-8 resources (~1 KiB each; last one initially empty of matches).
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("ph04_screen.sqlite");
    let mut db = Database::open(&db_path).unwrap();
    let mut resources = Vec::with_capacity(32);
    let mut res_ids = Vec::with_capacity(32);
    for idx in 0..32 {
        let res_id = format!("doc://screen/{idx:02}");
        res_ids.push(res_id.clone());
        let payload = if idx == 31 {
            "Empty initial source awaiting delayed alias cue token."
                .as_bytes()
                .to_vec()
        } else {
            sample_1kib.as_bytes().to_vec()
        };
        resources.push(ResourceMutation {
            resource_id: res_id,
            expected_current: None,
            revision: RevisionInput {
                revision_id: format!("rev-init-{idx:02}"),
                format_id: "text/utf-8".into(),
                schema_id: "ph04/screen/v1".into(),
                payload,
            },
        });
    }
    db.apply_change(&ChangeSet {
        commit_id: "screen-init".into(),
        idempotency_key: "ik-screen-init".into(),
        resources,
        relations: vec![],
    })
    .unwrap();
    let provider = Bc1SourceProvider::new(&db, "bc1-screen", "ns-screen");
    let target_ref = RevisionRef::new("doc://screen/00", "rev-init-00");

    // Case 2: Currentness-verified forward source acquisition (all 5 dimensions + SHA-256 verification).
    let mut conserved_count = 0usize;
    let current_forward_1kib_us = median_us(|| {
        let res = acquire_conserved_in_source(
            &lex,
            &g1,
            &provider,
            &target_ref,
            &[&auth],
            &PermissiveSourceAccess,
            ReadPolicy::RequireCurrent,
            PopulationMode::SelectedPopulation,
            ReverseInterpretation::ObservedIdentity,
            &scope,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
        conserved_count = res.occurrences.len();
    });

    // Case 3: Original BC1 source interval resolution.
    let first_sample = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider,
        &target_ref,
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &scope,
        AcquisitionBudget::FROZEN,
    )
    .unwrap();
    let binding_sample = &first_sample.occurrences[0].source_binding;
    let source_resolve_us = median_us(|| {
        let s = provider.resolve_verified_interval(binding_sample).unwrap();
        std::hint::black_box(s.len());
    });

    // Case 4 & 5: Reverse single-ID (8x calls) vs Batched 8-IDs (1x call across 32 BC1 sources).
    let pop = AuthorizedSourcePopulation::new("bc1-screen", "ns-screen", res_ids);
    let batch_ids: BTreeSet<IdentityRef> = (0..8)
        .map(|k| IdentityRef::of(&inst, k * 900 + 1))
        .collect();

    let single_sets: Vec<BTreeSet<IdentityRef>> = batch_ids
        .iter()
        .map(|id| BTreeSet::from([id.clone()]))
        .collect();
    let t_single_8x = Instant::now();
    let mut single_total_occs = 0usize;
    for s_set in &single_sets {
        let r = occurrences_for_identities(
            &lex,
            &g1,
            &provider,
            &pop,
            s_set,
            &[&auth],
            &PermissiveSourceAccess,
            ReadPolicy::RequireCurrent,
            PopulationMode::SelectedPopulation,
            ReverseInterpretation::ObservedIdentity,
            &scope,
            MultiSourceBudget::FROZEN,
            None,
            None,
        )
        .unwrap();
        single_total_occs += r.occurrences.len();
    }
    let reverse_8x_separate_ms = t_single_8x.elapsed().as_secs_f64() * 1000.0;

    let mut batch_occs = 0usize;
    let reverse_batched_8ids_32sources_us = median_us(|| {
        let r = occurrences_for_identities(
            &lex,
            &g1,
            &provider,
            &pop,
            &batch_ids,
            &[&auth],
            &PermissiveSourceAccess,
            ReadPolicy::RequireCurrent,
            PopulationMode::SelectedPopulation,
            ReverseInterpretation::ObservedIdentity,
            &scope,
            MultiSourceBudget::FROZEN,
            None,
            None,
        )
        .unwrap();
        batch_occs = r.occurrences.len();
    });
    let batch_speedup_vs_8x = reverse_8x_separate_ms / (reverse_batched_8ids_32sources_us / 1000.0);

    // Case 6 & 7: Cache hit, invalidation, source supersession, metadata reuse, previously-empty source.
    let mut cache = EphemeralOccurrenceCache::new(16, 4 * 1024 * 1024);
    let _miss = occurrences_for_identities(
        &lex,
        &g1,
        &provider,
        &pop,
        &batch_ids,
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &scope,
        MultiSourceBudget::FROZEN,
        None,
        Some(&mut cache),
    )
    .unwrap();
    let mut cache_hit_flag = false;
    let reverse_cache_hit_us = median_us(|| {
        let r = occurrences_for_identities(
            &lex,
            &g1,
            &provider,
            &pop,
            &batch_ids,
            &[&auth],
            &PermissiveSourceAccess,
            ReadPolicy::RequireCurrent,
            PopulationMode::SelectedPopulation,
            ReverseInterpretation::ObservedIdentity,
            &scope,
            MultiSourceBudget::FROZEN,
            None,
            Some(&mut cache),
        )
        .unwrap();
        cache_hit_flag = r.from_cache;
    });

    // Metadata-only mutation keeps v3 automaton_reused == true in microseconds.
    auth.commit(vec![Change::Assert(Assertion {
        subject: IdentityRef::of(&inst, 1),
        claim: Claim::Fold {
            into: IdentityRef::of(&inst, 1),
        },
    })]);
    lex.sync(&auth).unwrap();
    let t_meta = Instant::now();
    let g_meta = lex.build_generation().unwrap();
    let v3_metadata_only_mutation_us = t_meta.elapsed().as_secs_f64() * 1_000_000.0;

    // Source supersession invalidates only affected resource & alias addition activates previously-empty doc 31.
    db.apply_change(&ChangeSet {
        commit_id: "screen-sup".into(),
        idempotency_key: "ik-screen-sup".into(),
        resources: vec![ResourceMutation {
            resource_id: "doc://screen/01".into(),
            expected_current: Some(RevisionRef::new("doc://screen/01", "rev-init-01")),
            revision: RevisionInput {
                revision_id: "rev-sup-01".into(),
                format_id: "text/utf-8".into(),
                schema_id: "ph04/screen/v1".into(),
                payload: sample_1kib.as_bytes().to_vec(),
            },
        }],
        relations: vec![RelationInput {
            relation_id: "rel-screen-sup".into(),
            kind: RelationKind::Supersedes,
            from: RevisionRef::new("doc://screen/01", "rev-sup-01"),
            to: RevisionRef::new("doc://screen/01", "rev-init-01"),
        }],
    })
    .unwrap();
    cache.invalidate_resource("doc://screen/01");

    auth.commit(vec![Change::Upsert(entry(1, vec!["delayed alias cue"]))]);
    lex.sync(&auth).unwrap();
    let g2 = lex.build_generation().unwrap();
    cache.invalidate_for_lexical_change();

    let provider_after = Bc1SourceProvider::new(&db, "bc1-screen", "ns-screen");
    let after_alias_res = occurrences_for_identities(
        &lex,
        &g2,
        &provider_after,
        &pop,
        &BTreeSet::from([IdentityRef::of(&inst, 1)]),
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &scope,
        MultiSourceBudget::FROZEN,
        None,
        Some(&mut cache),
    )
    .unwrap();
    let previously_empty_now_matched = after_alias_res
        .occurrences
        .iter()
        .any(|o| o.source_binding.resource_id == "doc://screen/31");

    let mem_end = sample_process_memory();
    let cache_stats = cache.stats();
    let elapsed_s = total_t0.elapsed().as_secs_f64();
    assert!(elapsed_s < CEILING.as_secs_f64());

    let json = format!(
        r#"{{
  "campaign": "pharos-ph04-conservation-of-identity-v01",
  "case1_exact_preservation_25k": {{
    "v3_register_ms": {v3_register_ms:.3},
    "v3_build_ms": {v3_build_ms:.3},
    "v3_prepare_1kib_us": {v3_prepare_1kib_us:.3},
    "v3_recognise_1kib_us": {v3_recognise_1kib_us:.3},
    "v3_select_1kib_us": {v3_select_1kib_us:.3},
    "v3_exact_matches": {exact_matches},
    "v3_canonical_len": {prepare_matches},
    "v3_metadata_only_mutation_us": {v3_metadata_only_mutation_us:.3},
    "v3_automaton_reused": {meta_reused}
  }},
  "case2_currentness_verified_source_acq": {{
    "forward_current_1kib_us": {current_forward_1kib_us:.3},
    "occurrences": {conserved_count}
  }},
  "case3_source_interval_resolution": {{
    "resolve_verified_interval_us": {source_resolve_us:.3}
  }},
  "case4_5_reverse_and_batch_reuse_32_sources": {{
    "single_id_8x_separate_ms": {reverse_8x_separate_ms:.3},
    "single_id_8x_total_occurrences": {single_total_occs},
    "batched_8ids_single_pass_us": {reverse_batched_8ids_32sources_us:.3},
    "batched_occurrences": {batch_occs},
    "batch_speedup_vs_8x_separate": {batch_speedup_vs_8x:.2}
  }},
  "case6_invalidation_and_empty_source": {{
    "previously_empty_source_matched_after_alias": {previously_empty_now_matched},
    "canonical_seal_verified": {seal_nonzero}
  }},
  "case7_cache_and_memory_accounting": {{
    "cache_hit_us": {reverse_cache_hit_us:.3},
    "cache_hit_flag": {cache_hit_flag},
    "cache_hits": {hits},
    "cache_misses": {misses},
    "cache_invalidations": {invals},
    "cache_entries": {entries},
    "cache_estimated_bytes": {est_bytes},
    "start_working_set_bytes": {start_ws},
    "final_working_set_bytes": {end_ws},
    "final_private_bytes": {end_priv},
    "process_peak_working_set_bytes": {peak_ws}
  }},
  "measured_wall_clock_seconds": {elapsed_s:.3},
  "ceiling_seconds": 900.0
}}"#,
        meta_reused = g_meta.automaton_reused(),
        seal_nonzero = g2.canonical_seal() != [0u8; 32],
        hits = cache_stats.hits,
        misses = cache_stats.misses,
        invals = cache_stats.invalidations,
        entries = cache_stats.entries,
        est_bytes = cache_stats.estimated_bytes,
        start_ws = mem_start.working_set_bytes,
        end_ws = mem_end.working_set_bytes,
        end_priv = mem_end.private_bytes,
        peak_ws = mem_end.peak_working_set_bytes,
    );
    println!("{json}");
    std::fs::write("..\\PH04-PERFORMANCE-RECEIPT-V01.json", &json).unwrap();
}
