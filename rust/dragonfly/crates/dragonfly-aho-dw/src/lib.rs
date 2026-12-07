//! Dragonfly Double Wing: an independent Aho–Corasick literal recognition kernel over a packed,
//! bytewise XOR double array.
//!
//! Contract: `experiments/dragonfly-double-wing-v01/contracts/DW-00-FROZEN-CONTRACT-V01.md`.
//! It keeps the recognition responsibilities of the Dragonfly I incumbent (`dragonfly-aho` 0.1.0):
//! raw byte patterns with caller identifiers, overlapping and leftmost-longest recognition, explicit
//! limits, typed refusal, budgets and cancellation, and immutable automata.
//!
//! - Transitions: `t = base(s) ^ c`, accepted when slot `t` is a child labelled `c`. No edge search.
//! - Records: one 16-byte slot per state. Vacant slots are represented in the same array.
//! - Outputs: each state carries the head of its output chain; a pattern table links the chain.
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
    /// Capacity of every owned array, plus the header.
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

/// Root slot index. Block 0 is reserved: its slot 0 is the root and its other slots are never children.
pub(crate) const ROOT: u32 = 0;

/// Flag bit: the slot holds a non-root state, and `check` labels its incoming edge.
pub(crate) const CHILD: u8 = 1;

/// One physical slot, which is also one state. 16 bytes.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[repr(C)]
pub(crate) struct Slot {
    /// XOR base of this state's children (0 for leaves and vacant slots).
    pub(crate) base: u32,
    /// Slot of the failure state.
    pub(crate) fail: u32,
    /// Pattern index of the longest terminal among this state and its suffixes, or `NONE`.
    pub(crate) head: u32,
    /// Depth of this state.
    pub(crate) depth: u16,
    /// Byte labelling the incoming edge. Meaningful only when `CHILD` is set.
    pub(crate) check: u8,
    /// `CHILD` when the slot is a non-root state.
    pub(crate) flags: u8,
}

const _: () = assert!(std::mem::size_of::<Slot>() == 16);

/// An immutable compiled automaton. It is `Send + Sync` and may be shared across threads.
#[derive(Debug)]
pub struct Automaton {
    pub(crate) slots: Vec<Slot>,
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
            slots: self.slots.len(),
            blocks: self.blocks,
            occupied,
            max_pattern_len: self.max_pattern_len,
            retained_bytes: std::mem::size_of::<Self>()
                + self.slots.capacity() * std::mem::size_of::<Slot>()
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
        let mut state = ROOT;
        for (index, &byte) in haystack.iter().enumerate() {
            state = self.step(state, byte);
            let end = (index + 1) as u32;
            let mut p = self.slots[state as usize].head;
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

    /// Transition with failure resolution: the production transition path.
    #[inline(always)]
    pub(crate) fn step(&self, state: u32, byte: u8) -> u32 {
        scan::step(self, state, byte, fault::mode())
    }
}
