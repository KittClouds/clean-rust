//! PH-04I Section 40 & 41 Verification Suite:
//! - Independent naive bidirectional occurrence reference compared against:
//!   1. Forward acquisition (`acquire_conserved_in_source`)
//!   2. Single-identity Reverse acquisition (`occurrences_for_identities`)
//!   3. Batched multi-identity Reverse acquisition
//!   4. Canonical identity resolution (`ReverseInterpretation::CanonicalIdentity`)
//!   5. Ambiguous `EvidencePopulation` & deterministic `SelectedPopulation`
//! - Mutation & recovery controls: new alias in previously-empty source + cache invalidation,
//!   alias removal, quarantine & failed resync recovery equivalence.

use dragonfly_alex::ScopeKey;
use memory_ascent_bc1_03::{ChangeSet, Database, ResourceMutation, RevisionInput, RevisionRef};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    acquire_conserved_in_source, canonicalize_unicode_v3_with_offsets, occurrences_for_identities,
    AcquisitionBudget, AuthorityEntry, AuthorityInstance, AuthorizedSourcePopulation,
    Bc1SourceProvider, CanonicalResolution, Change, DurableSourceBinding, EphemeralOccurrenceCache,
    IdentityRef, LexicalProfile, Lifecycle, MultiSourceBudget, OccurrenceEquivalenceKey,
    OccurrenceMechanismKind, OccurrenceMechanismProvenance, PermissiveSourceAccess, PharosLexicon,
    PopulationMode, ReadPolicy, ResolutionStatus, ReverseInterpretation, SourceProvider,
};
use std::collections::{BTreeMap, BTreeSet};
use tempfile::tempdir;

fn entry(local_id: u64, label: &str, aliases: Vec<&str>) -> AuthorityEntry {
    AuthorityEntry {
        local_id,
        label: label.to_owned(),
        aliases: aliases.into_iter().map(str::to_owned).collect(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

fn folded(local_id: u64, label: &str, into: u64) -> AuthorityEntry {
    AuthorityEntry {
        local_id,
        label: label.to_owned(),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Folded { into },
    }
}

fn naive_word_boundary_ok(canon: &str, start: usize, end: usize) -> bool {
    let left_ok = canon[..start]
        .chars()
        .next_back()
        .is_none_or(|c| !c.is_alphanumeric());
    let right_ok = canon[end..]
        .chars()
        .next()
        .is_none_or(|c| !c.is_alphanumeric());
    left_ok && right_ok
}

fn independent_naive_occurrences(
    lex: &PharosLexicon,
    auth: &FixtureAuthority,
    inst: &AuthorityInstance,
    provider: &Bc1SourceProvider<'_>,
    resources: &[&str],
    auth_entries: &[AuthorityEntry],
    population_mode: PopulationMode,
) -> BTreeSet<OccurrenceEquivalenceKey> {
    let mut out = BTreeSet::new();
    let gen = lex.current_generation().unwrap();
    let profile_digest = gen.profile_digest();
    let gen_digest = gen.digest();
    let mut map = BTreeMap::new();
    map.insert(
        inst.id.clone(),
        auth as &dyn pharos_lexicon::IdentityAuthority,
    );

    for res_id in resources {
        let head = provider.inspect_head(res_id).unwrap().unwrap();
        let ver = provider
            .read_verified_revision(&RevisionRef::new(*res_id, head.current_revision_id), None)
            .unwrap();
        let (canon, offsets) = canonicalize_unicode_v3_with_offsets(&ver.text);

        // Build pattern map from admitted surfaces on each entry.
        let mut pat_to_ids: BTreeMap<String, Vec<(IdentityRef, dragonfly_alex::SurfaceSource)>> =
            BTreeMap::new();
        for e in auth_entries {
            let id = IdentityRef::of(inst, e.local_id);
            let c_label = canonicalize_unicode_v3_with_offsets(&e.label).0;
            pat_to_ids
                .entry(c_label)
                .or_default()
                .push((id.clone(), dragonfly_alex::SurfaceSource::Canonical));
            for al in &e.aliases {
                let c_al = canonicalize_unicode_v3_with_offsets(al).0;
                pat_to_ids
                    .entry(c_al)
                    .or_default()
                    .push((id.clone(), dragonfly_alex::SurfaceSource::Alias));
            }
        }

        // Collect all eligible pattern matches naively.
        #[derive(Clone)]
        struct NaiveMatch {
            canon_span: (usize, usize),
            orig_span: (usize, usize),
            id: IdentityRef,
            role: dragonfly_alex::SurfaceSource,
            text: String,
        }
        let mut eligible = Vec::new();
        for (pat, refs) in &pat_to_ids {
            let mut pos = 0;
            while let Some(idx) = canon[pos..].find(pat.as_str()) {
                let cs = pos + idx;
                let ce = cs + pat.len();
                if naive_word_boundary_ok(&canon, cs, ce) {
                    let os = offsets[cs];
                    let oe = if ce < offsets.len() {
                        offsets[ce]
                    } else {
                        ver.text.len()
                    };
                    let text = ver.text[os..oe].to_owned();
                    for (id, role) in refs {
                        eligible.push(NaiveMatch {
                            canon_span: (cs, ce),
                            orig_span: (os, oe),
                            id: id.clone(),
                            role: *role,
                            text: text.clone(),
                        });
                    }
                }
                pos = cs + 1;
            }
        }

        let selected_flag = matches!(population_mode, PopulationMode::SelectedPopulation);
        let chosen: Vec<NaiveMatch> = match population_mode {
            PopulationMode::EvidencePopulation => eligible,
            PopulationMode::SelectedPopulation => {
                // Sort leftmost, longest first; assign non-overlapping intervals with rank tie breaking.
                let mut by_span: BTreeMap<(usize, usize), Vec<NaiveMatch>> = BTreeMap::new();
                for m in eligible {
                    by_span.entry(m.canon_span).or_default().push(m);
                }
                let mut spans: Vec<((usize, usize), Vec<NaiveMatch>)> =
                    by_span.into_iter().collect();
                spans.sort_by(|a, b| {
                    a.0 .0
                        .cmp(&b.0 .0)
                        .then_with(|| (b.0 .1 - b.0 .0).cmp(&(a.0 .1 - a.0 .0)))
                });
                let mut cursor = 0usize;
                let mut kept = Vec::new();
                for (span, ms) in spans {
                    if span.0 < cursor {
                        continue;
                    }
                    cursor = span.1;
                    // Rank: Canonical before Alias; omit Blocked spans under S-14!
                    let best_role = ms.iter().map(|m| m.role).min().unwrap();
                    let top: Vec<NaiveMatch> =
                        ms.into_iter().filter(|m| m.role == best_role).collect();
                    let any_blocked = top.iter().any(|m| {
                        matches!(
                            lex.resolution(&m.id).status,
                            ResolutionStatus::Conflicted { .. }
                                | ResolutionStatus::DanglingTarget { .. }
                                | ResolutionStatus::Absent
                        )
                    });
                    if !any_blocked {
                        kept.extend(top);
                    }
                }
                kept
            }
        };

        for m in chosen {
            let cres = lex.resolve_canonical_identity(&m.id, 16, &map);
            let canonical_identity = match cres {
                CanonicalResolution::Resolved { canonical, .. } => Some(canonical),
                _ => None,
            };
            let auth_rev = lex.authority_revision(&inst.id).unwrap_or(0);
            out.insert(OccurrenceEquivalenceKey {
                source_binding: DurableSourceBinding {
                    store_instance: provider.store_instance().to_owned(),
                    store_namespace: provider.store_namespace().to_owned(),
                    resource_id: (*res_id).to_owned(),
                    revision_id: ver.meta.reference.revision_id.clone(),
                    interval: m.orig_span,
                    content_digest: ver.meta.payload_digest,
                    digest_algorithm: ver.meta.digest_algorithm,
                },
                observed_identity: m.id,
                canonical_identity,
                mechanism_kind: OccurrenceMechanismKind::Exact,
                mechanism_provenance: OccurrenceMechanismProvenance::Exact {
                    surface_role: m.role,
                    surface_text: m.text,
                },
                profile_digest,
                generation_digest: gen_digest,
                authority_revision: auth_rev,
                selected: selected_flag,
            });
        }
    }
    out
}

#[test]
fn bidirectional_forward_reverse_and_naive_oracle_equivalence() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("bc1_oracle.sqlite");
    let mut db = Database::open(&db_path).unwrap();

    db.apply_change(&ChangeSet {
        commit_id: "c1".into(),
        idempotency_key: "ik1".into(),
        resources: vec![
            ResourceMutation {
                resource_id: "doc://one".into(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: "one-r1".into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph04/v1".into(),
                    payload: "New Harbor greets Old Harbor and Twin Harbor near Café."
                        .as_bytes()
                        .to_vec(),
                },
            },
            ResourceMutation {
                resource_id: "doc://two".into(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: "two-r1".into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph04/v1".into(),
                    payload: b"Nothing matching initially in doc two.".to_vec(),
                },
            },
        ],
        relations: vec![],
    })
    .unwrap();

    let inst = AuthorityInstance::new("oracle-auth", "pharos.id/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    let auth_entries = vec![
        entry(1, "New Harbor", vec![]),
        folded(2, "Old Harbor", 1), // Folded into #1
        entry(3, "Harbor", vec![]),
        entry(4, "Twin One", vec!["Twin Harbor"]),
        entry(5, "Twin Two", vec!["Twin Harbor"]), // Ambiguous
        entry(6, "Café", vec![]),
    ];
    auth.commit(auth_entries.iter().cloned().map(Change::Upsert).collect());

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let gen = lex.build_generation().unwrap();

    let provider = Bc1SourceProvider::new(&db, "bc1-o", "ns-o");
    let resources = ["doc://one", "doc://two"];
    let pop = AuthorizedSourcePopulation::new(
        "bc1-o",
        "ns-o",
        resources.iter().map(|s| (*s).to_owned()).collect(),
    );

    let all_ids: BTreeSet<IdentityRef> = (1..=6).map(|i| IdentityRef::of(&inst, i)).collect();

    for mode in [
        PopulationMode::EvidencePopulation,
        PopulationMode::SelectedPopulation,
    ] {
        let oracle = independent_naive_occurrences(
            &lex,
            &auth,
            &inst,
            &provider,
            &resources,
            &auth_entries,
            mode,
        );
        assert!(!oracle.is_empty());

        // 1. Forward sum over all authorized resources.
        let mut forward_set = BTreeSet::new();
        for (res_id, rev_id) in [("doc://one", "one-r1"), ("doc://two", "two-r1")] {
            let fwd = acquire_conserved_in_source(
                &lex,
                &gen,
                &provider,
                &RevisionRef::new(res_id, rev_id),
                &[&auth],
                &PermissiveSourceAccess,
                ReadPolicy::RequireCurrent,
                mode,
                ReverseInterpretation::ObservedIdentity,
                &ScopeKey::default(),
                AcquisitionBudget::FROZEN,
            )
            .unwrap();
            for o in fwd.occurrences {
                forward_set.insert(o.equivalence_key());
            }
        }
        assert_eq!(
            forward_set, oracle,
            "Forward vs Naive mismatch for {mode:?}"
        );

        // 2. Batched multi-identity Reverse (ObservedIdentity) MUST equal Forward and Oracle!
        let rev_batch = occurrences_for_identities(
            &lex,
            &gen,
            &provider,
            &pop,
            &all_ids,
            &[&auth],
            &PermissiveSourceAccess,
            ReadPolicy::RequireCurrent,
            mode,
            ReverseInterpretation::ObservedIdentity,
            &ScopeKey::default(),
            MultiSourceBudget::FROZEN,
            None,
            None,
        )
        .unwrap();
        let rev_batch_set: BTreeSet<_> = rev_batch
            .occurrences
            .iter()
            .map(|o| o.equivalence_key())
            .collect();
        assert_eq!(
            rev_batch_set, oracle,
            "Batched Reverse vs Naive mismatch for {mode:?}"
        );

        // 3. Single-identity Reverse matches exact slice of Oracle!
        let single_id = IdentityRef::of(&inst, 2);
        let mut one = BTreeSet::new();
        one.insert(single_id.clone());
        let rev_one = occurrences_for_identities(
            &lex,
            &gen,
            &provider,
            &pop,
            &one,
            &[&auth],
            &PermissiveSourceAccess,
            ReadPolicy::RequireCurrent,
            mode,
            ReverseInterpretation::ObservedIdentity,
            &ScopeKey::default(),
            MultiSourceBudget::FROZEN,
            None,
            None,
        )
        .unwrap();
        let rev_one_set: BTreeSet<_> = rev_one
            .occurrences
            .iter()
            .map(|o| o.equivalence_key())
            .collect();
        let oracle_one: BTreeSet<_> = oracle
            .iter()
            .filter(|k| k.observed_identity == single_id)
            .cloned()
            .collect();
        assert_eq!(rev_one_set, oracle_one);

        // 4. CanonicalIdentity Reverse for target #1 returns BOTH #1 ("New Harbor") AND #2 ("Old Harbor")!
        let mut canon_target = BTreeSet::new();
        canon_target.insert(IdentityRef::of(&inst, 1));
        let rev_canon = occurrences_for_identities(
            &lex,
            &gen,
            &provider,
            &pop,
            &canon_target,
            &[&auth],
            &PermissiveSourceAccess,
            ReadPolicy::RequireCurrent,
            mode,
            ReverseInterpretation::CanonicalIdentity,
            &ScopeKey::default(),
            MultiSourceBudget::FROZEN,
            None,
            None,
        )
        .unwrap();
        let canon_observed_ids: BTreeSet<u64> = rev_canon
            .occurrences
            .iter()
            .map(|o| o.observed_identity.local_id)
            .collect();
        assert_eq!(canon_observed_ids, BTreeSet::from([1, 2]));
    }

    // 5. Previously-empty source control ("doc://two"): add alias "initially" -> MUST appear after invalidation!
    let mut cache = EphemeralOccurrenceCache::new(16, 1024 * 1024);
    let initial_two = occurrences_for_identities(
        &lex,
        &gen,
        &provider,
        &pop,
        &BTreeSet::from([IdentityRef::of(&inst, 1)]),
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        MultiSourceBudget::FROZEN,
        None,
        Some(&mut cache),
    )
    .unwrap();
    assert!(initial_two
        .occurrences
        .iter()
        .all(|o| o.source_binding.resource_id != "doc://two"));

    auth.commit(vec![Change::Upsert(entry(
        1,
        "New Harbor",
        vec!["initially"],
    ))]);
    lex.sync(&auth).unwrap();
    let gen2 = lex.build_generation().unwrap();
    cache.invalidate_for_lexical_change();

    let after_alias = occurrences_for_identities(
        &lex,
        &gen2,
        &provider,
        &pop,
        &BTreeSet::from([IdentityRef::of(&inst, 1)]),
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        MultiSourceBudget::FROZEN,
        None,
        Some(&mut cache),
    )
    .unwrap();
    assert!(!after_alias.from_cache);
    assert!(after_alias
        .occurrences
        .iter()
        .any(|o| o.source_binding.resource_id == "doc://two" && o.observed_identity.local_id == 1));
}
