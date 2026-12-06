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
//! Representation (treatment R0, the sparse reference): every state owns a sorted list of
//! `(byte, target)` edges. Each state carries a failure link, a dictionary link to the nearest
//! proper suffix that is terminal, the terminal identifier if any, and its depth.

#![forbid(unsafe_code)]

use std::collections::VecDeque;

/// Sentinel for "no state", "no identifier", and "no link".
pub const NONE: u32 = u32::MAX;
const ROOT: u32 = 0;

/// Largest input accepted by one scan. Offsets are `u32` with checked arithmetic.
pub const MAX_INPUT_BYTES: usize = 1 << 30;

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

#[derive(Clone, Debug)]
struct State {
    edges: Vec<(u8, u32)>,
    fail: u32,
    dict: u32,
    term: u32,
    depth: u32,
}

impl State {
    fn new(depth: u32) -> Self {
        State {
            edges: Vec::new(),
            fail: ROOT,
            dict: NONE,
            term: NONE,
            depth,
        }
    }
}

#[derive(Clone, Copy, Debug)]
struct Slot {
    start: u32,
    end: u32,
    id: u32,
}

const EMPTY_SLOT: Slot = Slot {
    start: NONE,
    end: NONE,
    id: NONE,
};

/// Reusable scratch storage for leftmost-longest scans. Keep one per thread and reuse it:
/// after the first scan of a given automaton size, scans allocate nothing.
#[derive(Debug, Default)]
pub struct Scratch {
    slots: Vec<Slot>,
}

impl Scratch {
    pub fn new() -> Self {
        Self::default()
    }
}

/// An immutable compiled automaton. It is `Send + Sync` and may be shared across threads.
#[derive(Debug)]
pub struct Automaton {
    states: Vec<State>,
    max_pattern_len: usize,
    outputs: usize,
    transitions: usize,
}

#[inline]
fn goto(states: &[State], state: u32, byte: u8) -> Option<u32> {
    let edges = &states[state as usize].edges;
    edges
        .binary_search_by_key(&byte, |edge| edge.0)
        .ok()
        .map(|index| edges[index].1)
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
        let mut total = 0usize;
        let mut max_pattern_len = 0usize;
        for (index, pattern) in patterns.iter().enumerate() {
            if pattern.bytes.is_empty() {
                return Err(BuildError::EmptyPattern { index });
            }
            if pattern.bytes.len() > limits.max_pattern_bytes {
                return Err(BuildError::PatternTooLong {
                    index,
                    len: pattern.bytes.len(),
                    max: limits.max_pattern_bytes,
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
        let mut states = vec![State::new(0)];
        let mut first_index: Vec<usize> = vec![usize::MAX];
        for (index, pattern) in patterns.iter().enumerate() {
            let mut current = ROOT as usize;
            for &byte in pattern.bytes {
                let existing = states[current]
                    .edges
                    .iter()
                    .find(|edge| edge.0 == byte)
                    .map(|edge| edge.1);
                current = match existing {
                    Some(target) => target as usize,
                    None => {
                        if states.len() >= state_cap {
                            return Err(BuildError::StateLimitExceeded { max: state_cap });
                        }
                        let depth = states[current].depth + 1;
                        states.push(State::new(depth));
                        first_index.push(usize::MAX);
                        let target = states.len() - 1;
                        states[current].edges.push((byte, target as u32));
                        target
                    }
                };
            }
            if states[current].term != NONE {
                return Err(BuildError::DuplicatePattern {
                    index,
                    first: first_index[current],
                });
            }
            states[current].term = pattern.id;
            first_index[current] = index;
        }

        for state in &mut states {
            state.edges.sort_unstable_by_key(|edge| edge.0);
        }
        let transitions: usize = states.iter().map(|state| state.edges.len()).sum();
        let outputs = states.iter().filter(|state| state.term != NONE).count();

        // Breadth-first order guarantees that a parent is processed before its children, and
        // that every failure target (a shallower state) has already been completed.
        let mut order = Vec::with_capacity(states.len());
        let mut queue = VecDeque::new();
        queue.push_back(ROOT);
        while let Some(node) = queue.pop_front() {
            order.push(node);
            for &(_, child) in &states[node as usize].edges {
                queue.push_back(child);
            }
        }
        for &node in &order {
            let edges = states[node as usize].edges.clone();
            for (byte, child) in edges {
                let fail = if node == ROOT {
                    ROOT
                } else {
                    let mut candidate = states[node as usize].fail;
                    loop {
                        if let Some(target) = goto(&states, candidate, byte) {
                            break target;
                        }
                        if candidate == ROOT {
                            break ROOT;
                        }
                        candidate = states[candidate as usize].fail;
                    }
                };
                let dict = if states[fail as usize].term != NONE {
                    fail
                } else {
                    states[fail as usize].dict
                };
                let child_state = &mut states[child as usize];
                child_state.fail = fail;
                child_state.dict = dict;
            }
        }

        #[cfg(feature = "fault-injection")]
        if fault_mode() == 1 {
            for state in &mut states {
                state.fail = ROOT;
            }
        }

        Ok(Automaton {
            states,
            max_pattern_len,
            outputs,
            transitions,
        })
    }

    /// Structural statistics. `retained_bytes` counts the capacities of the owned vectors.
    pub fn stats(&self) -> Stats {
        let state_bytes = self.states.capacity() * std::mem::size_of::<State>();
        let edge_bytes: usize = self
            .states
            .iter()
            .map(|state| state.edges.capacity() * std::mem::size_of::<(u8, u32)>())
            .sum();
        Stats {
            states: self.states.len(),
            transitions: self.transitions,
            outputs: self.outputs,
            max_pattern_len: self.max_pattern_len,
            retained_bytes: std::mem::size_of::<Self>() + state_bytes + edge_bytes,
        }
    }

    /// Automaton transition with failure fallback.
    #[inline]
    fn step(&self, mut state: u32, byte: u8) -> u32 {
        loop {
            if let Some(target) = goto(&self.states, state, byte) {
                return target;
            }
            if state == ROOT {
                return ROOT;
            }
            state = self.states[state as usize].fail;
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
                let current = &self.states[node as usize];
                let suppressed = (first && fault == 2) || (!first && fault == 3);
                if current.term != NONE && !suppressed {
                    if matches >= budget.max_matches {
                        return Ok(ScanReport {
                            matches,
                            completion: Completion::Incomplete(StopReason::MatchBudget),
                        });
                    }
                    let m = adjust(
                        Match {
                            start: end - current.depth,
                            end,
                            id: current.term,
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
                node = current.dict;
            }
        }
        Ok(ScanReport {
            matches,
            completion: Completion::Complete,
        })
    }

    /// Leftmost-longest, non-overlapping recognition (the Alex contract, section 5).
    ///
    /// Bounded arbitration: a candidate at start `s` is final once `s + max_pattern_len` is no
    /// greater than the current end, because no later occurrence can then start at or before `s`.
    /// Candidates live in a ring of `max_pattern_len + 1` slots, indexed by start, so the working
    /// set is fixed by the longest pattern and does not grow with the input.
    pub fn leftmost_longest<F>(
        &self,
        haystack: &[u8],
        scratch: &mut Scratch,
        budget: Budget,
        mut on_match: F,
    ) -> Result<ScanReport, ScanError>
    where
        F: FnMut(Match) -> Control,
    {
        check_len(haystack)?;
        let fault = fault_mode();
        let l = self.max_pattern_len;
        if l == 0 {
            return Ok(ScanReport {
                matches: 0,
                completion: Completion::Complete,
            });
        }
        let w = l + 1;
        if scratch.slots.len() < w {
            scratch.slots.resize(w, EMPTY_SLOT);
        }
        for slot in &mut scratch.slots[..w] {
            *slot = EMPTY_SLOT;
        }
        let mut arbiter = Arbiter {
            slots: &mut scratch.slots[..w],
            w,
            l,
            pending: None,
            resume: 0,
            matches: 0,
            budget,
            fault,
        };
        let mut state = ROOT;
        let mut end: u32 = 0;
        for &byte in haystack {
            state = self.step(state, byte);
            end += 1;
            let mut node = state;
            let mut first = true;
            while node != NONE {
                let current = &self.states[node as usize];
                let suppressed = (first && fault == 2) || (!first && fault == 3);
                if current.term != NONE && !suppressed {
                    arbiter.record(end - current.depth, end, current.term);
                }
                first = false;
                node = current.dict;
            }
            if let Some(stop) = arbiter.drain(end, false, &mut on_match) {
                return Ok(ScanReport {
                    matches: arbiter.matches,
                    completion: Completion::Incomplete(stop),
                });
            }
        }
        if let Some(stop) = arbiter.drain(end, true, &mut on_match) {
            return Ok(ScanReport {
                matches: arbiter.matches,
                completion: Completion::Incomplete(stop),
            });
        }
        Ok(ScanReport {
            matches: arbiter.matches,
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

    /// Verifies the construction invariants (directive §22) against the original inventory.
    /// This is a verification instrument. It rebuilds each state's string from the trie and
    /// checks the automaton's links against their definitions:
    /// - root and transition validity; strictly increasing edge labels;
    /// - prefix-path correspondence (depth equals string length);
    /// - failure link = longest proper suffix that is a trie state (and therefore shorter);
    /// - dictionary link = longest proper suffix that is terminal;
    /// - terminal identifier = the identifier of the pattern equal to the state's string.
    pub fn verify_structure(&self, patterns: &[Pattern<'_>]) -> Result<(), String> {
        use std::collections::HashMap;
        let n = self.states.len();
        if n == 0 || n >= NONE as usize {
            return Err(format!("state count {n} outside the checked index width"));
        }
        let mut strings: Vec<Vec<u8>> = vec![Vec::new(); n];
        let mut seen = vec![false; n];
        seen[0] = true;
        let mut stack = vec![ROOT];
        while let Some(node) = stack.pop() {
            for &(byte, child) in &self.states[node as usize].edges {
                let ci = child as usize;
                if ci >= n {
                    return Err(format!("edge {node} -{byte}-> {child} is out of range"));
                }
                if seen[ci] {
                    return Err(format!("state {child} has more than one parent"));
                }
                seen[ci] = true;
                let mut s = strings[node as usize].clone();
                s.push(byte);
                strings[ci] = s;
                stack.push(child);
            }
        }
        if seen.iter().any(|reached| !reached) {
            return Err("unreachable state".to_string());
        }
        let index_of: HashMap<&[u8], usize> = strings
            .iter()
            .enumerate()
            .map(|(i, s)| (s.as_slice(), i))
            .collect();
        let expected_ids: HashMap<&[u8], u32> = patterns.iter().map(|p| (p.bytes, p.id)).collect();

        for (i, state) in self.states.iter().enumerate() {
            if state.edges.windows(2).any(|pair| pair[0].0 >= pair[1].0) {
                return Err(format!(
                    "state {i}: edge labels are not strictly increasing"
                ));
            }
            if state.depth as usize != strings[i].len() {
                return Err(format!(
                    "state {i}: depth {} != string length {}",
                    state.depth,
                    strings[i].len()
                ));
            }
            let expected_term = expected_ids
                .get(strings[i].as_slice())
                .copied()
                .unwrap_or(NONE);
            if state.term != expected_term {
                return Err(format!(
                    "state {i}: terminal {} != expected {expected_term}",
                    state.term
                ));
            }
            if i == 0 {
                if state.fail != ROOT || state.dict != NONE {
                    return Err("root links are not root/none".to_string());
                }
                continue;
            }
            // Proper suffixes, longest first. The empty suffix (the root) always exists, so the
            // failure search always finds a state.
            let s = &strings[i];
            let mut expected_fail: Option<u32> = None;
            let mut expected_dict: Option<u32> = None;
            for cut in 1..=s.len() {
                if let Some(&j) = index_of.get(&s[cut..]) {
                    if expected_fail.is_none() {
                        expected_fail = Some(j as u32);
                    }
                    if expected_dict.is_none() && self.states[j].term != NONE {
                        expected_dict = Some(j as u32);
                    }
                    if expected_fail.is_some() && expected_dict.is_some() {
                        break;
                    }
                }
            }
            let expected_fail = expected_fail.unwrap_or(ROOT);
            let expected_dict = expected_dict.unwrap_or(NONE);
            if state.fail != expected_fail {
                return Err(format!(
                    "state {i}: fail {} != expected {expected_fail}",
                    state.fail
                ));
            }
            if state.dict != expected_dict {
                return Err(format!(
                    "state {i}: dict {} != expected {expected_dict}",
                    state.dict
                ));
            }
            if self.states[state.fail as usize].depth >= state.depth {
                return Err(format!("state {i}: fail is not shallower"));
            }
        }
        Ok(())
    }
}

/// Bounded leftmost-longest arbitration over the ring of candidate slots.
struct Arbiter<'a> {
    slots: &'a mut [Slot],
    w: usize,
    l: usize,
    pending: Option<u32>,
    resume: u32,
    matches: u64,
    budget: Budget,
    fault: u8,
}

impl Arbiter<'_> {
    /// Records one occurrence `[start, end)` with identifier `id`. Occurrences that start before
    /// the resume point are discarded: they overlap a match already delivered.
    fn record(&mut self, start: u32, end: u32, id: u32) {
        if start < self.resume {
            return;
        }
        let index = start as usize % self.w;
        let slot = &mut self.slots[index];
        let keep_existing = self.fault == 7 && slot.start == start;
        if !keep_existing {
            *slot = Slot { start, end, id };
        }
        self.pending = Some(self.pending.map_or(start, |p| p.min(start)));
    }

    /// Delivers candidates that are final. With `forced`, every pending candidate is final,
    /// which is the end of input. Otherwise a candidate at `s` is final once `s + l <= end`.
    fn drain<F>(&mut self, end: u32, forced: bool, on_match: &mut F) -> Option<StopReason>
    where
        F: FnMut(Match) -> Control,
    {
        while let Some(start) = self.pending {
            if !forced && (start as usize) + self.l > end as usize {
                break;
            }
            if self.matches >= self.budget.max_matches {
                return Some(StopReason::MatchBudget);
            }
            let slot = self.slots[start as usize % self.w];
            debug_assert_eq!(slot.start, start);
            self.slots[start as usize % self.w].start = NONE;
            self.matches += 1;
            self.resume = slot.end;
            let m = adjust(
                Match {
                    start,
                    end: slot.end,
                    id: slot.id,
                },
                self.fault,
            );
            if on_match(m) == Control::Stop {
                return Some(StopReason::Cancelled);
            }
            // Every pending candidate lies in [end - l, end] (proved by the drain invariant), so
            // the scan for the next candidate never needs to look further back than that.
            let from = self.resume.max(end.saturating_sub(self.l as u32));
            self.pending = (from..=end).find(|&s| self.slots[s as usize % self.w].start == s);
        }
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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
