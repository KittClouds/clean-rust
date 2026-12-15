//! Independent lexical reference (amendment section 9).
//!
//! The reference does not call the Aho automaton, the Chrysalis generation or the Pharos
//! recognition path. It admits each entry with `plan_entry`, finds every occurrence by naive
//! substring search over canonical text, and applies its own boundary and scope rules. It shares
//! with production only the canonicalizer and the admission function, both inherited and separately
//! qualified; the report states this.

use dragonfly_alex::{
    canonicalize_with_offsets, plan_entry, EntityKind, LexiconInput, ScopeKey, SurfaceSource,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AcquisitionBudget, AuthorityEntry, AuthorityInstance, Change, Eligibility, IdentityRef,
    LexicalProfile, Lifecycle, PharosLexicon, SourceBinding,
};
use std::collections::BTreeSet;

const NS: &str = "phoenix.registry.entity/v1";

type Tuple = (
    String,
    u64,
    usize,
    usize,
    usize,
    usize,
    SurfaceSource,
    Eligibility,
);

fn inst(id: &str) -> AuthorityInstance {
    AuthorityInstance::new(id, NS).unwrap()
}

fn e(local_id: u64, label: &str, kind: Option<EntityKind>, scope: ScopeKey) -> AuthorityEntry {
    AuthorityEntry {
        local_id,
        label: label.to_owned(),
        aliases: Vec::new(),
        kind,
        scope,
        lifecycle: Lifecycle::Live,
    }
}

fn world(w: &str) -> ScopeKey {
    ScopeKey {
        world_id: Some(w.to_owned()),
        ..ScopeKey::default()
    }
}

/// The reference's own scope rule: an entry field of `Some(v)` requires the request field to be
/// `Some(v)`; `None` matches anything.
fn reference_scope_ok(entry: &ScopeKey, request: &ScopeKey) -> bool {
    let f = |e: &Option<String>, r: &Option<String>| e.is_none() || e == r;
    f(&entry.world_id, &request.world_id)
        && f(&entry.narrative_id, &request.narrative_id)
        && f(&entry.folder_id, &request.folder_id)
        && f(&entry.folder_path, &request.folder_path)
}

/// The reference's own boundary rule for the v2 profile: neighbours must not be ASCII alphanumeric.
fn reference_boundary_ok(canonical: &[u8], start: usize, end: usize) -> bool {
    let bad = |b: Option<&u8>| b.is_some_and(|x| x.is_ascii_alphanumeric());
    !bad(start.checked_sub(1).and_then(|i| canonical.get(i))) && !bad(canonical.get(end))
}

/// All occurrences of `pattern` in `haystack`, by naive search.
fn occurrences(haystack: &[u8], pattern: &[u8]) -> Vec<usize> {
    if pattern.is_empty() || pattern.len() > haystack.len() {
        return Vec::new();
    }
    (0..=haystack.len() - pattern.len())
        .filter(|&i| &haystack[i..i + pattern.len()] == pattern)
        .collect()
}

/// Reference evidence: one tuple per (occurrence, identity association).
fn reference(entries: &[LexiconInput], text: &str, request: &ScopeKey) -> (usize, BTreeSet<Tuple>) {
    let (canonical, offsets) = canonicalize_with_offsets(text);
    let bytes = canonical.as_bytes();

    let mut pairs: Vec<(Vec<u8>, String, ScopeKey, SurfaceSource)> = Vec::new();
    for input in entries {
        let (planned, _) = plan_entry(input);
        for p in planned {
            pairs.push((
                p.pattern,
                input.entity_id.clone(),
                input.scope.clone(),
                p.source,
            ));
        }
    }

    let mut out = BTreeSet::new();
    let mut occurrence_count = 0usize;
    // Each surface pattern is one literal: count its occurrences once, however many identities share it.
    let unique_patterns: BTreeSet<Vec<u8>> = pairs.iter().map(|p| p.0.clone()).collect();
    for pattern in &unique_patterns {
        for start in occurrences(bytes, pattern) {
            occurrence_count += 1;
            let end = start + pattern.len();
            let boundary = reference_boundary_ok(bytes, start, end);
            let source_start = offsets[start];
            let source_end = offsets[end];
            for (p, entity_id, scope, source) in &pairs {
                if p != pattern {
                    continue;
                }
                let eligibility = if !boundary {
                    Eligibility::BoundaryExcluded
                } else if !reference_scope_ok(scope, request) {
                    Eligibility::ScopeExcluded
                } else {
                    Eligibility::Eligible
                };
                out.insert((
                    entity_id.clone(),
                    0,
                    start,
                    end,
                    source_start,
                    source_end,
                    *source,
                    eligibility,
                ));
            }
        }
    }
    (occurrence_count, out)
}

/// Production evidence in the same tuple shape.
fn production(lex: &PharosLexicon, text: &str, request: &ScopeKey) -> (usize, BTreeSet<Tuple>) {
    let ev = lex
        .acquire(
            text,
            request,
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let mut out = BTreeSet::new();
    for c in &ev.candidates {
        out.insert((
            c.identity.store_key(),
            0,
            c.canonical_span.0,
            c.canonical_span.1,
            c.source_span.0,
            c.source_span.1,
            c.role,
            c.eligibility,
        ));
    }
    (ev.occurrences, out)
}

fn fixture() -> (PharosLexicon, Vec<LexiconInput>) {
    let registry = inst("registry-a");
    let coordinator = inst("coordinator-b");
    let entries_a = vec![
        e(1, "Rome", Some(EntityKind::Location), ScopeKey::default()),
        e(2, "New Rome", Some(EntityKind::Location), world("w1")),
        e(
            3,
            "Harbor\u{2019}s Light",
            Some(EntityKind::Concept),
            ScopeKey::default(),
        ),
        e(
            4,
            "RFC 9110 HTTP Semantics",
            Some(EntityKind::Concept),
            ScopeKey::default(),
        ),
        e(
            5,
            "Jean-Luc Picard",
            Some(EntityKind::Character),
            ScopeKey::default(),
        ),
        e(
            6,
            "Curie Lab Institute Archive",
            Some(EntityKind::Organization),
            ScopeKey::default(),
        ),
        e(
            7,
            "Beacon",
            Some(EntityKind::Organization),
            ScopeKey::default(),
        ),
        e(8, "Mount Olympus Observatory", None, world("astro")),
    ];
    let entries_b = vec![
        e(
            7,
            "Harbor Beacon",
            Some(EntityKind::Location),
            ScopeKey::default(),
        ),
        e(
            9,
            "Harbor's Light",
            Some(EntityKind::Concept),
            ScopeKey::default(),
        ),
    ];

    let mut a = FixtureAuthority::new(registry.clone());
    a.commit(
        entries_a
            .iter()
            .map(|x| Change::Upsert(x.clone()))
            .collect(),
    );
    let mut b = FixtureAuthority::new(coordinator.clone());
    b.commit(
        entries_b
            .iter()
            .map(|x| Change::Upsert(x.clone()))
            .collect(),
    );

    let mut lex = PharosLexicon::new(LexicalProfile::v2()).unwrap();
    lex.register(&a).unwrap();
    lex.register(&b).unwrap();
    lex.build_generation().unwrap();

    let mut inputs = Vec::new();
    for (inst_ref, list) in [(&registry, &entries_a), (&coordinator, &entries_b)] {
        for x in list {
            inputs.push(LexiconInput {
                entity_id: IdentityRef::of(inst_ref, x.local_id).store_key(),
                label: x.label.clone(),
                aliases: x.aliases.clone(),
                kind: x.kind,
                scope: x.scope.clone(),
            });
        }
    }
    (lex, inputs)
}

#[test]
fn production_matches_the_independent_reference_on_every_fixture_text() {
    let (lex, inputs) = fixture();
    let texts = [
        "New Rome fell to the harbor\u{2019}s light, while Rome\u{2019}s walls held.",
        "See RFC 9110 HTTP Semantics; Jean-Luc Picard's log at Beacon and Harbor Beacon.",
        "Caf\u{e9} Rome opened near Curie Lab Institute Archive.",
        "Romeo met Jean Luc Picard, and the harbor's light and Harbor's Light shone.",
        "Mount Olympus Observatory and Beacon.",
    ];
    let requests = [
        ScopeKey::default(),
        world("w1"),
        world("astro"),
        world("w2"),
    ];
    for text in texts {
        for request in &requests {
            let (ref_occ, ref_set) = reference(&inputs, text, request);
            let (prod_occ, prod_set) = production(&lex, text, request);
            assert_eq!(
                prod_occ, ref_occ,
                "occurrence count for {text:?} / {request:?}"
            );
            assert_eq!(
                prod_set, ref_set,
                "candidate tuples for {text:?} / {request:?}"
            );
        }
    }
}

#[test]
fn the_reference_itself_is_not_vacuous() {
    let (_lex, inputs) = fixture();
    let (occ, set) = reference(&inputs, "New Rome fell", &ScopeKey::default());
    assert_eq!(occ, 2, "two literal occurrences: New Rome and Rome");
    assert!(set.iter().any(|t| t.7 == Eligibility::Eligible));
}

#[test]
fn reference_and_production_disagree_on_nothing_for_scope_exclusion() {
    let (lex, inputs) = fixture();
    let text = "Mount Olympus Observatory";
    let (_, ref_set) = reference(&inputs, text, &world("w2"));
    let (_, prod_set) = production(&lex, text, &world("w2"));
    assert!(ref_set.iter().any(|t| t.7 == Eligibility::ScopeExcluded));
    assert_eq!(prod_set, ref_set);
}
