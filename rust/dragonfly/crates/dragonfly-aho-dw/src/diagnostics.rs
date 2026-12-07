//! Diagnostics (feature `diagnostics`, verification only). A transition-only walk of the production
//! transition path, with counters. It exists to separate transition cost from arbitration and output
//! cost in DW-02. It is not a recognition API.

use crate::Automaton;
use crate::{CHILD, NONE, ROOT};

/// Counters of one transition-only walk.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct WalkStats {
    /// Checksum of the visited states, to keep the walk from being optimised away.
    pub checksum: u64,
    /// Slot probes, including failing probes.
    pub probes: u64,
    /// Failure links followed.
    pub failure_hops: u64,
    /// Input bytes at which the state carries a head.
    pub head_hits: u64,
}

/// Walks `text` through the production transition path, counting probes and failure hops.
pub fn walk(a: &Automaton, text: &[u8]) -> WalkStats {
    let mut stats = WalkStats::default();
    let mut s = ROOT;
    for &c in text {
        loop {
            stats.probes += 1;
            let rec = a.slots[s as usize];
            let t = rec.base ^ u32::from(c);
            let cand = a.slots[t as usize];
            if cand.flags == CHILD && cand.check == c {
                s = t;
                break;
            }
            if s == ROOT {
                break;
            }
            stats.failure_hops += 1;
            s = rec.fail;
        }
        if a.slots[s as usize].head != NONE {
            stats.head_hits += 1;
        }
        stats.checksum = stats
            .checksum
            .wrapping_mul(0x100_0000_01B3)
            .wrapping_add(u64::from(s));
    }
    stats
}
