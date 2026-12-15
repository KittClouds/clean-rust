//! Differential checks of the predicates refactored for the Chrysalis Pulse campaign
//! (LEXICON-CHRYSALIS-PULSE-V01, PU-06) against the expressions they replaced.
//!
//! The reference functions below restate the pre-campaign expressions from the production
//! code at commit f0009cca. Test-only: compiled under `cfg(test)`, so no release or
//! experiment binary contains them.

use crate::core::{resolve_options, CompactionRule, COMPACT_MIN_BYTES};
use crate::types::FstConfigOptions;

/// Pre-campaign compaction gate from set/arena.rs and map/arena.rs at f0009cca:
/// `if data.len() < COMPACT_MIN_BYTES || dead.saturating_mul(2) <= data.len() || referenced > ARENA_LIMIT { return false }`.
/// This restates the first two clauses. The third clause (`referenced > ARENA_LIMIT`) was not
/// changed by the refactor and is not part of the predicate under test.
fn old_compact_due(len: usize, dead: usize) -> bool {
    !(len < COMPACT_MIN_BYTES || dead.saturating_mul(2) <= len)
}

/// Pre-campaign additions trigger from core.rs: `live >= self.policy.adds_count`.
fn old_adds_due(live: usize, adds_count: usize) -> bool {
    live >= adds_count
}

#[test]
fn production_compaction_rule_matches_pre_campaign_gate_on_grid() {
    // Every (len, dead) pair up to 9,000 bytes, with dead running past len, so the 4096-byte
    // floor, the strict-majority boundary and the over-full case are all covered exhaustively.
    for len in 0..=9_000usize {
        for dead in 0..=len + 2 {
            assert_eq!(
                CompactionRule::PRODUCTION.is_due(len, dead),
                old_compact_due(len, dead),
                "compaction predicate differs at len {len}, dead {dead}"
            );
        }
    }
}

#[test]
fn production_compaction_rule_matches_pre_campaign_gate_at_extremes() {
    let cases = [
        (0, 0),
        (4095, 4095),
        (4096, 2048),
        (4096, 2049),
        (5000, usize::MAX),
        (usize::MAX, 0),
        (usize::MAX, usize::MAX / 2),
        (usize::MAX, usize::MAX / 2 + 1),
        (usize::MAX / 2 + 1, usize::MAX / 2 + 1),
        (usize::MAX, usize::MAX),
    ];
    for (len, dead) in cases {
        assert_eq!(
            CompactionRule::PRODUCTION.is_due(len, dead),
            old_compact_due(len, dead),
            "compaction predicate differs at len {len}, dead {dead}"
        );
    }
}

#[test]
fn default_options_resolve_to_production_compaction() {
    let (policy, _, _) = resolve_options(None).unwrap();
    assert_eq!(policy.compaction, CompactionRule::PRODUCTION);
    let (policy, _, _) = resolve_options(Some(FstConfigOptions::default())).unwrap();
    assert_eq!(policy.compaction, CompactionRule::PRODUCTION);
}

#[test]
fn fixed_adds_threshold_matches_pre_campaign_trigger() {
    for adds in [1usize, 2, 10, 2_500, 10_000] {
        let options = FstConfigOptions::new().with_rebuild_adds_count(adds);
        let (policy, _, _) = resolve_options(Some(options)).unwrap();
        // The threshold must not depend on the persisted key count when no pulse policy is set.
        for persisted in [0usize, 1, 10, 1_000, 1_000_000, usize::MAX] {
            let threshold = policy.adds_threshold(persisted);
            assert_eq!(threshold, adds, "threshold moved with persisted = {persisted}");
            for live in 0..=adds + 2 {
                assert_eq!(
                    live >= threshold,
                    old_adds_due(live, adds),
                    "adds trigger differs at live {live}, adds {adds}, persisted {persisted}"
                );
            }
        }
    }
}
