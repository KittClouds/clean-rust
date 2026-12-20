//! Dragonfly I literal recognition kernel: an independent Aho–Corasick automaton.
//!
//! Scope (see `experiments/dragonfly-aho-v01/contracts/`):
//! - raw byte patterns with caller-supplied `u32` identifiers;
//! - overlapping recognition (every occurrence, contract order);
//! - leftmost-longest, non-overlapping recognition (Alex-compatible, over the byte input given);
//! - explicit limits, typed errors, and explicit incomplete results;
//! - no normalization, no entity semantics, no Chrysalis knowledge (those live in adapters).
//!
//! The kernel has no external dependencies and forbids `unsafe` code.
//!
//! # Example
//!
//! ```
//! use dragonfly_aho::{Automaton, Limits, Pattern};
//!
//! let patterns = [
//!     Pattern { bytes: b"ann", id: 1 },
//!     Pattern { bytes: b"ann smith", id: 2 },
//! ];
//! let automaton = Automaton::build(&patterns, Limits::ENVELOPE).expect("within the envelope");
//!
//! // Every occurrence, in contract order.
//! let every = automaton.collect_overlapping(b"ann smith").expect("scan");
//! assert_eq!(every.len(), 2);
//!
//! // Leftmost-longest, non-overlapping: one match over the whole phrase.
//! let leftmost = automaton.collect_leftmost(b"ann smith").expect("scan");
//! assert_eq!(leftmost.len(), 1);
//! assert_eq!((leftmost[0].start, leftmost[0].end, leftmost[0].id), (0, 9, 2));
//! ```
//!
//! Representation (treatment R2, selected in DA-03; see
//! `experiments/dragonfly-aho-v01/reports/DRAGONFLY-TREATMENT-SELECTION-V01.md`):
//! - states are numbered breadth-first, so a failure target always has a smaller identifier and
//!   the states of depth at most two form a prefix of the identifier space;
//! - each state is one 16-byte record: depth, head (the longest terminal among the state and its
//!   suffixes), failure target, and the start of its outgoing edges;
//! - outgoing edges are flat, sorted label and target arrays;
//! - the breadth-first prefix of depth at most two carries fully resolved 256-entry transition rows;
//! - a dictionary link per state gives the nearest terminal proper suffix, for overlapping delivery.
//!
//! A state is terminal exactly when its head is itself, so no separate terminal array is kept.
//! Leftmost-longest arbitration reads one head per byte and finalizes a candidate once no occurrence
//! that starts at or before it can still end later.

#![forbid(unsafe_code)]

use std::collections::VecDeque;

/// Sentinel for "no state", "no identifier", and "no link".
pub const NONE: u32 = u32::MAX;
const ROOT: u32 = 0;

/// Largest input accepted by one scan. Offsets are `u32` with checked arithmetic.
pub const MAX_INPUT_BYTES: usize = 1 << 30;

/// Largest pattern the kernel accepts whatever the caller's limits say. Depths and heads are
/// stored as `u16`.
pub const MAX_PATTERN_BYTES: usize = u16::MAX as usize;

/// Breadth-first states of depth at most this value carry dense transition rows.
const DENSE_MAX_DEPTH: u16 = 2;
/// At most this many dense transition rows are stored.
const DENSE_CAP_STATES: usize = 16_384;

/// Construction limits. Every limit returns a typed error when exceeded.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Limits {
    pub max_pattern_bytes: usize,
    pub max_patterns: usize,
    pub max_total_pattern_bytes: usize,
    pub max_states: usize,
}

impl Limits {
    /// The DA-00 operating envelope: 200,000 patterns, 256 bytes each, 64 MiB of pattern bytes,
    /// and 2^26 states.
    pub const ENVELOPE: Limits = Limits {
        max_pattern_bytes: 256,
        max_patterns: 200_000,
        max_total_pattern_bytes: 64 * 1024 * 1024,
        max_states: 1 << 26,
    };
}

impl Default for Limits {
    fn default() -> Self {
        Self::ENVELOPE
    }
}

/// A pattern: its bytes (borrowed) and its caller-supplied identifier.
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

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ScanError {
    InputTooLarge { len: usize, max: usize },
}

/// Structural statistics of a compiled automaton.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Stats {
    pub states: usize,
    pub transitions: usize,
    pub outputs: usize,
    pub max_pattern_len: usize,
    pub retained_bytes: usize,
}

/// Scratch storage for leftmost-longest scans. Retained for interface stability: the arbitration
/// keeps only a head and a restart point, so scans need no storage and allocate nothing.
#[derive(Debug, Default)]
pub struct Scratch;

impl Scratch {
    pub fn new() -> Self {
        Self
    }
}

/// Depth and head of a state. The head is the longest terminal among the state and its suffixes.
#[derive(Clone, Copy, Debug, Default)]
#[repr(C)]
struct Info {
    depth: u16,
    head_len: u16,
    head_id: u32,
}

/// Terminal identifier of a state when the state itself is terminal, else `NONE`. A state is
/// terminal exactly when its head is itself: the head length equals the depth (the root has depth
/// zero and is never terminal).
#[inline]
fn own_id(info: Info) -> u32 {
    if info.depth != 0 && info.head_len == info.depth {
        info.head_id
    } else {
        NONE
    }
}

/// One record per state, read together on each visit. The record at index `n` is a sentinel whose
/// `edge_start` closes the outgoing edges of the last state.
#[derive(Clone, Copy, Debug, Default)]
#[repr(C)]
struct Record {
    info: Info,
    fail: u32,
    edge_start: u32,
}

/// Construction-time trie node. Discarded after the automaton is packed.
struct TrieNode {
    edges: Vec<(u8, u32)>,
    term: u32,
    depth: u16,
}

fn trie_goto(nodes: &[TrieNode], state: u32, byte: u8) -> Option<u32> {
    let edges = &nodes[state as usize].edges;
    edges
        .binary_search_by_key(&byte, |edge| edge.0)
        .ok()
        .map(|index| edges[index].1)
}

/// An immutable compiled automaton. It is `Send + Sync` and may be shared across threads.
#[derive(Debug)]
pub struct Automaton {
    records: Vec<Record>,
    dict: Vec<u32>,
    edge_label: Vec<u8>,
    edge_target: Vec<u32>,
    dense: Vec<u32>,
    dense_states: u32,
    max_pattern_len: usize,
    outputs: usize,
    transitions: usize,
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

// ---- Controlled-fault hooks (verification only; compiled only with `fault-injection`) ----

/// Fault modes used by the DA-02 sensitivity harness. Mode 0 is the production behaviour.
#[cfg(feature = "fault-injection")]
static FAULT_MODE: std::sync::atomic::AtomicU8 = std::sync::atomic::AtomicU8::new(0);

/// Sets the fault mode. 1 failure links to root, 2 missing terminal output, 3 missing suffix
/// (dictionary) output, 4 incorrect start, 5 incorrect exclusive end, 6 incorrect identifier,
/// 7 shortest-instead-of-longest arbitration in leftmost mode.
#[cfg(feature = "fault-injection")]
pub fn set_fault_mode(mode: u8) {
    FAULT_MODE.store(mode, std::sync::atomic::Ordering::SeqCst);
}

#[inline]
fn fault_mode() -> u8 {
    #[cfg(feature = "fault-injection")]
    {
        FAULT_MODE.load(std::sync::atomic::Ordering::Relaxed)
    }
    #[cfg(not(feature = "fault-injection"))]
    {
        0
    }
}

#[inline]
fn adjust(mut m: Match, fault: u8) -> Match {
    match fault {
        4 => m.start = m.start.wrapping_add(1),
        5 => m.end = m.end.wrapping_add(1),
        6 => m.id = m.id.wrapping_add(1),
        _ => {}
    }
    m
}

impl Automaton {
    /// Compiles an automaton from patterns. Construction is deterministic for a given input
    /// sequence: the same patterns in the same order always produce the same automaton.
    pub fn build(patterns: &[Pattern<'_>], limits: Limits) -> Result<Self, BuildError> {
        if patterns.len() > limits.max_patterns {
            return Err(BuildError::TooManyPatterns {
                count: patterns.len(),
                max: limits.max_patterns,
            });
        }
        let pattern_cap = limits.max_pattern_bytes.min(MAX_PATTERN_BYTES);
        let mut total = 0usize;
        let mut max_pattern_len = 0usize;
        for (index, pattern) in patterns.iter().enumerate() {
            if pattern.bytes.is_empty() {
                return Err(BuildError::EmptyPattern { index });
            }
            if pattern.bytes.len() > pattern_cap {
                return Err(BuildError::PatternTooLong {
                    index,
                    len: pattern.bytes.len(),
                    max: pattern_cap,
                });
            }
            if pattern.id == NONE {
                return Err(BuildError::IdentifierReserved { index });
            }
            total += pattern.bytes.len();
            if total > limits.max_total_pattern_bytes {
                return Err(BuildError::TotalPatternBytesExceeded {
                    total,
                    max: limits.max_total_pattern_bytes,
                });
            }
            max_pattern_len = max_pattern_len.max(pattern.bytes.len());
        }

        // State indices must stay below NONE, so the effective cap is strictly below u32::MAX.
        let state_cap = limits.max_states.min(NONE as usize - 1);
        let mut nodes = vec![TrieNode {
            edges: Vec::new(),
            term: NONE,
            depth: 0,
        }];
        let mut first_index: Vec<usize> = vec![usize::MAX];
        for (index, pattern) in patterns.iter().enumerate() {
            let mut current = ROOT as usize;
            for &byte in pattern.bytes {
                let existing = nodes[current]
                    .edges
                    .iter()
                    .find(|edge| edge.0 == byte)
                    .map(|edge| edge.1);
                current = match existing {
                    Some(target) => target as usize,
                    None => {
                        if nodes.len() >= state_cap {
                            return Err(BuildError::StateLimitExceeded { max: state_cap });
                        }
                        let depth = nodes[current].depth + 1;
                        nodes.push(TrieNode {
                            edges: Vec::new(),
                            term: NONE,
                            depth,
                        });
                        first_index.push(usize::MAX);
                        let target = nodes.len() - 1;
                        nodes[current].edges.push((byte, target as u32));
                        target
                    }
                };
            }
            if nodes[current].term != NONE {
                return Err(BuildError::DuplicatePattern {
                    index,
                    first: first_index[current],
                });
            }
            nodes[current].term = pattern.id;
            first_index[current] = index;
        }

        for node in &mut nodes {
            node.edges.sort_unstable_by_key(|edge| edge.0);
        }
        let n = nodes.len();
        let transitions: usize = nodes.iter().map(|node| node.edges.len()).sum();
        let outputs = nodes.iter().filter(|node| node.term != NONE).count();

        // Breadth-first order: identifiers are positions in this order, so depth never decreases
        // along identifiers and every failure target (strictly shallower) has a smaller identifier.
        let mut order: Vec<u32> = Vec::with_capacity(n);
        let mut queue = VecDeque::new();
        queue.push_back(ROOT);
        while let Some(node) = queue.pop_front() {
            order.push(node);
            for &(_, child) in &nodes[node as usize].edges {
                queue.push_back(child);
            }
        }
        let mut new_id = vec![0u32; n];
        for (position, &node) in order.iter().enumerate() {
            new_id[node as usize] = position as u32;
        }

        // Failure and dictionary links, computed in breadth-first order over the trie.
        let mut fail_old = vec![ROOT; n];
        let mut dict_old = vec![NONE; n];
        for &node in &order {
            for &(byte, child) in &nodes[node as usize].edges {
                let fail = if node == ROOT {
                    ROOT
                } else {
                    let mut candidate = fail_old[node as usize];
                    loop {
                        if let Some(target) = trie_goto(&nodes, candidate, byte) {
                            break target;
                        }
                        if candidate == ROOT {
                            break ROOT;
                        }
                        candidate = fail_old[candidate as usize];
                    }
                };
                fail_old[child as usize] = fail;
                dict_old[child as usize] = if nodes[fail as usize].term != NONE {
                    fail
                } else {
                    dict_old[fail as usize]
                };
            }
        }

        // Pack in breadth-first order. The terminal identifiers are kept only long enough to
        // compute the heads.
        let mut records = Vec::with_capacity(n + 1);
        let mut dict = Vec::with_capacity(n);
        let mut edge_label = Vec::with_capacity(transitions);
        let mut edge_target = Vec::with_capacity(transitions);
        let mut terminals = Vec::with_capacity(n);
        for &old in &order {
            let node = &nodes[old as usize];
            records.push(Record {
                info: Info {
                    depth: node.depth,
                    head_len: 0,
                    head_id: 0,
                },
                fail: new_id[fail_old[old as usize] as usize],
                edge_start: edge_label.len() as u32,
            });
            let dict_link = dict_old[old as usize];
            dict.push(if dict_link == NONE {
                NONE
            } else {
                new_id[dict_link as usize]
            });
            terminals.push(node.term);
            for &(byte, child) in &node.edges {
                edge_label.push(byte);
                edge_target.push(new_id[child as usize]);
            }
        }
        records.push(Record {
            info: Info::default(),
            fail: 0,
            edge_start: edge_label.len() as u32,
        });
        drop(nodes);

        let mut automaton = Automaton {
            records,
            dict,
            edge_label,
            edge_target,
            dense: Vec::new(),
            dense_states: 0,
            max_pattern_len,
            outputs,
            transitions,
        };

        // Fault 1 (verification only): every failure link points to the root, before the dense
        // rows and heads are derived from them, so the fault is visible on every path.
        #[cfg(feature = "fault-injection")]
        {
            if fault_mode() == 1 {
                for record in &mut automaton.records[..n] {
                    record.fail = ROOT;
                }
            }
        }

        automaton.fill_dense();
        automaton.fill_heads(&terminals);
        Ok(automaton)
    }

    /// Number of automaton states. The sentinel record is not a state.
    fn num_states(&self) -> usize {
        self.records.len() - 1
    }

    /// Fully resolved transition rows for the breadth-first prefix of depth at most
    /// `DENSE_MAX_DEPTH`. A dense state's failure target is a smaller identifier and also dense, so
    /// its row is built from that row.
    fn fill_dense(&mut self) {
        let n = self.num_states();
        let want = self.records[..n]
            .iter()
            .take_while(|record| record.info.depth <= DENSE_MAX_DEPTH)
            .count()
            .min(DENSE_CAP_STATES);
        if want == 0 {
            return;
        }
        let mut table = vec![ROOT; want * 256];
        for state in 0..want {
            for byte in 0..=255u8 {
                let target = match self.goto(state as u32, byte) {
                    Some(target) => target,
                    None if state == 0 => ROOT,
                    None => table[self.records[state].fail as usize * 256 + byte as usize],
                };
                table[state * 256 + byte as usize] = target;
            }
        }
        self.dense = table;
        self.dense_states = want as u32;
    }

    /// Heads: the longest terminal among each state and its suffixes. Fail links point to smaller
    /// identifiers, so one forward pass fills every record.
    fn fill_heads(&mut self, terminals: &[u32]) {
        for (state, &terminal) in terminals.iter().enumerate().skip(1) {
            if terminal != NONE {
                let depth = self.records[state].info.depth;
                self.records[state].info.head_len = depth;
                self.records[state].info.head_id = terminal;
            } else {
                let fail = self.records[state].fail as usize;
                let inherited = self.records[fail].info;
                self.records[state].info.head_len = inherited.head_len;
                self.records[state].info.head_id = inherited.head_id;
            }
        }
    }

    /// Structural statistics. `retained_bytes` counts the capacities of the owned vectors.
    pub fn stats(&self) -> Stats {
        Stats {
            states: self.num_states(),
            transitions: self.transitions,
            outputs: self.outputs,
            max_pattern_len: self.max_pattern_len,
            retained_bytes: std::mem::size_of::<Self>()
                + self.records.capacity() * std::mem::size_of::<Record>()
                + self.dict.capacity() * std::mem::size_of::<u32>()
                + self.edge_label.capacity()
                + self.edge_target.capacity() * std::mem::size_of::<u32>()
                + self.dense.capacity() * std::mem::size_of::<u32>(),
        }
    }

    /// Sparse transition of a state: the stored edge for `byte`, if any.
    #[inline]
    fn goto(&self, state: u32, byte: u8) -> Option<u32> {
        let start = self.records[state as usize].edge_start as usize;
        let end = self.records[state as usize + 1].edge_start as usize;
        self.edge_label[start..end]
            .binary_search(&byte)
            .ok()
            .map(|index| self.edge_target[start + index])
    }

    /// Transition with failure resolution, without the dense rows. Used to verify them.
    fn step_sparse(&self, mut state: u32, byte: u8) -> u32 {
        loop {
            if let Some(target) = self.goto(state, byte) {
                return target;
            }
            if state == ROOT {
                return ROOT;
            }
            state = self.records[state as usize].fail;
        }
    }

    /// Automaton transition with failure fallback. Dense rows serve the breadth-first prefix.
    #[inline]
    fn step(&self, mut state: u32, byte: u8) -> u32 {
        loop {
            if state < self.dense_states {
                return self.dense[state as usize * 256 + byte as usize];
            }
            if let Some(target) = self.goto(state, byte) {
                return target;
            }
            if state == ROOT {
                return ROOT;
            }
            state = self.records[state as usize].fail;
        }
    }

    /// Head of a state as a scan sees it. Under the fault modes, the head is adjusted the way the
    /// overlapping path adjusts outputs: fault 2 drops the state's own output (the head then comes
    /// from its failure target), and fault 3 keeps only the state's own output.
    #[inline]
    fn scan_head(&self, state: u32, info: Info, fault: u8) -> (u16, u32) {
        match fault {
            2 if own_id(info) != NONE => {
                let fail = self.records[state as usize].fail as usize;
                let inherited = self.records[fail].info;
                (inherited.head_len, inherited.head_id)
            }
            3 => {
                if own_id(info) != NONE {
                    (info.depth, info.head_id)
                } else {
                    (0, NONE)
                }
            }
            _ => (info.head_len, info.head_id),
        }
    }

    /// Every occurrence, overlapping, in the contract order: end ascending, then length
    /// descending. Each delivered match passes to `on_match`. The scan stops at the budget or
    /// when the callback returns `Control::Stop`, and the report says which happened.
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
        let fault = fault_mode();
        let mut matches = 0u64;
        let mut state = ROOT;
        for (index, &byte) in haystack.iter().enumerate() {
            state = self.step(state, byte);
            let end = (index + 1) as u32;
            let mut node = state;
            let mut first = true;
            while node != NONE {
                let info = self.records[node as usize].info;
                let id = own_id(info);
                let suppressed = (first && fault == 2) || (!first && fault == 3);
                if id != NONE && !suppressed {
                    if matches >= budget.max_matches {
                        return Ok(ScanReport {
                            matches,
                            completion: Completion::Incomplete(StopReason::MatchBudget),
                        });
                    }
                    let m = adjust(
                        Match {
                            start: end - info.depth as u32,
                            end,
                            id,
                        },
                        fault,
                    );
                    matches += 1;
                    if on_match(m) == Control::Stop {
                        return Ok(ScanReport {
                            matches,
                            completion: Completion::Incomplete(StopReason::Cancelled),
                        });
                    }
                }
                first = false;
                node = self.dict[node as usize];
            }
        }
        Ok(ScanReport {
            matches,
            completion: Completion::Complete,
        })
    }

    /// Leftmost-longest, non-overlapping recognition (the Alex contract, section 5).
    ///
    /// Head-restart arbitration. Each pass starts at a restart point with the root state, so
    /// every occurrence it sees starts at or after that point. At each end the state's head is the
    /// longest terminal suffix, which has the smallest start among the occurrences ending there.
    /// The best candidate (smallest start, then its longest end) is final once
    /// `position - depth(state) > start`: an occurrence still open at `position` has its consumed
    /// part as a trie prefix, which the state's depth bounds, so no open occurrence starts at or
    /// before `start`. The candidate is delivered and the next pass restarts at its exclusive end.
    /// No pass enumerates every output at a position, and scans need no storage.
    pub fn leftmost_longest<F>(
        &self,
        haystack: &[u8],
        _scratch: &mut Scratch,
        budget: Budget,
        mut on_match: F,
    ) -> Result<ScanReport, ScanError>
    where
        F: FnMut(Match) -> Control,
    {
        check_len(haystack)?;
        let fault = fault_mode();
        if self.max_pattern_len == 0 {
            return Ok(ScanReport {
                matches: 0,
                completion: Completion::Complete,
            });
        }
        let n = haystack.len();
        let mut matches = 0u64;
        let mut restart = 0usize;
        while restart < n {
            let mut state = ROOT;
            let mut best: Option<Match> = None;
            let mut position = restart;
            let mut emitted = false;
            while position < n {
                state = self.step(state, haystack[position]);
                position += 1;
                let info = self.records[state as usize].info;
                let (head_len, head_id) = self.scan_head(state, info, fault);
                if head_len != 0 {
                    let start = (position - head_len as usize) as u32;
                    match best {
                        Some(b) if start > b.start => {}
                        Some(b) if start == b.start => {
                            // Fault 7 keeps the shorter candidate for the same start.
                            if fault != 7 {
                                best = Some(Match {
                                    start,
                                    end: position as u32,
                                    id: head_id,
                                });
                            }
                        }
                        _ => {
                            best = Some(Match {
                                start,
                                end: position as u32,
                                id: head_id,
                            });
                        }
                    }
                }
                if let Some(b) = best {
                    if position - info.depth as usize > b.start as usize {
                        if matches >= budget.max_matches {
                            return Ok(ScanReport {
                                matches,
                                completion: Completion::Incomplete(StopReason::MatchBudget),
                            });
                        }
                        matches += 1;
                        if on_match(adjust(b, fault)) == Control::Stop {
                            return Ok(ScanReport {
                                matches,
                                completion: Completion::Incomplete(StopReason::Cancelled),
                            });
                        }
                        restart = b.end as usize;
                        emitted = true;
                        break;
                    }
                }
            }
            if !emitted {
                // End of input: every pending candidate is final.
                match best {
                    Some(b) => {
                        if matches >= budget.max_matches {
                            return Ok(ScanReport {
                                matches,
                                completion: Completion::Incomplete(StopReason::MatchBudget),
                            });
                        }
                        matches += 1;
                        if on_match(adjust(b, fault)) == Control::Stop {
                            return Ok(ScanReport {
                                matches,
                                completion: Completion::Incomplete(StopReason::Cancelled),
                            });
                        }
                        restart = b.end as usize;
                    }
                    None => break,
                }
            }
        }
        Ok(ScanReport {
            matches,
            completion: Completion::Complete,
        })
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
        let mut scratch = Scratch::new();
        let mut out = Vec::new();
        self.leftmost_longest(haystack, &mut scratch, Budget::UNLIMITED, |m| {
            out.push(m);
            Control::Continue
        })?;
        Ok(out)
    }

    /// Verifies the construction invariants (directive §22) against the original inventory. This
    /// is a verification instrument. It rebuilds each state's string from the edges and checks:
    /// - the root, edge labels strictly increasing per state, each state reached from one parent;
    /// - breadth-first order (depth never decreases along identifiers);
    /// - depth equals string length, and terminal identifier equals the pattern of that string;
    /// - failure link = longest proper suffix that is a trie state (and therefore shorter);
    /// - dictionary link = longest proper suffix that is terminal;
    /// - head = longest terminal suffix, including the state itself;
    /// - every dense row equals the sparse transition it stores.
    pub fn verify_structure_exhaustive(&self, patterns: &[Pattern<'_>]) -> Result<(), String> {
        use std::collections::HashMap;
        use std::hash::{BuildHasherDefault, Hasher};

        /// FNV-1a over the key bytes. Verification tables are keyed by the automaton's own
        /// patterns and states, so a fast non-cryptographic hash is enough: collisions cost time,
        /// never correctness, because every probe is compared for equality.
        struct Fnv(u64);
        impl Default for Fnv {
            fn default() -> Self {
                Fnv(0xcbf2_9ce4_8422_2325)
            }
        }
        impl Hasher for Fnv {
            fn finish(&self) -> u64 {
                self.0
            }
            fn write(&mut self, bytes: &[u8]) {
                for &byte in bytes {
                    self.0 ^= u64::from(byte);
                    self.0 = self.0.wrapping_mul(0x0000_0100_0000_01b3);
                }
            }
        }
        type FnvMap<K, V> = HashMap<K, V, BuildHasherDefault<Fnv>>;

        let n = self.num_states();
        if n == 0 || n >= NONE as usize {
            return Err(format!("state count {n} outside the checked index width"));
        }
        let mut strings: Vec<Vec<u8>> = vec![Vec::new(); n];
        let mut seen = vec![false; n];
        seen[0] = true;
        let mut stack: Vec<usize> = vec![0];
        while let Some(node) = stack.pop() {
            let start = self.records[node].edge_start as usize;
            let end = self.records[node + 1].edge_start as usize;
            for edge in start..end {
                let byte = self.edge_label[edge];
                let child = self.edge_target[edge] as usize;
                if child >= n {
                    return Err(format!("edge {node} -{byte}-> {child} is out of range"));
                }
                if seen[child] {
                    return Err(format!("state {child} has more than one parent"));
                }
                seen[child] = true;
                let mut string = strings[node].clone();
                string.push(byte);
                strings[child] = string;
                stack.push(child);
            }
        }
        if seen.iter().any(|reached| !reached) {
            return Err("unreachable state".to_string());
        }
        let index_of: FnvMap<&[u8], usize> = strings
            .iter()
            .enumerate()
            .map(|(i, s)| (s.as_slice(), i))
            .collect();
        let expected_ids: FnvMap<&[u8], u32> = patterns.iter().map(|p| (p.bytes, p.id)).collect();

        let mut previous_depth = 0u16;
        for (i, s) in strings.iter().enumerate() {
            let record = self.records[i];
            let info = record.info;
            if info.depth < previous_depth {
                return Err(format!("state {i}: breadth-first order violated"));
            }
            previous_depth = info.depth;
            let start = record.edge_start as usize;
            let end = self.records[i + 1].edge_start as usize;
            if self.edge_label[start..end]
                .windows(2)
                .any(|pair| pair[0] >= pair[1])
            {
                return Err(format!(
                    "state {i}: edge labels are not strictly increasing"
                ));
            }
            if info.depth as usize != s.len() {
                return Err(format!(
                    "state {i}: depth {} != string length {}",
                    info.depth,
                    s.len()
                ));
            }
            let expected_term = expected_ids.get(s.as_slice()).copied().unwrap_or(NONE);
            if own_id(info) != expected_term {
                return Err(format!(
                    "state {i}: terminal {} != expected {expected_term}",
                    own_id(info)
                ));
            }
            // Head: the longest terminal suffix, including the state itself.
            let mut expected_head: Option<(u16, u32)> = None;
            for cut in 0..s.len() {
                if let Some(&id) = expected_ids.get(&s[cut..]) {
                    expected_head = Some(((s.len() - cut) as u16, id));
                    break;
                }
            }
            let (expected_head_len, expected_head_id) = expected_head.unwrap_or((0, NONE));
            if info.head_len != expected_head_len
                || (expected_head_len != 0 && info.head_id != expected_head_id)
            {
                return Err(format!(
                    "state {i}: head ({}, {}) != expected ({expected_head_len}, {expected_head_id})",
                    info.head_len, info.head_id
                ));
            }
            if i == 0 {
                if record.fail != ROOT || self.dict[0] != NONE || info.head_len != 0 {
                    return Err("root links or head are not root/none/empty".to_string());
                }
                continue;
            }
            // Proper suffixes, longest first. The empty suffix (the root) always exists.
            let mut expected_fail: Option<u32> = None;
            let mut expected_dict: Option<u32> = None;
            for cut in 1..=s.len() {
                if let Some(&j) = index_of.get(&s[cut..]) {
                    if expected_fail.is_none() {
                        expected_fail = Some(j as u32);
                    }
                    if expected_dict.is_none() && expected_ids.contains_key(&s[cut..]) {
                        expected_dict = Some(j as u32);
                    }
                    if expected_fail.is_some() && expected_dict.is_some() {
                        break;
                    }
                }
            }
            let expected_fail = expected_fail.unwrap_or(ROOT);
            let expected_dict = expected_dict.unwrap_or(NONE);
            if record.fail != expected_fail {
                return Err(format!(
                    "state {i}: fail {} != expected {expected_fail}",
                    record.fail
                ));
            }
            if self.dict[i] != expected_dict {
                return Err(format!(
                    "state {i}: dict {} != expected {expected_dict}",
                    self.dict[i]
                ));
            }
            if self.records[record.fail as usize].info.depth >= info.depth {
                return Err(format!("state {i}: fail is not shallower"));
            }
        }
        for state in 0..self.dense_states as usize {
            for byte in 0..=255u8 {
                let expected = self.step_sparse(state as u32, byte);
                let stored = self.dense[state * 256 + byte as usize];
                if stored != expected {
                    return Err(format!(
                        "dense row {state} byte {byte}: stored {stored} != expected {expected}"
                    ));
                }
            }
        }
        Ok(())
    }

    /// Checks the automaton against its patterns in time linear in the states and the pattern
    /// bytes. Each state is checked against the defining recurrence of the construction, using
    /// only states already verified: the failure link is `goto` applied to the failure link of the
    /// parent; the dictionary link is the failure target if that is terminal, else its dictionary
    /// link; the head is the state itself if terminal, else the failure target's head. Terminal
    /// identifiers come from walking each pattern through the trie. The exhaustive reference
    /// (`verify_structure_exhaustive`) checks the same properties by definition.
    pub fn verify_structure(&self, patterns: &[Pattern<'_>]) -> Result<(), String> {
        let n = self.num_states();
        if n == 0 || n >= NONE as usize {
            return Err(format!("state count {n} outside the checked index width"));
        }
        if self.records[0].info.depth != 0
            || self.records[0].fail != ROOT
            || self.dict[0] != NONE
            || self.records[0].info.head_len != 0
        {
            return Err("root links, depth or head are not root/none/empty".to_string());
        }

        // Tree shape: one parent per state, children after their parents, labels increasing,
        // depth one more than the parent's, and identifiers in breadth-first order.
        let mut parent: Vec<(usize, u8)> = vec![(usize::MAX, 0); n];
        for node in 0..n {
            let start = self.records[node].edge_start as usize;
            let end = self.records[node + 1].edge_start as usize;
            if self.edge_label[start..end]
                .windows(2)
                .any(|pair| pair[0] >= pair[1])
            {
                return Err(format!(
                    "state {node}: edge labels are not strictly increasing"
                ));
            }
            for edge in start..end {
                let child = self.edge_target[edge] as usize;
                if child <= node || child >= n {
                    return Err(format!(
                        "edge {node} -> {child} is out of range or not forward"
                    ));
                }
                if parent[child].0 != usize::MAX {
                    return Err(format!("state {child} has more than one parent"));
                }
                if self.records[child].info.depth != self.records[node].info.depth + 1 {
                    return Err(format!(
                        "state {child}: depth is not its parent's depth plus one"
                    ));
                }
                parent[child] = (node, self.edge_label[edge]);
            }
        }
        if let Some(orphan) = (1..n).find(|&state| parent[state].0 == usize::MAX) {
            return Err(format!("state {orphan}: unreachable"));
        }
        if let Some(state) = (1..n)
            .find(|&state| self.records[state].info.depth < self.records[state - 1].info.depth)
        {
            return Err(format!("state {state}: breadth-first order violated"));
        }

        // Terminal identifiers, from the patterns alone.
        let mut terminal = vec![NONE; n];
        for pattern in patterns {
            let mut state = ROOT;
            for &byte in pattern.bytes {
                match self.goto(state, byte) {
                    Some(next) => state = next,
                    None => {
                        return Err(format!("pattern {} is not a path in the trie", pattern.id))
                    }
                }
            }
            let index = state as usize;
            if state == ROOT || terminal[index] != NONE {
                return Err(format!("pattern {} has no state of its own", pattern.id));
            }
            terminal[index] = pattern.id;
        }
        for (state, &expected) in terminal.iter().enumerate() {
            let stored = own_id(self.records[state].info);
            if stored != expected {
                return Err(format!(
                    "state {state}: terminal {stored} != expected {expected}"
                ));
            }
        }

        // Failure, dictionary and head links, in breadth-first order. Every state consulted here
        // has a smaller identifier than the state being checked, so it has already been verified.
        for state in 1..n {
            let info = self.records[state].info;
            let (node, byte) = parent[state];
            let expected_fail = if node == ROOT as usize {
                ROOT
            } else {
                self.step_sparse(self.records[node].fail, byte)
            };
            let stored_fail = self.records[state].fail;
            if stored_fail != expected_fail {
                return Err(format!(
                    "state {state}: fail {stored_fail} != expected {expected_fail}"
                ));
            }
            let target = expected_fail as usize;
            if self.records[target].info.depth >= info.depth {
                return Err(format!("state {state}: fail is not shallower"));
            }
            let expected_dict = if terminal[target] != NONE {
                expected_fail
            } else {
                self.dict[target]
            };
            if self.dict[state] != expected_dict {
                return Err(format!(
                    "state {state}: dict {} != expected {expected_dict}",
                    self.dict[state]
                ));
            }
            let (expected_len, expected_id) = if terminal[state] != NONE {
                (info.depth, terminal[state])
            } else {
                let head = self.records[target].info;
                (head.head_len, head.head_id)
            };
            if info.head_len != expected_len || (expected_len != 0 && info.head_id != expected_id) {
                return Err(format!(
                    "state {state}: head ({}, {}) != expected ({expected_len}, {expected_id})",
                    info.head_len, info.head_id
                ));
            }
        }

        for state in 0..self.dense_states as usize {
            for byte in 0..=255u8 {
                let expected = self.step_sparse(state as u32, byte);
                let stored = self.dense[state * 256 + byte as usize];
                if stored != expected {
                    return Err(format!(
                        "dense row {state} byte {byte}: stored {stored} != expected {expected}"
                    ));
                }
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_recurrence_verifier_agrees_with_the_exhaustive_reference_and_rejects_damage() {
        let mut state = 0x2545_F491_4F6C_DD1Du64;
        let mut next = move |bound: u64| {
            state ^= state << 13;
            state ^= state >> 7;
            state ^= state << 17;
            state % bound
        };
        let alphabet = [b'a', b'b', b'c'];
        for _ in 0..300 {
            let count = 1 + next(8) as usize;
            let mut owned: Vec<Vec<u8>> = Vec::new();
            for _ in 0..count {
                let len = 1 + next(6) as usize;
                owned.push((0..len).map(|_| alphabet[next(3) as usize]).collect());
            }
            owned.sort();
            owned.dedup();
            let patterns: Vec<Pattern<'_>> = owned
                .iter()
                .enumerate()
                .map(|(index, bytes)| p(bytes, index as u32 + 1))
                .collect();

            let automaton = build(&patterns);
            assert_eq!(automaton.verify_structure(&patterns), Ok(()));
            assert_eq!(automaton.verify_structure_exhaustive(&patterns), Ok(()));

            // Damage one failure link that is not already the root: both verifiers must refuse.
            let damage = (1..automaton.num_states()).find(|&i| automaton.records[i].fail != ROOT);
            if let Some(index) = damage {
                let mut damaged = build(&patterns);
                damaged.records[index].fail = ROOT;
                assert!(damaged.verify_structure(&patterns).is_err());
                assert!(damaged.verify_structure_exhaustive(&patterns).is_err());
            }
        }
    }

    fn p(bytes: &[u8], id: u32) -> Pattern<'_> {
        Pattern { bytes, id }
    }

    fn build(patterns: &[Pattern<'_>]) -> Automaton {
        Automaton::build(patterns, Limits::ENVELOPE).expect("build")
    }

    #[test]
    fn ushers_overlapping_matches_the_contract_order() {
        let patterns = [p(b"he", 1), p(b"she", 2), p(b"his", 3), p(b"hers", 4)];
        let a = build(&patterns);
        assert_eq!(
            a.collect_overlapping(b"ushers").unwrap(),
            vec![
                Match {
                    start: 1,
                    end: 4,
                    id: 2
                },
                Match {
                    start: 2,
                    end: 4,
                    id: 1
                },
                Match {
                    start: 2,
                    end: 6,
                    id: 4
                },
            ]
        );
        a.verify_structure(&patterns).expect("structure");
    }

    #[test]
    fn leftmost_prefers_earliest_start_over_earlier_end() {
        let patterns = [p(b"bc", 1), p(b"abcd", 2)];
        let a = build(&patterns);
        assert_eq!(
            a.collect_leftmost(b"abcd").unwrap(),
            vec![Match {
                start: 0,
                end: 4,
                id: 2
            }]
        );
    }

    #[test]
    fn leftmost_resumes_after_the_chosen_match() {
        let patterns = [p(b"ab", 1), p(b"bcde", 2)];
        let a = build(&patterns);
        assert_eq!(
            a.collect_leftmost(b"abcde").unwrap(),
            vec![Match {
                start: 0,
                end: 2,
                id: 1
            }]
        );
    }

    #[test]
    fn historical_family_leftmost() {
        let patterns = [p(b"a", 1), p(b"aa", 2), p(b"aaa", 3), p(b"aaaa", 4)];
        let a = build(&patterns);
        assert_eq!(
            a.collect_leftmost(b"aaaaaaa").unwrap(),
            vec![
                Match {
                    start: 0,
                    end: 4,
                    id: 4
                },
                Match {
                    start: 4,
                    end: 7,
                    id: 3
                }
            ]
        );
        a.verify_structure(&patterns).expect("structure");
    }

    #[test]
    fn dense_prefix_and_heads_verify_on_a_two_level_trie() {
        let patterns = [
            p(b"ab", 1),
            p(b"abc", 2),
            p(b"b", 3),
            p(b"bc", 4),
            p(b"ca", 5),
        ];
        let a = build(&patterns);
        a.verify_structure(&patterns).expect("structure");
        // Hand-derived: from 0 the smallest start is 1 (ab, abc), longest abc [1,4); from 4 the
        // smallest start is 4 (ab, abc), longest abc [4,7); "ca" at [6,8) overlaps and is skipped.
        assert_eq!(
            a.collect_leftmost(b"xabcabca").unwrap(),
            vec![
                Match {
                    start: 1,
                    end: 4,
                    id: 2
                },
                Match {
                    start: 4,
                    end: 7,
                    id: 2
                }
            ]
        );
    }

    #[test]
    fn empty_inventory_and_empty_input() {
        let a = Automaton::build(&[], Limits::ENVELOPE).unwrap();
        assert_eq!(a.collect_overlapping(b"anything").unwrap(), vec![]);
        assert_eq!(a.collect_leftmost(b"anything").unwrap(), vec![]);
        let patterns = [p(b"a", 1)];
        let b = build(&patterns);
        assert_eq!(b.collect_leftmost(b"").unwrap(), vec![]);
        assert_eq!(b.collect_overlapping(b"").unwrap(), vec![]);
    }

    #[test]
    fn refusal_of_empty_duplicate_reserved_and_oversized() {
        assert_eq!(
            Automaton::build(&[p(b"", 1)], Limits::ENVELOPE).unwrap_err(),
            BuildError::EmptyPattern { index: 0 }
        );
        assert_eq!(
            Automaton::build(&[p(b"x", 1), p(b"x", 2)], Limits::ENVELOPE).unwrap_err(),
            BuildError::DuplicatePattern { index: 1, first: 0 }
        );
        assert_eq!(
            Automaton::build(&[p(b"x", NONE)], Limits::ENVELOPE).unwrap_err(),
            BuildError::IdentifierReserved { index: 0 }
        );
        let long = vec![b'a'; 257];
        assert_eq!(
            Automaton::build(
                &[Pattern {
                    bytes: &long,
                    id: 1
                }],
                Limits::ENVELOPE
            )
            .unwrap_err(),
            BuildError::PatternTooLong {
                index: 0,
                len: 257,
                max: 256
            }
        );
    }

    #[test]
    fn kernel_depth_cap_refuses_patterns_longer_than_u16() {
        let unlimited = Limits {
            max_pattern_bytes: usize::MAX,
            ..Limits::ENVELOPE
        };
        let long = vec![b'a'; MAX_PATTERN_BYTES + 1];
        assert_eq!(
            Automaton::build(
                &[Pattern {
                    bytes: &long,
                    id: 1
                }],
                unlimited
            )
            .unwrap_err(),
            BuildError::PatternTooLong {
                index: 0,
                len: MAX_PATTERN_BYTES + 1,
                max: MAX_PATTERN_BYTES
            }
        );
    }

    #[test]
    fn limits_are_enforced_with_typed_errors() {
        let small = Limits {
            max_pattern_bytes: 256,
            max_patterns: 1,
            max_total_pattern_bytes: 1 << 20,
            max_states: 1 << 26,
        };
        assert_eq!(
            Automaton::build(&[p(b"a", 1), p(b"b", 2)], small).unwrap_err(),
            BuildError::TooManyPatterns { count: 2, max: 1 }
        );
        let tight_total = Limits {
            max_total_pattern_bytes: 3,
            ..Limits::ENVELOPE
        };
        assert_eq!(
            Automaton::build(&[p(b"abcd", 1)], tight_total).unwrap_err(),
            BuildError::TotalPatternBytesExceeded { total: 4, max: 3 }
        );
        let tight_states = Limits {
            max_states: 3,
            ..Limits::ENVELOPE
        };
        assert_eq!(
            Automaton::build(&[p(b"abcd", 1)], tight_states).unwrap_err(),
            BuildError::StateLimitExceeded { max: 3 }
        );
    }

    #[test]
    fn budget_and_cancellation_are_reported_not_hidden() {
        let patterns = [p(b"a", 1)];
        let a = build(&patterns);
        let mut scratch = Scratch::new();
        let report = a
            .leftmost_longest(b"aaaa", &mut scratch, Budget { max_matches: 2 }, |_| {
                Control::Continue
            })
            .unwrap();
        assert_eq!(report.matches, 2);
        assert_eq!(
            report.completion,
            Completion::Incomplete(StopReason::MatchBudget)
        );
        let exact = a
            .leftmost_longest(b"aaaa", &mut scratch, Budget { max_matches: 4 }, |_| {
                Control::Continue
            })
            .unwrap();
        assert_eq!(exact.completion, Completion::Complete);
        let cancelled = a
            .overlapping(b"aaaa", Budget::UNLIMITED, |_| Control::Stop)
            .unwrap();
        assert_eq!(
            cancelled.completion,
            Completion::Incomplete(StopReason::Cancelled)
        );
    }

    #[test]
    fn input_limit_is_refused() {
        let a = build(&[p(b"a", 1)]);
        let mut scratch = Scratch::new();
        let big = vec![0u8; MAX_INPUT_BYTES + 1];
        assert_eq!(
            a.leftmost_longest(&big, &mut scratch, Budget::UNLIMITED, |_| Control::Continue),
            Err(ScanError::InputTooLarge {
                len: MAX_INPUT_BYTES + 1,
                max: MAX_INPUT_BYTES
            })
        );
    }

    #[test]
    fn scratch_is_reusable_across_automata_of_different_sizes() {
        let big = build(&[p(b"abcdefghij", 1)]);
        let small = build(&[p(b"x", 2)]);
        let mut scratch = Scratch::new();
        let first = big
            .leftmost_longest(b"zzabcdefghijzz", &mut scratch, Budget::UNLIMITED, |_| {
                Control::Continue
            })
            .unwrap();
        let second = small
            .leftmost_longest(b"axbx", &mut scratch, Budget::UNLIMITED, |_| {
                Control::Continue
            })
            .unwrap();
        assert_eq!(first.matches, 1);
        assert_eq!(second.matches, 2);
    }

    #[test]
    fn automaton_is_send_and_sync_and_construction_is_deterministic() {
        fn assert_send_sync<T: Send + Sync>() {}
        assert_send_sync::<Automaton>();
        let patterns = [p(b"he", 1), p(b"she", 2), p(b"his", 3), p(b"hers", 4)];
        let a = build(&patterns);
        let b = build(&patterns);
        assert_eq!(format!("{a:?}"), format!("{b:?}"));
        assert_eq!(a.stats(), b.stats());
    }
}
