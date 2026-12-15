//! PH-04B / PH-04D / PH-04E / PH-04I Verification Suite:
//! - Refined identity lifecycle states (Live, Folded, Withdrawn, Conflicted, Dangling, Missing, Unknown)
//! - Bounded multi-step merge chains, cycle detection, and non-resurrection when merge targets withdraw
//! - Pre-read & mid-flight permission checks, hidden-identity non-interference with S-14/budgets/ties
//! - Authority unavailability fail-closed, cache access-context isolation, and positive Three Eyes recruitment

use dragonfly_alex::ScopeKey;
use dragonfly_lev::{Policy, Radius};
use dragonfly_lev_chrysalis::Limits as ApproxLimits;
use dragonfly_nfa::{CompileLimits, Pattern};
use memory_ascent_bc1_03::{ChangeSet, Database, ResourceMutation, RevisionInput, RevisionRef};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    acquire_conserved_in_source, acquire_conserved_three_eyes_in_source,
    occurrences_for_identities, AcquisitionBudget, Assertion, AuthorityEntry, AuthorityInstance,
    Bc1SourceProvider, CanonicalResolution, Change, Claim, CompoundWitnessKind, ConservationError,
    ControlledAccessContext, CooperationPolicy, DanglingReason, DimensionCurrency,
    EphemeralOccurrenceCache, ExactToStructuralPolicy, IdentityAuthority, IdentityLifecycleState,
    IdentityRef, LexicalProfile, Lifecycle, MultiSourceBudget, PermissionCheckStage,
    PermissiveSourceAccess, PharosLexicon, PopulationMode, ReadPolicy, ReverseInterpretation,
    SourceProvider, StructuralRuleSpec, StructuralToApproxPolicy, StructuralVocabulary,
    UnknownLifecycleReason,
};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;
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

fn provision_bc1(docs: &[(&str, &str, &str)]) -> (tempfile::TempDir, Database) {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("bc1_conservation.sqlite");
    let mut db = Database::open(&db_path).unwrap();
    let resources = docs
        .iter()
        .map(|(res_id, rev_id, text)| ResourceMutation {
            resource_id: (*res_id).to_owned(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: (*rev_id).to_owned(),
                format_id: "text/utf-8".into(),
                schema_id: "ph04/test/v1".into(),
                payload: text.as_bytes().to_vec(),
            },
        })
        .collect();
    db.apply_change(&ChangeSet {
        commit_id: "c-init".into(),
        idempotency_key: "ik-init".into(),
        resources,
        relations: vec![],
    })
    .unwrap();
    (dir, db)
}

#[test]
fn identity_lifecycle_distinguishes_withdrawn_missing_unknown_without_tombstones() {
    let inst_explicit = AuthorityInstance::new("auth-explicit", "pharos.id/v1").unwrap();
    let inst_omission = AuthorityInstance::new("auth-omission", "pharos.id/v1").unwrap();
    let mut explicit = FixtureAuthority::with_explicit_withdrawals(inst_explicit.clone());
    let mut omission = FixtureAuthority::new(inst_omission.clone());

    explicit.commit(vec![
        Change::Upsert(entry(1, "Alpha", vec![])),
        Change::Upsert(entry(2, "Beta", vec![])),
    ]);
    explicit.commit(vec![Change::Withdraw(2)]);

    omission.commit(vec![
        Change::Upsert(entry(1, "Gamma", vec![])),
        Change::Upsert(entry(2, "Delta", vec![])),
    ]);
    omission.commit(vec![Change::Withdraw(2)]);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&explicit).unwrap();
    lex.register(&omission).unwrap();

    // Explicit withdrawals distinguishes Live, Withdrawn, and genuinely never-present Missing.
    assert_eq!(
        lex.inspect_identity_lifecycle(&IdentityRef::of(&inst_explicit, 1), Some(&explicit), None),
        IdentityLifecycleState::Live
    );
    assert!(matches!(
        lex.inspect_identity_lifecycle(&IdentityRef::of(&inst_explicit, 2), Some(&explicit), None),
        IdentityLifecycleState::Withdrawn { .. }
    ));
    assert_eq!(
        lex.inspect_identity_lifecycle(
            &IdentityRef::of(&inst_explicit, 999),
            Some(&explicit),
            None
        ),
        IdentityLifecycleState::Missing
    );

    // Omission-only authority CANNOT distinguish withdrawal from never-existed (no synthetic tombstone).
    assert_eq!(
        lex.inspect_identity_lifecycle(&IdentityRef::of(&inst_omission, 2), Some(&omission), None),
        IdentityLifecycleState::Unknown(
            UnknownLifecycleReason::OmissionCannotDistinguishWithdrawal
        )
    );
    assert_eq!(
        lex.inspect_identity_lifecycle(
            &IdentityRef::of(&inst_omission, 999),
            Some(&omission),
            None
        ),
        IdentityLifecycleState::Unknown(
            UnknownLifecycleReason::OmissionCannotDistinguishWithdrawal
        )
    );

    // Unavailable authority reports Unavailable rather than Missing/Withdrawn.
    explicit.set_unavailable(Some("network partition"));
    assert!(matches!(
        lex.inspect_identity_lifecycle(&IdentityRef::of(&inst_explicit, 2), Some(&explicit), None),
        IdentityLifecycleState::Unknown(UnknownLifecycleReason::AuthorityUnavailable(_))
    ));
}

#[test]
fn merge_chains_cycles_conflicts_and_non_resurrection_on_target_withdrawal() {
    let inst_a = AuthorityInstance::new("auth-a", "pharos.id/v1").unwrap();
    let inst_b = AuthorityInstance::new("auth-b", "pharos.id/v1").unwrap();
    let mut a = FixtureAuthority::with_explicit_withdrawals(inst_a.clone());
    let mut b = FixtureAuthority::with_explicit_withdrawals(inst_b.clone());

    // Chain: 3 -> 2 -> 1 (Live); Cycle: 10 -> 11 -> 10; Self-cycle: 12 -> 12.
    // Conflict: 20 has governed claim from b -> 1 AND a claims Live.
    // Ungoverned assertion: b claims about unregistered/ungoverned subject -> refused at sync!
    a.commit(vec![
        Change::Upsert(entry(1, "Root Target", vec![])),
        Change::Upsert(folded(2, "Middle Node", 1)),
        Change::Upsert(folded(3, "Leaf Node", 2)),
        Change::Upsert(folded(10, "Cycle One", 11)),
        Change::Upsert(folded(11, "Cycle Two", 10)),
        Change::Upsert(folded(12, "Self Cycle", 12)),
        Change::Upsert(entry(20, "Contested Node", vec![])),
        Change::Upsert(folded(30, "Dangling Missing", 999)),
    ]);
    b.commit(vec![
        Change::Govern(vec!["auth-a".into()]),
        Change::Upsert(entry(1, "B Root", vec![])), // Same local_id=1 in auth-b stays distinct!
        Change::Assert(Assertion {
            subject: IdentityRef::of(&inst_a, 20),
            claim: Claim::Fold {
                into: IdentityRef::of(&inst_a, 1),
            },
        }),
    ]);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&a).unwrap();
    lex.register(&b).unwrap();
    let _g1 = lex.build_generation().unwrap();

    let mut map: BTreeMap<String, &dyn IdentityAuthority> = BTreeMap::new();
    map.insert("auth-a".into(), &a);
    map.insert("auth-b".into(), &b);

    // Multi-step chain resolves cleanly with hop provenance.
    let res_chain = lex.resolve_canonical_identity(&IdentityRef::of(&inst_a, 3), 8, &map);
    assert_eq!(
        res_chain,
        CanonicalResolution::Resolved {
            original: IdentityRef::of(&inst_a, 3),
            canonical: IdentityRef::of(&inst_a, 1),
            hops: vec![
                pharos_lexicon::CanonicalHop {
                    identity: IdentityRef::of(&inst_a, 2),
                    via_authority: "auth-a".into(),
                    authority_revision: 1,
                },
                pharos_lexicon::CanonicalHop {
                    identity: IdentityRef::of(&inst_a, 1),
                    via_authority: "auth-a".into(),
                    authority_revision: 1,
                },
            ],
        }
    );

    // Hop limit enforcement prevents unbounded traversal.
    let res_hop_cap = lex.resolve_canonical_identity(&IdentityRef::of(&inst_a, 3), 1, &map);
    assert!(matches!(
        res_hop_cap,
        CanonicalResolution::Blocked {
            state: IdentityLifecycleState::Dangling {
                reason: DanglingReason::HopLimitExceeded { max_hops: 1 },
                ..
            },
            ..
        }
    ));

    // Cycle detection (both mutual cycle and self-loop).
    assert!(matches!(
        lex.resolve_canonical_identity(&IdentityRef::of(&inst_a, 10), 8, &map),
        CanonicalResolution::Blocked {
            state: IdentityLifecycleState::Dangling {
                reason: DanglingReason::CycleDetected,
                ..
            },
            ..
        }
    ));
    assert!(matches!(
        lex.resolve_canonical_identity(&IdentityRef::of(&inst_a, 12), 8, &map),
        CanonicalResolution::Blocked {
            state: IdentityLifecycleState::Dangling {
                reason: DanglingReason::CycleDetected,
                ..
            },
            ..
        }
    ));

    // Conflict stays Ambiguous (no insertion-order tie breaking).
    assert!(matches!(
        lex.resolve_canonical_identity(&IdentityRef::of(&inst_a, 20), 8, &map),
        CanonicalResolution::Ambiguous { own_live: true, .. }
    ));

    // Cross-authority identical local_id (#1) resolves only to its own authority.
    assert_eq!(
        lex.resolve_canonical_identity(&IdentityRef::of(&inst_b, 1), 8, &map),
        CanonicalResolution::Resolved {
            original: IdentityRef::of(&inst_b, 1),
            canonical: IdentityRef::of(&inst_b, 1),
            hops: vec![],
        }
    );

    // Withdraw final target #1 in auth-a: #3 and #2 MUST NOT resurrect #3/#2; they become Dangling(TargetWithdrawn)!
    a.commit(vec![Change::Withdraw(1)]);
    lex.sync(&a).unwrap();
    let _g2 = lex.build_generation().unwrap();
    let mut map2: BTreeMap<String, &dyn IdentityAuthority> = BTreeMap::new();
    map2.insert("auth-a".into(), &a);
    map2.insert("auth-b".into(), &b);

    let after_withdraw = lex.resolve_canonical_identity(&IdentityRef::of(&inst_a, 3), 8, &map2);
    assert!(matches!(
        after_withdraw,
        CanonicalResolution::Blocked {
            state: IdentityLifecycleState::Dangling {
                reason: DanglingReason::TargetWithdrawn,
                ..
            },
            ..
        }
    ));
}

struct ReadCounterProvider<'a> {
    inner: Bc1SourceProvider<'a>,
    read_calls: std::cell::Cell<usize>,
}

impl SourceProvider for ReadCounterProvider<'_> {
    fn store_instance(&self) -> &str {
        self.inner.store_instance()
    }
    fn store_namespace(&self) -> &str {
        self.inner.store_namespace()
    }
    fn inspect_head(
        &self,
        resource_id: &str,
    ) -> Result<Option<pharos_lexicon::ResourceHead>, pharos_lexicon::SourceProviderError> {
        self.inner.inspect_head(resource_id)
    }
    fn revision_metadata(
        &self,
        reference: &RevisionRef,
    ) -> Result<pharos_lexicon::SourceRevisionMeta, pharos_lexicon::SourceProviderError> {
        self.inner.revision_metadata(reference)
    }
    fn read_verified_revision(
        &self,
        reference: &RevisionRef,
        expected: Option<(pharos_lexicon::DigestAlgorithm, [u8; 32])>,
    ) -> Result<pharos_lexicon::VerifiedSourceRevision, pharos_lexicon::SourceProviderError> {
        self.read_calls.set(self.read_calls.get() + 1);
        self.inner.read_verified_revision(reference, expected)
    }
    fn resolve_verified_interval(
        &self,
        binding: &pharos_lexicon::DurableSourceBinding,
    ) -> Result<String, pharos_lexicon::SourceProviderError> {
        self.inner.resolve_verified_interval(binding)
    }
    fn supersedes(
        &self,
        reference: &RevisionRef,
    ) -> Result<Vec<RevisionRef>, pharos_lexicon::SourceProviderError> {
        self.inner.supersedes(reference)
    }
    fn superseded_by(
        &self,
        reference: &RevisionRef,
    ) -> Result<Vec<RevisionRef>, pharos_lexicon::SourceProviderError> {
        self.inner.superseded_by(reference)
    }
}

#[test]
fn permission_before_read_stage_revocation_and_hidden_candidate_non_interference() {
    let inst = AuthorityInstance::new("perm-auth", "pharos.id/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    // Hidden longer entity "Secret Harbor" (#1) overlaps visible "Harbor" (#2).
    // Hidden entity "Secret Vault" (#5) matches twice without visible identities.
    // Neither hidden identity MAY:
    //   - suppress shorter visible "Harbor" under S-14,
    //   - consume public literal_occurrences budget (budget=2),
    //   - appear in candidate counts.
    // Also hidden canonical #3 ("Twin") MUST NOT block visible alias #4 ("Twin") or win.
    auth.commit(vec![
        Change::Upsert(entry(1, "Secret Harbor", vec![])),
        Change::Upsert(entry(2, "Harbor", vec![])),
        Change::Upsert(entry(3, "Twin", vec![])),
        Change::Upsert(entry(4, "Visible Twin", vec!["Twin"])),
        Change::Upsert(entry(5, "Secret Vault", vec![])),
    ]);
    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let g1 = lex.build_generation().unwrap();

    let (_dir, db) = provision_bc1(&[
        (
            "doc://denied",
            "denied-r1",
            "Secret Harbor contains Secret Vault",
        ),
        (
            "doc://public",
            "public-r1",
            "Secret Vault and Secret Vault and Secret Harbor and Twin.",
        ),
    ]);
    let provider = ReadCounterProvider {
        inner: Bc1SourceProvider::new(&db, "bc1-test", "ns-main"),
        read_calls: std::cell::Cell::new(0),
    };

    let mut ctx = ControlledAccessContext::new("analyst-low");
    ctx.denied_resources.insert("doc://denied".into());
    ctx.hidden_identities.insert(IdentityRef::of(&inst, 1));
    ctx.hidden_identities.insert(IdentityRef::of(&inst, 3));
    ctx.hidden_identities.insert(IdentityRef::of(&inst, 5));

    // 1. Denied source NEVER reads bytes from BC1!
    let err_denied = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider,
        &RevisionRef::new("doc://denied", "denied-r1"),
        &[&auth],
        &ctx,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        AcquisitionBudget::FROZEN,
    )
    .unwrap_err();
    assert!(matches!(
        err_denied,
        ConservationError::PermissionDenied {
            stage: PermissionCheckStage::BeforeRead,
            ..
        }
    ));
    assert_eq!(provider.read_calls.get(), 0);

    // 2. Hidden "Secret Harbor" appears twice before visible "Harbor" with max_literal_occurrences=2!
    // Under PH-04 pre-budget filtering, hidden hits MUST NOT exhaust the visible budget or suppress "Harbor",
    // and visible "Twin" (#4) MUST be uniquely selected because hidden #3 is excluded.
    let tight_budget = AcquisitionBudget {
        max_source_bytes: 65_536,
        max_literal_occurrences: 2,
        max_candidates: 8,
    };
    let res = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider,
        &RevisionRef::new("doc://public", "public-r1"),
        &[&auth],
        &ctx,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        tight_budget,
    )
    .unwrap();
    assert!(res.complete);
    assert_eq!(res.visible_literal_occurrences, 2); // Only "Harbor" (#2) and "Twin" (#4)!
    let observed: Vec<u64> = res
        .occurrences
        .iter()
        .map(|o| o.observed_identity.local_id)
        .collect();
    assert_eq!(observed, vec![2, 4]);

    // 3. Stage-specific revocations during acquisition & before return fail closed!
    for stage in [
        PermissionCheckStage::DuringAcquisition,
        PermissionCheckStage::BeforeReturn,
    ] {
        let mut rev_ctx = ControlledAccessContext::new("revoking");
        rev_ctx.revoke_at_stage = Some((stage, "doc://public".into(), "session revoked".into()));
        let err = acquire_conserved_in_source(
            &lex,
            &g1,
            &provider,
            &RevisionRef::new("doc://public", "public-r1"),
            &[&auth],
            &rev_ctx,
            ReadPolicy::AllowHistorical,
            PopulationMode::SelectedPopulation,
            ReverseInterpretation::ObservedIdentity,
            &ScopeKey::default(),
            AcquisitionBudget::FROZEN,
        )
        .unwrap_err();
        assert!(matches!(
            err,
            ConservationError::PermissionDenied { stage: s, .. } if s == stage
        ));
    }

    // 4. Historical read under AllowHistorical STILL refuses denied permission!
    let mut mut_ctx = ctx.clone();
    mut_ctx.denied_resources.insert("doc://public".into());
    let err_hist_denied = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider,
        &RevisionRef::new("doc://public", "public-r1"),
        &[&auth],
        &mut_ctx,
        ReadPolicy::AllowHistorical,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        AcquisitionBudget::FROZEN,
    )
    .unwrap_err();
    assert!(matches!(
        err_hist_denied,
        ConservationError::PermissionDenied { .. }
    ));

    // 5. Unavailable external authority fails closed under RequireCurrent.
    auth.set_unavailable(Some("offline"));
    let err_unavail = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider,
        &RevisionRef::new("doc://public", "public-r1"),
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        AcquisitionBudget::FROZEN,
    )
    .unwrap_err();
    match err_unavail {
        ConservationError::NotCurrent(report) => {
            assert!(matches!(
                report.identity,
                DimensionCurrency::Unavailable { .. }
            ));
        }
        other => panic!("expected NotCurrent(Unavailable), got {other:?}"),
    }
    auth.set_unavailable(None);

    // 6. Cache isolation across SourceAccessContext instances.
    let pop = pharos_lexicon::AuthorizedSourcePopulation::new(
        "bc1-test",
        "ns-main",
        vec!["doc://public".into()],
    );
    let mut cache = EphemeralOccurrenceCache::new(8, 1024 * 1024);
    let mut ids = BTreeSet::new();
    ids.insert(IdentityRef::of(&inst, 1));
    ids.insert(IdentityRef::of(&inst, 2));

    let r_low = occurrences_for_identities(
        &lex,
        &g1,
        &provider,
        &pop,
        &ids,
        &[&auth],
        &ctx,
        ReadPolicy::RequireCurrent,
        PopulationMode::EvidencePopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        MultiSourceBudget::FROZEN,
        None,
        Some(&mut cache),
    )
    .unwrap();
    assert!(!r_low.from_cache);
    // Notice Secret Harbor (#1) was NOT returned for low-clearance context!
    assert!(r_low
        .occurrences
        .iter()
        .all(|o| o.observed_identity.local_id == 2));

    let r_full = occurrences_for_identities(
        &lex,
        &g1,
        &provider,
        &pop,
        &ids,
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::EvidencePopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        MultiSourceBudget::FROZEN,
        None,
        Some(&mut cache),
    )
    .unwrap();
    assert!(!r_full.from_cache); // Different access_context_digest MUST NOT reuse r_low cache entry!
    assert!(r_full
        .occurrences
        .iter()
        .any(|o| o.observed_identity.local_id == 1));
}

#[test]
fn three_eyes_conservation_and_positive_structural_to_approximate_recruitment() {
    let inst = AuthorityInstance::new("three-eyes-auth", "pharos.id/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    auth.commit(vec![
        Change::Upsert(entry(1, "Harbor", vec![])),
        Change::Upsert(entry(2, "calm", vec![])),
        Change::Upsert(entry(3, "palm", vec![])), // Tied distance=1 to "balm"
        Change::Upsert(entry(4, "Secret Harbor", vec![])),
    ]);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let mut vocab = StructuralVocabulary::new();
    let t_said = vocab.define("said", 0);
    lex.set_structural_rules(
        Arc::new(vocab),
        vec![StructuralRuleSpec {
            id: 7,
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
    let g1 = lex.build_generation().unwrap();

    let (_dir, db) = provision_bc1(&[
        (
            "doc://positive",
            "pos-r1",
            "Secret Harbor; balm said wait near calm.",
        ),
        ("doc://empty-cue", "empty-r1", "Secret Harbor near Harbor."),
    ]);
    let provider = Bc1SourceProvider::new(&db, "bc1-3e", "ns-3e");

    let mut ctx = ControlledAccessContext::new("3e-reader");
    ctx.hidden_identities.insert(IdentityRef::of(&inst, 4)); // Secret Harbor hidden!

    let policy = CooperationPolicy {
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

    // Positive structural-to-approximate recruitment ("balm said" -> captures "balm" -> ties "calm" & "palm").
    let (curr, res_pos) = acquire_conserved_three_eyes_in_source(
        &lex,
        &g1,
        &provider,
        &RevisionRef::new("doc://positive", "pos-r1"),
        &[&auth],
        &ctx,
        ReadPolicy::RequireCurrent,
        &policy,
        &ScopeKey::default(),
    )
    .unwrap();
    assert!(curr.all_current());
    assert!(res_pos
        .compound
        .iter()
        .any(|w| w.kind == CompoundWitnessKind::StructureGuidedApproximate));
    assert_eq!(res_pos.approximate.len(), 1);
    assert_eq!(res_pos.approximate[0].candidates.len(), 2); // Ties "calm" & "palm" preserved!
                                                            // Hidden identity #4 never appears in exact candidates!
    assert!(res_pos
        .exact
        .unwrap()
        .candidates
        .iter()
        .all(|c| c.identity.local_id != 4));

    // Negative mandatory-anchor skip cleanly distinguishes SkippedByPolicy from executed empty!
    let (_curr2, res_skip) = acquire_conserved_three_eyes_in_source(
        &lex,
        &g1,
        &provider,
        &RevisionRef::new("doc://empty-cue", "empty-r1"),
        &[&auth],
        &ctx,
        ReadPolicy::RequireCurrent,
        &policy,
        &ScopeKey::default(),
    )
    .unwrap();
    assert!(res_skip.structural.is_none());
    assert!(matches!(
        res_skip.receipt.unwrap().structural,
        pharos_lexicon::MechanismDecision::SkippedByPolicy { .. }
    ));
}
