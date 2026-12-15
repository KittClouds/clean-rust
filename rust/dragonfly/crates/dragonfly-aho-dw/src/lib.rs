//! Dragonfly Double Wing: an independent Aho–Corasick literal recognition kernel over a packed,
//! bytewise XOR double array.
//!
//! Contract: `experiments/dragonfly-double-wing-v01/contracts/DW-00-FROZEN-CONTRACT-V01.md`.
//! It keeps the recognition responsibilities of the Dragonfly I incumbent (`dragonfly-aho` 0.1.0):
//! raw byte patterns with caller identifiers, overlapping and leftmost-longest recognition, explicit
//! limits, typed refusal, budgets and cancellation, and immutable automata.
//!
//! - Transitions: `t = base(s) ^ c`, accepted when slot `t` is a child labelled `c`. No edge search.
//! - Records (DW-02 C3): one packed 8-byte hot word per slot (BASE, FAIL, CHECK). Vacant slots are
//!   represented in the same array by a reserved FAIL value. Output metadata is stored separately.
//! - Shallow rows (DW-02 C4): every state of depth `<= DENSE_DEPTH` also has a fully resolved row of 256
//!   next states. Scan states are tagged: `SLOT_LIMIT + dense id` for a shallow state, a slot address
//!   otherwise. The double array keeps every state; rows only accelerate it.
//! - Outputs: each state's cold metadata holds the head of its output chain; a pattern table links it.
//! - Construction: deterministic breadth-first placement. The temporary trie is discarded.
//!
//! The crate has no dependencies and forbids `unsafe` code.
//!
//! # Example
//!
//! ```
//! use dragonfly_aho_dw::{Automaton, Budget, Control, Limits, Pattern, Scratch};
//!
//! let patterns = [
//!     Pattern { bytes: b"ann", id: 1 },
//!     Pattern { bytes: b"ann smith", id: 2 },
//! ];
//! let automaton = Automaton::build(&patterns, Limits::ENVELOPE).expect("within the envelope");
//!
//! let every = automaton.collect_overlapping(b"ann smith").expect("scan");
//! assert_eq!(every.len(), 2);
//!
//! let leftmost = automaton.collect_leftmost(b"ann smith").expect("scan");
//! assert_eq!(leftmost.len(), 1);
//! assert_eq!((leftmost[0].start, leftmost[0].end, leftmost[0].id), (0, 9, 2));
//!
//! // Streaming delivery with a budget and cancellation, through the callback form.
//! let mut scratch = Scratch::new();
//! let mut seen = 0;
//! let report = automaton
//!     .leftmost_longest(b"ann smith", &mut scratch, Budget::UNLIMITED, |_| {
//!         seen += 1;
//!         Control::Continue
//!     })
//!     .expect("scan");
//! assert_eq!(seen, 1);
//! assert_eq!(report.matches, 1);
//! ```

#![forbid(unsafe_code)]

mod build;
#[cfg(feature = "diagnostics")]
pub mod diagnostics;
mod fault;
mod scan;
#[cfg(test)]
mod tests;

#[cfg(feature = "fault-injection")]
pub use fault::set_fault_mode;

/// Sentinel for "no pattern" and "no identifier".
pub const NONE: u32 = u32::MAX;

/// Largest input accepted by one scan. Offsets are `u32` with checked arithmetic.
pub const MAX_INPUT_BYTES: usize = 1 << 30;

/// Largest pattern the kernel accepts whatever the caller's limits say. Lengths are stored as `u16`.
pub const MAX_PATTERN_BYTES: usize = u16::MAX as usize;

/// Slots per block. A state's children all lie in one block, at `base ^ c` for each child byte `c`.
pub const BLOCK_SLOTS: usize = 256;

/// Construction limits. Every limit returns a typed error when exceeded.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Limits {
    pub max_pattern_bytes: usize,
    pub max_patterns: usize,
    pub max_total_pattern_bytes: usize,
    pub max_states: usize,
}

impl Limits {
    /// The Dragonfly operating envelope: 200,000 patterns, 256 bytes each, 64 MiB of pattern bytes,
    /// and 2^26 states.
    pub const ENVELOPE: Limits = Limits {
        max_pattern_bytes: 256,
        max_patterns: 200_000,
        max_total_pattern_bytes: 64 << 20,
        max_states: 1 << 26,
    };
}

impl Default for Limits {
    fn default() -> Self {
        Limits::ENVELOPE
    }
}

/// A byte pattern with a caller-supplied identifier.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Pattern<'a> {
    pub bytes: &'a [u8],
    pub id: u32,
}

/// Construction errors. Every one names the offending index or the exceeded limit.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BuildError {
    EmptyPattern {
        index: usize,
    },
    DuplicatePattern {
        index: usize,
        first: usize,
    },
    PatternTooLong {
        index: usize,
        len: usize,
        max: usize,
    },
    IdentifierReserved {
        index: usize,
    },
    TooManyPatterns {
        count: usize,
        max: usize,
    },
    TotalPatternBytesExceeded {
        total: usize,
        max: usize,
    },
    StateLimitExceeded {
        max: usize,
    },
    /// The placement would need more blocks than the packing bound allows. No partial automaton is
    /// returned and no other representation is substituted.
    PackingExhausted {
        blocks: usize,
        max_blocks: usize,
    },
}

/// One recognized occurrence: source byte span `[start, end)` and its identifier.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Match {
    pub start: u32,
    pub end: u32,
    pub id: u32,
}

/// Returned by a callback to continue or to stop the scan (caller cancellation).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Control {
    Continue,
    Stop,
}

/// Maximum number of matches a scan may deliver.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Budget {
    pub max_matches: u64,
}

impl Budget {
    pub const UNLIMITED: Budget = Budget {
        max_matches: u64::MAX,
    };
}

/// Why a scan stopped before completion.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StopReason {
    MatchBudget,
    Cancelled,
}

/// Whether a scan delivered every match it was entitled to deliver.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Completion {
    Complete,
    Incomplete(StopReason),
}

/// Report returned by every scan. An incomplete report is never presented as complete.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ScanReport {
    pub matches: u64,
    pub completion: Completion,
}

/// Scan refusals.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ScanError {
    InputTooLarge { len: usize, max: usize },
}

/// Structural statistics of a compiled automaton.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Stats {
    /// Logical states, including the root.
    pub states: usize,
    /// Trie edges (`states - 1`).
    pub transitions: usize,
    /// Patterns, each one terminal state.
    pub outputs: usize,
    /// Physical slots (`blocks * BLOCK_SLOTS`), including vacant slots and the reserved block.
    pub slots: usize,
    /// Physical blocks, including the reserved block 0.
    pub blocks: usize,
    /// Occupied slots: the root and every child.
    pub occupied: usize,
    pub max_pattern_len: usize,
    /// Hot transition words (8 bytes per slot).
    pub hot_bytes: usize,
    /// Cold output and arbitration metadata (head, depth, has-output bitset).
    pub cold_bytes: usize,
    /// States with a dense shallow row (C4), including the root.
    pub dense_states: usize,
    /// Dense rows plus their per-row metadata (head, depth, slot).
    pub dense_bytes: usize,
    /// Capacity of every owned array (hot, cold, dense, pattern table), plus the header.
    pub retained_bytes: usize,
}

/// Scratch storage for leftmost-longest scans. Retained for interface stability: the arbitration keeps
/// only a head and a restart point, so scans need no storage and allocate nothing.
#[derive(Debug, Default)]
pub struct Scratch;

impl Scratch {
    pub fn new() -> Self {
        Self
    }
}

/// Largest number of logical states (the envelope, 2^26). Larger limits are refused with
/// `StateLimitExceeded` naming this bound (amendment A1, section 2).
pub const MAX_STATES: usize = 1 << 26;

/// Root slot index. Block 0 is reserved: its slot 0 is the root and its other slots are never children.
pub(crate) const ROOT: u32 = 0;

/// Physical block capacity of the envelope: `(2 * MAX_STATES) / BLOCK_SLOTS + 1`.
pub(crate) const MAX_BLOCKS: usize = (2 * MAX_STATES) / BLOCK_SLOTS + 1;

/// Physical slot-address capacity, `2^27 + 256`. Every slot address is below it.
pub(crate) const SLOT_LIMIT: u32 = (MAX_BLOCKS * BLOCK_SLOTS) as u32;

/// Width of the BASE and FAIL fields.
pub(crate) const FIELD_BITS: u32 = 28;
pub(crate) const FIELD_MASK: u64 = (1 << FIELD_BITS) - 1;

/// Reserved FAIL value of a vacant slot. Never a slot address and never a dense tag.
pub(crate) const VACANT: u32 = (1 << FIELD_BITS) - 1;

/// The hot word of a vacant slot: BASE 0, FAIL `VACANT`, CHECK 0.
pub(crate) const VACANT_WORD: u64 = (VACANT as u64) << 8;

/// CHECK of the root word. Only a leaf probe on byte 0 reaches slot 0, so a non-zero CHECK keeps the root from
/// ever being accepted as a child.
pub(crate) const ROOT_CHECK: u8 = 1;

/// Depth bound of the dense shallow population (C4, amendment A1 section 4).
pub(crate) const DENSE_DEPTH: u16 = 2;

/// The tagged scan state of the root: dense id 0.
pub(crate) const START: u32 = SLOT_LIMIT;

const _: () = assert!(SLOT_LIMIT as u64 <= FIELD_MASK);
const _: () = assert!((VACANT as u64) >= SLOT_LIMIT as u64);
// Every dense tag (`SLOT_LIMIT + id`, id < MAX_STATES) fits the FAIL field below the vacant value.
const _: () = assert!((SLOT_LIMIT as u64) + (MAX_STATES as u64) < VACANT as u64);

/// Packs a hot word: CHECK in bits 0–7, FAIL in bits 8–35, BASE in bits 36–63.
#[inline(always)]
pub(crate) fn pack(base: u32, fail: u32, check: u8) -> u64 {
    debug_assert!(u64::from(base) <= FIELD_MASK && u64::from(fail) <= FIELD_MASK);
    (u64::from(base) << 36) | (u64::from(fail) << 8) | u64::from(check)
}

#[inline(always)]
pub(crate) fn base_of(word: u64) -> u32 {
    (word >> 36) as u32
}

#[inline(always)]
pub(crate) fn fail_of(word: u64) -> u32 {
    ((word >> 8) & FIELD_MASK) as u32
}

#[inline(always)]
pub(crate) fn check_of(word: u64) -> u8 {
    word as u8
}

/// True when `word` is an occupied child slot labelled `c`.
#[inline(always)]
pub(crate) fn is_child(word: u64, c: u8) -> bool {
    check_of(word) == c && fail_of(word) != VACANT
}

/// An immutable compiled automaton. It is `Send + Sync` and may be shared across threads.
#[derive(Debug)]
pub struct Automaton {
    /// Hot transition words, one per physical slot.
    pub(crate) hot: Vec<u64>,
    /// Cold: output-chain head per slot, or `NONE`.
    pub(crate) head: Vec<u32>,
    /// Cold: depth per slot.
    pub(crate) depth: Vec<u16>,
    /// Cold: bit `s` is set when slot `s` has an output head.
    pub(crate) outbits: Vec<u64>,
    /// Dense rows: 256 tagged next states per shallow state, indexed `id * 256 + byte`.
    pub(crate) rows: Vec<u32>,
    /// Output head per dense id, or `NONE`.
    pub(crate) dhead: Vec<u32>,
    /// Depth per dense id.
    pub(crate) ddepth: Vec<u16>,
    /// Slot of each dense id in the double array.
    pub(crate) dslot: Vec<u32>,
    /// Pattern length per pattern index.
    pub(crate) plen: Vec<u16>,
    /// Caller identifier per pattern index.
    pub(crate) pid: Vec<u32>,
    /// Next pattern in the output chain (nearest terminal proper suffix), or `NONE`.
    pub(crate) pnext: Vec<u32>,
    pub(crate) max_pattern_len: usize,
    pub(crate) states: usize,
    pub(crate) blocks: usize,
    pub(crate) transitions: usize,
}

fn check_len(haystack: &[u8]) -> Result<(), ScanError> {
    if haystack.len() > MAX_INPUT_BYTES {
        Err(ScanError::InputTooLarge {
            len: haystack.len(),
            max: MAX_INPUT_BYTES,
        })
    } else {
        Ok(())
    }
}

impl Automaton {
    /// Compiles an automaton from patterns. Construction is deterministic: the same ordered patterns
    /// and limits always produce the same arrays.
    pub fn build(patterns: &[Pattern<'_>], limits: Limits) -> Result<Self, BuildError> {
        build::build(patterns, limits)
    }

    /// Structural statistics.
    pub fn stats(&self) -> Stats {
        let occupied = self.states;
        Stats {
            states: self.states,
            transitions: self.transitions,
            outputs: self.pid.len(),
            slots: self.hot.len(),
            blocks: self.blocks,
            occupied,
            max_pattern_len: self.max_pattern_len,
            hot_bytes: self.hot.capacity() * 8,
            cold_bytes: self.head.capacity() * 4
                + self.depth.capacity() * 2
                + self.outbits.capacity() * 8,
            dense_states: self.dslot.len(),
            dense_bytes: self.dense_bytes(),
            retained_bytes: std::mem::size_of::<Self>()
                + self.hot.capacity() * 8
                + self.head.capacity() * 4
                + self.depth.capacity() * 2
                + self.outbits.capacity() * 8
                + self.dense_bytes()
                + self.plen.capacity() * std::mem::size_of::<u16>()
                + self.pid.capacity() * std::mem::size_of::<u32>()
                + self.pnext.capacity() * std::mem::size_of::<u32>(),
        }
    }

    /// Every occurrence, overlapping, in the contract order: end ascending, then length descending.
    /// Each delivered match passes to `on_match`. The scan stops at the budget or when the callback
    /// returns `Control::Stop`, and the report says which happened.
    pub fn overlapping<F>(
        &self,
        haystack: &[u8],
        budget: Budget,
        mut on_match: F,
    ) -> Result<ScanReport, ScanError>
    where
        F: FnMut(Match) -> Control,
    {
        check_len(haystack)?;
        let fault = fault::mode();
        let mut matches = 0u64;
        let mut state = START;
        for (index, &byte) in haystack.iter().enumerate() {
            state = self.step(state, byte);
            let end = (index + 1) as u32;
            let mut p = self.out_head(state);
            while p != NONE {
                if matches >= budget.max_matches {
                    return Ok(ScanReport {
                        matches,
                        completion: Completion::Incomplete(StopReason::MatchBudget),
                    });
                }
                let m = scan::emit_overlap(self, p, end, fault);
                matches += 1;
                if on_match(m) == Control::Stop {
                    return Ok(ScanReport {
                        matches,
                        completion: Completion::Incomplete(StopReason::Cancelled),
                    });
                }
                p = self.pnext[p as usize];
            }
        }
        Ok(ScanReport {
            matches,
            completion: Completion::Complete,
        })
    }

    /// Leftmost-longest, non-overlapping recognition (the Alex contract, section 5).
    ///
    /// Head-restart arbitration: each pass starts at a restart point with the root, so every
    /// occurrence it sees starts at or after that point. The best candidate has the smallest start,
    /// and for that start the longest end. A candidate is final once `position - depth(state) > start`.
    /// The candidate is delivered and the next pass restarts at its exclusive end.
    pub fn leftmost_longest<F>(
        &self,
        haystack: &[u8],
        _scratch: &mut Scratch,
        budget: Budget,
        on_match: F,
    ) -> Result<ScanReport, ScanError>
    where
        F: FnMut(Match) -> Control,
    {
        check_len(haystack)?;
        scan::leftmost(self, haystack, budget, on_match)
    }

    /// Convenience: collects every overlapping occurrence into a vector.
    pub fn collect_overlapping(&self, haystack: &[u8]) -> Result<Vec<Match>, ScanError> {
        let mut out = Vec::new();
        self.overlapping(haystack, Budget::UNLIMITED, |m| {
            out.push(m);
            Control::Continue
        })?;
        Ok(out)
    }

    /// Convenience: collects leftmost-longest occurrences into a vector.
    pub fn collect_leftmost(&self, haystack: &[u8]) -> Result<Vec<Match>, ScanError> {
        let mut out = Vec::new();
        let mut scratch = Scratch::new();
        self.leftmost_longest(haystack, &mut scratch, Budget::UNLIMITED, |m| {
            out.push(m);
            Control::Continue
        })?;
        Ok(out)
    }

    /// Output head of slot `s`, or `NONE`. The bitset answers most bytes without touching the head array.
    #[inline(always)]
    pub(crate) fn head_at(&self, s: usize) -> u32 {
        if (self.outbits[s >> 6] >> (s & 63)) & 1 == 0 {
            NONE
        } else {
            self.head[s]
        }
    }

    fn dense_bytes(&self) -> usize {
        self.rows.capacity() * 4
            + self.dhead.capacity() * 4
            + self.ddepth.capacity() * 2
            + self.dslot.capacity() * 4
    }

    /// Output head of a tagged scan state, or `NONE`.
    #[inline(always)]
    pub(crate) fn out_head(&self, state: u32) -> u32 {
        if state >= SLOT_LIMIT {
            self.dhead[(state - SLOT_LIMIT) as usize]
        } else {
            self.head_at(state as usize)
        }
    }

    /// Depth of a tagged scan state.
    #[inline(always)]
    pub(crate) fn depth_of(&self, state: u32) -> u16 {
        if state >= SLOT_LIMIT {
            self.ddepth[(state - SLOT_LIMIT) as usize]
        } else {
            self.depth[state as usize]
        }
    }

    /// Slot address of a tagged scan state (verification and diagnostics).
    #[allow(dead_code)]
    pub(crate) fn slot_of(&self, state: u32) -> u32 {
        if state >= SLOT_LIMIT {
            self.dslot[(state - SLOT_LIMIT) as usize]
        } else {
            state
        }
    }

    /// Transition with failure resolution: the production transition path.
    #[inline(always)]
    pub(crate) fn step(&self, state: u32, byte: u8) -> u32 {
        scan::step(self, state, byte, fault::mode())
    }
}
