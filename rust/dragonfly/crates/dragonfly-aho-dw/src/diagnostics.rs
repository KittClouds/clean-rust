//! Diagnostics (feature `diagnostics`, verification only). A transition-only walk of the production
//! transition representation, with counters. It separates transition cost from arbitration and output
//! cost in DW-02. It is not a recognition API.

use crate::Automaton;
use crate::{base_of, fail_of, is_child, NONE, SLOT_LIMIT, START};

/// Counters of one transition-only walk.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct WalkStats {
    /// Checksum of the visited states, to keep the walk from being optimised away.
    pub checksum: u64,
    /// Double-array slot probes, including failing probes.
    pub probes: u64,
    /// Failure links followed.
    pub failure_hops: u64,
    /// Input bytes at which the state carries a head.
    pub head_hits: u64,
    /// Transitions resolved by a dense shallow row (C4), directly or at the end of a failure walk.
    pub row_hits: u64,
}

/// Walks `text` through the production transition representation, counting probes, failure hops and
/// row lookups.
pub fn walk(a: &Automaton, text: &[u8]) -> WalkStats {
    let mut stats = WalkStats::default();
    let mut s = START;
    for &c in text {
        loop {
            if s >= SLOT_LIMIT {
                stats.row_hits += 1;
                s = a.rows[(((s - SLOT_LIMIT) as usize) << 8) | usize::from(c)];
                break;
            }
            stats.probes += 1;
            let word = a.hot[s as usize];
            let t = base_of(word) ^ u32::from(c);
            if is_child(a.hot[t as usize], c) {
                s = t;
                break;
            }
            stats.failure_hops += 1;
            s = fail_of(word);
        }
        if a.out_head(s) != NONE {
            stats.head_hits += 1;
        }
        stats.checksum = stats
            .checksum
            .wrapping_mul(0x100_0000_01B3)
            .wrapping_add(u64::from(s));
    }
    stats
}
