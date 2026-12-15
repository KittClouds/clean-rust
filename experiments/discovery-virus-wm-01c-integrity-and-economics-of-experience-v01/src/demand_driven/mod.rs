//! Stage C1 & C1-B: Demand-Driven Exact Attention, Zero-Copy Candidate Borrowing,
//! Interned Contiguous Postings, Exact Lossless Stopping (`AT1`/`AT2`), and
//! Relationship Sufficiency Factorization (`DD1..DD4`, `AQ-R0..R4`).
//!
//! HARD DATA-TYPE FIREWALL:
//! Zero gold spans, gold labels, coreference clusters, corpus/source labels, or
//! evaluator masks anywhere in this module. Accepts strictly target-blind text,
//! frozen `DVRVGEN2` Pass-1 observables, and `ExactRecognitionEngine` workspaces.
//!
//! Binding Refinements enforced:
//! - Refinement 1: Zero-copy `DD1` borrowing (`&'a str` slices + checked `u32` `WitnessHandle`
//!   with overflow validation, interned `u32` surface IDs, contiguous position-sorted CSR
//!   postings, reusable `DemandScratchArena`, ZERO per-candidate owned `String` allocations).
//! - Refinement 2: `AT2_EXACT_ELIGIBILITY_EXIT` is provably lossless (`0` decision diffs vs
//!   contracted `DR7_SP7_RG3`) and strictly separated from any changed-policy comparator.
//! - Refinement 5: Clear separation of exact-parity arms (`DD3_CAP3 + AT1 + AT2`) from
//!   changed-policy arms (`DD4`, `AQ-R0..R2`, `AQ-R4`).

use std::fmt;

use crate::acquisition::{
    AcquisitionConfig, AcquisitionRule, OperationalCandidate, OperationalDocument,
};
use crate::candidates::CandidateSpan;
use crate::corpus_synth::EntityClass;
use crate::eligibility::{
    CandidateCorrectionDelta, EligibilityConfig, PostCorrectionCandidate, SelectivePolicy,
};
use crate::exact_register::{
    BindingHypothesis, CompetingHypothesisSummary, EvictionPolicy, ExecutionMode,
    RegisterComparator, RegisterConfig, RetainedCapacity, WitnessEntry,
};
use crate::frontier_and_eval::RidgeSystem;
use crate::head_abi::ComposedCapsule;
use crate::json::Json;
use crate::kernel::{
    emit_base_cached_fids, emit_rf1_stack, emit_rf3_zero_alloc, KernelScratch, KernelTables,
    EMPTY_FID,
};
use crate::kernel_m2::{stable_log_softmax_4, stable_sigmoid, RecognitionDisposition};
use crate::lifecycle::{PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256};
use crate::recognition::{DocContextScratch, ExactFrontendWorkspace, ExactRecognitionEngine};
use crate::regime::{
    ObservableRegimeClass, ObservableRegimeTelemetry, RegimeModulation, RegimePolicy,
};
use crate::token::{SentencePolicy, TokenSpan, SHAPE_ALL_UPPER, SHAPE_UPPER_START};

/// Sentinel for absent interned IDs, bucket indices, and posting links.
pub const EMPTY_ID: u32 = u32::MAX;

/// Checked dense 32-bit handle referencing a candidate inside `DemandScratchArena::candidates`.
/// `WitnessHandle(u32::MAX)` is reserved as `EMPTY`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct WitnessHandle(pub u32);

impl WitnessHandle {
    pub const EMPTY: Self = Self(EMPTY_ID);

    #[inline(always)]
    pub fn try_from_usize(idx: usize) -> Result<Self, DemandError> {
        if idx >= EMPTY_ID as usize {
            return Err(DemandError::CandidateIndexOverflow { value: idx });
        }
        Ok(Self(idx as u32))
    }

    #[inline(always)]
    pub const fn as_usize(self) -> usize {
        self.0 as usize
    }

    #[inline(always)]
    pub const fn is_empty(self) -> bool {
        self.0 == EMPTY_ID
    }
}

/// Fail-closed error type for span handle validation, UTF-8 boundaries, generation binding,
/// and anti-leakage / causal invariants.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum DemandError {
    SpanOffsetOverflow {
        field: &'static str,
        value: usize,
    },
    CandidateIndexOverflow {
        value: usize,
    },
    InvalidSpanRange {
        start: u32,
        end: u32,
        text_len: usize,
    },
    InvalidUtf8Boundary {
        start: u32,
        end: u32,
    },
    GenerationMismatch {
        expected_id: String,
        actual_id: String,
        expected_sha256: String,
        actual_sha256: String,
    },
    CrossDocLeakage {
        active_keys: usize,
        active_witnesses: usize,
    },
    SelfOrOverlapLeak {
        target_idx: u32,
        witness_idx: u32,
    },
    CausalOrderViolation {
        target_idx: u32,
        witness_idx: u32,
    },
}

impl fmt::Display for DemandError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::SpanOffsetOverflow { field, value } => {
                write!(f, "u32 overflow on {field}: {value} > {}", u32::MAX)
            }
            Self::CandidateIndexOverflow { value } => {
                write!(f, "WitnessHandle u32 overflow: {value} >= {}", EMPTY_ID)
            }
            Self::InvalidSpanRange {
                start,
                end,
                text_len,
            } => write!(
                f,
                "invalid span range [{start}..{end}) for text_len={text_len}"
            ),
            Self::InvalidUtf8Boundary { start, end } => {
                write!(f, "non-UTF-8 char boundary in span [{start}..{end})")
            }
            Self::GenerationMismatch {
                expected_id,
                actual_id,
                expected_sha256,
                actual_sha256,
            } => write!(
                f,
                "generation mismatch: expected ({expected_id}, {expected_sha256}), got ({actual_id}, {actual_sha256})"
            ),
            Self::CrossDocLeakage {
                active_keys,
                active_witnesses,
            } => write!(
                f,
                "cross-doc leakage after reset: keys={active_keys}, witnesses={active_witnesses}"
            ),
            Self::SelfOrOverlapLeak {
                target_idx,
                witness_idx,
            } => write!(
                f,
                "self/overlap witness leak: target={target_idx}, witness={witness_idx}"
            ),
            Self::CausalOrderViolation {
                target_idx,
                witness_idx,
            } => write!(
                f,
                "causal ordering violation: target={target_idx}, future witness={witness_idx}"
            ),
        }
    }
}

impl std::error::Error for DemandError {}

#[inline(always)]
pub fn checked_u32(field: &'static str, value: usize) -> Result<u32, DemandError> {
    if value > u32::MAX as usize {
        Err(DemandError::SpanOffsetOverflow { field, value })
    } else {
        Ok(value as u32)
    }
}

#[inline(always)]
pub fn validate_utf8_span(text: &str, start: u32, end: u32) -> Result<&str, DemandError> {
    let s = start as usize;
    let e = end as usize;
    if s > e || e > text.len() {
        return Err(DemandError::InvalidSpanRange {
            start,
            end,
            text_len: text.len(),
        });
    }
    if !text.is_char_boundary(s) || !text.is_char_boundary(e) {
        return Err(DemandError::InvalidUtf8Boundary { start, end });
    }
    Ok(&text[s..e])
}

// ============================================================================
// 1. Zero-Copy Collision-Safe Surface Interner (Reusable Across Documents)
// ============================================================================

#[derive(Clone, Copy, Debug)]
struct InternSlot {
    hash: u64,
    id: u32,
}

impl InternSlot {
    const EMPTY: Self = Self {
        hash: 0,
        id: EMPTY_ID,
    };
}

#[inline(always)]
fn fnv1a_mix64(bytes: &[u8]) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64;
    for &b in bytes {
        h ^= b as u64;
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    h ^= h >> 30;
    h = h.wrapping_mul(0xbf58_476d_1ce4_e5b9);
    h ^= h >> 27;
    h = h.wrapping_mul(0x94d0_49bb_1331_11eb);
    h ^ (h >> 31)
}

/// Zero-copy-friendly flat arena string interner with exact byte verification on lookup
/// (100% immune to 64-bit hash collisions) and O(active_keys) capacity-retaining reset.
#[derive(Clone, Debug)]
pub struct SurfaceInterner {
    bytes: Vec<u8>,
    spans: Vec<(u32, u32)>,
    slots: Vec<InternSlot>,
    mask: usize,
    dirty_slots: Vec<u32>,
    lower_scratch: Vec<u8>,
    /// Optional forced hash override used strictly in unit tests to verify collision safety.
    #[cfg(test)]
    force_hash: Option<u64>,
}

impl Default for SurfaceInterner {
    fn default() -> Self {
        Self::with_capacity(256, 2048)
    }
}

impl SurfaceInterner {
    pub fn with_capacity(min_keys: usize, byte_cap: usize) -> Self {
        let cap = (min_keys.saturating_mul(3).max(64)).next_power_of_two();
        Self {
            bytes: Vec::with_capacity(byte_cap),
            spans: Vec::with_capacity(min_keys),
            slots: vec![InternSlot::EMPTY; cap],
            mask: cap - 1,
            dirty_slots: Vec::with_capacity(min_keys),
            lower_scratch: Vec::new(),
            #[cfg(test)]
            force_hash: None,
        }
    }

    #[inline(always)]
    fn hash_bytes(&self, b: &[u8]) -> u64 {
        #[cfg(test)]
        if let Some(fh) = self.force_hash {
            return fh;
        }
        fnv1a_mix64(b)
    }

    #[inline(always)]
    pub fn len(&self) -> usize {
        self.spans.len()
    }

    #[inline(always)]
    pub fn is_empty(&self) -> bool {
        self.spans.is_empty()
    }

    #[inline(always)]
    pub fn resolve_bytes(&self, id: u32) -> &[u8] {
        let (start, len) = self.spans[id as usize];
        &self.bytes[start as usize..(start + len) as usize]
    }

    #[inline(always)]
    pub fn resolve(&self, id: u32) -> &str {
        let b = self.resolve_bytes(id);
        // All inserted slices are validated UTF-8 (&str or ASCII-lowercased &str).
        std::str::from_utf8(b).unwrap_or("")
    }

    fn grow_table(&mut self) {
        let new_cap = (self.slots.len() * 2).max(64);
        let new_mask = new_cap - 1;
        let mut new_slots = vec![InternSlot::EMPTY; new_cap];
        self.dirty_slots.clear();
        for (id_usize, &(start, len)) in self.spans.iter().enumerate() {
            let b = &self.bytes[start as usize..(start + len) as usize];
            let h = self.hash_bytes(b);
            let mut pos = (h as usize) & new_mask;
            loop {
                if new_slots[pos].id == EMPTY_ID {
                    new_slots[pos] = InternSlot {
                        hash: h,
                        id: id_usize as u32,
                    };
                    self.dirty_slots.push(pos as u32);
                    break;
                }
                pos = (pos + 1) & new_mask;
            }
        }
        self.slots = new_slots;
        self.mask = new_mask;
    }

    fn intern_bytes(&mut self, probe: &[u8]) -> Result<u32, DemandError> {
        if (self.spans.len() + 1) * 5 >= self.slots.len() * 2 {
            self.grow_table();
        }
        let h = self.hash_bytes(probe);
        let mut pos = (h as usize) & self.mask;
        loop {
            let slot = self.slots[pos];
            if slot.id == EMPTY_ID {
                let start = checked_u32("interner_byte_offset", self.bytes.len())?;
                let len = checked_u32("interner_byte_len", probe.len())?;
                let id = WitnessHandle::try_from_usize(self.spans.len())?.0;
                self.bytes.extend_from_slice(probe);
                self.spans.push((start, len));
                self.slots[pos] = InternSlot { hash: h, id };
                self.dirty_slots.push(pos as u32);
                return Ok(id);
            }
            if slot.hash == h {
                let (s, l) = self.spans[slot.id as usize];
                if &self.bytes[s as usize..(s + l) as usize] == probe {
                    return Ok(slot.id);
                }
            }
            pos = (pos + 1) & self.mask;
        }
    }

    #[inline]
    pub fn intern_str(&mut self, s: &str) -> Result<u32, DemandError> {
        self.intern_bytes(s.as_bytes())
    }

    /// Intern `s.to_ascii_lowercase()` with ZERO heap allocation for spans `<= 256` bytes.
    #[inline]
    pub fn intern_ascii_lower(&mut self, s: &str) -> Result<u32, DemandError> {
        let sb = s.as_bytes();
        if !sb.iter().any(|b| b.is_ascii_uppercase()) {
            return self.intern_bytes(sb);
        }
        if sb.len() <= 256 {
            let mut stack_buf = [0u8; 256];
            for (dst, &src) in stack_buf.iter_mut().zip(sb.iter()) {
                *dst = src.to_ascii_lowercase();
            }
            return self.intern_bytes(&stack_buf[..sb.len()]);
        }
        // Reusable fallback buffer for >256B spans (no per-call String alloc!)
        self.lower_scratch.clear();
        self.lower_scratch.reserve(sb.len());
        for &b in sb {
            self.lower_scratch.push(b.to_ascii_lowercase());
        }
        let mut tmp = std::mem::take(&mut self.lower_scratch);
        let res = self.intern_bytes(&tmp);
        tmp.clear();
        self.lower_scratch = tmp;
        res
    }

    #[inline]
    fn lookup_bytes(&self, probe: &[u8]) -> Option<u32> {
        if self.spans.is_empty() {
            return None;
        }
        let h = self.hash_bytes(probe);
        let mut pos = (h as usize) & self.mask;
        loop {
            let slot = self.slots[pos];
            if slot.id == EMPTY_ID {
                return None;
            }
            if slot.hash == h {
                let (s, l) = self.spans[slot.id as usize];
                if &self.bytes[s as usize..(s + l) as usize] == probe {
                    return Some(slot.id);
                }
            }
            pos = (pos + 1) & self.mask;
        }
    }

    #[inline]
    pub fn lookup_str(&self, s: &str) -> Option<u32> {
        self.lookup_bytes(s.as_bytes())
    }

    /// Pure `&self` lookup of `s.to_ascii_lowercase()` with ZERO heap allocation for `<= 256` B.
    #[inline]
    pub fn lookup_ascii_lower(&self, s: &str) -> Option<u32> {
        if self.spans.is_empty() {
            return None;
        }
        let sb = s.as_bytes();
        if !sb.iter().any(|b| b.is_ascii_uppercase()) {
            return self.lookup_bytes(sb);
        }
        if sb.len() <= 256 {
            let mut stack_buf = [0u8; 256];
            for (dst, &src) in stack_buf.iter_mut().zip(sb.iter()) {
                *dst = src.to_ascii_lowercase();
            }
            return self.lookup_bytes(&stack_buf[..sb.len()]);
        }
        let lowered: Vec<u8> = sb.iter().map(|b| b.to_ascii_lowercase()).collect();
        self.lookup_bytes(&lowered)
    }

    /// Capacity-retaining O(active_keys) reset: zero `free()` churn across documents.
    pub fn reset(&mut self) {
        for &pos in &self.dirty_slots {
            self.slots[pos as usize] = InternSlot::EMPTY;
        }
        self.dirty_slots.clear();
        self.bytes.clear();
        self.spans.clear();
        self.lower_scratch.clear();
    }

    pub fn allocated_bytes(&self) -> usize {
        self.bytes.capacity()
            + self.spans.capacity() * std::mem::size_of::<(u32, u32)>()
            + self.slots.capacity() * std::mem::size_of::<InternSlot>()
            + self.dirty_slots.capacity() * std::mem::size_of::<u32>()
            + self.lower_scratch.capacity()
    }
}

// ============================================================================
// 2. Contiguous Position-Sorted CSR Postings & Streaming Causal Slab Postings
// ============================================================================

/// Contiguous position-sorted Compressed Sparse Row (CSR) posting list.
/// ZERO per-key `Vec` heap allocations; retains capacity across document resets.
#[derive(Clone, Debug, Default)]
pub struct CsrPostings {
    counts: Vec<u32>,
    offsets: Vec<u32>,
    cursors: Vec<u32>,
    entries: Vec<WitnessHandle>,
    temp_pairs: Vec<(u32, WitnessHandle)>,
}

impl CsrPostings {
    #[inline]
    pub fn reset(&mut self) {
        self.counts.clear();
        self.offsets.clear();
        self.cursors.clear();
        self.entries.clear();
        self.temp_pairs.clear();
    }

    #[inline]
    pub fn push_pair(&mut self, key_id: u32, handle: WitnessHandle) {
        self.temp_pairs.push((key_id, handle));
    }

    /// Finalize pairs pushed in ascending document order into contiguous position-sorted slices.
    pub fn finalize(&mut self, num_keys: usize) {
        self.counts.clear();
        self.counts.resize(num_keys, 0);
        for &(k, _) in &self.temp_pairs {
            if (k as usize) < num_keys {
                self.counts[k as usize] += 1;
            }
        }
        self.offsets.clear();
        self.offsets.reserve(num_keys + 1);
        self.cursors.clear();
        self.cursors.reserve(num_keys);
        let mut acc = 0u32;
        for &c in &self.counts {
            self.offsets.push(acc);
            self.cursors.push(acc);
            acc = acc.saturating_add(c);
        }
        self.offsets.push(acc);

        self.entries.clear();
        self.entries.resize(acc as usize, WitnessHandle::EMPTY);
        for &(k, h) in &self.temp_pairs {
            if (k as usize) < num_keys {
                let dst = self.cursors[k as usize] as usize;
                self.entries[dst] = h;
                self.cursors[k as usize] += 1;
            }
        }
        self.temp_pairs.clear();
    }

    #[inline(always)]
    pub fn get(&self, key_id: u32) -> &[WitnessHandle] {
        let k = key_id as usize;
        if k + 1 >= self.offsets.len() {
            return &[];
        }
        let s = self.offsets[k] as usize;
        let e = self.offsets[k + 1] as usize;
        &self.entries[s..e]
    }

    #[inline(always)]
    pub fn total_entries(&self) -> usize {
        self.entries.len()
    }

    pub fn allocated_bytes(&self) -> usize {
        (self.counts.capacity() + self.offsets.capacity() + self.cursors.capacity())
            * std::mem::size_of::<u32>()
            + self.entries.capacity() * std::mem::size_of::<WitnessHandle>()
            + self.temp_pairs.capacity() * std::mem::size_of::<(u32, WitnessHandle)>()
    }
}

/// Flat intrusive linked-slab posting list for strictly streaming `CausalPrefixOnly` mode.
/// O(1) append as each witness arrives, ZERO per-key `Vec` allocs, retains capacity on reset.
#[derive(Clone, Debug, Default)]
pub struct SlabPostings {
    head: Vec<u32>,
    tail: Vec<u32>,
    nodes: Vec<(WitnessHandle, u32)>,
}

impl SlabPostings {
    #[inline]
    pub fn reset(&mut self) {
        self.head.clear();
        self.tail.clear();
        self.nodes.clear();
    }

    #[inline]
    pub fn append(&mut self, key_id: u32, handle: WitnessHandle) {
        let k = key_id as usize;
        if k >= self.head.len() {
            self.head.resize(k + 1, EMPTY_ID);
            self.tail.resize(k + 1, EMPTY_ID);
        }
        let node_idx = self.nodes.len() as u32;
        self.nodes.push((handle, EMPTY_ID));
        let prev_tail = self.tail[k];
        if prev_tail == EMPTY_ID {
            self.head[k] = node_idx;
            self.tail[k] = node_idx;
        } else {
            self.nodes[prev_tail as usize].1 = node_idx;
            self.tail[k] = node_idx;
        }
    }

    #[inline]
    pub fn iter(&self, key_id: u32) -> SlabIter<'_> {
        let cur = self.head.get(key_id as usize).copied().unwrap_or(EMPTY_ID);
        SlabIter {
            nodes: &self.nodes,
            cur,
        }
    }

    #[inline(always)]
    pub fn is_empty_key(&self, key_id: u32) -> bool {
        self.head
            .get(key_id as usize)
            .copied()
            .unwrap_or(EMPTY_ID)
            == EMPTY_ID
    }

    #[inline(always)]
    pub fn total_entries(&self) -> usize {
        self.nodes.len()
    }

    pub fn allocated_bytes(&self) -> usize {
        (self.head.capacity() + self.tail.capacity()) * std::mem::size_of::<u32>()
            + self.nodes.capacity() * std::mem::size_of::<(WitnessHandle, u32)>()
    }
}

pub struct SlabIter<'a> {
    nodes: &'a [(WitnessHandle, u32)],
    cur: u32,
}

impl<'a> Iterator for SlabIter<'a> {
    type Item = WitnessHandle;

    #[inline(always)]
    fn next(&mut self) -> Option<Self::Item> {
        if self.cur == EMPTY_ID {
            return None;
        }
        let (h, next) = self.nodes[self.cur as usize];
        self.cur = next;
        Some(h)
    }
}

// ============================================================================
// 3. Zero-Copy Borrowed Candidate & Document View (`DD1`)
// ============================================================================

const FLAG_ADMITTED_PRE_BC1: u16 = 1 << 0;
const FLAG_BC1_SUPPRESSED: u16 = 1 << 1;
const FLAG_ADMITTED_POST_BC1: u16 = 1 << 2;
const FLAG_VALID_WITNESS: u16 = 1 << 3;
const FLAG_ELIGIBLE_SURFACE: u16 = 1 << 4;
const FLAG_ACRONYM_SHAPE: u16 = 1 << 5;
const FLAG_MULTI_CAP: u16 = 1 << 6;
const FLAG_SINGLE_CAP_3: u16 = 1 << 7;

/// Compact `Copy` zero-copy candidate record: ZERO owned `String`s, ZERO `Vec`s.
/// Surface text is borrowed directly from the source document `&'a str` using checked `u32` offsets.
#[derive(Clone, Copy, Debug)]
pub struct BorrowedCandidate {
    pub cand_idx: u32,
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    pub sentence_id: u32,
    pub paragraph_id: u32,
    pub section_id: u32,
    pub p6_origin_mask: u16,
    pub flags: u16,
    pub p6_pattern_id: u32,
    pub z_e: f64,
    pub q: f64,
    pub z_t: [f64; 4],
    pub r_probs: [f64; 4],
    pub z_u: f64,
    pub u: f64,
    pub best_type: EntityClass,
    pub best_type_prob: f64,
    pub second_type_prob: f64,
    pub frozen_disposition: RecognitionDisposition,
    pub reliability_cw: f64,
    pub exact_surf_id: u32,
    pub lower_surf_id: u32,
    pub surname_id: u32,
    pub head_first_id: u32,
    pub head_last_id: u32,
}

impl BorrowedCandidate {
    #[inline(always)]
    pub fn surface<'a>(&self, text: &'a str) -> &'a str {
        &text[self.start_byte as usize..self.end_byte as usize]
    }

    #[inline(always)]
    pub fn trimmed_surface<'a>(&self, text: &'a str) -> &'a str {
        self.surface(text).trim()
    }

    #[inline(always)]
    pub fn tok_len(&self) -> u32 {
        self.tok_end.saturating_sub(self.tok_start)
    }

    #[inline(always)]
    pub fn type_margin(&self) -> f64 {
        (self.best_type_prob - self.second_type_prob).max(0.0)
    }

    #[inline(always)]
    pub fn overlaps(&self, other: &Self) -> bool {
        self.start_byte < other.end_byte && other.start_byte < self.end_byte
    }

    #[inline(always)]
    pub fn overlaps_span(&self, sb: u32, eb: u32) -> bool {
        self.start_byte < eb && sb < self.end_byte
    }

    #[inline(always)]
    pub fn admitted_pre_bc1(&self) -> bool {
        (self.flags & FLAG_ADMITTED_PRE_BC1) != 0
    }

    #[inline(always)]
    pub fn bc1_suppressed(&self) -> bool {
        (self.flags & FLAG_BC1_SUPPRESSED) != 0
    }

    #[inline(always)]
    pub fn admitted_post_bc1(&self) -> bool {
        (self.flags & FLAG_ADMITTED_POST_BC1) != 0
    }

    #[inline(always)]
    pub fn is_valid_witness(&self) -> bool {
        (self.flags & FLAG_VALID_WITNESS) != 0
    }

    #[inline(always)]
    pub fn compute_reliability_cw(
        admitted_post_bc1: bool,
        q: f64,
        u: f64,
        best_tp: f64,
        second_tp: f64,
        disp: RecognitionDisposition,
    ) -> f64 {
        if !admitted_post_bc1 {
            return 0.0;
        }
        match disp {
            RecognitionDisposition::EntityTyped(_) => {
                let margin = (best_tp - second_tp).clamp(0.0, 1.0);
                (0.35 * q + 0.40 * best_tp + 0.25 * margin).clamp(0.0, 1.0)
            }
            RecognitionDisposition::EntityOutOfOntology => {
                (0.5 * q + 0.5 * (1.0 - u)).clamp(0.0, 0.85)
            }
            _ => 0.0,
        }
    }
}

/// Zero-copy borrowed view over an input document and frozen Pass-1 frontend slices.
pub struct DemandDocWorkspace<'a> {
    pub doc_id: &'a str,
    pub generation_id: &'a str,
    pub generation_sha256: &'a str,
    pub text: &'a str,
    pub tokens: &'a [TokenSpan],
    pub sentence_spans: &'a [(u32, u32)],
    pub paragraph_spans: &'a [(u32, u32)],
    pub raw_spans: Option<&'a [CandidateSpan]>,
    pub section_transitions: usize,
    pub total_p6_candidates: u32,
}

// ============================================================================
// 4. Demand Organization, Cap Policy, Relationship Tiers, & Stopping Config
// ============================================================================

/// Explicit acquisition cap policy distinguishing `CAP2` (uncapped lazy) from `CAP3`
/// (Phase B exact bounded caps for 0-diff parity against `DR7_SP7_RG3`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum CapPolicy {
    /// `CAP2`: Uncapped lazy demand-driven postings (no 48/576/24/128 pair caps; retains `DR7` `R=4, k_read=4, max_keys=512`).
    UncappedCap0,
    /// `CAP3`: Bounded Phase B acquisition caps (`48/576/24/128` + `DR7` `R=4, k_read=4, max_keys=512`), 0-diff parity with `DR7_SP7_RG3`.
    BoundedCap1,
}

impl CapPolicy {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::UncappedCap0 => "CAP2_UNCAPPED_CAP0",
            Self::BoundedCap1 => "CAP3_BOUNDED_CAP1",
        }
    }
}

/// Candidate demand-driven organizations (`DD1..DD4`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum DemandOrganization {
    /// `DD1`: Compact interned zero-copy observation representation + reusable arena.
    Dd1ZeroCopyArena,
    /// `DD2`: Factorized exact-surface postings (`AQ0`, lazy retrieval on demand).
    Dd2ExactSurfacePostings,
    /// `DD3`: Factorized full `AQ0..AQ7` semantics, lazy on-demand derivation (`CAP2` or `CAP3`).
    Dd3FactorizedFullAq,
    /// `DD4`: Narrow `AQ0 + AQ2 + AQ7` demand-driven acquisition (changed policy).
    Dd4NarrowAq0Aq2Aq7,
}

impl DemandOrganization {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Dd1ZeroCopyArena => "DD1_ZERO_COPY_ARENA",
            Self::Dd2ExactSurfacePostings => "DD2_EXACT_SURFACE_POSTINGS",
            Self::Dd3FactorizedFullAq => "DD3_FACTORIZED_FULL_AQ",
            Self::Dd4NarrowAq0Aq2Aq7 => "DD4_NARROW_AQ0_AQ2_AQ7",
        }
    }

    pub fn is_changed_policy(self) -> bool {
        matches!(
            self,
            Self::Dd2ExactSurfacePostings | Self::Dd4NarrowAq0Aq2Aq7
        )
    }
}

/// Stage C1-B relationship sufficiency hierarchy (`AQ-R0..AQ-R4`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum RelationshipTier {
    /// `AQ-R0`: Exact surface only (`AQ0`).
    AqR0ExactSurface,
    /// `AQ-R1`: Exact surface + contradiction (`AQ0 + AQ7`).
    AqR1ExactPlusContradiction,
    /// `AQ-R2`: Exact surface + explicit alias + contradiction (`AQ0 + AQ2 + AQ7`).
    AqR2ExactAliasContradiction,
    /// `AQ-R3`: Full `AQ0..AQ7` exact semantics.
    AqR3FullAq0ToAq7,
    /// `AQ-R4`: Progressive demand-driven staged acquisition (`exact -> alias -> competing -> structural`).
    AqR4ProgressiveDemandDriven,
}

impl RelationshipTier {
    pub const ALL: [Self; 5] = [
        Self::AqR0ExactSurface,
        Self::AqR1ExactPlusContradiction,
        Self::AqR2ExactAliasContradiction,
        Self::AqR3FullAq0ToAq7,
        Self::AqR4ProgressiveDemandDriven,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::AqR0ExactSurface => "AQ_R0_EXACT_SURFACE",
            Self::AqR1ExactPlusContradiction => "AQ_R1_EXACT_PLUS_CONTRADICTION",
            Self::AqR2ExactAliasContradiction => "AQ_R2_EXACT_ALIAS_CONTRADICTION",
            Self::AqR3FullAq0ToAq7 => "AQ_R3_FULL_AQ0_TO_AQ7",
            Self::AqR4ProgressiveDemandDriven => "AQ_R4_PROGRESSIVE_DEMAND_DRIVEN",
        }
    }

    pub fn acq_config(self) -> AcquisitionConfig {
        match self {
            Self::AqR0ExactSurface => AcquisitionConfig::AQ0_ONLY,
            Self::AqR1ExactPlusContradiction => AcquisitionConfig {
                aq0_exact: true,
                aq7_competing: true,
                ..AcquisitionConfig::NONE
            },
            Self::AqR2ExactAliasContradiction => AcquisitionConfig {
                aq0_exact: true,
                aq2_alias: true,
                aq7_competing: true,
                ..AcquisitionConfig::NONE
            },
            Self::AqR3FullAq0ToAq7 | Self::AqR4ProgressiveDemandDriven => AcquisitionConfig::ALL,
        }
    }

    pub fn is_changed_policy(self) -> bool {
        !matches!(self, Self::AqR3FullAq0ToAq7)
    }
}

/// Exact lossless early-exit controls (`AT1` and `AT2` — Binding Refinement 2).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct StoppingConfig {
    /// `AT1_EMPTY_BUCKET_EXIT`: return `Delta == 0` immediately when no active posting exists.
    pub enable_at1_empty_bucket: bool,
    /// `AT2_EXACT_ELIGIBILITY_EXIT`: evaluate frozen `SP7` eligibility before touching any postings.
    pub enable_at2_exact_eligibility: bool,
}

impl StoppingConfig {
    pub const BOTH_EXACT: Self = Self {
        enable_at1_empty_bucket: true,
        enable_at2_exact_eligibility: true,
    };

    pub const NONE: Self = Self {
        enable_at1_empty_bucket: false,
        enable_at2_exact_eligibility: false,
    };
}

/// Full execution configuration for `DemandEngine`.
#[derive(Clone, Copy, Debug)]
pub struct DemandConfig {
    pub org: DemandOrganization,
    pub tier: RelationshipTier,
    pub cap_policy: CapPolicy,
    pub reg_cfg: RegisterConfig,
    pub sel_cfg: EligibilityConfig,
    pub regime_policy: RegimePolicy,
    pub stopping: StoppingConfig,
    /// Whether `direct bucket fallback` (matching `ExactWitnessRegister` lines 960-1012) is active.
    pub enable_direct_bucket_fallback: bool,
}

impl DemandConfig {
    /// Exact parity configuration matching Phase B `DR7_SP7_RG3` (`CAP3` + `AT1` + `AT2`).
    pub fn dd3_cap3_exact(mode: ExecutionMode) -> Self {
        let mut reg_cfg =
            RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
        reg_cfg.acq_cfg = AcquisitionConfig::ALL;
        Self {
            org: DemandOrganization::Dd3FactorizedFullAq,
            tier: RelationshipTier::AqR3FullAq0ToAq7,
            cap_policy: CapPolicy::BoundedCap1,
            reg_cfg,
            sel_cfg: EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
            stopping: StoppingConfig::BOTH_EXACT,
            enable_direct_bucket_fallback: true,
        }
    }

    /// Uncapped lazy `DD3` (`CAP2` + `AT1` + `AT2`).
    pub fn dd3_cap2_uncapped(mode: ExecutionMode) -> Self {
        let mut c = Self::dd3_cap3_exact(mode);
        c.cap_policy = CapPolicy::UncappedCap0;
        c
    }

    /// `DD2` factorized exact-surface postings (`AQ0` only).
    pub fn dd2_exact_surface(mode: ExecutionMode) -> Self {
        let mut reg_cfg =
            RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
        reg_cfg.acq_cfg = RelationshipTier::AqR0ExactSurface.acq_config();
        Self {
            org: DemandOrganization::Dd2ExactSurfacePostings,
            tier: RelationshipTier::AqR0ExactSurface,
            cap_policy: CapPolicy::UncappedCap0,
            reg_cfg,
            sel_cfg: EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
            stopping: StoppingConfig::BOTH_EXACT,
            enable_direct_bucket_fallback: false,
        }
    }

    /// `DD4` narrow `AQ0 + AQ2 + AQ7` demand-driven acquisition (changed policy).
    pub fn dd4_narrow_aq0_aq2_aq7(mode: ExecutionMode) -> Self {
        let mut reg_cfg =
            RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
        reg_cfg.acq_cfg = RelationshipTier::AqR2ExactAliasContradiction.acq_config();
        Self {
            org: DemandOrganization::Dd4NarrowAq0Aq2Aq7,
            tier: RelationshipTier::AqR2ExactAliasContradiction,
            cap_policy: CapPolicy::UncappedCap0,
            reg_cfg,
            sel_cfg: EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
            stopping: StoppingConfig::BOTH_EXACT,
            enable_direct_bucket_fallback: false,
        }
    }

    /// Construct configuration for any relationship tier `AQ-R0..R4`.
    pub fn for_tier(tier: RelationshipTier, cap_policy: CapPolicy, mode: ExecutionMode) -> Self {
        let mut reg_cfg =
            RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode);
        reg_cfg.acq_cfg = tier.acq_config();
        let org = match tier {
            RelationshipTier::AqR0ExactSurface | RelationshipTier::AqR1ExactPlusContradiction => {
                DemandOrganization::Dd2ExactSurfacePostings
            }
            RelationshipTier::AqR2ExactAliasContradiction => DemandOrganization::Dd4NarrowAq0Aq2Aq7,
            RelationshipTier::AqR3FullAq0ToAq7 | RelationshipTier::AqR4ProgressiveDemandDriven => {
                DemandOrganization::Dd3FactorizedFullAq
            }
        };
        Self {
            org,
            tier,
            cap_policy,
            reg_cfg,
            sel_cfg: EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
            stopping: StoppingConfig::BOTH_EXACT,
            enable_direct_bucket_fallback: matches!(
                tier,
                RelationshipTier::AqR3FullAq0ToAq7 | RelationshipTier::AqR4ProgressiveDemandDriven
            ),
        }
    }
}

// ============================================================================
// 5. Complete Attention-Economics Expenditure Ledger
// ============================================================================

/// Exact per-doc / corpus attention-economics expenditure counters.
#[derive(Clone, Debug, Default)]
pub struct AttentionExpenditureLedger {
    pub docs_processed: u64,
    pub total_p6_candidates: u64,
    pub indexed_observations: u64,
    pub witness_entries_written: u64,
    pub witness_entries_evicted: u64,
    pub surface_keys_exact: u64,
    pub surface_keys_lower: u64,
    pub alias_keys_indexed: u64,
    pub posting_entries_total: u64,
    pub lookup_attempts: u64,
    pub at2_exact_eligibility_exits: u64,
    pub at1_empty_bucket_exits: u64,
    pub active_postings_lookups: u64,
    pub postings_examined: u64,
    pub relationships_derived_on_demand: u64,
    pub relationships_derived_by_rule: [u64; 8],
    pub relationships_retained: u64,
    pub eligible_witnesses: u64,
    pub witnesses_exercised: u64,
    pub corrections_applied: u64,
    pub abstained_conflicts: u64,
    pub dispositions_changed: u64,
    pub aq_r4_stage_exits: [u64; 4],
    pub peak_arena_bytes: usize,
    pub fanout_samples: Vec<u32>,
}

impl AttentionExpenditureLedger {
    pub fn reset(&mut self) {
        self.docs_processed = 0;
        self.total_p6_candidates = 0;
        self.indexed_observations = 0;
        self.witness_entries_written = 0;
        self.witness_entries_evicted = 0;
        self.surface_keys_exact = 0;
        self.surface_keys_lower = 0;
        self.alias_keys_indexed = 0;
        self.posting_entries_total = 0;
        self.lookup_attempts = 0;
        self.at2_exact_eligibility_exits = 0;
        self.at1_empty_bucket_exits = 0;
        self.active_postings_lookups = 0;
        self.postings_examined = 0;
        self.relationships_derived_on_demand = 0;
        self.relationships_derived_by_rule = [0; 8];
        self.relationships_retained = 0;
        self.eligible_witnesses = 0;
        self.witnesses_exercised = 0;
        self.corrections_applied = 0;
        self.abstained_conflicts = 0;
        self.dispositions_changed = 0;
        self.aq_r4_stage_exits = [0; 4];
        self.peak_arena_bytes = 0;
        self.fanout_samples.clear();
    }

    pub fn merge(&mut self, other: &Self) {
        self.docs_processed += other.docs_processed;
        self.total_p6_candidates += other.total_p6_candidates;
        self.indexed_observations += other.indexed_observations;
        self.witness_entries_written += other.witness_entries_written;
        self.witness_entries_evicted += other.witness_entries_evicted;
        self.surface_keys_exact += other.surface_keys_exact;
        self.surface_keys_lower += other.surface_keys_lower;
        self.alias_keys_indexed += other.alias_keys_indexed;
        self.posting_entries_total += other.posting_entries_total;
        self.lookup_attempts += other.lookup_attempts;
        self.at2_exact_eligibility_exits += other.at2_exact_eligibility_exits;
        self.at1_empty_bucket_exits += other.at1_empty_bucket_exits;
        self.active_postings_lookups += other.active_postings_lookups;
        self.postings_examined += other.postings_examined;
        self.relationships_derived_on_demand += other.relationships_derived_on_demand;
        for i in 0..8 {
            self.relationships_derived_by_rule[i] += other.relationships_derived_by_rule[i];
        }
        self.relationships_retained += other.relationships_retained;
        self.eligible_witnesses += other.eligible_witnesses;
        self.witnesses_exercised += other.witnesses_exercised;
        self.corrections_applied += other.corrections_applied;
        self.abstained_conflicts += other.abstained_conflicts;
        self.dispositions_changed += other.dispositions_changed;
        for i in 0..4 {
            self.aq_r4_stage_exits[i] += other.aq_r4_stage_exits[i];
        }
        self.peak_arena_bytes = self.peak_arena_bytes.max(other.peak_arena_bytes);
        self.fanout_samples.extend_from_slice(&other.fanout_samples);
    }

    pub fn fanout_quantiles(&self) -> (f64, u32, u32, u32, u32) {
        if self.fanout_samples.is_empty() {
            return (0.0, 0, 0, 0, 0);
        }
        let mut s = self.fanout_samples.clone();
        s.sort_unstable();
        let n = s.len();
        let mean = s.iter().map(|&x| x as f64).sum::<f64>() / n as f64;
        let p50 = s[(n * 50) / 100];
        let p95 = s[((n - 1) * 95) / 100];
        let p99 = s[((n - 1) * 99) / 100];
        let mx = s[n - 1];
        (mean, p50, p95, p99, mx)
    }

    pub fn to_json(&self) -> Json {
        let (f_mean, f_p50, f_p95, f_p99, f_max) = self.fanout_quantiles();
        let mut by_rule = Json::obj();
        for r in AcquisitionRule::ALL {
            by_rule = by_rule.put(r.as_str(), self.relationships_derived_by_rule[r as usize]);
        }
        Json::obj()
            .put("docs_processed", self.docs_processed)
            .put("total_p6_candidates", self.total_p6_candidates)
            .put("indexed_observations", self.indexed_observations)
            .put("witness_entries_written", self.witness_entries_written)
            .put("witness_entries_evicted", self.witness_entries_evicted)
            .put("surface_keys_exact", self.surface_keys_exact)
            .put("surface_keys_lower", self.surface_keys_lower)
            .put("alias_keys_indexed", self.alias_keys_indexed)
            .put("posting_entries_total", self.posting_entries_total)
            .put("lookup_attempts", self.lookup_attempts)
            .put("at2_exact_eligibility_exits", self.at2_exact_eligibility_exits)
            .put("at1_empty_bucket_exits", self.at1_empty_bucket_exits)
            .put("active_postings_lookups", self.active_postings_lookups)
            .put("postings_examined", self.postings_examined)
            .put("fanout_mean", f_mean)
            .put("fanout_p50", f_p50 as u64)
            .put("fanout_p95", f_p95 as u64)
            .put("fanout_p99", f_p99 as u64)
            .put("fanout_max", f_max as u64)
            .put("relationships_derived_on_demand", self.relationships_derived_on_demand)
            .put("relationships_derived_by_rule", by_rule)
            .put("relationships_retained", self.relationships_retained)
            .put("eligible_witnesses", self.eligible_witnesses)
            .put("witnesses_exercised", self.witnesses_exercised)
            .put("corrections_applied", self.corrections_applied)
            .put("abstained_conflicts", self.abstained_conflicts)
            .put("dispositions_changed", self.dispositions_changed)
            .put("aq_r4_stage_exits_exact", self.aq_r4_stage_exits[0])
            .put("aq_r4_stage_exits_alias", self.aq_r4_stage_exits[1])
            .put("aq_r4_stage_exits_conflict", self.aq_r4_stage_exits[2])
            .put("aq_r4_stage_exits_structural", self.aq_r4_stage_exits[3])
            .put("peak_arena_bytes", self.peak_arena_bytes)
    }
}

// ============================================================================
// 6. Compact Inline Key Bucket (`R=4, max_hyp=4`, ZERO Per-Bucket Heap Allocs!)
// ============================================================================

#[derive(Clone, Copy, Debug)]
struct CompactWitnessSlot {
    handle: WitnessHandle,
    reliability_cw: f64,
    write_seq: u64,
    frozen_disposition: RecognitionDisposition,
}

impl Default for CompactWitnessSlot {
    fn default() -> Self {
        Self {
            handle: WitnessHandle::EMPTY,
            reliability_cw: 0.0,
            write_seq: 0,
            frozen_disposition: RecognitionDisposition::NonEntity,
        }
    }
}

#[derive(Clone, Copy, Debug)]
struct CompactHypSlot {
    hypothesis: BindingHypothesis,
    count: u32,
    max_cw: f64,
    sum_cw: f64,
    latest_sentence_id: u32,
}

impl Default for CompactHypSlot {
    fn default() -> Self {
        Self {
            hypothesis: BindingHypothesis::OutOfOntology,
            count: 0,
            max_cw: 0.0,
            sum_cw: 0.0,
            latest_sentence_id: 0,
        }
    }
}

#[derive(Clone, Debug, Default)]
struct CompactKeyBucket {
    /// Inline fixed storage for up to 4 witnesses (`DR7` `R=4` = ZERO heap allocs!).
    w_inline: [CompactWitnessSlot; 4],
    w_len: u8,
    /// Overflow only used when `retain_r == RetainedCapacity::All` (> 4 witnesses).
    w_overflow: Vec<CompactWitnessSlot>,
    /// Inline fixed storage for up to 4 competing hypotheses (`DR7` `max_hyp=4` = ZERO heap allocs!).
    h_inline: [CompactHypSlot; 4],
    h_len: u8,
    h_overflow: Vec<CompactHypSlot>,
    total_written: u32,
    total_evicted: u32,
}

impl CompactKeyBucket {
    #[inline]
    fn clear_retaining_capacity(&mut self) {
        self.w_len = 0;
        self.w_overflow.clear();
        self.h_len = 0;
        self.h_overflow.clear();
        self.total_written = 0;
        self.total_evicted = 0;
    }

    #[inline]
    fn witness_count(&self) -> usize {
        self.w_len as usize + self.w_overflow.len()
    }

    #[inline]
    fn hyp_count(&self) -> usize {
        self.h_len as usize + self.h_overflow.len()
    }

    #[inline]
    fn witness_at(&self, i: usize) -> CompactWitnessSlot {
        if i < 4 {
            self.w_inline[i]
        } else {
            self.w_overflow[i - 4]
        }
    }

    #[inline]
    fn set_witness_at(&mut self, i: usize, slot: CompactWitnessSlot) {
        if i < 4 {
            self.w_inline[i] = slot;
        } else {
            self.w_overflow[i - 4] = slot;
        }
    }

    #[inline]
    fn push_witness(&mut self, slot: CompactWitnessSlot) {
        if (self.w_len as usize) < 4 {
            self.w_inline[self.w_len as usize] = slot;
            self.w_len += 1;
        } else {
            self.w_overflow.push(slot);
        }
    }

    #[inline]
    fn hyp_at(&self, i: usize) -> CompactHypSlot {
        if i < 4 {
            self.h_inline[i]
        } else {
            self.h_overflow[i - 4]
        }
    }

    #[inline]
    fn hyp_at_mut(&mut self, i: usize) -> &mut CompactHypSlot {
        if i < 4 {
            &mut self.h_inline[i]
        } else {
            &mut self.h_overflow[i - 4]
        }
    }

    fn record_hypothesis(
        &mut self,
        disp: RecognitionDisposition,
        cw: f64,
        sent_id: u32,
        max_hyp: usize,
    ) {
        if max_hyp == 0 {
            return;
        }
        let Some(hyp) = BindingHypothesis::from_disposition(disp) else {
            return;
        };
        let hc = self.hyp_count();
        for i in 0..hc {
            let slot = self.hyp_at_mut(i);
            if slot.hypothesis == hyp {
                slot.count += 1;
                slot.max_cw = slot.max_cw.max(cw);
                slot.sum_cw += cw;
                slot.latest_sentence_id = slot.latest_sentence_id.max(sent_id);
                return;
            }
        }
        let new_slot = CompactHypSlot {
            hypothesis: hyp,
            count: 1,
            max_cw: cw,
            sum_cw: cw,
            latest_sentence_id: sent_id,
        };
        if hc < max_hyp {
            if (self.h_len as usize) < 4 {
                self.h_inline[self.h_len as usize] = new_slot;
                self.h_len += 1;
            } else {
                self.h_overflow.push(new_slot);
            }
        } else {
            let mut min_i = 0usize;
            let mut min_cw = self.hyp_at(0).max_cw;
            for i in 1..hc {
                let c = self.hyp_at(i).max_cw;
                if c < min_cw {
                    min_cw = c;
                    min_i = i;
                }
            }
            if cw > min_cw {
                *self.hyp_at_mut(min_i) = new_slot;
            }
        }
    }

    /// Exact bit-for-bit match of `ExactWitnessRegister::evict_and_insert_into_bucket`.
    /// Returns `(evicted_flag, evicted_handle_if_replaced)`.
    fn insert_or_evict(
        &mut self,
        r_cap: usize,
        eviction: EvictionPolicy,
        incoming: CompactWitnessSlot,
    ) -> (bool, Option<WitnessHandle>) {
        self.total_written += 1;
        let wc = self.witness_count();
        if wc < r_cap {
            self.push_witness(incoming);
            return (false, None);
        }
        if wc == 0 {
            return (false, None);
        }

        let victim_idx_opt: Option<usize> = match eviction {
            EvictionPolicy::FirstReliable => None,
            EvictionPolicy::MostRecent | EvictionPolicy::NearestEligible => {
                let mut min_i = 0usize;
                let mut min_seq = self.witness_at(0).write_seq;
                for i in 1..wc {
                    let s = self.witness_at(i).write_seq;
                    if s < min_seq {
                        min_seq = s;
                        min_i = i;
                    }
                }
                Some(min_i)
            }
            EvictionPolicy::HighestConfidence => {
                let mut min_i = 0usize;
                let mut min_cw = self.witness_at(0).reliability_cw;
                for i in 1..wc {
                    let c = self.witness_at(i).reliability_cw;
                    if c.total_cmp(&min_cw) == std::cmp::Ordering::Less {
                        min_cw = c;
                        min_i = i;
                    }
                }
                if incoming.reliability_cw > min_cw {
                    Some(min_i)
                } else {
                    None
                }
            }
            EvictionPolicy::CompetingPreserving => {
                // Up to 5 discrete hypotheses (4 typed classes + OOO) -> fixed stack array!
                let hyp_idx = |d: RecognitionDisposition| -> Option<usize> {
                    match BindingHypothesis::from_disposition(d)? {
                        BindingHypothesis::Typed(c) => Some(c.index().min(3)),
                        BindingHypothesis::OutOfOntology => Some(4),
                    }
                };
                let mut hyp_counts = [0u32; 5];
                for i in 0..wc {
                    if let Some(hi) = hyp_idx(self.witness_at(i).frozen_disposition) {
                        hyp_counts[hi] += 1;
                    }
                }
                let inc_hi = hyp_idx(incoming.frozen_disposition);
                let inc_is_new_hyp = inc_hi.is_some_and(|hi| hyp_counts[hi] == 0);

                let mut non_singleton_victim: Option<(usize, f64)> = None;
                for i in 0..wc {
                    let w = self.witness_at(i);
                    let is_ns = hyp_idx(w.frozen_disposition)
                        .is_some_and(|hi| hyp_counts[hi] >= 2);
                    if is_ns {
                        match non_singleton_victim {
                            None => non_singleton_victim = Some((i, w.reliability_cw)),
                            Some((_, cur_cw))
                                if w.reliability_cw.total_cmp(&cur_cw)
                                    == std::cmp::Ordering::Less =>
                            {
                                non_singleton_victim = Some((i, w.reliability_cw));
                            }
                            _ => {}
                        }
                    }
                }

                if let Some((vi, v_cw)) = non_singleton_victim {
                    if inc_is_new_hyp || incoming.reliability_cw > v_cw {
                        Some(vi)
                    } else {
                        None
                    }
                } else {
                    let mut same_victim: Option<(usize, f64)> = None;
                    for i in 0..wc {
                        let w = self.witness_at(i);
                        if hyp_idx(w.frozen_disposition) == inc_hi {
                            match same_victim {
                                None => same_victim = Some((i, w.reliability_cw)),
                                Some((_, cur_cw))
                                    if w.reliability_cw.total_cmp(&cur_cw)
                                        == std::cmp::Ordering::Less =>
                                {
                                    same_victim = Some((i, w.reliability_cw));
                                }
                                _ => {}
                            }
                        }
                    }
                    same_victim.and_then(|(vi, v_cw)| {
                        if incoming.reliability_cw > v_cw {
                            Some(vi)
                        } else {
                            None
                        }
                    })
                }
            }
        };

        self.total_evicted += 1;
        if let Some(vi) = victim_idx_opt {
            let old_h = self.witness_at(vi).handle;
            self.set_witness_at(vi, incoming);
            (true, Some(old_h))
        } else {
            (true, Some(incoming.handle))
        }
    }

    fn allocated_overflow_bytes(&self) -> usize {
        self.w_overflow.capacity() * std::mem::size_of::<CompactWitnessSlot>()
            + self.h_overflow.capacity() * std::mem::size_of::<CompactHypSlot>()
    }
}

// ============================================================================
// 7. Compact Stack-Only Surface Predicates (Bit-Exact Parity with `acquisition/mod.rs`)
// ============================================================================

#[inline]
fn is_stopword_lower(s: &str) -> bool {
    matches!(
        s,
        "the"
            | "a"
            | "an"
            | "of"
            | "in"
            | "on"
            | "at"
            | "to"
            | "for"
            | "by"
            | "with"
            | "from"
            | "and"
            | "or"
            | "but"
            | "is"
            | "was"
            | "are"
            | "were"
            | "be"
            | "been"
            | "being"
            | "it"
            | "its"
            | "he"
            | "him"
            | "his"
            | "she"
            | "her"
            | "hers"
            | "they"
            | "them"
            | "their"
            | "theirs"
            | "we"
            | "us"
            | "our"
            | "you"
            | "your"
            | "i"
            | "me"
            | "my"
            | "this"
            | "that"
            | "these"
            | "those"
            | "who"
            | "whom"
            | "whose"
            | "which"
            | "what"
            | "where"
            | "when"
            | "why"
            | "how"
            | "as"
            | "not"
            | "no"
            | "if"
            | "so"
            | "than"
            | "then"
            | "there"
            | "here"
            | "all"
            | "some"
            | "any"
            | "one"
            | "two"
            | "three"
            | "also"
            | "such"
            | "other"
            | "more"
            | "most"
            | "many"
            | "much"
            | "very"
            | "can"
            | "may"
            | "will"
            | "would"
            | "could"
            | "should"
            | "has"
            | "have"
            | "had"
            | "do"
            | "does"
            | "did"
    )
}

#[inline]
fn is_title_or_hon_lower(w_lower: &str) -> bool {
    matches!(
        w_lower.trim_end_matches('.'),
        "dr" | "mr"
            | "mrs"
            | "ms"
            | "prof"
            | "sir"
            | "rev"
            | "gen"
            | "col"
            | "lt"
            | "capt"
            | "sgt"
            | "pres"
            | "president"
            | "sen"
            | "rep"
            | "gov"
            | "king"
            | "queen"
            | "prince"
            | "princess"
            | "lord"
            | "lady"
            | "st"
    )
}

#[inline]
fn is_generic_org_or_loc_head_lower(w_lower: &str) -> bool {
    matches!(
        w_lower.trim_end_matches('.'),
        "inc"
            | "corp"
            | "ltd"
            | "llc"
            | "co"
            | "plc"
            | "company"
            | "corporation"
            | "university"
            | "college"
            | "institute"
            | "school"
            | "bank"
            | "group"
            | "party"
            | "ministry"
            | "department"
            | "office"
            | "agency"
            | "board"
            | "committee"
            | "commission"
            | "association"
            | "foundation"
            | "society"
            | "city"
            | "town"
            | "village"
            | "county"
            | "state"
            | "province"
            | "country"
            | "republic"
            | "kingdom"
            | "island"
            | "islands"
            | "river"
            | "lake"
            | "mountain"
            | "mount"
            | "street"
            | "road"
            | "avenue"
            | "park"
            | "station"
            | "airport"
            | "war"
            | "act"
            | "law"
            | "treaty"
            | "award"
            | "prize"
            | "cup"
            | "league"
            | "team"
            | "club"
            | "day"
            | "year"
            | "century"
    )
}

/// Zero-alloc stack ASCII lowercase helper for short tokens (returns `None` if >64 bytes).
#[inline]
fn ascii_lower_stack<'a>(s: &str, buf: &'a mut [u8; 64]) -> Option<&'a str> {
    let sb = s.as_bytes();
    if sb.len() > buf.len() {
        return None;
    }
    for (d, &b) in buf.iter_mut().zip(sb.iter()) {
        *d = b.to_ascii_lowercase();
    }
    std::str::from_utf8(&buf[..sb.len()]).ok()
}

/// Zero-alloc bit-exact match of `acquisition::is_eligible_surface`.
#[inline]
pub fn is_eligible_surface_fast(surface: &str) -> bool {
    let trimmed = surface.trim();
    if trimmed.len() < 2 {
        return false;
    }
    if !trimmed.chars().any(|c| c.is_alphanumeric()) {
        return false;
    }
    // Longest stopword is 6 bytes ("should", "theirs", "around" etc.).
    if trimmed.len() > 8 {
        return true;
    }
    let mut buf = [0u8; 64];
    let lower = match ascii_lower_stack(trimmed, &mut buf) {
        Some(l) => l,
        None => return true,
    };
    if !is_stopword_lower(lower) {
        return true;
    }
    trimmed.chars().all(|c| c.is_ascii_uppercase())
        && !matches!(
            lower,
            "the"
                | "and"
                | "for"
                | "are"
                | "was"
                | "were"
                | "not"
                | "but"
                | "with"
                | "from"
                | "this"
                | "that"
                | "these"
                | "those"
                | "all"
                | "any"
                | "some"
                | "can"
                | "may"
                | "will"
                | "has"
                | "have"
                | "had"
                | "one"
                | "two"
                | "three"
                | "you"
                | "our"
                | "her"
                | "his"
                | "she"
                | "they"
                | "them"
                | "their"
        )
}

#[inline]
fn is_capitalized_surface_fast(s: &str) -> bool {
    s.chars()
        .find(|c| c.is_alphabetic())
        .is_some_and(|c| c.is_uppercase())
}

/// Zero-alloc bit-exact match of `acquisition::is_acronym_shape`.
#[inline]
fn is_acronym_shape_fast(s: &str) -> bool {
    let mut clean_bytes = 0usize;
    let mut upper_cnt = 0usize;
    let mut alpha_cnt = 0usize;
    for c in s.chars() {
        if c.is_alphanumeric() {
            clean_bytes += c.len_utf8();
            if clean_bytes > 10 {
                return false;
            }
            if c.is_alphabetic() {
                alpha_cnt += 1;
                if c.is_uppercase() {
                    upper_cnt += 1;
                } else {
                    return false;
                }
            }
        }
    }
    (2..=10).contains(&clean_bytes) && alpha_cnt >= 2 && upper_cnt == alpha_cnt
}

/// Zero-alloc bit-exact match of `acquisition::words_initials_match_acronym`.
fn words_initials_match_acronym_fast(long_surface: &str, short_acronym: &str) -> bool {
    let mut acro = ['\0'; 10];
    let mut acro_len = 0usize;
    for c in short_acronym.chars() {
        if c.is_alphanumeric() {
            if acro_len >= 10 {
                return false;
            }
            acro[acro_len] = c.to_ascii_uppercase();
            acro_len += 1;
        }
    }
    if acro_len < 2 {
        return false;
    }

    let mut all_init = ['\0'; 32];
    let mut all_len = 0usize;
    let mut content_init = ['\0'; 32];
    let mut content_len = 0usize;
    let mut word_count = 0usize;
    let mut buf = [0u8; 64];

    for w in long_surface.split(|c: char| !c.is_alphanumeric()) {
        if w.is_empty() {
            continue;
        }
        word_count += 1;
        let first_ch = match w.chars().next() {
            Some(c) => c.to_ascii_uppercase(),
            None => continue,
        };
        if all_len < 32 {
            all_init[all_len] = first_ch;
            all_len += 1;
        } else {
            // Fallback for >32-word spans
            return words_initials_match_acronym_fallback(long_surface, &acro[..acro_len]);
        }
        let is_minor = if w.len() <= 4 {
            ascii_lower_stack(w, &mut buf).is_some_and(|wl| {
                matches!(
                    wl,
                    "of" | "the" | "and" | "for" | "in" | "on" | "at" | "to" | "by"
                )
            })
        } else {
            false
        };
        if !is_minor {
            if content_len < 32 {
                content_init[content_len] = first_ch;
                content_len += 1;
            } else {
                return words_initials_match_acronym_fallback(long_surface, &acro[..acro_len]);
            }
        }
    }

    if word_count < 2 {
        return false;
    }
    if all_len == acro_len && all_init[..all_len] == acro[..acro_len] {
        return true;
    }
    if content_len == acro_len && content_init[..content_len] == acro[..acro_len] {
        return true;
    }
    if acro_len >= 3
        && content_len >= acro_len
        && content_init[..acro_len] == acro[..acro_len]
    {
        return true;
    }
    false
}

fn words_initials_match_acronym_fallback(long_surface: &str, acro: &[char]) -> bool {
    let words: Vec<&str> = long_surface
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .collect();
    if words.len() < 2 {
        return false;
    }
    let all_init: Vec<char> = words
        .iter()
        .filter_map(|w| w.chars().next().map(|c| c.to_ascii_uppercase()))
        .collect();
    if all_init == acro {
        return true;
    }
    let content_init: Vec<char> = words
        .iter()
        .filter(|w| {
            !matches!(
                w.to_ascii_lowercase().as_str(),
                "of" | "the" | "and" | "for" | "in" | "on" | "at" | "to" | "by"
            )
        })
        .filter_map(|w| w.chars().next().map(|c| c.to_ascii_uppercase()))
        .collect();
    if content_init == acro {
        return true;
    }
    acro.len() >= 3 && content_init.len() >= acro.len() && content_init[..acro.len()] == acro[..]
}

/// Zero-alloc surname slice extractor matching `acquisition::extract_surname_alias` bit-for-bit.
/// Returns the original `&'a str` slice of the surname tail (caller ASCII-lowercases via interner).
fn extract_surname_slice<'a>(surface: &'a str) -> Option<&'a str> {
    let mut words = [""; 6];
    let mut n = 0usize;
    for raw in surface.split_whitespace() {
        let w = raw.trim_matches(|c: char| !c.is_alphanumeric() && c != '-' && c != '\'');
        if w.is_empty() {
            continue;
        }
        if n >= 5 {
            return None;
        }
        words[n] = w;
        n += 1;
    }
    if n < 2 {
        return None;
    }
    let mut buf = [0u8; 64];
    for &w in &words[..n] {
        if w.bytes().any(|b| b.is_ascii_digit()) {
            return None;
        }
        if w.len() <= 4 {
            if let Some(wl) = ascii_lower_stack(w, &mut buf) {
                if matches!(wl, "of" | "the" | "and" | "for" | "in" | "at" | "de" | "la") {
                    return None;
                }
            }
        }
    }
    let first_ok = is_capitalized_surface_fast(words[0])
        || ascii_lower_stack(words[0], &mut buf).is_some_and(is_title_or_hon_lower);
    if !first_ok {
        return None;
    }
    for &w in &words[1..n] {
        if !is_capitalized_surface_fast(w) {
            return None;
        }
    }
    let last = words[n - 1];
    if last.len() < 3 {
        return None;
    }
    if let Some(ll) = ascii_lower_stack(last, &mut buf) {
        if is_stopword_lower(ll) || is_generic_org_or_loc_head_lower(ll) {
            return None;
        }
    }
    Some(last)
}

/// Zero-alloc extractor of `(first_head, last_head)` slices matching `acquisition` `AQ5` bit-for-bit.
fn extract_aq5_head_slices<'a>(surface: &'a str, tok_len: u32) -> (Option<&'a str>, Option<&'a str>) {
    let surf = surface.trim();
    if tok_len < 2 || !is_capitalized_surface_fast(surf) || !is_eligible_surface_fast(surf) {
        return (None, None);
    }
    let mut first: Option<&'a str> = None;
    let mut last: Option<&'a str> = None;
    let mut cnt = 0usize;
    for raw in surf.split_whitespace() {
        let w = raw.trim_matches(|ch: char| !ch.is_alphanumeric());
        if w.is_empty() {
            continue;
        }
        if first.is_none() {
            first = Some(w);
        }
        last = Some(w);
        cnt += 1;
    }
    if cnt < 2 {
        return (None, None);
    }
    let mut buf = [0u8; 64];
    let check_head = |w: &'a str, buf: &mut [u8; 64]| -> Option<&'a str> {
        if w.len() < 4 || !is_capitalized_surface_fast(w) {
            return None;
        }
        if let Some(wl) = ascii_lower_stack(w, buf) {
            if is_stopword_lower(wl) {
                return None;
            }
        }
        Some(w)
    };
    let h_first = first.and_then(|w| check_head(w, &mut buf));
    let h_last = last.and_then(|w| check_head(w, &mut buf));
    (h_first, h_last)
}

/// Zero-alloc `AQ5` shared-subphrase compatibility predicate matching `acquisition/mod.rs` lines 1351-1360.
fn aq5_subphrase_compatible(surf_a: &str, surf_b: &str) -> bool {
    let ta_trim = surf_a.trim();
    let tb_trim = surf_b.trim();
    if ta_trim.eq_ignore_ascii_case(tb_trim) {
        return false;
    }
    // Collect unique lowercased non-stopword tokens into stack slices (fallback to Vec if >16)
    let mut a_toks = [""; 16];
    let mut a_len = 0usize;
    let mut buf = [0u8; 64];
    for w in ta_trim.split_whitespace() {
        let is_sw = w.len() <= 8 && ascii_lower_stack(w, &mut buf).is_some_and(is_stopword_lower);
        if is_sw {
            continue;
        }
        if !a_toks[..a_len].iter().any(|prev| prev.eq_ignore_ascii_case(w)) {
            if a_len >= 16 {
                return aq5_subphrase_compatible_fallback(ta_trim, tb_trim);
            }
            a_toks[a_len] = w;
            a_len += 1;
        }
    }
    let mut b_toks = [""; 16];
    let mut b_len = 0usize;
    for w in tb_trim.split_whitespace() {
        let is_sw = w.len() <= 8 && ascii_lower_stack(w, &mut buf).is_some_and(is_stopword_lower);
        if is_sw {
            continue;
        }
        if !b_toks[..b_len].iter().any(|prev| prev.eq_ignore_ascii_case(w)) {
            if b_len >= 16 {
                return aq5_subphrase_compatible_fallback(ta_trim, tb_trim);
            }
            b_toks[b_len] = w;
            b_len += 1;
        }
    }
    let mut shared = 0usize;
    for &wa in &a_toks[..a_len] {
        if b_toks[..b_len].iter().any(|wb| wb.eq_ignore_ascii_case(wa)) {
            shared += 1;
        }
    }
    shared >= 2 || (shared >= 1 && (shared == a_len || shared == b_len))
}

fn aq5_subphrase_compatible_fallback(ta_trim: &str, tb_trim: &str) -> bool {
    let la = ta_trim.to_ascii_lowercase();
    let lb = tb_trim.to_ascii_lowercase();
    let ta: std::collections::BTreeSet<&str> = la
        .split_whitespace()
        .filter(|w| !is_stopword_lower(w))
        .collect();
    let tb: std::collections::BTreeSet<&str> = lb
        .split_whitespace()
        .filter(|w| !is_stopword_lower(w))
        .collect();
    let shared = ta.intersection(&tb).count();
    shared >= 2 || (shared >= 1 && (ta.is_subset(&tb) || tb.is_subset(&ta)))
}

/// Zero-alloc stack `AQ6` context window extractor (max 4 unique `norm_id`s in `+-2` tokens).
#[inline]
fn extract_aq6_context(
    tokens: &[TokenSpan],
    tok_start: u32,
    tok_end: u32,
) -> Option<(u32, [u32; 4], u8)> {
    let ts = tok_start as usize;
    let te = tok_end as usize;
    if tokens.is_empty() || ts >= tokens.len() || te > tokens.len() || ts >= te {
        return None;
    }
    let mut ctx = [0u32; 4];
    let mut len = 0u8;
    let mut push_unique = |nid: u32| {
        for &x in &ctx[..len as usize] {
            if x == nid {
                return;
            }
        }
        ctx[len as usize] = nid;
        len += 1;
    };
    for ti in ts.saturating_sub(2)..ts {
        push_unique(tokens[ti].norm_id);
    }
    for ti in te..(te + 2).min(tokens.len()) {
        push_unique(tokens[ti].norm_id);
    }
    if len < 2 {
        return None;
    }
    Some((tokens[te - 1].norm_id, ctx, len))
}

#[inline]
fn aq6_ctx_overlap(a: &[u32; 4], al: u8, b: &[u32; 4], bl: u8) -> usize {
    let mut cnt = 0usize;
    for &x in &a[..al as usize] {
        for &y in &b[..bl as usize] {
            if x == y {
                cnt += 1;
                break;
            }
        }
    }
    cnt
}

#[inline]
fn is_intro_cue_fast(gap: &str) -> bool {
    const PATS: [&str; 18] = [
        ",",
        ", a",
        ", an",
        ", the",
        "is a",
        "is an",
        "is the",
        "was a",
        "was an",
        "was the",
        "known as",
        "also known as",
        "called",
        "named",
        "aka",
        "a.k.a.",
        ", or",
        ":",
    ];
    PATS.iter().any(|p| gap.eq_ignore_ascii_case(p))
}

// ============================================================================
// 8. Reusable `DemandScratchArena` (Zero Heap Churn Across Documents!)
// ============================================================================

#[derive(Clone, Copy, Debug)]
struct Aq6WitnessEntry {
    head_norm: u32,
    handle: WitnessHandle,
    ctx: [u32; 4],
    ctx_len: u8,
}

#[derive(Clone, Copy, Debug)]
struct CompactRetrievedWitness {
    cand_idx: u32,
    start_byte: u32,
    end_byte: u32,
    reliability_cw: f64,
    frozen_disposition: RecognitionDisposition,
    rel_rule: AcquisitionRule,
    rel_strength_rtw: f64,
    sentence_distance: usize,
    recency_weight: f64,
}

/// Compact post-correction output entry for zero-alloc operational inference.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct CompactPostDecision {
    pub cand_idx: u32,
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    pub sentence_id: u32,
    pub frozen_q: f64,
    pub post_q: f64,
    pub post_u: f64,
    pub post_r_probs: [f64; 4],
    pub post_best_type: EntityClass,
    pub post_best_tp: f64,
    pub admitted_pre_bc1: bool,
    pub bc1_suppressed: bool,
    pub frozen_disposition: RecognitionDisposition,
    pub post_disposition: RecognitionDisposition,
    pub g_entity: f64,
    pub abstained_conflict: bool,
    pub witness_count_read: u16,
    pub witness_count_used: u16,
}

impl CompactPostDecision {
    pub fn to_post_correction_candidate(&self) -> PostCorrectionCandidate {
        PostCorrectionCandidate {
            cand_idx: self.cand_idx as usize,
            start_byte: self.start_byte,
            end_byte: self.end_byte,
            tok_start: self.tok_start,
            tok_end: self.tok_end,
            sentence_id: self.sentence_id,
            frozen_q: self.frozen_q,
            post_q: self.post_q,
            post_u: self.post_u,
            post_r_probs: self.post_r_probs,
            post_best_type: self.post_best_type,
            post_best_tp: self.post_best_tp,
            admitted_pre_bc1: self.admitted_pre_bc1,
            bc1_suppressed: self.bc1_suppressed,
            bc1_changed_by_cascade: false,
            frozen_disposition: self.frozen_disposition,
            post_disposition: self.post_disposition,
            delta: CandidateCorrectionDelta {
                cand_idx: self.cand_idx as usize,
                g_entity: self.g_entity,
                delta_z_e: 0.0,
                delta_z_t: [0.0; 4],
                delta_z_u: 0.0,
                witness_count_read: self.witness_count_read as usize,
                witness_count_used: self.witness_count_used as usize,
                abstained_conflict: self.abstained_conflict,
                preserved_frozen: self.g_entity == 0.0,
                factor_summary: None,
                dominant_witness_class: None,
            },
        }
    }
}

/// Complete reusable scratch arena for `DD1..DD4`.
/// `.reset()` clears all vectors while retaining capacity -> ZERO `free()` churn across docs,
/// and enforces `active_keys == 0 && active_witnesses == 0` cleanly.
pub struct DemandScratchArena {
    pub candidates: Vec<BorrowedCandidate>,
    pub exact_interner: SurfaceInterner,
    pub lower_interner: SurfaceInterner,
    pub surname_interner: SurfaceInterner,
    pub head_interner: SurfaceInterner,

    // Register buckets & membership bitsets
    buckets: Vec<CompactKeyBucket>,
    lower_to_bucket: Vec<u32>,
    active_bucket_count: usize,
    active_witness_count: usize,
    next_write_seq: u64,
    written_flag: Vec<bool>,
    retained_flag: Vec<bool>,

    // Offline contiguous CSR postings
    exact_csr: CsrPostings,
    lower_csr: CsrPostings,
    surname_full_csr: CsrPostings,
    single_cap_csr: CsrPostings,
    head_csr: CsrPostings,

    // Causal streaming flat slab postings
    exact_slab: SlabPostings,
    lower_slab: SlabPostings,
    surname_full_slab: SlabPostings,
    single_cap_slab: SlabPostings,
    head_slab: SlabPostings,

    // AQ2b compact unique key lists (lower_id, representative_handle)
    acro_key_seen: Vec<bool>,
    acro_unique_keys: Vec<(u32, WitnessHandle)>,
    multicap_key_seen: Vec<bool>,
    multicap_unique_keys: Vec<(u32, WitnessHandle)>,
    acro_csr: CsrPostings,
    multicap_csr: CsrPostings,
    acro_slab: SlabPostings,
    multicap_slab: SlabPostings,

    // AQ6 compact entries sorted by head_norm (Offline) or appended (Causal)
    aq6_entries: Vec<Aq6WitnessEntry>,

    // CAP3 (BoundedCap1) exact cap counters (populated only under CapPolicy::BoundedCap1)
    cap3_exact_raw_counts: Vec<u32>,
    cap3_lower_raw_counts: Vec<u32>,
    cap3_head_raw_counts: Vec<u32>,
    cap3_acro_raw_counts: Vec<u32>,
    cap3_multicap_raw_counts: Vec<u32>,
    cap3_surname_full_raw_counts: Vec<u32>,
    cap3_single_cap_raw_counts: Vec<u32>,
    cap3_aq6_admitted_in_128: Vec<bool>,

    // Per-doc regime telemetry scratch
    regime_sent_lens: Vec<u32>,
    regime_surf_counts: Vec<u32>,
    regime_unique_norms: Vec<u32>,
    regime_norm_mark: Vec<u32>,
    regime_norm_epoch: u32,
    section_markers_scratch: Vec<u32>,

    // Per-target read scratch (reused across every target!)
    seen_witnesses: Vec<u32>,
    retrieved: Vec<CompactRetrievedWitness>,
    top_q_scratch: Vec<WitnessHandle>,
    cap3_elig_scratch: Vec<WitnessHandle>,
    competing_hyps_scratch: Vec<CompetingHypothesisSummary>,

    // Output buffers
    pub decisions: Vec<CompactPostDecision>,
    pub total_p6_candidates: u32,
}

impl Default for DemandScratchArena {
    fn default() -> Self {
        Self::new()
    }
}

impl DemandScratchArena {
    pub fn new() -> Self {
        Self {
            candidates: Vec::with_capacity(512),
            exact_interner: SurfaceInterner::with_capacity(256, 4096),
            lower_interner: SurfaceInterner::with_capacity(256, 4096),
            surname_interner: SurfaceInterner::with_capacity(64, 1024),
            head_interner: SurfaceInterner::with_capacity(128, 2048),
            buckets: Vec::with_capacity(256),
            lower_to_bucket: Vec::with_capacity(256),
            active_bucket_count: 0,
            active_witness_count: 0,
            next_write_seq: 1,
            written_flag: Vec::with_capacity(512),
            retained_flag: Vec::with_capacity(512),
            exact_csr: CsrPostings::default(),
            lower_csr: CsrPostings::default(),
            surname_full_csr: CsrPostings::default(),
            single_cap_csr: CsrPostings::default(),
            head_csr: CsrPostings::default(),
            exact_slab: SlabPostings::default(),
            lower_slab: SlabPostings::default(),
            surname_full_slab: SlabPostings::default(),
            single_cap_slab: SlabPostings::default(),
            head_slab: SlabPostings::default(),
            acro_key_seen: Vec::with_capacity(256),
            acro_unique_keys: Vec::with_capacity(32),
            multicap_key_seen: Vec::with_capacity(256),
            multicap_unique_keys: Vec::with_capacity(128),
            acro_csr: CsrPostings::default(),
            multicap_csr: CsrPostings::default(),
            acro_slab: SlabPostings::default(),
            multicap_slab: SlabPostings::default(),
            aq6_entries: Vec::with_capacity(128),
            cap3_exact_raw_counts: Vec::new(),
            cap3_lower_raw_counts: Vec::new(),
            cap3_head_raw_counts: Vec::new(),
            cap3_acro_raw_counts: Vec::new(),
            cap3_multicap_raw_counts: Vec::new(),
            cap3_surname_full_raw_counts: Vec::new(),
            cap3_single_cap_raw_counts: Vec::new(),
            cap3_aq6_admitted_in_128: Vec::new(),
            regime_sent_lens: Vec::with_capacity(256),
            regime_surf_counts: Vec::with_capacity(256),
            regime_unique_norms: Vec::with_capacity(1024),
            regime_norm_mark: Vec::new(),
            regime_norm_epoch: 0,
            section_markers_scratch: Vec::with_capacity(64),
            seen_witnesses: Vec::with_capacity(32),
            retrieved: Vec::with_capacity(32),
            top_q_scratch: Vec::with_capacity(32),
            cap3_elig_scratch: Vec::with_capacity(64),
            competing_hyps_scratch: Vec::with_capacity(8),
            decisions: Vec::with_capacity(512),
            total_p6_candidates: 0,
        }
    }

    /// Clear all document-local state while retaining allocated vector capacities.
    /// Enforces `active_keys == 0 && active_witnesses == 0`.
    pub fn reset(&mut self) {
        self.candidates.clear();
        self.exact_interner.reset();
        self.lower_interner.reset();
        self.surname_interner.reset();
        self.head_interner.reset();

        for i in 0..self.active_bucket_count {
            self.buckets[i].clear_retaining_capacity();
        }
        self.lower_to_bucket.clear();
        self.active_bucket_count = 0;
        self.active_witness_count = 0;
        self.next_write_seq = 1;
        self.written_flag.clear();
        self.retained_flag.clear();

        self.exact_csr.reset();
        self.lower_csr.reset();
        self.surname_full_csr.reset();
        self.single_cap_csr.reset();
        self.head_csr.reset();
        self.exact_slab.reset();
        self.lower_slab.reset();
        self.surname_full_slab.reset();
        self.single_cap_slab.reset();
        self.head_slab.reset();

        self.acro_key_seen.clear();
        self.acro_unique_keys.clear();
        self.multicap_key_seen.clear();
        self.multicap_unique_keys.clear();
        self.acro_csr.reset();
        self.multicap_csr.reset();
        self.acro_slab.reset();
        self.multicap_slab.reset();

        self.aq6_entries.clear();
        self.cap3_exact_raw_counts.clear();
        self.cap3_lower_raw_counts.clear();
        self.cap3_head_raw_counts.clear();
        self.cap3_acro_raw_counts.clear();
        self.cap3_multicap_raw_counts.clear();
        self.cap3_surname_full_raw_counts.clear();
        self.cap3_single_cap_raw_counts.clear();
        self.cap3_aq6_admitted_in_128.clear();

        self.regime_sent_lens.clear();
        self.regime_surf_counts.clear();
        self.regime_unique_norms.clear();
        self.section_markers_scratch.clear();

        self.seen_witnesses.clear();
        self.retrieved.clear();
        self.top_q_scratch.clear();
        self.cap3_elig_scratch.clear();
        self.competing_hyps_scratch.clear();
        self.decisions.clear();
        self.total_p6_candidates = 0;
    }

    #[inline(always)]
    pub fn active_keys(&self) -> usize {
        self.active_bucket_count
    }

    #[inline(always)]
    pub fn active_witnesses(&self) -> usize {
        self.active_witness_count
    }

    pub fn verify_clean(&self) -> Result<(), DemandError> {
        if self.active_bucket_count != 0
            || self.active_witness_count != 0
            || !self.exact_interner.is_empty()
            || !self.lower_interner.is_empty()
            || !self.candidates.is_empty()
        {
            return Err(DemandError::CrossDocLeakage {
                active_keys: self.active_bucket_count.max(self.lower_interner.len()),
                active_witnesses: self.active_witness_count.max(self.candidates.len()),
            });
        }
        Ok(())
    }

    pub fn allocated_bytes(&self) -> usize {
        let mut b = std::mem::size_of::<Self>()
            + self.candidates.capacity() * std::mem::size_of::<BorrowedCandidate>()
            + self.exact_interner.allocated_bytes()
            + self.lower_interner.allocated_bytes()
            + self.surname_interner.allocated_bytes()
            + self.head_interner.allocated_bytes()
            + self.buckets.capacity() * std::mem::size_of::<CompactKeyBucket>()
            + self.lower_to_bucket.capacity() * std::mem::size_of::<u32>()
            + self.written_flag.capacity()
            + self.retained_flag.capacity()
            + self.exact_csr.allocated_bytes()
            + self.lower_csr.allocated_bytes()
            + self.surname_full_csr.allocated_bytes()
            + self.single_cap_csr.allocated_bytes()
            + self.head_csr.allocated_bytes()
            + self.exact_slab.allocated_bytes()
            + self.lower_slab.allocated_bytes()
            + self.surname_full_slab.allocated_bytes()
            + self.single_cap_slab.allocated_bytes()
            + self.head_slab.allocated_bytes()
            + self.acro_csr.allocated_bytes()
            + self.multicap_csr.allocated_bytes()
            + self.acro_slab.allocated_bytes()
            + self.multicap_slab.allocated_bytes()
            + self.aq6_entries.capacity() * std::mem::size_of::<Aq6WitnessEntry>()
            + self.decisions.capacity() * std::mem::size_of::<CompactPostDecision>();
        for bk in &self.buckets {
            b += bk.allocated_overflow_bytes();
        }
        b
    }

    /// Write a single frozen witness into `self.buckets` (matching `ExactWitnessRegister::write_frozen_witness`).
    fn write_witness_to_bucket(
        &mut self,
        handle: WitnessHandle,
        reg_cfg: &RegisterConfig,
        ledger: &mut AttentionExpenditureLedger,
    ) -> bool {
        let h_idx = handle.as_usize();
        let c = self.candidates[h_idx];
        if !c.is_valid_witness() || c.lower_surf_id == EMPTY_ID {
            return false;
        }
        let seq = self.next_write_seq;
        self.next_write_seq += 1;

        self.written_flag[h_idx] = true;
        let lid = c.lower_surf_id as usize;
        if lid >= self.lower_to_bucket.len() {
            self.lower_to_bucket.resize(lid + 1, EMPTY_ID);
        }
        let existing_b = self.lower_to_bucket[lid];
        let b_idx = if existing_b != EMPTY_ID {
            existing_b as usize
        } else {
            if self.active_bucket_count >= reg_cfg.max_keys_per_doc {
                ledger.witness_entries_evicted += 1;
                return false;
            }
            let new_idx = self.active_bucket_count;
            self.active_bucket_count += 1;
            if new_idx >= self.buckets.len() {
                self.buckets.push(CompactKeyBucket::default());
            } else {
                self.buckets[new_idx].clear_retaining_capacity();
            }
            self.lower_to_bucket[lid] = new_idx as u32;
            new_idx
        };

        let slot = CompactWitnessSlot {
            handle,
            reliability_cw: c.reliability_cw,
            write_seq: seq,
            frozen_disposition: c.frozen_disposition,
        };
        let bk = &mut self.buckets[b_idx];
        bk.record_hypothesis(
            c.frozen_disposition,
            c.reliability_cw,
            c.sentence_id,
            reg_cfg.max_hypotheses_per_key,
        );
        let (evicted, evicted_handle) =
            bk.insert_or_evict(reg_cfg.retain_r.limit(), reg_cfg.eviction, slot);
        ledger.witness_entries_written += 1;
        if evicted {
            ledger.witness_entries_evicted += 1;
            match evicted_handle {
                Some(eh) if eh == handle => {
                    // Incoming was rejected on eviction -> not retained
                    self.retained_flag[h_idx] = false;
                }
                Some(eh) => {
                    self.retained_flag[eh.as_usize()] = false;
                    self.retained_flag[h_idx] = true;
                }
                None => {
                    self.retained_flag[h_idx] = true;
                    self.active_witness_count += 1;
                }
            }
        } else {
            self.retained_flag[h_idx] = true;
            self.active_witness_count += 1;
        }
        true
    }
}

// ============================================================================
// 9. Zero-Copy Frontend Pass-1 Borrowing (`DD1`) & Regime Hook
// ============================================================================

#[inline]
fn find_container_u32(spans: &[(u32, u32)], byte_pos: u32) -> u32 {
    if spans.is_empty() {
        return 0;
    }
    let idx = spans.partition_point(|&(s, _)| s <= byte_pos);
    if idx == 0 {
        0
    } else {
        (idx - 1) as u32
    }
}

/// Zero-copy `DD1` Pass-1 extraction directly from `ExactRecognitionEngine`!
/// - Runs `frontend.prepare_document` + `doc_cache.prepare` + hot Pass-1 admission scan.
/// - Skips ALL ~92% rejected `P6` spans (`q < cap.tau_exist`) without allocating strings or structs!
/// - Evaluates `z_t`/`z_u` and `BC1` ONLY on the ~8% admitted survivors, pushing compact Copy
///   `BorrowedCandidate`s into reusable `arena.candidates` (ZERO per-candidate owned `String`s!).
/// - Validates `u32` offsets and UTF-8 boundaries fail-closed.
#[allow(clippy::too_many_arguments)]
pub fn extract_borrowed_from_engine<'a>(
    doc_id: &'a str,
    text: &'a str,
    external_sents: Option<&'a [(u32, u32)]>,
    external_pars: Option<&'a [(u32, u32)]>,
    sys: &RidgeSystem,
    cap: &ComposedCapsule,
    tables: &KernelTables,
    use_deferral: bool,
    frontend: &'a mut ExactFrontendWorkspace,
    ctx_scratch: &mut DocContextScratch,
    kernel_scratch: &mut KernelScratch,
    arena: &mut DemandScratchArena,
) -> Result<DemandDocWorkspace<'a>, DemandError> {
    let _text_len_u32 = checked_u32("text.len()", text.len())?;
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    frontend.prepare_document(text, sys, policy, p6_b02);

    let ctx = frontend.build_doc_context(text, sys, ctx_scratch);
    kernel_scratch
        .doc_cache
        .prepare(text, ctx.tokens, ctx.base_vocab_len, ctx.idf, tables);

    let spans = &frontend.spans;
    let total_p6 = checked_u32("spans.len()", spans.len())?;
    arena.total_p6_candidates = total_p6;
    arena.candidates.clear();

    let sentence_spans: &[(u32, u32)] = match external_sents {
        Some(s) if !s.is_empty() => s,
        _ => &frontend.sents,
    };
    let single_par = [(0u32, text.len() as u32)];
    let paragraph_spans: &[(u32, u32)] = match external_pars {
        Some(p) if !p.is_empty() => p,
        _ => &single_par,
    };

    arena.section_markers_scratch.clear();
    arena.section_markers_scratch.push(0u32);
    let mut prev_par = 0u32;
    for (si, &(sb, _)) in sentence_spans.iter().enumerate() {
        let p = find_container_u32(paragraph_spans, sb);
        if si > 0 && p != prev_par {
            arena.section_markers_scratch.push(si as u32);
        }
        prev_par = p;
    }

    let eval_rf1 = cap.cfg.typ_rf1 || (cap.cfg.onto_rf1 && cap.cfg.use_u4);

    for (ci, c) in spans.iter().enumerate() {
        let mut z_e = cap.b_e as f64;
        emit_base_cached_fids(&ctx, &kernel_scratch.doc_cache, tables, c, |fid, v| {
            z_e += cap.w_e[fid as usize] as f64 * (v as f64);
        });
        if cap.cfg.adm_rf3 {
            emit_rf3_zero_alloc(&kernel_scratch.doc_cache, tables, c, |fid, v| {
                z_e += cap.w_e[fid as usize] as f64 * (v as f64);
            });
        }
        let q = cap.apply_exist_prob(z_e);
        if q < cap.tau_exist {
            continue;
        }

        // Validate UTF-8 boundaries fail-closed on admitted survivor
        let _ = validate_utf8_span(text, c.start_byte, c.end_byte)?;

        let mut z_t = [
            cap.b_t[0] as f64,
            cap.b_t[1] as f64,
            cap.b_t[2] as f64,
            cap.b_t[3] as f64,
        ];
        let mut z_u = cap.b_u as f64;
        emit_base_cached_fids(&ctx, &kernel_scratch.doc_cache, tables, c, |fid, v| {
            let fv = v as f64;
            let row = cap.w_t[fid as usize];
            z_t[0] += row[0] as f64 * fv;
            z_t[1] += row[1] as f64 * fv;
            z_t[2] += row[2] as f64 * fv;
            z_t[3] += row[3] as f64 * fv;
            z_u += cap.w_u[fid as usize] as f64 * fv;
        });
        if eval_rf1 {
            emit_rf1_stack(text, c, |k, v| {
                let fid = tables.get_rf1_fid(k);
                if fid != EMPTY_FID {
                    let fv = v as f64;
                    if cap.cfg.typ_rf1 {
                        let row = cap.w_t[fid as usize];
                        z_t[0] += row[0] as f64 * fv;
                        z_t[1] += row[1] as f64 * fv;
                        z_t[2] += row[2] as f64 * fv;
                        z_t[3] += row[3] as f64 * fv;
                    }
                    if cap.cfg.onto_rf1 && cap.cfg.use_u4 {
                        z_u += cap.w_u[fid as usize] as f64 * fv;
                    }
                }
            });
        }

        let u = if cap.cfg.use_u4 {
            stable_sigmoid(z_u).unwrap_or(0.5)
        } else {
            1.0
        };
        let (r_probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let (bt, bp) = (0..4)
            .map(|k| (k, r_probs[k]))
            .max_by(|a, b| a.1.total_cmp(&b.1))
            .unwrap_or((0, 0.25));
        let mut second_tp = f64::NEG_INFINITY;
        for (k, &p) in r_probs.iter().enumerate() {
            if k != bt && p > second_tp {
                second_tp = p;
            }
        }
        if !second_tp.is_finite() {
            second_tp = bp;
        }

        let sent_id = if !frontend.toks.is_empty() && (c.tok_start as usize) < frontend.toks.len() {
            frontend.toks[c.tok_start as usize].sentence_id
        } else {
            find_container_u32(sentence_spans, c.start_byte)
        };
        let par_id = find_container_u32(paragraph_spans, c.start_byte);
        let sec_id = arena
            .section_markers_scratch
            .partition_point(|&m| m <= sent_id)
            .saturating_sub(1) as u32;

        arena.candidates.push(BorrowedCandidate {
            cand_idx: ci as u32,
            start_byte: c.start_byte,
            end_byte: c.end_byte,
            tok_start: c.tok_start,
            tok_end: c.tok_end,
            sentence_id: sent_id,
            paragraph_id: par_id,
            section_id: sec_id,
            p6_origin_mask: c.origin as u16,
            flags: FLAG_ADMITTED_PRE_BC1 | FLAG_ADMITTED_POST_BC1,
            p6_pattern_id: c.pattern_id,
            z_e,
            q,
            z_t,
            r_probs,
            z_u,
            u,
            best_type: EntityClass::from_index(bt),
            best_type_prob: bp,
            second_type_prob: second_tp,
            frozen_disposition: RecognitionDisposition::NonEntity,
            reliability_cw: 0.0,
            exact_surf_id: EMPTY_ID,
            lower_surf_id: EMPTY_ID,
            surname_id: EMPTY_ID,
            head_first_id: EMPTY_ID,
            head_last_id: EMPTY_ID,
        });
    }

    ExactFrontendWorkspace::reclaim_doc_context(ctx, ctx_scratch);

    // Exact BC1 boundary competition on admitted survivors in-place
    let m = arena.candidates.len();
    if cap.cfg.use_bc1 && m > 1 {
        for i in 0..m {
            if arena.candidates[i].tok_len() >= 4 {
                let sb_i = arena.candidates[i].start_byte;
                let eb_i = arena.candidates[i].end_byte;
                let q_i = arena.candidates[i].q;
                for j in 0..m {
                    if i == j || !arena.candidates[j].admitted_post_bc1() {
                        continue;
                    }
                    let cj = &arena.candidates[j];
                    if sb_i <= cj.start_byte && cj.end_byte <= eb_i && cj.q > q_i + 0.08 {
                        arena.candidates[i].flags &= !FLAG_ADMITTED_POST_BC1;
                        arena.candidates[i].flags |= FLAG_BC1_SUPPRESSED;
                        break;
                    }
                }
            }
        }
    }

    // Finalize frozen_disposition & witness eligibility on survivors
    for c in &mut arena.candidates {
        if c.admitted_post_bc1() {
            let disp = if cap.cfg.use_u4 && c.u < cap.tau_u {
                RecognitionDisposition::EntityOutOfOntology
            } else if use_deferral && c.best_type_prob < cap.tau_defer {
                RecognitionDisposition::EntityTypeUnknown
            } else {
                RecognitionDisposition::EntityTyped(c.best_type)
            };
            c.frozen_disposition = disp;
            let cw = BorrowedCandidate::compute_reliability_cw(
                true,
                c.q,
                c.u,
                c.best_type_prob,
                c.second_type_prob,
                disp,
            );
            c.reliability_cw = cw;
            if cw > 0.0
                && !matches!(
                    disp,
                    RecognitionDisposition::NonEntity
                        | RecognitionDisposition::EntityAdmissionUnresolved
                        | RecognitionDisposition::EntityTypeUnknown
                )
            {
                c.flags |= FLAG_VALID_WITNESS;
            }
        }
    }

    let sec_trans = arena.section_markers_scratch.len().saturating_sub(1);
    let sent_out: &'a [(u32, u32)] = match external_sents {
        Some(s) if !s.is_empty() => s,
        _ => &frontend.sents,
    };
    let par_out: &'a [(u32, u32)] = match external_pars {
        Some(p) if !p.is_empty() => p,
        _ => &[],
    };

    Ok(DemandDocWorkspace {
        doc_id,
        generation_id: PINNED_DVRVGEN2_GENERATION_ID,
        generation_sha256: PINNED_DVRVGEN2_SHA256,
        text,
        tokens: &frontend.toks,
        sentence_spans: sent_out,
        paragraph_spans: par_out,
        raw_spans: Some(&frontend.spans),
        section_transitions: sec_trans,
        total_p6_candidates: total_p6,
    })
}

/// Zero-copy adapter borrowing directly from an existing `OperationalDocument`
/// (extracts ONLY admitted survivors into `arena.candidates`, ZERO `String` allocations!).
pub fn borrow_from_operational_doc<'a>(
    doc: &'a OperationalDocument,
    arena: &mut DemandScratchArena,
) -> Result<DemandDocWorkspace<'a>, DemandError> {
    let _ = checked_u32("text.len()", doc.text.len())?;
    let total_p6 = checked_u32("doc.candidates.len()", doc.candidates.len())?;
    arena.total_p6_candidates = total_p6;
    arena.candidates.clear();

    for c in &doc.candidates {
        if !c.admitted_post_bc1 {
            continue;
        }
        let _ = validate_utf8_span(&doc.text, c.start_byte, c.end_byte)?;
        let cidx = checked_u32("cand_idx", c.cand_idx)?;
        let mut flags = FLAG_ADMITTED_PRE_BC1 | FLAG_ADMITTED_POST_BC1;
        if c.bc1_suppressed {
            flags |= FLAG_BC1_SUPPRESSED;
            flags &= !FLAG_ADMITTED_POST_BC1;
        }
        let cw = WitnessEntry::compute_reliability_cw(c);
        if c.admitted_post_bc1
            && cw > 0.0
            && !matches!(
                c.frozen_disposition,
                RecognitionDisposition::NonEntity
                    | RecognitionDisposition::EntityAdmissionUnresolved
                    | RecognitionDisposition::EntityTypeUnknown
            )
        {
            flags |= FLAG_VALID_WITNESS;
        }
        arena.candidates.push(BorrowedCandidate {
            cand_idx: cidx,
            start_byte: c.start_byte,
            end_byte: c.end_byte,
            tok_start: c.tok_start,
            tok_end: c.tok_end,
            sentence_id: c.sentence_id,
            paragraph_id: c.paragraph_id,
            section_id: c.section_id,
            p6_origin_mask: c.p6_origin_mask,
            flags,
            p6_pattern_id: c.p6_pattern_id,
            z_e: c.z_e,
            q: c.q,
            z_t: c.z_t,
            r_probs: c.r_probs,
            z_u: c.z_u,
            u: c.u,
            best_type: c.best_type,
            best_type_prob: c.best_type_prob,
            second_type_prob: c.second_type_prob,
            frozen_disposition: c.frozen_disposition,
            reliability_cw: cw,
            exact_surf_id: EMPTY_ID,
            lower_surf_id: EMPTY_ID,
            surname_id: EMPTY_ID,
            head_first_id: EMPTY_ID,
            head_last_id: EMPTY_ID,
        });
    }

    Ok(DemandDocWorkspace {
        doc_id: &doc.doc_id,
        generation_id: &doc.generation_id,
        generation_sha256: &doc.generation_sha256,
        text: &doc.text,
        tokens: &doc.tokens,
        sentence_spans: &doc.sentence_spans,
        paragraph_spans: &doc.paragraph_spans,
        raw_spans: None,
        section_transitions: doc.section_markers.len().saturating_sub(1),
        total_p6_candidates: total_p6,
    })
}

/// Compute strictly observable `RG0..RG3` regime telemetry & modulation directly from
/// `DemandDocWorkspace` + `arena.candidates` (ZERO `BTreeMap<String, usize>`, ZERO `HashSet`!).
/// Bit-for-bit identical to `regime::evaluate_regime_hook`.
pub fn evaluate_regime_zero_copy(
    policy: RegimePolicy,
    ws: &DemandDocWorkspace<'_>,
    arena: &mut DemandScratchArena,
) -> (ObservableRegimeTelemetry, RegimeModulation) {
    if policy == RegimePolicy::Rg0Unconditioned {
        return (
            ObservableRegimeTelemetry::default(),
            RegimeModulation::default(),
        );
    }

    let tok_n = ws.tokens.len();
    let sent_n = ws.sentence_spans.len().max(1);
    let par_n = ws.paragraph_spans.len().max(1);
    let sec_trans = ws.section_transitions;

    let mut cap_cnt = 0usize;
    let mut all_caps_cnt = 0usize;
    arena.regime_sent_lens.clear();
    arena.regime_sent_lens.resize(sent_n, 0);

    // Zero-alloc distinct norm_id counter via epoch-stamped dense array (fallback if huge norm_id)
    arena.regime_norm_epoch = arena.regime_norm_epoch.wrapping_add(1);
    if arena.regime_norm_epoch == 0 {
        arena.regime_norm_mark.fill(0);
        arena.regime_norm_epoch = 1;
    }
    let epoch = arena.regime_norm_epoch;
    let mut unique_norms_cnt = 0usize;
    arena.regime_unique_norms.clear();
    for t in ws.tokens {
        if (t.shape & (SHAPE_UPPER_START | SHAPE_ALL_UPPER)) != 0 {
            cap_cnt += 1;
        }
        if (t.shape & SHAPE_ALL_UPPER) != 0 {
            all_caps_cnt += 1;
        }
        let nid = t.norm_id as usize;
        if nid < 131_072 {
            if nid >= arena.regime_norm_mark.len() {
                arena.regime_norm_mark.resize(nid + 1, 0);
            }
            if arena.regime_norm_mark[nid] != epoch {
                arena.regime_norm_mark[nid] = epoch;
                unique_norms_cnt += 1;
            }
        } else {
            arena.regime_unique_norms.push(t.norm_id);
        }
        let sid = (t.sentence_id as usize).min(sent_n - 1);
        arena.regime_sent_lens[sid] += 1;
    }
    if !arena.regime_unique_norms.is_empty() {
        arena.regime_unique_norms.sort_unstable();
        arena.regime_unique_norms.dedup();
        unique_norms_cnt += arena.regime_unique_norms.len();
    }

    let mean_slen = if sent_n > 0 {
        tok_n as f64 / sent_n as f64
    } else {
        0.0
    };
    let var_slen = if sent_n > 1 && mean_slen > 0.0 {
        arena
            .regime_sent_lens
            .iter()
            .map(|&l| {
                let d = l as f64 - mean_slen;
                d * d
            })
            .sum::<f64>()
            / sent_n as f64
    } else {
        0.0
    };
    let cv_slen = if mean_slen > 0.0 {
        var_slen.sqrt() / mean_slen
    } else {
        0.0
    };

    let mut admitted_cnt = 0usize;
    let mut deferred_cnt = 0usize;
    let mut ooo_cnt = 0usize;
    let mut sum_q = 0.0f64;

    // Count lowercased surface frequencies directly using interned lower_surf_id!
    // NOTE: Must be called AFTER lower_surf_id is populated for all admitted_post_bc1 spans,
    // OR we intern on the fly into `arena.lower_interner`.
    let n_keys_init = arena.lower_interner.len();
    arena.regime_surf_counts.clear();
    arena.regime_surf_counts.resize(n_keys_init, 0);

    for i in 0..arena.candidates.len() {
        let c = arena.candidates[i];
        if !c.admitted_post_bc1() {
            continue;
        }
        admitted_cnt += 1;
        sum_q += c.q;
        let trimmed = c.trimmed_surface(ws.text);
        if trimmed.len() >= 2 {
            let lid = if c.lower_surf_id != EMPTY_ID {
                c.lower_surf_id
            } else {
                arena
                    .lower_interner
                    .intern_ascii_lower(trimmed)
                    .unwrap_or(EMPTY_ID)
            };
            if lid != EMPTY_ID {
                let lu = lid as usize;
                if lu >= arena.regime_surf_counts.len() {
                    arena.regime_surf_counts.resize(lu + 1, 0);
                }
                arena.regime_surf_counts[lu] += 1;
            }
        }
        match c.frozen_disposition {
            RecognitionDisposition::EntityTypeUnknown => deferred_cnt += 1,
            RecognitionDisposition::EntityOutOfOntology => ooo_cnt += 1,
            _ => {}
        }
    }

    let mut repeat_cnt = 0usize;
    let mut total_surf_occ = 0usize;
    for &cnt in &arena.regime_surf_counts {
        if cnt > 0 {
            total_surf_occ += cnt as usize;
            if cnt >= 2 {
                repeat_cnt += cnt as usize;
            }
        }
    }

    let cap_ratio = cap_cnt as f64 / tok_n.max(1) as f64;
    let all_caps_ratio = all_caps_cnt as f64 / tok_n.max(1) as f64;
    let p6_density = ws.total_p6_candidates as f64 / tok_n.max(1) as f64;
    let adm_density = admitted_cnt as f64 / tok_n.max(1) as f64;
    let ttr = unique_norms_cnt as f64 / tok_n.max(1) as f64;
    let sec_rate = sec_trans as f64 / sent_n.max(1) as f64;
    let def_frac = deferred_cnt as f64 / admitted_cnt.max(1) as f64;
    let ooo_frac = ooo_cnt as f64 / admitted_cnt.max(1) as f64;
    let repeat_frac = repeat_cnt as f64 / total_surf_occ.max(1) as f64;
    let mean_q = if admitted_cnt > 0 {
        sum_q / admitted_cnt as f64
    } else {
        0.0
    };

    let regime_class = if admitted_cnt < 4 || sent_n < 3 {
        ObservableRegimeClass::LowFootprintShort
    } else if ooo_frac >= 0.45 || cap_ratio < 0.08 {
        ObservableRegimeClass::SparseCapOrHighOoo
    } else if repeat_frac >= 0.35 && cap_ratio >= 0.14 {
        ObservableRegimeClass::DenseRepeatProper
    } else {
        ObservableRegimeClass::MixedSectionNarrative
    };

    let telemetry = ObservableRegimeTelemetry {
        token_count: tok_n,
        sentence_count: sent_n,
        paragraph_count: par_n,
        section_transitions: sec_trans,
        cap_ratio,
        all_caps_ratio,
        p6_candidate_density: p6_density,
        admitted_mention_density: adm_density,
        sentence_len_mean: mean_slen,
        sentence_len_cv: cv_slen,
        lexical_novelty_ttr: ttr,
        section_transition_rate: sec_rate,
        pass1_deferred_fraction: def_frac,
        pass1_ooo_fraction: ooo_frac,
        pass1_repeat_surface_fraction: repeat_frac,
        pass1_mean_q_admitted: mean_q,
        regime_class: Some(regime_class),
    };

    let modulation = match policy {
        RegimePolicy::Rg0Unconditioned | RegimePolicy::Rg1ObservableTelemetryOnly => {
            RegimeModulation {
                policy,
                regime_class,
                gain_scale: 1.0,
                preserve_floor_shift: 0.0,
                require_strict_corroboration: false,
            }
        }
        RegimePolicy::Rg2DiscreteRegimeGated => match regime_class {
            ObservableRegimeClass::DenseRepeatProper => RegimeModulation {
                policy,
                regime_class,
                gain_scale: 1.0,
                preserve_floor_shift: 0.0,
                require_strict_corroboration: false,
            },
            ObservableRegimeClass::SparseCapOrHighOoo => RegimeModulation {
                policy,
                regime_class,
                gain_scale: 0.65,
                preserve_floor_shift: 0.08,
                require_strict_corroboration: true,
            },
            ObservableRegimeClass::MixedSectionNarrative => RegimeModulation {
                policy,
                regime_class,
                gain_scale: 0.90,
                preserve_floor_shift: 0.02,
                require_strict_corroboration: false,
            },
            ObservableRegimeClass::LowFootprintShort => RegimeModulation {
                policy,
                regime_class,
                gain_scale: 0.80,
                preserve_floor_shift: 0.05,
                require_strict_corroboration: true,
            },
        },
        RegimePolicy::Rg3ContinuousRegimeModulated => {
            let ooo_damp = (1.0 - 0.65 * telemetry.pass1_ooo_fraction).clamp(0.35, 1.0);
            let rep_boost =
                (0.75 + 0.25 * telemetry.pass1_repeat_surface_fraction).clamp(0.75, 1.0);
            let gain = (ooo_damp * rep_boost).clamp(0.35, 1.0);
            let floor_shift = (0.10 * telemetry.pass1_ooo_fraction).clamp(0.0, 0.08);
            RegimeModulation {
                policy,
                regime_class,
                gain_scale: gain,
                preserve_floor_shift: floor_shift,
                require_strict_corroboration: telemetry.pass1_ooo_fraction >= 0.40,
            }
        }
    };

    (telemetry, modulation)
}

// ============================================================================
// 10. Exact Lossless `AT2_EXACT_ELIGIBILITY_EXIT` Predicate (Binding Refinement 2)
// ============================================================================

/// Provably lossless `AT2_EXACT_ELIGIBILITY_EXIT` predicate.
///
/// Returns `true` ONLY when `eligibility::compute_candidate_delta` is mathematically guaranteed
/// to return `Delta == 0` (`g_entity == 0.0`) regardless of the contents of `WitnessReadBundle`!
#[inline(always)]
pub fn is_guaranteed_zero_delta_at2(
    target: &BorrowedCandidate,
    sel_cfg: &EligibilityConfig,
    regime: &RegimeModulation,
) -> bool {
    if sel_cfg.policy == SelectivePolicy::Sp0None {
        return true;
    }
    let can_rescue_admission = !target.admitted_post_bc1()
        && sel_cfg.enable_admission_rescue
        && !target.bc1_suppressed()
        && target.q >= sel_cfg.rescue_q_min;
    if !target.admitted_post_bc1() && !can_rescue_admission {
        return true;
    }
    if target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
        && !sel_cfg.allow_ooo_override
    {
        return true;
    }
    if matches!(
        sel_cfg.policy,
        SelectivePolicy::Sp4CompetingAbstention
            | SelectivePolicy::Sp5MultiWitnessAgreement
            | SelectivePolicy::Sp7SelectivePreservation
    ) && !sel_cfg.enable_contradictory_override
    {
        if matches!(
            target.frozen_disposition,
            RecognitionDisposition::EntityTyped(_)
        ) {
            let is_frozen_confident = target.best_type_prob
                >= (sel_cfg.preserve_tp_floor + regime.preserve_floor_shift)
                || target.type_margin() >= sel_cfg.preserve_margin_floor;
            if is_frozen_confident {
                return true;
            }
        }
    }
    false
}

// ============================================================================
// 11. Core Factorized Index Build & Lazy On-Demand Retrieval Engine (`DD2..DD4`)
// ============================================================================

/// Optional reference to raw P6 spans (zero-copy borrow from `ExactFrontendWorkspace::spans`
/// or `OperationalDocument::candidates`) used ONLY under `CapPolicy::BoundedCap1` (`CAP3`) to
/// replicate Phase B's exact `48`/`576`/`24`/`128` raw occurrence cap thresholds.
pub enum RawSpanCountsSource<'a> {
    None,
    CandidateSpans(&'a [CandidateSpan]),
    OperationalCandidates(&'a [OperationalCandidate]),
}

/// Build interned IDs, register buckets (for Offline mode), and factorized CSR postings.
fn build_factorized_index_offline(
    ws: &DemandDocWorkspace<'_>,
    cfg: &DemandConfig,
    raw_src: RawSpanCountsSource<'_>,
    arena: &mut DemandScratchArena,
    ledger: &mut AttentionExpenditureLedger,
) -> Result<(), DemandError> {
    let acq = cfg.reg_cfg.acq_cfg;
    let m = arena.candidates.len();
    arena.written_flag.clear();
    arena.written_flag.resize(m, false);
    arena.retained_flag.clear();
    arena.retained_flag.resize(m, false);

    // Step 1: Intern surfaces & attributes for admitted candidates (zero owned Strings!)
    for i in 0..m {
        if !arena.candidates[i].admitted_post_bc1() {
            continue;
        }
        let surf = arena.candidates[i].trimmed_surface(ws.text);
        let lower_id = arena.lower_interner.intern_ascii_lower(surf)?;
        arena.candidates[i].lower_surf_id = lower_id;

        if is_eligible_surface_fast(surf) {
            arena.candidates[i].flags |= FLAG_ELIGIBLE_SURFACE;
            let exact_id = arena.exact_interner.intern_str(surf)?;
            arena.candidates[i].exact_surf_id = exact_id;

            if acq.aq2_alias {
                if is_acronym_shape_fast(surf) {
                    arena.candidates[i].flags |= FLAG_ACRONYM_SHAPE;
                }
                if arena.candidates[i].tok_len() >= 2 && is_capitalized_surface_fast(surf) {
                    arena.candidates[i].flags |= FLAG_MULTI_CAP;
                }
                if let Some(sname) = extract_surname_slice(surf) {
                    arena.candidates[i].surname_id =
                        arena.surname_interner.intern_ascii_lower(sname)?;
                }
                if arena.candidates[i].tok_len() == 1
                    && is_capitalized_surface_fast(surf)
                    && surf.len() >= 3
                {
                    arena.candidates[i].flags |= FLAG_SINGLE_CAP_3;
                    // Also intern into surname_interner for O(1) surname <-> single_cap join!
                    let _ = arena.surname_interner.intern_ascii_lower(surf)?;
                }
            }
            if acq.aq5_super_entity {
                let (h1, h2) = extract_aq5_head_slices(surf, arena.candidates[i].tok_len());
                if let Some(w) = h1 {
                    arena.candidates[i].head_first_id =
                        arena.head_interner.intern_ascii_lower(w)?;
                }
                if let Some(w) = h2 {
                    arena.candidates[i].head_last_id =
                        arena.head_interner.intern_ascii_lower(w)?;
                }
            }
        }
        ledger.indexed_observations += 1;
    }

    // Step 2: Populate CAP3 (BoundedCap1) raw count guards if requested
    if cfg.cap_policy == CapPolicy::BoundedCap1 {
        populate_cap3_raw_guards(ws, &acq, raw_src, arena)?;
    }

    // Step 3: Write all valid frozen Pass-1 witnesses to compact buckets & collect CSR posting pairs
    let num_lower = arena.lower_interner.len();
    if acq.aq2_alias {
        arena.acro_key_seen.clear();
        arena.acro_key_seen.resize(num_lower, false);
        arena.multicap_key_seen.clear();
        arena.multicap_key_seen.resize(num_lower, false);
    }

    for i in 0..m {
        let h = WitnessHandle(i as u32);
        let c = arena.candidates[i];
        if !c.is_valid_witness() || c.q < cfg.reg_cfg.min_witness_q {
            continue;
        }
        arena.write_witness_to_bucket(h, &cfg.reg_cfg, ledger);

        if (c.flags & FLAG_ELIGIBLE_SURFACE) == 0 {
            continue;
        }
        if acq.aq0_exact && c.exact_surf_id != EMPTY_ID {
            arena.exact_csr.push_pair(c.exact_surf_id, h);
        }
        if acq.aq1_case && c.lower_surf_id != EMPTY_ID {
            arena.lower_csr.push_pair(c.lower_surf_id, h);
        }
        if acq.aq2_alias {
            if (c.flags & FLAG_ACRONYM_SHAPE) != 0 && c.lower_surf_id != EMPTY_ID {
                let lid = c.lower_surf_id as usize;
                if !arena.acro_key_seen[lid] {
                    arena.acro_key_seen[lid] = true;
                    arena.acro_unique_keys.push((c.lower_surf_id, h));
                }
                arena.acro_csr.push_pair(c.lower_surf_id, h);
            }
            if (c.flags & FLAG_MULTI_CAP) != 0 && c.lower_surf_id != EMPTY_ID {
                let lid = c.lower_surf_id as usize;
                if !arena.multicap_key_seen[lid] {
                    arena.multicap_key_seen[lid] = true;
                    arena.multicap_unique_keys.push((c.lower_surf_id, h));
                }
                arena.multicap_csr.push_pair(c.lower_surf_id, h);
            }
            if c.surname_id != EMPTY_ID {
                arena.surname_full_csr.push_pair(c.surname_id, h);
            }
            if (c.flags & FLAG_SINGLE_CAP_3) != 0 {
                let surf = c.trimmed_surface(ws.text);
                if let Some(sid) = arena.surname_interner.lookup_ascii_lower(surf) {
                    arena.single_cap_csr.push_pair(sid, h);
                }
            }
        }
        if acq.aq5_super_entity {
            if c.head_first_id != EMPTY_ID {
                arena.head_csr.push_pair(c.head_first_id, h);
            }
            if c.head_last_id != EMPTY_ID && c.head_last_id != c.head_first_id {
                arena.head_csr.push_pair(c.head_last_id, h);
            }
        }
        if acq.aq6_context_compat && !ws.tokens.is_empty() {
            let allow_aq6 = cfg.cap_policy == CapPolicy::UncappedCap0
                || arena
                    .cap3_aq6_admitted_in_128
                    .get(i)
                    .copied()
                    .unwrap_or(true);
            if allow_aq6 {
                if let Some((hn, ctx, clen)) = extract_aq6_context(ws.tokens, c.tok_start, c.tok_end)
                {
                    arena.aq6_entries.push(Aq6WitnessEntry {
                        head_norm: hn,
                        handle: h,
                        ctx,
                        ctx_len: clen,
                    });
                }
            }
        }
    }

    // Step 4: Finalize contiguous position-sorted CSR arrays
    if acq.aq0_exact {
        arena.exact_csr.finalize(arena.exact_interner.len());
    }
    if acq.aq1_case {
        arena.lower_csr.finalize(arena.lower_interner.len());
    }
    if acq.aq2_alias {
        arena.acro_csr.finalize(arena.lower_interner.len());
        arena.multicap_csr.finalize(arena.lower_interner.len());
        arena.surname_full_csr.finalize(arena.surname_interner.len());
        arena.single_cap_csr.finalize(arena.surname_interner.len());
    }
    if acq.aq5_super_entity {
        arena.head_csr.finalize(arena.head_interner.len());
    }
    if acq.aq6_context_compat && !arena.aq6_entries.is_empty() {
        arena
            .aq6_entries
            .sort_unstable_by_key(|e| (e.head_norm, e.handle.0));
    }

    ledger.surface_keys_exact += arena.exact_interner.len() as u64;
    ledger.surface_keys_lower += arena.lower_interner.len() as u64;
    ledger.alias_keys_indexed += (arena.acro_unique_keys.len()
        + arena.multicap_unique_keys.len()
        + arena.surname_interner.len()
        + arena.head_interner.len()) as u64;
    ledger.posting_entries_total += (arena.exact_csr.total_entries()
        + arena.lower_csr.total_entries()
        + arena.acro_csr.total_entries()
        + arena.multicap_csr.total_entries()
        + arena.surname_full_csr.total_entries()
        + arena.single_cap_csr.total_entries()
        + arena.head_csr.total_entries()
        + arena.aq6_entries.len()) as u64;

    Ok(())
}

/// Populate `CAP3` (`BoundedCap1`) exact raw occurrence count guards using zero-copy lookups
/// against already-interned admitted keys (never allocates strings for rejected P6 spans!).
fn populate_cap3_raw_guards(
    ws: &DemandDocWorkspace<'_>,
    acq: &AcquisitionConfig,
    raw_src: RawSpanCountsSource<'_>,
    arena: &mut DemandScratchArena,
) -> Result<(), DemandError> {
    let n_ex = arena.exact_interner.len();
    let n_lo = arena.lower_interner.len();
    let n_hd = arena.head_interner.len();
    let n_sn = arena.surname_interner.len();

    arena.cap3_exact_raw_counts.clear();
    arena.cap3_exact_raw_counts.resize(n_ex, 0);
    arena.cap3_lower_raw_counts.clear();
    arena.cap3_lower_raw_counts.resize(n_lo, 0);
    arena.cap3_head_raw_counts.clear();
    arena.cap3_head_raw_counts.resize(n_hd, 0);
    arena.cap3_acro_raw_counts.clear();
    arena.cap3_acro_raw_counts.resize(n_lo, 0);
    arena.cap3_multicap_raw_counts.clear();
    arena.cap3_multicap_raw_counts.resize(n_lo, 0);
    arena.cap3_surname_full_raw_counts.clear();
    arena.cap3_surname_full_raw_counts.resize(n_sn, 0);
    arena.cap3_single_cap_raw_counts.clear();
    arena.cap3_single_cap_raw_counts.resize(n_sn, 0);

    let m = arena.candidates.len();
    arena.cap3_aq6_admitted_in_128.clear();
    arena.cap3_aq6_admitted_in_128.resize(m, false);

    let mut aq6_count = 0usize;
    let mut adm_cursor = 0usize;

    let mut process_raw_span = |cand_idx: u32,
                                sb: u32,
                                eb: u32,
                                tok_s: u32,
                                tok_e: u32,
                                is_admitted: bool| {
        let surf = ws
            .text
            .get(sb as usize..eb as usize)
            .unwrap_or("")
            .trim();
        let elig = is_eligible_surface_fast(surf);
        if elig {
            if let Some(eid) = arena.exact_interner.lookup_str(surf) {
                arena.cap3_exact_raw_counts[eid as usize] += 1;
            }
            if let Some(lid) = arena.lower_interner.lookup_ascii_lower(surf) {
                arena.cap3_lower_raw_counts[lid as usize] += 1;
                if acq.aq2_alias {
                    if is_acronym_shape_fast(surf) {
                        arena.cap3_acro_raw_counts[lid as usize] += 1;
                    }
                    if tok_e.saturating_sub(tok_s) >= 2 && is_capitalized_surface_fast(surf) {
                        arena.cap3_multicap_raw_counts[lid as usize] += 1;
                    }
                }
            }
            if acq.aq2_alias {
                if let Some(sn) = extract_surname_slice(surf) {
                    if let Some(sid) = arena.surname_interner.lookup_ascii_lower(sn) {
                        arena.cap3_surname_full_raw_counts[sid as usize] += 1;
                    }
                }
                if tok_e.saturating_sub(tok_s) == 1
                    && is_capitalized_surface_fast(surf)
                    && surf.len() >= 3
                {
                    if let Some(sid) = arena.surname_interner.lookup_ascii_lower(surf) {
                        arena.cap3_single_cap_raw_counts[sid as usize] += 1;
                    }
                }
            }
            if acq.aq5_super_entity {
                let (h1, h2) = extract_aq5_head_slices(surf, tok_e.saturating_sub(tok_s));
                if let Some(w) = h1 {
                    if let Some(hid) = arena.head_interner.lookup_ascii_lower(w) {
                        arena.cap3_head_raw_counts[hid as usize] += 1;
                    }
                }
                if let Some(w) = h2 {
                    if let Some(hid) = arena.head_interner.lookup_ascii_lower(w) {
                        arena.cap3_head_raw_counts[hid as usize] += 1;
                    }
                }
            }
        }
        if acq.aq6_context_compat && aq6_count < 128 && !ws.tokens.is_empty() {
            let raw_s = ws.text.get(sb as usize..eb as usize).unwrap_or("");
            if (is_admitted || is_capitalized_surface_fast(raw_s)) && is_eligible_surface_fast(raw_s)
            {
                if extract_aq6_context(ws.tokens, tok_s, tok_e).is_some() {
                    aq6_count += 1;
                    if is_admitted {
                        while adm_cursor < m && arena.candidates[adm_cursor].cand_idx < cand_idx {
                            adm_cursor += 1;
                        }
                        if adm_cursor < m && arena.candidates[adm_cursor].cand_idx == cand_idx {
                            arena.cap3_aq6_admitted_in_128[adm_cursor] = true;
                        }
                    }
                }
            }
        }
    };

    match raw_src {
        RawSpanCountsSource::OperationalCandidates(raw_cands) => {
            for c in raw_cands {
                process_raw_span(
                    c.cand_idx as u32,
                    c.start_byte,
                    c.end_byte,
                    c.tok_start,
                    c.tok_end,
                    c.admitted_post_bc1,
                );
            }
        }
        RawSpanCountsSource::CandidateSpans(raw_spans) => {
            let mut cur = 0usize;
            for (ci, s) in raw_spans.iter().enumerate() {
                while cur < m && (arena.candidates[cur].cand_idx as usize) < ci {
                    cur += 1;
                }
                let is_adm = cur < m
                    && (arena.candidates[cur].cand_idx as usize) == ci
                    && arena.candidates[cur].admitted_post_bc1();
                process_raw_span(
                    ci as u32,
                    s.start_byte,
                    s.end_byte,
                    s.tok_start,
                    s.tok_end,
                    is_adm,
                );
            }
        }
        RawSpanCountsSource::None => {
            // Admitted-only counting (matches `execute_document_lifecycle_fast`)
            for i in 0..m {
                let c = arena.candidates[i];
                process_raw_span(
                    c.cand_idx,
                    c.start_byte,
                    c.end_byte,
                    c.tok_start,
                    c.tok_end,
                    c.admitted_post_bc1(),
                );
            }
        }
    }

    Ok(())
}

/// Evaluate selective correction directly on `arena.retrieved` + `arena.competing_hyps_scratch`
/// (ZERO `WitnessReadBundle` Vec/String heap allocations per target!).
/// Bit-for-bit identical to `eligibility::compute_candidate_delta`.
fn compute_delta_zero_alloc(
    target: &BorrowedCandidate,
    retrieved: &[CompactRetrievedWitness],
    competing_hyps: &[CompetingHypothesisSummary],
    has_aq7_conflict: bool,
    cfg: &EligibilityConfig,
    regime: &RegimeModulation,
) -> (f64, [f64; 4], bool, u16) {
    if cfg.policy == SelectivePolicy::Sp0None || retrieved.is_empty() {
        return (0.0, [0.0; 4], false, 0);
    }
    if target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
        && !cfg.allow_ooo_override
    {
        return (0.0, [0.0; 4], false, 0);
    }
    if !target.admitted_post_bc1() {
        return (0.0, [0.0; 4], false, 0);
    }

    // Up to k_read (typically 4, max 16 stack slots with overflow guard)
    let mut typed_buf: [(usize, EntityClass, f64, f64, f64); 16] =
        [(0, EntityClass::Person, 0.0, 0.0, 0.0); 16];
    let mut typed_len = 0usize;
    let mut typed_overflow: Vec<(usize, EntityClass, f64, f64, f64)> = Vec::new();
    let mut ooo_witness_weight = 0.0f64;

    for (idx, rw) in retrieved.iter().enumerate() {
        let c_w = rw.reliability_cw.clamp(0.0, 1.0);
        let r_tw = (rw.rel_strength_rtw * rw.recency_weight).clamp(0.0, 1.0);
        let score = c_w * r_tw;
        match rw.frozen_disposition {
            RecognitionDisposition::EntityTyped(cls) if cls.index() < 4 => {
                let item = (idx, cls, c_w, r_tw, score);
                if typed_len < 16 {
                    typed_buf[typed_len] = item;
                    typed_len += 1;
                } else {
                    if typed_overflow.is_empty() {
                        typed_overflow.extend_from_slice(&typed_buf);
                    }
                    typed_overflow.push(item);
                }
            }
            RecognitionDisposition::EntityOutOfOntology => {
                ooo_witness_weight += score;
            }
            _ => {}
        }
    }

    let typed_slice: &mut [(usize, EntityClass, f64, f64, f64)] = if !typed_overflow.is_empty() {
        &mut typed_overflow[..]
    } else {
        &mut typed_buf[..typed_len]
    };

    if typed_slice.is_empty() {
        return (0.0, [0.0; 4], false, 0);
    }

    if cfg.policy == SelectivePolicy::Sp1NaiveNearest {
        let (_, cls, c_w, r_tw, _) = typed_slice[0];
        let g = (c_w * r_tw * regime.gain_scale).clamp(0.0, 1.0);
        if g <= 0.0 {
            return (0.0, [0.0; 4], false, 0);
        }
        let mut dz_t = [0.0; 4];
        for k in 0..4 {
            dz_t[k] = if k == cls.index() {
                cfg.alpha_type * g
            } else {
                -0.33 * cfg.alpha_type * g
            };
        }
        return (g, dz_t, false, 1);
    }

    // Exact tie-break sort matching `eligibility/mod.rs` lines 396-400
    typed_slice.sort_by(|a, b| {
        b.4.total_cmp(&a.4)
            .then_with(|| retrieved[a.0].cand_idx.cmp(&retrieved[b.0].cand_idx))
    });

    let mut class_support = [0.0f64; 4];
    let mut class_counts = [0usize; 4];
    let mut class_max_cw = [0.0f64; 4];
    let mut class_has_exact_or_alias = [false; 4];
    let mut accepted_spans: [[(u32, u32); 16]; 4] = [[(0, 0); 16]; 4];
    let mut accepted_lens = [0usize; 4];

    for &(rw_idx, cls, c_w, _r_tw, w) in typed_slice.iter() {
        let rw = &retrieved[rw_idx];
        let k = cls.index();
        if c_w > class_max_cw[k] {
            class_max_cw[k] = c_w;
        }
        if matches!(
            rw.rel_rule,
            AcquisitionRule::Aq0ExactSurface
                | AcquisitionRule::Aq1CaseNormalized
                | AcquisitionRule::Aq2ExplicitAlias
        ) {
            class_has_exact_or_alias[k] = true;
        }
        let sb = rw.start_byte;
        let eb = rw.end_byte;
        let mut overlaps_prev = false;
        for &(asb, aeb) in &accepted_spans[k][..accepted_lens[k]] {
            if sb < aeb && asb < eb {
                overlaps_prev = true;
                break;
            }
        }
        if overlaps_prev {
            continue;
        }
        if accepted_lens[k] < 16 {
            accepted_spans[k][accepted_lens[k]] = (sb, eb);
            accepted_lens[k] += 1;
        }
        class_support[k] += w;
        class_counts[k] += 1;
    }

    let mut best_k = 0usize;
    let mut second_k = 1usize;
    if class_support[1] > class_support[0] {
        best_k = 1;
        second_k = 0;
    }
    for k in 2..4 {
        if class_support[k] > class_support[best_k] {
            second_k = best_k;
            best_k = k;
        } else if class_support[k] > class_support[second_k] {
            second_k = k;
        }
    }
    let best_sup = class_support[best_k];
    let second_sup = class_support[second_k];
    let total_sup: f64 = class_support.iter().sum::<f64>() + ooo_witness_weight;
    let best_cls = EntityClass::from_index(best_k);
    let best_share = if total_sup > 0.0 {
        best_sup / total_sup
    } else {
        0.0
    };

    // Competing hypotheses check (stack sorted, max 8)
    let mut h_arr = [(0.0f64, 0.0f64); 8];
    let mut h_len = 0usize;
    for h in competing_hyps {
        if h.max_cw >= 0.45 && h_len < 8 {
            h_arr[h_len] = (h.sum_cw, h.max_cw);
            h_len += 1;
        }
    }
    h_arr[..h_len].sort_by(|a, b| b.0.total_cmp(&a.0));
    let bucket_competing_conflict = h_len > 1
        && h_arr[1].0 >= cfg.conflict_ratio * h_arr[0].0
        && h_arr[1].1 >= 0.55;
    let strict_aq7_conflict = has_aq7_conflict
        && (second_sup > 0.0 || (h_len > 1 && h_arr[1].0 >= 0.30 * h_arr[0].0));
    let has_local_conflict = (second_sup > 0.0 && second_sup >= cfg.conflict_ratio * best_sup)
        || (ooo_witness_weight >= cfg.conflict_ratio * best_sup)
        || bucket_competing_conflict
        || (cfg.policy == SelectivePolicy::Sp4CompetingAbstention && strict_aq7_conflict);

    let is_deferred = target.frozen_disposition == RecognitionDisposition::EntityTypeUnknown;
    let is_frozen_typed = matches!(
        target.frozen_disposition,
        RecognitionDisposition::EntityTyped(_)
    );
    let is_frozen_confident = is_frozen_typed
        && (target.best_type_prob >= (cfg.preserve_tp_floor + regime.preserve_floor_shift)
            || target.type_margin() >= cfg.preserve_margin_floor);

    match cfg.policy {
        SelectivePolicy::Sp2Strongest => {
            let best_single = typed_slice[0];
            if best_single.4 < cfg.theta_strong {
                return (0.0, [0.0; 4], false, 0);
            }
            let need = if is_deferred { 1.0 } else { 0.4 };
            let g = (best_single.4 * need * regime.gain_scale).clamp(0.0, 1.0);
            if g <= 0.0 {
                return (0.0, [0.0; 4], false, 0);
            }
            let mut dz_t = [0.0; 4];
            for k in 0..4 {
                dz_t[k] = if k == best_single.1.index() {
                    cfg.alpha_type * g
                } else {
                    -0.33 * cfg.alpha_type * g
                };
            }
            return (g, dz_t, false, 1);
        }
        SelectivePolicy::Sp3ConfidenceWeighted => {
            if best_sup < cfg.theta_strong * 0.75 {
                return (0.0, [0.0; 4], false, 0);
            }
        }
        SelectivePolicy::Sp4CompetingAbstention => {
            if has_local_conflict {
                return (0.0, [0.0; 4], true, 0);
            }
            if is_frozen_confident {
                return (0.0, [0.0; 4], false, 0);
            }
        }
        SelectivePolicy::Sp5MultiWitnessAgreement => {
            if has_local_conflict {
                return (0.0, [0.0; 4], true, 0);
            }
            let multi_ok = class_counts[best_k] >= cfg.min_agree_witnesses;
            let single_exact_ok = class_counts[best_k] == 1
                && class_has_exact_or_alias[best_k]
                && class_max_cw[best_k] >= cfg.single_reliable_floor;
            if !multi_ok && !single_exact_ok {
                return (0.0, [0.0; 4], false, 0);
            }
            if is_frozen_confident {
                return (0.0, [0.0; 4], false, 0);
            }
        }
        SelectivePolicy::Sp6ContradictoryCorrection => {
            if has_local_conflict {
                return (0.0, [0.0; 4], true, 0);
            }
            if !is_deferred {
                if target.best_type == best_cls
                    || target.best_type_prob >= cfg.override_tp_cap
                    || best_share < 0.80
                    || class_max_cw[best_k] < 0.65
                {
                    return (0.0, [0.0; 4], false, 0);
                }
            }
        }
        SelectivePolicy::Sp7SelectivePreservation => {
            if has_local_conflict {
                return (0.0, [0.0; 4], true, 0);
            }
            let corroboration_ok = if regime.require_strict_corroboration {
                class_counts[best_k] >= 2
                    || (class_has_exact_or_alias[best_k]
                        && class_max_cw[best_k] >= cfg.single_reliable_floor)
            } else {
                class_counts[best_k] >= 2
                    || (class_has_exact_or_alias[best_k] && class_max_cw[best_k] >= 0.58)
                    || (best_sup >= cfg.theta_strong)
            };
            if !corroboration_ok {
                return (0.0, [0.0; 4], false, 0);
            }
            if is_frozen_confident {
                let can_override = cfg.enable_contradictory_override
                    && target.best_type != best_cls
                    && target.best_type_prob < cfg.override_tp_cap
                    && class_counts[best_k] >= 2
                    && best_share >= 0.85
                    && class_max_cw[best_k] >= 0.70;
                if !can_override {
                    return (0.0, [0.0; 4], false, 0);
                }
            }
        }
        SelectivePolicy::Sp0None | SelectivePolicy::Sp1NaiveNearest => unreachable!(),
    }

    let mean_cw = class_support[best_k] / class_counts[best_k].max(1) as f64;
    let need = if is_deferred {
        1.0
    } else if target.best_type != best_cls {
        (1.0 - target.best_type_prob * 0.65).clamp(0.35, 1.0)
    } else {
        0.5
    };
    let multi_boost = (1.0 + 0.15 * (class_counts[best_k].saturating_sub(1) as f64)).min(1.35);
    let g_entity = (mean_cw * best_share * need * multi_boost * regime.gain_scale).clamp(0.0, 1.0);
    if g_entity <= 1e-12 {
        return (0.0, [0.0; 4], false, 0);
    }

    let mut dz_t = [0.0; 4];
    for k in 0..4 {
        let p_mem_k = if total_sup > 0.0 {
            class_support[k] / total_sup
        } else {
            0.25
        };
        dz_t[k] = cfg.alpha_type * g_entity * (p_mem_k - 0.25);
    }
    (g_entity, dz_t, false, class_counts[best_k] as u16)
}

#[inline]
fn dispositions_conflict(a: RecognitionDisposition, b: RecognitionDisposition) -> bool {
    match (a, b) {
        (RecognitionDisposition::EntityTyped(x), RecognitionDisposition::EntityTyped(y)) => x != y,
        (
            RecognitionDisposition::EntityTyped(_),
            RecognitionDisposition::EntityOutOfOntology,
        )
        | (
            RecognitionDisposition::EntityOutOfOntology,
            RecognitionDisposition::EntityTyped(_),
        ) => true,
        _ => false,
    }
}

/// Sort retrieved witnesses identically to `ExactWitnessRegister::read_eligible_witnesses`
/// and truncate to `k_read`.
fn sort_and_truncate_retrieved(
    retrieved: &mut Vec<CompactRetrievedWitness>,
    reg_cfg: &RegisterConfig,
) {
    match reg_cfg.comparator {
        RegisterComparator::Dr5RecencyConditioned => {
            retrieved.sort_by(|a, b| {
                a.sentence_distance
                    .cmp(&b.sentence_distance)
                    .then_with(|| {
                        (b.reliability_cw * b.rel_strength_rtw * b.recency_weight).total_cmp(
                            &(a.reliability_cw * a.rel_strength_rtw * a.recency_weight),
                        )
                    })
                    .then_with(|| a.cand_idx.cmp(&b.cand_idx))
            });
        }
        _ => match reg_cfg.eviction {
            EvictionPolicy::NearestEligible | EvictionPolicy::MostRecent => {
                retrieved.sort_by(|a, b| {
                    a.sentence_distance
                        .cmp(&b.sentence_distance)
                        .then_with(|| b.reliability_cw.total_cmp(&a.reliability_cw))
                        .then_with(|| a.cand_idx.cmp(&b.cand_idx))
                });
            }
            _ => {
                retrieved.sort_by(|a, b| {
                    (b.reliability_cw * b.rel_strength_rtw)
                        .total_cmp(&(a.reliability_cw * a.rel_strength_rtw))
                        .then_with(|| a.sentence_distance.cmp(&b.sentence_distance))
                        .then_with(|| a.cand_idx.cmp(&b.cand_idx))
                });
            }
        },
    }
    let k_lim = reg_cfg.read_k.limit();
    if retrieved.len() > k_lim {
        retrieved.truncate(k_lim);
    }
}

/// Helper: consider one lazily derived witness candidate `(src_handle, rule, strength)`.
#[allow(clippy::too_many_arguments)]
#[inline]
fn consider_lazy_witness(
    target: &BorrowedCandidate,
    src_h: WitnessHandle,
    rule: AcquisitionRule,
    strength: f64,
    candidates: &[BorrowedCandidate],
    written_flag: &[bool],
    retained_flag: &[bool],
    reg_cfg: &RegisterConfig,
    seen_witnesses: &mut Vec<u32>,
    retrieved: &mut Vec<CompactRetrievedWitness>,
    has_aq7_conflict: &mut bool,
    ledger: &mut AttentionExpenditureLedger,
) -> Result<(), DemandError> {
    let sh = src_h.as_usize();
    if !written_flag[sh] {
        return Ok(());
    }
    let w = &candidates[sh];
    if w.cand_idx == target.cand_idx || w.overlaps(target) {
        return Ok(());
    }
    if reg_cfg.mode == ExecutionMode::CausalPrefixOnly && w.end_byte > target.start_byte {
        return Ok(());
    }

    ledger.relationships_derived_on_demand += 1;
    ledger.relationships_derived_by_rule[rule as usize] += 1;

    // AQ7 conflict detection strictly over enabled AQ0..AQ3 edges
    if reg_cfg.acq_cfg.aq7_competing
        && matches!(
            rule,
            AcquisitionRule::Aq0ExactSurface
                | AcquisitionRule::Aq1CaseNormalized
                | AcquisitionRule::Aq2ExplicitAlias
                | AcquisitionRule::Aq3IntroDefinition
        )
        && w.admitted_post_bc1()
        && target.admitted_post_bc1()
        && dispositions_conflict(w.frozen_disposition, target.frozen_disposition)
    {
        if !*has_aq7_conflict {
            ledger.relationships_derived_on_demand += 1;
            ledger.relationships_derived_by_rule[AcquisitionRule::Aq7CompetingContradictory as usize] +=
                1;
        }
        *has_aq7_conflict = true;
    }

    let sd = (w.sentence_id as isize - target.sentence_id as isize).unsigned_abs();
    if let RegisterComparator::Dr1EnlargedLocalWindow { window_sents } = reg_cfg.comparator {
        if sd > window_sents {
            return Ok(());
        }
    }

    if reg_cfg.retain_r != RetainedCapacity::All && !retained_flag[sh] {
        return Ok(());
    }
    if seen_witnesses.contains(&w.cand_idx) {
        return Ok(());
    }
    seen_witnesses.push(w.cand_idx);

    let recency_w = if reg_cfg.recency_decay > 0.0 {
        1.0 / (1.0 + reg_cfg.recency_decay * (sd as f64))
    } else {
        1.0
    };
    ledger.relationships_retained += 1;
    retrieved.push(CompactRetrievedWitness {
        cand_idx: w.cand_idx,
        start_byte: w.start_byte,
        end_byte: w.end_byte,
        reliability_cw: w.reliability_cw,
        frozen_disposition: w.frozen_disposition,
        rel_rule: rule,
        rel_strength_rtw: strength,
        sentence_distance: sd,
        recency_weight: recency_w,
    });
    Ok(())
}

/// Lazy on-demand retrieval for one `AT2`-eligible target in `OfflineSymmetric` mode.
#[allow(clippy::too_many_arguments)]
fn lazy_retrieve_offline(
    target_idx: usize,
    ws: &DemandDocWorkspace<'_>,
    cfg: &DemandConfig,
    regime: &RegimeModulation,
    arena: &mut DemandScratchArena,
    ledger: &mut AttentionExpenditureLedger,
) -> Result<(bool, u32), DemandError> {
    let target = arena.candidates[target_idx];
    let acq = cfg.reg_cfg.acq_cfg;
    let is_cap3 = cfg.cap_policy == CapPolicy::BoundedCap1;
    let is_r4 = cfg.tier == RelationshipTier::AqR4ProgressiveDemandDriven;

    arena.seen_witnesses.clear();
    arena.retrieved.clear();
    arena.competing_hyps_scratch.clear();
    let mut has_aq7_conflict = false;
    let mut postings_examined_here: u32 = 0;

    // Copy target's bucket competing hypotheses (at most 4 small Copy structs)
    let target_bucket_idx = if target.lower_surf_id != EMPTY_ID {
        arena
            .lower_to_bucket
            .get(target.lower_surf_id as usize)
            .copied()
            .unwrap_or(EMPTY_ID)
    } else {
        EMPTY_ID
    };
    if target_bucket_idx != EMPTY_ID {
        let bk = &arena.buckets[target_bucket_idx as usize];
        for i in 0..bk.hyp_count() {
            let h = bk.hyp_at(i);
            arena.competing_hyps_scratch.push(CompetingHypothesisSummary {
                hypothesis: h.hypothesis,
                count: h.count as usize,
                max_cw: h.max_cw,
                sum_cw: h.sum_cw,
                latest_sentence_id: h.latest_sentence_id,
            });
        }
    }

    let target_elig_surf = (target.flags & FLAG_ELIGIBLE_SURFACE) != 0;

    // AT1_EMPTY_BUCKET_EXIT fast check for exact-surface-only configs (DD2 / AQ-R0 / AQ-R1)
    if cfg.stopping.enable_at1_empty_bucket
        && !acq.aq1_case
        && !acq.aq2_alias
        && !acq.aq3_intro
        && !acq.aq5_super_entity
        && !acq.aq6_context_compat
    {
        let exact_empty = !target_elig_surf
            || target.exact_surf_id == EMPTY_ID
            || arena.exact_csr.get(target.exact_surf_id).is_empty();
        let bucket_empty = !cfg.enable_direct_bucket_fallback
            || target_bucket_idx == EMPTY_ID
            || arena.buckets[target_bucket_idx as usize].witness_count() == 0;
        if exact_empty && bucket_empty {
            ledger.at1_empty_bucket_exits += 1;
            return Ok((false, 0));
        }
    }

    // ---- STAGE 1: AQ0 Exact Surface ----
    if acq.aq0_exact && target_elig_surf && target.exact_surf_id != EMPTY_ID {
        let eid = target.exact_surf_id;
        let postings = arena.exact_csr.get(eid);
        if !postings.is_empty() {
            let raw_cnt = if is_cap3 {
                arena
                    .cap3_exact_raw_counts
                    .get(eid as usize)
                    .copied()
                    .unwrap_or(postings.len() as u32)
            } else {
                0
            };
            if !is_cap3 || raw_cnt <= 48 {
                for &sh in postings {
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq0ExactSurface,
                        1.0,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            } else {
                // CAP3 >48 window +-12 + top_q(6) over ALL `admitted_post_bc1 && q >= 0.24`
                // (including `EntityTypeUnknown`, matching `acquisition::mod.rs` lines 842-857)
                arena.cap3_elig_scratch.clear();
                for (ci, cc) in arena.candidates.iter().enumerate() {
                    if cc.admitted_post_bc1()
                        && cc.q >= 0.24
                        && (cc.flags & FLAG_ELIGIBLE_SURFACE) != 0
                        && cc.exact_surf_id == eid
                    {
                        arena.cap3_elig_scratch.push(WitnessHandle(ci as u32));
                    }
                }
                arena.top_q_scratch.clear();
                arena.top_q_scratch.extend_from_slice(&arena.cap3_elig_scratch);
                arena.top_q_scratch.sort_by(|a, b| {
                    arena.candidates[b.as_usize()]
                        .q
                        .total_cmp(&arena.candidates[a.as_usize()].q)
                });
                arena.top_q_scratch.truncate(6);
                let pos = arena.cap3_elig_scratch.partition_point(|&h| {
                    arena.candidates[h.as_usize()].cand_idx < target.cand_idx
                });
                let lo = pos.saturating_sub(12);
                let hi = (pos + 12).min(arena.cap3_elig_scratch.len());
                for idx_i in lo..hi {
                    let sh = arena.cap3_elig_scratch[idx_i];
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq0ExactSurface,
                        1.0,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
                for idx_t in 0..arena.top_q_scratch.len() {
                    let sh = arena.top_q_scratch[idx_t];
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq0ExactSurface,
                        1.0,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            }
        }
    }

    // AQ-R4 Stage 1 Early Exit: if exact surface already resolves or hits strong conflict, STOP!
    if is_r4 && !arena.retrieved.is_empty() {
        let mut tmp = arena.retrieved.clone();
        sort_and_truncate_retrieved(&mut tmp, &cfg.reg_cfg);
        let (g, _, conflict, _) = compute_delta_zero_alloc(
            &target,
            &tmp,
            &arena.competing_hyps_scratch,
            has_aq7_conflict,
            &cfg.sel_cfg,
            regime,
        );
        if g > 0.0 || conflict {
            ledger.aq_r4_stage_exits[0] += 1;
            sort_and_truncate_retrieved(&mut arena.retrieved, &cfg.reg_cfg);
            return Ok((has_aq7_conflict, postings_examined_here));
        }
    }

    // ---- STAGE 2: AQ1 Case-Folded Surface ----
    if acq.aq1_case && target_elig_surf && target.lower_surf_id != EMPTY_ID {
        let lid = target.lower_surf_id;
        let postings = arena.lower_csr.get(lid);
        let tgt_raw = target.surface(ws.text);
        if !postings.is_empty() {
            let raw_cnt = if is_cap3 {
                arena
                    .cap3_lower_raw_counts
                    .get(lid as usize)
                    .copied()
                    .unwrap_or(postings.len() as u32)
            } else {
                0
            };
            if !is_cap3 || raw_cnt <= 48 {
                for &sh in postings {
                    postings_examined_here += 1;
                    if arena.candidates[sh.as_usize()].surface(ws.text) == tgt_raw {
                        continue;
                    }
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq1CaseNormalized,
                        0.94,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            } else {
                arena.cap3_elig_scratch.clear();
                for (ci, cc) in arena.candidates.iter().enumerate() {
                    if cc.admitted_post_bc1()
                        && cc.q >= 0.24
                        && (cc.flags & FLAG_ELIGIBLE_SURFACE) != 0
                        && cc.lower_surf_id == lid
                    {
                        arena.cap3_elig_scratch.push(WitnessHandle(ci as u32));
                    }
                }
                arena.top_q_scratch.clear();
                arena.top_q_scratch.extend_from_slice(&arena.cap3_elig_scratch);
                arena.top_q_scratch.sort_by(|a, b| {
                    arena.candidates[b.as_usize()]
                        .q
                        .total_cmp(&arena.candidates[a.as_usize()].q)
                });
                arena.top_q_scratch.truncate(6);
                let pos = arena.cap3_elig_scratch.partition_point(|&h| {
                    arena.candidates[h.as_usize()].cand_idx < target.cand_idx
                });
                let lo = pos.saturating_sub(12);
                let hi = (pos + 12).min(arena.cap3_elig_scratch.len());
                for idx_i in lo..hi {
                    let sh = arena.cap3_elig_scratch[idx_i];
                    postings_examined_here += 1;
                    if arena.candidates[sh.as_usize()].surface(ws.text) == tgt_raw {
                        continue;
                    }
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq1CaseNormalized,
                        0.94,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
                for idx_t in 0..arena.top_q_scratch.len() {
                    let sh = arena.top_q_scratch[idx_t];
                    postings_examined_here += 1;
                    if arena.candidates[sh.as_usize()].surface(ws.text) == tgt_raw {
                        continue;
                    }
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq1CaseNormalized,
                        0.94,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            }
        }
    }

    // ---- STAGE 2b: AQ2 Explicit Alias (2a Parenthetical, 2b Acronym, 2c Surname) ----
    if acq.aq2_alias && target_elig_surf {
        let tgt_surf = target.surface(ws.text);
        let m = arena.candidates.len();

        // 2a. Parenthetical definition in same sentence (O(log M) local neighbor scan!)
        // Case A: witness is long form i < target_idx (short form j)
        {
            let mut k = target_idx;
            while k > 0 {
                k -= 1;
                let w = arena.candidates[k];
                if w.sentence_id != target.sentence_id {
                    if target.start_byte > w.end_byte + 16 {
                        break;
                    }
                    continue;
                }
                if target.start_byte > w.end_byte + 6 {
                    // Notice spans are sorted by start_byte; an earlier span could still end nearby
                    if target.start_byte > w.start_byte + 256 {
                        break;
                    }
                    continue;
                }
                if target.start_byte <= w.end_byte || !arena.written_flag[k] {
                    continue;
                }
                if (w.flags & FLAG_ELIGIBLE_SURFACE) == 0 {
                    continue;
                }
                let between = ws
                    .text
                    .get(w.end_byte as usize..target.start_byte as usize)
                    .unwrap_or("")
                    .trim();
                let after = ws
                    .text
                    .get(target.end_byte as usize..(target.end_byte as usize + 4).min(ws.text.len()))
                    .unwrap_or("");
                if (between == "(" || between == ", (" || between == "- (")
                    && after.trim_start().starts_with(')')
                {
                    let w_surf = w.surface(ws.text);
                    let acro_ok = (w.tok_len() >= 2
                        && words_initials_match_acronym_fast(w_surf, tgt_surf))
                        || (target.tok_len() <= 2
                            && is_acronym_shape_fast(tgt_surf)
                            && w.tok_len() >= 2);
                    if acro_ok {
                        postings_examined_here += 1;
                        consider_lazy_witness(
                            &target,
                            WitnessHandle(k as u32),
                            AcquisitionRule::Aq2ExplicitAlias,
                            0.92,
                            &arena.candidates,
                            &arena.written_flag,
                            &arena.retained_flag,
                            &cfg.reg_cfg,
                            &mut arena.seen_witnesses,
                            &mut arena.retrieved,
                            &mut has_aq7_conflict,
                            ledger,
                        )?;
                    }
                }
            }
        }
        // Case B: target is long form i < witness j (short form)
        for k in (target_idx + 1)..m {
            let w = arena.candidates[k];
            if w.sentence_id != target.sentence_id {
                if w.start_byte > target.end_byte + 16 {
                    break;
                }
                continue;
            }
            if w.start_byte > target.end_byte + 6 {
                break;
            }
            if w.start_byte <= target.end_byte || !arena.written_flag[k] {
                continue;
            }
            if (w.flags & FLAG_ELIGIBLE_SURFACE) == 0 {
                continue;
            }
            let between = ws
                .text
                .get(target.end_byte as usize..w.start_byte as usize)
                .unwrap_or("")
                .trim();
            let after = ws
                .text
                .get(w.end_byte as usize..(w.end_byte as usize + 4).min(ws.text.len()))
                .unwrap_or("");
            if (between == "(" || between == ", (" || between == "- (")
                && after.trim_start().starts_with(')')
            {
                let w_surf = w.surface(ws.text);
                let acro_ok = (target.tok_len() >= 2
                    && words_initials_match_acronym_fast(tgt_surf, w_surf))
                    || (w.tok_len() <= 2
                        && is_acronym_shape_fast(w_surf)
                        && target.tok_len() >= 2);
                if acro_ok {
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        WitnessHandle(k as u32),
                        AcquisitionRule::Aq2ExplicitAlias,
                        0.92,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            }
        }

        // 2b. Acronym <-> Multi-word capitalized phrase
        if (target.flags & FLAG_ACRONYM_SHAPE) != 0 && !arena.multicap_unique_keys.is_empty() {
            let a_raw = if is_cap3 && target.lower_surf_id != EMPTY_ID {
                arena
                    .cap3_acro_raw_counts
                    .get(target.lower_surf_id as usize)
                    .copied()
                    .unwrap_or(1) as usize
            } else {
                1
            };
            let n_mc = arena.multicap_unique_keys.len();
            for uk in 0..n_mc {
                let (mc_lid, rep_h) = arena.multicap_unique_keys[uk];
                let l_surf = arena.candidates[rep_h.as_usize()].surface(ws.text);
                if !words_initials_match_acronym_fast(l_surf, tgt_surf) {
                    continue;
                }
                let postings = arena.multicap_csr.get(mc_lid);
                let l_raw = if is_cap3 {
                    arena
                        .cap3_multicap_raw_counts
                        .get(mc_lid as usize)
                        .copied()
                        .unwrap_or(postings.len() as u32) as usize
                } else {
                    0
                };
                if !is_cap3 || a_raw * l_raw <= 576 {
                    for &sh in postings {
                        postings_examined_here += 1;
                        consider_lazy_witness(
                            &target,
                            sh,
                            AcquisitionRule::Aq2ExplicitAlias,
                            0.88,
                            &arena.candidates,
                            &arena.written_flag,
                            &arena.retained_flag,
                            &cfg.reg_cfg,
                            &mut arena.seen_witnesses,
                            &mut arena.retrieved,
                            &mut has_aq7_conflict,
                            ledger,
                        )?;
                    }
                } else {
                    let pos = postings.partition_point(|&h| arena.candidates[h.as_usize()].cand_idx < target.cand_idx);
                    let lo = pos.saturating_sub(12);
                    let hi = (pos + 12).min(postings.len());
                    for &sh in postings[lo..hi].iter().chain(postings.iter().take(4)) {
                        postings_examined_here += 1;
                        consider_lazy_witness(
                            &target,
                            sh,
                            AcquisitionRule::Aq2ExplicitAlias,
                            0.88,
                            &arena.candidates,
                            &arena.written_flag,
                            &arena.retained_flag,
                            &cfg.reg_cfg,
                            &mut arena.seen_witnesses,
                            &mut arena.retrieved,
                            &mut has_aq7_conflict,
                            ledger,
                        )?;
                    }
                }
            }
        }
        if (target.flags & FLAG_MULTI_CAP) != 0 && !arena.acro_unique_keys.is_empty() {
            let l_raw = if is_cap3 && target.lower_surf_id != EMPTY_ID {
                arena
                    .cap3_multicap_raw_counts
                    .get(target.lower_surf_id as usize)
                    .copied()
                    .unwrap_or(1) as usize
            } else {
                1
            };
            let n_ac = arena.acro_unique_keys.len();
            for uk in 0..n_ac {
                let (ac_lid, rep_h) = arena.acro_unique_keys[uk];
                let a_surf = arena.candidates[rep_h.as_usize()].surface(ws.text);
                if !words_initials_match_acronym_fast(tgt_surf, a_surf) {
                    continue;
                }
                let postings = arena.acro_csr.get(ac_lid);
                let a_raw = if is_cap3 {
                    arena
                        .cap3_acro_raw_counts
                        .get(ac_lid as usize)
                        .copied()
                        .unwrap_or(postings.len() as u32) as usize
                } else {
                    0
                };
                if !is_cap3 || a_raw * l_raw <= 576 {
                    for &sh in postings {
                        postings_examined_here += 1;
                        consider_lazy_witness(
                            &target,
                            sh,
                            AcquisitionRule::Aq2ExplicitAlias,
                            0.88,
                            &arena.candidates,
                            &arena.written_flag,
                            &arena.retained_flag,
                            &cfg.reg_cfg,
                            &mut arena.seen_witnesses,
                            &mut arena.retrieved,
                            &mut has_aq7_conflict,
                            ledger,
                        )?;
                    }
                } else {
                    let pos = postings.partition_point(|&h| arena.candidates[h.as_usize()].cand_idx < target.cand_idx);
                    let lo = pos.saturating_sub(12);
                    let hi = (pos + 12).min(postings.len());
                    for &sh in postings[lo..hi].iter().chain(postings.iter().take(4)) {
                        postings_examined_here += 1;
                        consider_lazy_witness(
                            &target,
                            sh,
                            AcquisitionRule::Aq2ExplicitAlias,
                            0.88,
                            &arena.candidates,
                            &arena.written_flag,
                            &arena.retained_flag,
                            &cfg.reg_cfg,
                            &mut arena.seen_witnesses,
                            &mut arena.retrieved,
                            &mut has_aq7_conflict,
                            ledger,
                        )?;
                    }
                }
            }
        }

        // 2c. Deterministic surname <-> full-name
        if (target.flags & FLAG_SINGLE_CAP_3) != 0 {
            if let Some(sid) = arena.surname_interner.lookup_ascii_lower(target.trimmed_surface(ws.text)) {
                let postings = arena.surname_full_csr.get(sid);
                if !postings.is_empty() {
                    let f_raw = if is_cap3 {
                        arena.cap3_surname_full_raw_counts.get(sid as usize).copied().unwrap_or(postings.len() as u32) as usize
                    } else { 0 };
                    let s_raw = if is_cap3 {
                        arena.cap3_single_cap_raw_counts.get(sid as usize).copied().unwrap_or(1) as usize
                    } else { 0 };
                    if !is_cap3 || f_raw * s_raw <= 576 {
                        for &sh in postings {
                            postings_examined_here += 1;
                            consider_lazy_witness(
                                &target,
                                sh,
                                AcquisitionRule::Aq2ExplicitAlias,
                                0.85,
                                &arena.candidates,
                                &arena.written_flag,
                                &arena.retained_flag,
                                &cfg.reg_cfg,
                                &mut arena.seen_witnesses,
                                &mut arena.retrieved,
                                &mut has_aq7_conflict,
                                ledger,
                            )?;
                        }
                    } else {
                        let pos = postings.partition_point(|&h| arena.candidates[h.as_usize()].cand_idx < target.cand_idx);
                        let lo = pos.saturating_sub(12);
                        let hi = (pos + 12).min(postings.len());
                        for &sh in postings[lo..hi].iter().chain(postings.iter().take(4)) {
                            postings_examined_here += 1;
                            consider_lazy_witness(
                                &target,
                                sh,
                                AcquisitionRule::Aq2ExplicitAlias,
                                0.85,
                                &arena.candidates,
                                &arena.written_flag,
                                &arena.retained_flag,
                                &cfg.reg_cfg,
                                &mut arena.seen_witnesses,
                                &mut arena.retrieved,
                                &mut has_aq7_conflict,
                                ledger,
                            )?;
                        }
                    }
                }
            }
        }
        if target.surname_id != EMPTY_ID {
            let sid = target.surname_id;
            let postings = arena.single_cap_csr.get(sid);
            if !postings.is_empty() {
                let f_raw = if is_cap3 {
                    arena.cap3_surname_full_raw_counts.get(sid as usize).copied().unwrap_or(1) as usize
                } else { 0 };
                let s_raw = if is_cap3 {
                    arena.cap3_single_cap_raw_counts.get(sid as usize).copied().unwrap_or(postings.len() as u32) as usize
                } else { 0 };
                if !is_cap3 || f_raw * s_raw <= 576 {
                    for &sh in postings {
                        postings_examined_here += 1;
                        consider_lazy_witness(
                            &target,
                            sh,
                            AcquisitionRule::Aq2ExplicitAlias,
                            0.80,
                            &arena.candidates,
                            &arena.written_flag,
                            &arena.retained_flag,
                            &cfg.reg_cfg,
                            &mut arena.seen_witnesses,
                            &mut arena.retrieved,
                            &mut has_aq7_conflict,
                            ledger,
                        )?;
                    }
                } else {
                    let pos = postings.partition_point(|&h| arena.candidates[h.as_usize()].cand_idx < target.cand_idx);
                    let lo = pos.saturating_sub(12);
                    let hi = (pos + 12).min(postings.len());
                    for &sh in postings[lo..hi].iter().chain(postings.iter().take(4)) {
                        postings_examined_here += 1;
                        consider_lazy_witness(
                            &target,
                            sh,
                            AcquisitionRule::Aq2ExplicitAlias,
                            0.80,
                            &arena.candidates,
                            &arena.written_flag,
                            &arena.retained_flag,
                            &cfg.reg_cfg,
                            &mut arena.seen_witnesses,
                            &mut arena.retrieved,
                            &mut has_aq7_conflict,
                            ledger,
                        )?;
                    }
                }
            }
        }
    }

    // AQ-R4 Stage 2 Early Exit (after Case + Alias)
    if is_r4 && !arena.retrieved.is_empty() {
        let mut tmp = arena.retrieved.clone();
        sort_and_truncate_retrieved(&mut tmp, &cfg.reg_cfg);
        let (g, _, conflict, _) = compute_delta_zero_alloc(
            &target,
            &tmp,
            &arena.competing_hyps_scratch,
            has_aq7_conflict,
            &cfg.sel_cfg,
            regime,
        );
        if g > 0.0 || conflict {
            if conflict {
                ledger.aq_r4_stage_exits[2] += 1;
            } else {
                ledger.aq_r4_stage_exits[1] += 1;
            }
            sort_and_truncate_retrieved(&mut arena.retrieved, &cfg.reg_cfg);
            return Ok((has_aq7_conflict, postings_examined_here));
        }
    }

    // ---- STAGE 4: Structural / Intro / Contextual (AQ3, AQ5, AQ6) ----
    if acq.aq3_intro && target_elig_surf {
        let tgt_cap = is_capitalized_surface_fast(target.surface(ws.text));
        let m = arena.candidates.len();
        // Backward within same sentence (w.end_byte < target.start_byte <= w.end_byte + 24)
        let mut k = target_idx;
        while k > 0 {
            k -= 1;
            let w = arena.candidates[k];
            if w.sentence_id != target.sentence_id {
                if w.sentence_id < target.sentence_id {
                    break;
                }
                continue;
            }
            if target.start_byte <= w.end_byte || !arena.written_flag[k] {
                continue;
            }
            if target.start_byte > w.end_byte + 24 {
                if target.start_byte > w.start_byte + 256 {
                    break;
                }
                continue;
            }
            if (w.flags & FLAG_ELIGIBLE_SURFACE) == 0 {
                continue;
            }
            let gap = ws
                .text
                .get(w.end_byte as usize..target.start_byte as usize)
                .unwrap_or("")
                .trim();
            if is_intro_cue_fast(gap) && (tgt_cap || is_capitalized_surface_fast(w.surface(ws.text)))
            {
                postings_examined_here += 1;
                consider_lazy_witness(
                    &target,
                    WitnessHandle(k as u32),
                    AcquisitionRule::Aq3IntroDefinition,
                    0.76,
                    &arena.candidates,
                    &arena.written_flag,
                    &arena.retained_flag,
                    &cfg.reg_cfg,
                    &mut arena.seen_witnesses,
                    &mut arena.retrieved,
                    &mut has_aq7_conflict,
                    ledger,
                )?;
            }
        }
        // Forward within same sentence
        for k in (target_idx + 1)..m {
            let w = arena.candidates[k];
            if w.sentence_id != target.sentence_id {
                if w.sentence_id > target.sentence_id {
                    break;
                }
                continue;
            }
            if w.start_byte > target.end_byte + 24 {
                break;
            }
            if w.start_byte <= target.end_byte || !arena.written_flag[k] {
                continue;
            }
            if (w.flags & FLAG_ELIGIBLE_SURFACE) == 0 {
                continue;
            }
            let gap = ws
                .text
                .get(target.end_byte as usize..w.start_byte as usize)
                .unwrap_or("")
                .trim();
            if is_intro_cue_fast(gap) && (tgt_cap || is_capitalized_surface_fast(w.surface(ws.text)))
            {
                postings_examined_here += 1;
                consider_lazy_witness(
                    &target,
                    WitnessHandle(k as u32),
                    AcquisitionRule::Aq3IntroDefinition,
                    0.76,
                    &arena.candidates,
                    &arena.written_flag,
                    &arena.retained_flag,
                    &cfg.reg_cfg,
                    &mut arena.seen_witnesses,
                    &mut arena.retrieved,
                    &mut has_aq7_conflict,
                    ledger,
                )?;
            }
        }
    }

    if acq.aq5_super_entity
        && (target.head_first_id != EMPTY_ID || target.head_last_id != EMPTY_ID)
    {
        let tgt_surf = target.surface(ws.text);
        let head_ids = [target.head_first_id, target.head_last_id];
        for (hi_idx, &hid) in head_ids.iter().enumerate() {
            if hid == EMPTY_ID || (hi_idx == 1 && hid == head_ids[0]) {
                continue;
            }
            if is_cap3 {
                let raw_c = arena
                    .cap3_head_raw_counts
                    .get(hid as usize)
                    .copied()
                    .unwrap_or(0);
                if raw_c > 24 {
                    continue;
                }
            }
            let postings = arena.head_csr.get(hid);
            for &sh in postings {
                postings_examined_here += 1;
                let w = &arena.candidates[sh.as_usize()];
                if w.cand_idx == target.cand_idx || w.overlaps(&target) {
                    continue;
                }
                if !aq5_subphrase_compatible(w.surface(ws.text), tgt_surf) {
                    continue;
                }
                consider_lazy_witness(
                    &target,
                    sh,
                    AcquisitionRule::Aq5SuperEntityRelation,
                    0.65,
                    &arena.candidates,
                    &arena.written_flag,
                    &arena.retained_flag,
                    &cfg.reg_cfg,
                    &mut arena.seen_witnesses,
                    &mut arena.retrieved,
                    &mut has_aq7_conflict,
                    ledger,
                )?;
            }
        }
    }

    if acq.aq6_context_compat && !arena.aq6_entries.is_empty() && target_elig_surf {
        let allow_tgt = !is_cap3
            || arena
                .cap3_aq6_admitted_in_128
                .get(target_idx)
                .copied()
                .unwrap_or(false);
        if allow_tgt {
            if let Some((t_head, t_ctx, t_clen)) =
                extract_aq6_context(ws.tokens, target.tok_start, target.tok_end)
            {
                let start = arena.aq6_entries.partition_point(|e| e.head_norm < t_head);
                let tgt_surf = target.surface(ws.text);
                for e in &arena.aq6_entries[start..] {
                    if e.head_norm != t_head {
                        break;
                    }
                    postings_examined_here += 1;
                    let w = &arena.candidates[e.handle.as_usize()];
                    if w.cand_idx == target.cand_idx || w.overlaps(&target) {
                        continue;
                    }
                    if w.surface(ws.text).eq_ignore_ascii_case(tgt_surf) {
                        continue;
                    }
                    if aq6_ctx_overlap(&e.ctx, e.ctx_len, &t_ctx, t_clen) >= 1 {
                        consider_lazy_witness(
                            &target,
                            e.handle,
                            AcquisitionRule::Aq6RepeatedContextualCompat,
                            0.50,
                            &arena.candidates,
                            &arena.written_flag,
                            &arena.retained_flag,
                            &cfg.reg_cfg,
                            &mut arena.seen_witnesses,
                            &mut arena.retrieved,
                            &mut has_aq7_conflict,
                            ledger,
                        )?;
                    }
                }
            }
        }
    }

    // Direct retained bucket fallback (exact match of `ExactWitnessRegister` lines 961-1012)
    if cfg.enable_direct_bucket_fallback
        && target_bucket_idx != EMPTY_ID
        && (acq.aq0_exact || acq.aq1_case)
    {
        let bk = &arena.buckets[target_bucket_idx as usize];
        let wc = bk.witness_count();
        for wi in 0..wc {
            let slot = bk.witness_at(wi);
            let w = &arena.candidates[slot.handle.as_usize()];
            if w.cand_idx == target.cand_idx || w.overlaps(&target) {
                continue;
            }
            if cfg.reg_cfg.mode == ExecutionMode::CausalPrefixOnly
                && w.end_byte > target.start_byte
            {
                continue;
            }
            let sd = (w.sentence_id as isize - target.sentence_id as isize).unsigned_abs();
            if let RegisterComparator::Dr1EnlargedLocalWindow { window_sents } =
                cfg.reg_cfg.comparator
            {
                if sd > window_sents {
                    continue;
                }
            }
            let rule = if acq.aq0_exact {
                AcquisitionRule::Aq0ExactSurface
            } else {
                AcquisitionRule::Aq1CaseNormalized
            };
            if !acq.is_enabled(rule) || arena.seen_witnesses.contains(&w.cand_idx) {
                continue;
            }
            postings_examined_here += 1;
            arena.seen_witnesses.push(w.cand_idx);
            let recency_w = if cfg.reg_cfg.recency_decay > 0.0 {
                1.0 / (1.0 + cfg.reg_cfg.recency_decay * (sd as f64))
            } else {
                1.0
            };
            ledger.relationships_retained += 1;
            arena.retrieved.push(CompactRetrievedWitness {
                cand_idx: w.cand_idx,
                start_byte: w.start_byte,
                end_byte: w.end_byte,
                reliability_cw: w.reliability_cw,
                frozen_disposition: w.frozen_disposition,
                rel_rule: rule,
                rel_strength_rtw: 0.95,
                sentence_distance: sd,
                recency_weight: recency_w,
            });
        }
    }

    if is_r4 {
        ledger.aq_r4_stage_exits[3] += 1;
    }

    if cfg.stopping.enable_at1_empty_bucket && arena.retrieved.is_empty() && !has_aq7_conflict {
        ledger.at1_empty_bucket_exits += 1;
        return Ok((false, postings_examined_here));
    }

    ledger.eligible_witnesses += arena.retrieved.len() as u64;
    sort_and_truncate_retrieved(&mut arena.retrieved, &cfg.reg_cfg);
    Ok((has_aq7_conflict, postings_examined_here))
}

/// Strictly streaming Causal Prefix-Only lazy retrieval (`SlabPostings` contain ONLY witnesses `< target_idx`).
#[allow(clippy::too_many_arguments)]
fn lazy_retrieve_causal_streaming(
    target_idx: usize,
    ws: &DemandDocWorkspace<'_>,
    cfg: &DemandConfig,
    arena: &mut DemandScratchArena,
    ledger: &mut AttentionExpenditureLedger,
) -> Result<(bool, u32), DemandError> {
    let target = arena.candidates[target_idx];
    let acq = cfg.reg_cfg.acq_cfg;
    let is_cap3 = cfg.cap_policy == CapPolicy::BoundedCap1;

    arena.seen_witnesses.clear();
    arena.retrieved.clear();
    arena.competing_hyps_scratch.clear();
    let mut has_aq7_conflict = false;
    let mut postings_examined_here: u32 = 0;

    let target_bucket_idx = if target.lower_surf_id != EMPTY_ID {
        arena
            .lower_to_bucket
            .get(target.lower_surf_id as usize)
            .copied()
            .unwrap_or(EMPTY_ID)
    } else {
        EMPTY_ID
    };
    if target_bucket_idx != EMPTY_ID {
        let bk = &arena.buckets[target_bucket_idx as usize];
        for i in 0..bk.hyp_count() {
            let h = bk.hyp_at(i);
            arena.competing_hyps_scratch.push(CompetingHypothesisSummary {
                hypothesis: h.hypothesis,
                count: h.count as usize,
                max_cw: h.max_cw,
                sum_cw: h.sum_cw,
                latest_sentence_id: h.latest_sentence_id,
            });
        }
    }

    let target_elig_surf = (target.flags & FLAG_ELIGIBLE_SURFACE) != 0;

    // AQ0 Exact Surface (streaming prefix slab)
    if acq.aq0_exact && target_elig_surf && target.exact_surf_id != EMPTY_ID {
        let eid = target.exact_surf_id;
        if !arena.exact_slab.is_empty_key(eid) {
            let raw_cnt = if is_cap3 {
                arena
                    .cap3_exact_raw_counts
                    .get(eid as usize)
                    .copied()
                    .unwrap_or(0)
            } else {
                0
            };
            arena.cap3_elig_scratch.clear();
            for sh in arena.exact_slab.iter(eid) {
                arena.cap3_elig_scratch.push(sh);
            }
            if !is_cap3 || raw_cnt <= 48 {
                for i in 0..arena.cap3_elig_scratch.len() {
                    let sh = arena.cap3_elig_scratch[i];
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq0ExactSurface,
                        1.0,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            } else {
                let len = arena.cap3_elig_scratch.len();
                let lo = len.saturating_sub(12);
                for i in lo..len {
                    let sh = arena.cap3_elig_scratch[i];
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq0ExactSurface,
                        1.0,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
                arena.top_q_scratch.clear();
                arena.top_q_scratch.extend_from_slice(&arena.cap3_elig_scratch);
                arena.top_q_scratch.sort_by(|a, b| {
                    arena.candidates[b.as_usize()]
                        .q
                        .total_cmp(&arena.candidates[a.as_usize()].q)
                });
                arena.top_q_scratch.truncate(6);
                for i in 0..arena.top_q_scratch.len() {
                    let sh = arena.top_q_scratch[i];
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq0ExactSurface,
                        1.0,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            }
        }
    }

    // AQ1 Case-Folded Surface (streaming prefix slab)
    if acq.aq1_case && target_elig_surf && target.lower_surf_id != EMPTY_ID {
        let lid = target.lower_surf_id;
        if !arena.lower_slab.is_empty_key(lid) {
            let tgt_raw = target.surface(ws.text);
            let raw_cnt = if is_cap3 {
                arena
                    .cap3_lower_raw_counts
                    .get(lid as usize)
                    .copied()
                    .unwrap_or(0)
            } else {
                0
            };
            arena.cap3_elig_scratch.clear();
            for sh in arena.lower_slab.iter(lid) {
                arena.cap3_elig_scratch.push(sh);
            }
            if !is_cap3 || raw_cnt <= 48 {
                for i in 0..arena.cap3_elig_scratch.len() {
                    let sh = arena.cap3_elig_scratch[i];
                    postings_examined_here += 1;
                    if arena.candidates[sh.as_usize()].surface(ws.text) == tgt_raw {
                        continue;
                    }
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq1CaseNormalized,
                        0.94,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            } else {
                let len = arena.cap3_elig_scratch.len();
                let lo = len.saturating_sub(12);
                for i in lo..len {
                    let sh = arena.cap3_elig_scratch[i];
                    postings_examined_here += 1;
                    if arena.candidates[sh.as_usize()].surface(ws.text) == tgt_raw {
                        continue;
                    }
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq1CaseNormalized,
                        0.94,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            }
        }
    }

    // AQ2 (2a backward-only parenthetical, 2b acronym, 2c surname)
    if acq.aq2_alias && target_elig_surf {
        let tgt_surf = target.surface(ws.text);
        let mut k = target_idx;
        while k > 0 {
            k -= 1;
            let w = arena.candidates[k];
            if w.sentence_id != target.sentence_id {
                if target.start_byte > w.end_byte + 16 {
                    break;
                }
                continue;
            }
            if target.start_byte > w.end_byte + 6 {
                if target.start_byte > w.start_byte + 256 {
                    break;
                }
                continue;
            }
            if target.start_byte <= w.end_byte || !arena.written_flag[k] {
                continue;
            }
            if (w.flags & FLAG_ELIGIBLE_SURFACE) == 0 {
                continue;
            }
            let between = ws
                .text
                .get(w.end_byte as usize..target.start_byte as usize)
                .unwrap_or("")
                .trim();
            let after = ws
                .text
                .get(target.end_byte as usize..(target.end_byte as usize + 4).min(ws.text.len()))
                .unwrap_or("");
            if (between == "(" || between == ", (" || between == "- (")
                && after.trim_start().starts_with(')')
            {
                let w_surf = w.surface(ws.text);
                let acro_ok = (w.tok_len() >= 2
                    && words_initials_match_acronym_fast(w_surf, tgt_surf))
                    || (target.tok_len() <= 2
                        && is_acronym_shape_fast(tgt_surf)
                        && w.tok_len() >= 2);
                if acro_ok {
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        WitnessHandle(k as u32),
                        AcquisitionRule::Aq2ExplicitAlias,
                        0.92,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            }
        }

        // 2b Acronym <-> Multi-cap (prefix only)
        if (target.flags & FLAG_ACRONYM_SHAPE) != 0 && !arena.multicap_unique_keys.is_empty() {
            let n_mc = arena.multicap_unique_keys.len();
            for uk in 0..n_mc {
                let (mc_lid, rep_h) = arena.multicap_unique_keys[uk];
                let l_surf = arena.candidates[rep_h.as_usize()].surface(ws.text);
                if !words_initials_match_acronym_fast(l_surf, tgt_surf) {
                    continue;
                }
                arena.cap3_elig_scratch.clear();
                for sh in arena.multicap_slab.iter(mc_lid) {
                    arena.cap3_elig_scratch.push(sh);
                }
                for i in 0..arena.cap3_elig_scratch.len() {
                    let sh = arena.cap3_elig_scratch[i];
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq2ExplicitAlias,
                        0.88,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            }
        }
        if (target.flags & FLAG_MULTI_CAP) != 0 && !arena.acro_unique_keys.is_empty() {
            let n_ac = arena.acro_unique_keys.len();
            for uk in 0..n_ac {
                let (ac_lid, rep_h) = arena.acro_unique_keys[uk];
                let a_surf = arena.candidates[rep_h.as_usize()].surface(ws.text);
                if !words_initials_match_acronym_fast(tgt_surf, a_surf) {
                    continue;
                }
                arena.cap3_elig_scratch.clear();
                for sh in arena.acro_slab.iter(ac_lid) {
                    arena.cap3_elig_scratch.push(sh);
                }
                for i in 0..arena.cap3_elig_scratch.len() {
                    let sh = arena.cap3_elig_scratch[i];
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq2ExplicitAlias,
                        0.88,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            }
        }

        // 2c Surname <-> Full-name (prefix only)
        if (target.flags & FLAG_SINGLE_CAP_3) != 0 {
            if let Some(sid) = arena
                .surname_interner
                .lookup_ascii_lower(target.trimmed_surface(ws.text))
            {
                arena.cap3_elig_scratch.clear();
                for sh in arena.surname_full_slab.iter(sid) {
                    arena.cap3_elig_scratch.push(sh);
                }
                for i in 0..arena.cap3_elig_scratch.len() {
                    let sh = arena.cap3_elig_scratch[i];
                    postings_examined_here += 1;
                    consider_lazy_witness(
                        &target,
                        sh,
                        AcquisitionRule::Aq2ExplicitAlias,
                        0.85,
                        &arena.candidates,
                        &arena.written_flag,
                        &arena.retained_flag,
                        &cfg.reg_cfg,
                        &mut arena.seen_witnesses,
                        &mut arena.retrieved,
                        &mut has_aq7_conflict,
                        ledger,
                    )?;
                }
            }
        }
        if target.surname_id != EMPTY_ID {
            arena.cap3_elig_scratch.clear();
            for sh in arena.single_cap_slab.iter(target.surname_id) {
                arena.cap3_elig_scratch.push(sh);
            }
            for i in 0..arena.cap3_elig_scratch.len() {
                let sh = arena.cap3_elig_scratch[i];
                postings_examined_here += 1;
                consider_lazy_witness(
                    &target,
                    sh,
                    AcquisitionRule::Aq2ExplicitAlias,
                    0.80,
                    &arena.candidates,
                    &arena.written_flag,
                    &arena.retained_flag,
                    &cfg.reg_cfg,
                    &mut arena.seen_witnesses,
                    &mut arena.retrieved,
                    &mut has_aq7_conflict,
                    ledger,
                )?;
            }
        }
    }

    // AQ3 backward-only in same sentence
    if acq.aq3_intro && target_elig_surf {
        let tgt_cap = is_capitalized_surface_fast(target.surface(ws.text));
        let mut k = target_idx;
        while k > 0 {
            k -= 1;
            let w = arena.candidates[k];
            if w.sentence_id != target.sentence_id {
                if w.sentence_id < target.sentence_id {
                    break;
                }
                continue;
            }
            if target.start_byte <= w.end_byte || !arena.written_flag[k] {
                continue;
            }
            if target.start_byte > w.end_byte + 24 {
                if target.start_byte > w.start_byte + 256 {
                    break;
                }
                continue;
            }
            if (w.flags & FLAG_ELIGIBLE_SURFACE) == 0 {
                continue;
            }
            let gap = ws
                .text
                .get(w.end_byte as usize..target.start_byte as usize)
                .unwrap_or("")
                .trim();
            if is_intro_cue_fast(gap) && (tgt_cap || is_capitalized_surface_fast(w.surface(ws.text)))
            {
                postings_examined_here += 1;
                consider_lazy_witness(
                    &target,
                    WitnessHandle(k as u32),
                    AcquisitionRule::Aq3IntroDefinition,
                    0.76,
                    &arena.candidates,
                    &arena.written_flag,
                    &arena.retained_flag,
                    &cfg.reg_cfg,
                    &mut arena.seen_witnesses,
                    &mut arena.retrieved,
                    &mut has_aq7_conflict,
                    ledger,
                )?;
            }
        }
    }

    // AQ5 Super-entity head (prefix only)
    if acq.aq5_super_entity
        && (target.head_first_id != EMPTY_ID || target.head_last_id != EMPTY_ID)
    {
        let tgt_surf = target.surface(ws.text);
        let head_ids = [target.head_first_id, target.head_last_id];
        for (hi_idx, &hid) in head_ids.iter().enumerate() {
            if hid == EMPTY_ID || (hi_idx == 1 && hid == head_ids[0]) {
                continue;
            }
            if is_cap3 {
                let raw_c = arena
                    .cap3_head_raw_counts
                    .get(hid as usize)
                    .copied()
                    .unwrap_or(0);
                if raw_c > 24 {
                    continue;
                }
            }
            arena.cap3_elig_scratch.clear();
            for sh in arena.head_slab.iter(hid) {
                arena.cap3_elig_scratch.push(sh);
            }
            for i in 0..arena.cap3_elig_scratch.len() {
                let sh = arena.cap3_elig_scratch[i];
                postings_examined_here += 1;
                let w = &arena.candidates[sh.as_usize()];
                if w.cand_idx == target.cand_idx || w.overlaps(&target) {
                    continue;
                }
                if !aq5_subphrase_compatible(w.surface(ws.text), tgt_surf) {
                    continue;
                }
                consider_lazy_witness(
                    &target,
                    sh,
                    AcquisitionRule::Aq5SuperEntityRelation,
                    0.65,
                    &arena.candidates,
                    &arena.written_flag,
                    &arena.retained_flag,
                    &cfg.reg_cfg,
                    &mut arena.seen_witnesses,
                    &mut arena.retrieved,
                    &mut has_aq7_conflict,
                    ledger,
                )?;
            }
        }
    }

    // AQ6 Contextual compat (prefix only)
    if acq.aq6_context_compat && !arena.aq6_entries.is_empty() && target_elig_surf {
        let allow_tgt = !is_cap3
            || arena
                .cap3_aq6_admitted_in_128
                .get(target_idx)
                .copied()
                .unwrap_or(false);
        if allow_tgt {
            if let Some((t_head, t_ctx, t_clen)) =
                extract_aq6_context(ws.tokens, target.tok_start, target.tok_end)
            {
                let tgt_surf = target.surface(ws.text);
                for ei in 0..arena.aq6_entries.len() {
                    let e = arena.aq6_entries[ei];
                    if e.head_norm != t_head {
                        continue;
                    }
                    postings_examined_here += 1;
                    let w = &arena.candidates[e.handle.as_usize()];
                    if w.cand_idx == target.cand_idx || w.overlaps(&target) {
                        continue;
                    }
                    if w.surface(ws.text).eq_ignore_ascii_case(tgt_surf) {
                        continue;
                    }
                    if aq6_ctx_overlap(&e.ctx, e.ctx_len, &t_ctx, t_clen) >= 1 {
                        consider_lazy_witness(
                            &target,
                            e.handle,
                            AcquisitionRule::Aq6RepeatedContextualCompat,
                            0.50,
                            &arena.candidates,
                            &arena.written_flag,
                            &arena.retained_flag,
                            &cfg.reg_cfg,
                            &mut arena.seen_witnesses,
                            &mut arena.retrieved,
                            &mut has_aq7_conflict,
                            ledger,
                        )?;
                    }
                }
            }
        }
    }

    // Direct retained bucket fallback
    if cfg.enable_direct_bucket_fallback
        && target_bucket_idx != EMPTY_ID
        && (acq.aq0_exact || acq.aq1_case)
    {
        let bk = &arena.buckets[target_bucket_idx as usize];
        let wc = bk.witness_count();
        for wi in 0..wc {
            let slot = bk.witness_at(wi);
            let w = &arena.candidates[slot.handle.as_usize()];
            if w.cand_idx == target.cand_idx
                || w.overlaps(&target)
                || w.end_byte > target.start_byte
            {
                continue;
            }
            let sd = (w.sentence_id as isize - target.sentence_id as isize).unsigned_abs();
            let rule = if acq.aq0_exact {
                AcquisitionRule::Aq0ExactSurface
            } else {
                AcquisitionRule::Aq1CaseNormalized
            };
            if !acq.is_enabled(rule) || arena.seen_witnesses.contains(&w.cand_idx) {
                continue;
            }
            postings_examined_here += 1;
            arena.seen_witnesses.push(w.cand_idx);
            let recency_w = if cfg.reg_cfg.recency_decay > 0.0 {
                1.0 / (1.0 + cfg.reg_cfg.recency_decay * (sd as f64))
            } else {
                1.0
            };
            ledger.relationships_retained += 1;
            arena.retrieved.push(CompactRetrievedWitness {
                cand_idx: w.cand_idx,
                start_byte: w.start_byte,
                end_byte: w.end_byte,
                reliability_cw: w.reliability_cw,
                frozen_disposition: w.frozen_disposition,
                rel_rule: rule,
                rel_strength_rtw: 0.95,
                sentence_distance: sd,
                recency_weight: recency_w,
            });
        }
    }

    if cfg.stopping.enable_at1_empty_bucket && arena.retrieved.is_empty() && !has_aq7_conflict {
        ledger.at1_empty_bucket_exits += 1;
        return Ok((false, postings_examined_here));
    }

    ledger.eligible_witnesses += arena.retrieved.len() as u64;
    sort_and_truncate_retrieved(&mut arena.retrieved, &cfg.reg_cfg);
    Ok((has_aq7_conflict, postings_examined_here))
}

/// Apply `(g_entity, dz_t)` to a single admitted candidate, preserving exact `U4` & `tau_defer`.
#[inline]
fn finalize_single_decision(
    c: &BorrowedCandidate,
    g_entity: f64,
    dz_t: [f64; 4],
    abstained_conflict: bool,
    witness_count_read: u16,
    witness_count_used: u16,
    cap: &ComposedCapsule,
    use_deferral: bool,
) -> CompactPostDecision {
    if g_entity == 0.0 {
        return CompactPostDecision {
            cand_idx: c.cand_idx,
            start_byte: c.start_byte,
            end_byte: c.end_byte,
            tok_start: c.tok_start,
            tok_end: c.tok_end,
            sentence_id: c.sentence_id,
            frozen_q: c.q,
            post_q: c.q,
            post_u: c.u,
            post_r_probs: c.r_probs,
            post_best_type: c.best_type,
            post_best_tp: c.best_type_prob,
            admitted_pre_bc1: c.admitted_pre_bc1(),
            bc1_suppressed: c.bc1_suppressed(),
            frozen_disposition: c.frozen_disposition,
            post_disposition: c.frozen_disposition,
            g_entity: 0.0,
            abstained_conflict,
            witness_count_read,
            witness_count_used: 0,
        };
    }

    let z_t_new = [
        c.z_t[0] + dz_t[0],
        c.z_t[1] + dz_t[1],
        c.z_t[2] + dz_t[2],
        c.z_t[3] + dz_t[3],
    ];
    let (r_probs_new, _) = stable_log_softmax_4(z_t_new).unwrap_or(([0.25; 4], [-1.386; 4]));
    let (bt, bp) = (0..4)
        .map(|k| (k, r_probs_new[k]))
        .max_by(|a, b| a.1.total_cmp(&b.1))
        .unwrap_or((0, 0.25));
    let bt_cls = EntityClass::from_index(bt);

    let post_disp = if !c.admitted_post_bc1() {
        RecognitionDisposition::NonEntity
    } else if cap.cfg.use_u4 && c.u < cap.tau_u {
        RecognitionDisposition::EntityOutOfOntology
    } else if use_deferral && bp < cap.tau_defer {
        RecognitionDisposition::EntityTypeUnknown
    } else {
        RecognitionDisposition::EntityTyped(bt_cls)
    };

    CompactPostDecision {
        cand_idx: c.cand_idx,
        start_byte: c.start_byte,
        end_byte: c.end_byte,
        tok_start: c.tok_start,
        tok_end: c.tok_end,
        sentence_id: c.sentence_id,
        frozen_q: c.q,
        post_q: c.q,
        post_u: c.u,
        post_r_probs: r_probs_new,
        post_best_type: bt_cls,
        post_best_tp: bp,
        admitted_pre_bc1: c.admitted_pre_bc1(),
        bc1_suppressed: c.bc1_suppressed(),
        frozen_disposition: c.frozen_disposition,
        post_disposition: post_disp,
        g_entity,
        abstained_conflict,
        witness_count_read,
        witness_count_used,
    }
}

/// Execute complete demand-driven exact attention (`IndexBuild` + `LazyAcq+Read` + `Elig+BC1`)
/// over a prepared `DemandDocWorkspace<'_>` inside `arena`.
///
/// NOTE: Caller invokes `arena.reset()` after reading `arena.decisions` so timings for
/// `IndexBuild`, `LazyAcq+Read`, `Elig`, and `Reset` can be measured cleanly and independently!
#[allow(clippy::too_many_arguments)]
pub fn execute_demand_prepared(
    ws: &DemandDocWorkspace<'_>,
    cap: &ComposedCapsule,
    use_deferral: bool,
    cfg: &DemandConfig,
    raw_src: RawSpanCountsSource<'_>,
    expected_gen_id: &str,
    expected_gen_sha256: &str,
    arena: &mut DemandScratchArena,
    ledger: &mut AttentionExpenditureLedger,
) -> Result<RegimeModulation, DemandError> {
    if ws.generation_id != expected_gen_id || ws.generation_sha256 != expected_gen_sha256 {
        return Err(DemandError::GenerationMismatch {
            expected_id: expected_gen_id.to_string(),
            actual_id: ws.generation_id.to_string(),
            expected_sha256: expected_gen_sha256.to_string(),
            actual_sha256: ws.generation_sha256.to_string(),
        });
    }

    ledger.docs_processed += 1;
    ledger.total_p6_candidates += ws.total_p6_candidates as u64;

    let m = arena.candidates.len();
    arena.decisions.clear();
    arena.decisions.reserve(m);

    // Offline vs Causal execution
    match cfg.reg_cfg.mode {
        ExecutionMode::OfflineSymmetric => {
            build_factorized_index_offline(ws, cfg, raw_src, arena, ledger)?;
            let (_, regime_mod) = evaluate_regime_zero_copy(cfg.regime_policy, ws, arena);

            for i in 0..m {
                let target = arena.candidates[i];
                if !target.admitted_post_bc1() {
                    arena.decisions.push(finalize_single_decision(
                        &target,
                        0.0,
                        [0.0; 4],
                        false,
                        0,
                        0,
                        cap,
                        use_deferral,
                    ));
                    continue;
                }
                ledger.lookup_attempts += 1;
                if cfg.stopping.enable_at2_exact_eligibility
                    && is_guaranteed_zero_delta_at2(&target, &cfg.sel_cfg, &regime_mod)
                {
                    ledger.at2_exact_eligibility_exits += 1;
                    arena.decisions.push(finalize_single_decision(
                        &target,
                        0.0,
                        [0.0; 4],
                        false,
                        0,
                        0,
                        cap,
                        use_deferral,
                    ));
                    continue;
                }

                let (has_aq7, examined) =
                    lazy_retrieve_offline(i, ws, cfg, &regime_mod, arena, ledger)?;
                ledger.postings_examined += examined as u64;
                if examined > 0 || !arena.retrieved.is_empty() {
                    ledger.active_postings_lookups += 1;
                    ledger.fanout_samples.push(examined);
                }

                // Verify strict anti-self-reinforcing invariant
                for rw in &arena.retrieved {
                    if rw.cand_idx == target.cand_idx
                        || (rw.start_byte < target.end_byte && target.start_byte < rw.end_byte)
                    {
                        return Err(DemandError::SelfOrOverlapLeak {
                            target_idx: target.cand_idx,
                            witness_idx: rw.cand_idx,
                        });
                    }
                }

                let read_cnt = arena.retrieved.len() as u16;
                let (g, dz_t, abstained, used) = compute_delta_zero_alloc(
                    &target,
                    &arena.retrieved,
                    &arena.competing_hyps_scratch,
                    has_aq7,
                    &cfg.sel_cfg,
                    &regime_mod,
                );
                if abstained {
                    ledger.abstained_conflicts += 1;
                }
                if g > 0.0 {
                    ledger.corrections_applied += 1;
                    ledger.witnesses_exercised += used as u64;
                }
                let dec = finalize_single_decision(
                    &target,
                    g,
                    dz_t,
                    abstained,
                    read_cnt,
                    used,
                    cap,
                    use_deferral,
                );
                if dec.frozen_disposition != dec.post_disposition {
                    ledger.dispositions_changed += 1;
                }
                arena.decisions.push(dec);
            }

            ledger.peak_arena_bytes = ledger.peak_arena_bytes.max(arena.allocated_bytes());
            Ok(regime_mod)
        }
        ExecutionMode::CausalPrefixOnly => {
            let acq = cfg.reg_cfg.acq_cfg;
            arena.written_flag.clear();
            arena.written_flag.resize(m, false);
            arena.retained_flag.clear();
            arena.retained_flag.resize(m, false);

            // Intern surface keys for admitted spans first (needed for RG3 telemetry & CAP3)
            for i in 0..m {
                if !arena.candidates[i].admitted_post_bc1() {
                    continue;
                }
                let surf = arena.candidates[i].trimmed_surface(ws.text);
                arena.candidates[i].lower_surf_id =
                    arena.lower_interner.intern_ascii_lower(surf)?;
                if is_eligible_surface_fast(surf) {
                    arena.candidates[i].flags |= FLAG_ELIGIBLE_SURFACE;
                    arena.candidates[i].exact_surf_id = arena.exact_interner.intern_str(surf)?;
                    if acq.aq2_alias {
                        if is_acronym_shape_fast(surf) {
                            arena.candidates[i].flags |= FLAG_ACRONYM_SHAPE;
                        }
                        if arena.candidates[i].tok_len() >= 2 && is_capitalized_surface_fast(surf) {
                            arena.candidates[i].flags |= FLAG_MULTI_CAP;
                        }
                        if let Some(sn) = extract_surname_slice(surf) {
                            arena.candidates[i].surname_id =
                                arena.surname_interner.intern_ascii_lower(sn)?;
                        }
                        if arena.candidates[i].tok_len() == 1
                            && is_capitalized_surface_fast(surf)
                            && surf.len() >= 3
                        {
                            arena.candidates[i].flags |= FLAG_SINGLE_CAP_3;
                            let _ = arena.surname_interner.intern_ascii_lower(surf)?;
                        }
                    }
                    if acq.aq5_super_entity {
                        let (h1, h2) =
                            extract_aq5_head_slices(surf, arena.candidates[i].tok_len());
                        if let Some(w) = h1 {
                            arena.candidates[i].head_first_id =
                                arena.head_interner.intern_ascii_lower(w)?;
                        }
                        if let Some(w) = h2 {
                            arena.candidates[i].head_last_id =
                                arena.head_interner.intern_ascii_lower(w)?;
                        }
                    }
                }
                ledger.indexed_observations += 1;
            }
            if cfg.cap_policy == CapPolicy::BoundedCap1 {
                populate_cap3_raw_guards(ws, &acq, raw_src, arena)?;
            }
            let (_, regime_mod) = evaluate_regime_zero_copy(cfg.regime_policy, ws, arena);

            let num_lower = arena.lower_interner.len();
            if acq.aq2_alias {
                arena.acro_key_seen.clear();
                arena.acro_key_seen.resize(num_lower, false);
                arena.multicap_key_seen.clear();
                arena.multicap_key_seen.resize(num_lower, false);
            }

            // Strictly causal left-to-right loop: READ(M_{t-1}) -> CORRECT(t) -> WRITE(frozen t)
            for i in 0..m {
                let target = arena.candidates[i];
                if !target.admitted_post_bc1() {
                    arena.decisions.push(finalize_single_decision(
                        &target,
                        0.0,
                        [0.0; 4],
                        false,
                        0,
                        0,
                        cap,
                        use_deferral,
                    ));
                    continue;
                }
                ledger.lookup_attempts += 1;
                if cfg.stopping.enable_at2_exact_eligibility
                    && is_guaranteed_zero_delta_at2(&target, &cfg.sel_cfg, &regime_mod)
                {
                    ledger.at2_exact_eligibility_exits += 1;
                    arena.decisions.push(finalize_single_decision(
                        &target,
                        0.0,
                        [0.0; 4],
                        false,
                        0,
                        0,
                        cap,
                        use_deferral,
                    ));
                } else {
                    let (has_aq7, examined) =
                        lazy_retrieve_causal_streaming(i, ws, cfg, arena, ledger)?;
                    ledger.postings_examined += examined as u64;
                    if examined > 0 || !arena.retrieved.is_empty() {
                        ledger.active_postings_lookups += 1;
                        ledger.fanout_samples.push(examined);
                    }
                    for rw in &arena.retrieved {
                        if rw.cand_idx == target.cand_idx
                            || (rw.start_byte < target.end_byte && target.start_byte < rw.end_byte)
                        {
                            return Err(DemandError::SelfOrOverlapLeak {
                                target_idx: target.cand_idx,
                                witness_idx: rw.cand_idx,
                            });
                        }
                        if rw.end_byte > target.start_byte {
                            return Err(DemandError::CausalOrderViolation {
                                target_idx: target.cand_idx,
                                witness_idx: rw.cand_idx,
                            });
                        }
                    }
                    let read_cnt = arena.retrieved.len() as u16;
                    let (g, dz_t, abstained, used) = compute_delta_zero_alloc(
                        &target,
                        &arena.retrieved,
                        &arena.competing_hyps_scratch,
                        has_aq7,
                        &cfg.sel_cfg,
                        &regime_mod,
                    );
                    if abstained {
                        ledger.abstained_conflicts += 1;
                    }
                    if g > 0.0 {
                        ledger.corrections_applied += 1;
                        ledger.witnesses_exercised += used as u64;
                    }
                    let dec = finalize_single_decision(
                        &target,
                        g,
                        dz_t,
                        abstained,
                        read_cnt,
                        used,
                        cap,
                        use_deferral,
                    );
                    if dec.frozen_disposition != dec.post_disposition {
                        ledger.dispositions_changed += 1;
                    }
                    arena.decisions.push(dec);
                }

                // Step 5 (Causal): Write frozen Pass-1 witness AFTER evaluating target!
                let h = WitnessHandle(i as u32);
                if target.is_valid_witness() && target.q >= cfg.reg_cfg.min_witness_q {
                    arena.write_witness_to_bucket(h, &cfg.reg_cfg, ledger);
                    if (target.flags & FLAG_ELIGIBLE_SURFACE) != 0 {
                        if acq.aq0_exact && target.exact_surf_id != EMPTY_ID {
                            arena.exact_slab.append(target.exact_surf_id, h);
                        }
                        if acq.aq1_case && target.lower_surf_id != EMPTY_ID {
                            arena.lower_slab.append(target.lower_surf_id, h);
                        }
                        if acq.aq2_alias {
                            if (target.flags & FLAG_ACRONYM_SHAPE) != 0
                                && target.lower_surf_id != EMPTY_ID
                            {
                                let lid = target.lower_surf_id as usize;
                                if !arena.acro_key_seen[lid] {
                                    arena.acro_key_seen[lid] = true;
                                    arena.acro_unique_keys.push((target.lower_surf_id, h));
                                }
                                arena.acro_slab.append(target.lower_surf_id, h);
                            }
                            if (target.flags & FLAG_MULTI_CAP) != 0
                                && target.lower_surf_id != EMPTY_ID
                            {
                                let lid = target.lower_surf_id as usize;
                                if !arena.multicap_key_seen[lid] {
                                    arena.multicap_key_seen[lid] = true;
                                    arena.multicap_unique_keys.push((target.lower_surf_id, h));
                                }
                                arena.multicap_slab.append(target.lower_surf_id, h);
                            }
                            if target.surname_id != EMPTY_ID {
                                arena.surname_full_slab.append(target.surname_id, h);
                            }
                            if (target.flags & FLAG_SINGLE_CAP_3) != 0 {
                                if let Some(sid) = arena
                                    .surname_interner
                                    .lookup_ascii_lower(target.trimmed_surface(ws.text))
                                {
                                    arena.single_cap_slab.append(sid, h);
                                }
                            }
                        }
                        if acq.aq5_super_entity {
                            if target.head_first_id != EMPTY_ID {
                                arena.head_slab.append(target.head_first_id, h);
                            }
                            if target.head_last_id != EMPTY_ID
                                && target.head_last_id != target.head_first_id
                            {
                                arena.head_slab.append(target.head_last_id, h);
                            }
                        }
                        if acq.aq6_context_compat && !ws.tokens.is_empty() {
                            let allow_aq6 = cfg.cap_policy == CapPolicy::UncappedCap0
                                || arena
                                    .cap3_aq6_admitted_in_128
                                    .get(i)
                                    .copied()
                                    .unwrap_or(true);
                            if allow_aq6 {
                                if let Some((hn, ctx, clen)) = extract_aq6_context(
                                    ws.tokens,
                                    target.tok_start,
                                    target.tok_end,
                                ) {
                                    arena.aq6_entries.push(Aq6WitnessEntry {
                                        head_norm: hn,
                                        handle: h,
                                        ctx,
                                        ctx_len: clen,
                                    });
                                }
                            }
                        }
                    }
                }
            }

            ledger.surface_keys_exact += arena.exact_interner.len() as u64;
            ledger.surface_keys_lower += arena.lower_interner.len() as u64;
            ledger.alias_keys_indexed += (arena.acro_unique_keys.len()
                + arena.multicap_unique_keys.len()
                + arena.surname_interner.len()
                + arena.head_interner.len()) as u64;
            ledger.posting_entries_total += (arena.exact_slab.total_entries()
                + arena.lower_slab.total_entries()
                + arena.acro_slab.total_entries()
                + arena.multicap_slab.total_entries()
                + arena.surname_full_slab.total_entries()
                + arena.single_cap_slab.total_entries()
                + arena.head_slab.total_entries()
                + arena.aq6_entries.len()) as u64;
            ledger.peak_arena_bytes = ledger.peak_arena_bytes.max(arena.allocated_bytes());
            Ok(regime_mod)
        }
    }
}

/// High-level single-document convenience runner directly on `ExactRecognitionEngine` + `DemandScratchArena`
/// with automatic fail-closed reset verification!
#[allow(clippy::too_many_arguments)]
pub fn run_demand_on_text(
    doc_id: &str,
    text: &str,
    sys: &RidgeSystem,
    cap: &ComposedCapsule,
    engine: &mut ExactRecognitionEngine,
    use_deferral: bool,
    cfg: &DemandConfig,
    arena: &mut DemandScratchArena,
    ledger: &mut AttentionExpenditureLedger,
) -> Result<(Vec<CompactPostDecision>, RegimeModulation), DemandError> {
    let ws = extract_borrowed_from_engine(
        doc_id,
        text,
        None,
        None,
        sys,
        cap,
        &engine.tables,
        use_deferral,
        &mut engine.frontend,
        &mut engine.ctx_scratch,
        &mut engine.scratch,
        arena,
    )?;
    let raw_src = if cfg.cap_policy == CapPolicy::BoundedCap1 {
        match ws.raw_spans {
            Some(s) => RawSpanCountsSource::CandidateSpans(s),
            None => RawSpanCountsSource::None,
        }
    } else {
        RawSpanCountsSource::None
    };
    let rmod = execute_demand_prepared(
        &ws,
        cap,
        use_deferral,
        cfg,
        raw_src,
        PINNED_DVRVGEN2_GENERATION_ID,
        PINNED_DVRVGEN2_SHA256,
        arena,
        ledger,
    )?;
    let out = arena.decisions.clone();
    arena.reset();
    arena.verify_clean()?;
    Ok((out, rmod))
}

/// Sub-stage timing breakdown for Stage C1 profiling (`Base E3`, `FastDoc`, `IndexBuild`,
/// `LazyAcq+Read`, `Elig+BC1`, `Reset`).
#[derive(Clone, Debug, Default)]
pub struct DemandSubStageTimings {
    pub base_e3_ms: f64,
    pub fastdoc_delta_ms: f64,
    pub index_build_ms: f64,
    pub lazy_acq_read_ms: f64,
    pub elig_finalize_ms: f64,
    pub reset_ms: f64,
    pub total_end_to_end_ms: f64,
    pub fastdoc_plus_reset_ms: f64,
}

/// Execute sub-stage timed run of `DD3 + AT1 + AT2` on a single document for profiling.
#[allow(clippy::too_many_arguments)]
pub fn profile_single_doc_demand(
    doc_id: &str,
    text: &str,
    sys: &RidgeSystem,
    cap: &ComposedCapsule,
    engine: &mut ExactRecognitionEngine,
    cfg: &DemandConfig,
    arena: &mut DemandScratchArena,
) -> Result<(DemandSubStageTimings, AttentionExpenditureLedger, usize), DemandError> {
    use std::time::Instant;

    // 1. Measure Base E3 alone
    let t_base = Instant::now();
    let base_out = engine.execute_operational(text, sys, cap, true, 10_000.0);
    let base_e3_ms = t_base.elapsed().as_secs_f64() * 1000.0;
    std::hint::black_box(base_out.fingerprint_u64);

    // 2. Measure integrated DD1 Pass-1 extraction + Demand stages
    let mut ledger = AttentionExpenditureLedger::default();
    let t_all = Instant::now();

    let t_fd = Instant::now();
    let ws = extract_borrowed_from_engine(
        doc_id,
        text,
        None,
        None,
        sys,
        cap,
        &engine.tables,
        true,
        &mut engine.frontend,
        &mut engine.ctx_scratch,
        &mut engine.scratch,
        arena,
    )?;
    let fd_total_ms = t_fd.elapsed().as_secs_f64() * 1000.0;
    let fastdoc_delta_ms = (fd_total_ms - base_e3_ms).max(0.0);

    let t_idx = Instant::now();
    let raw_src = if cfg.cap_policy == CapPolicy::BoundedCap1 {
        match ws.raw_spans {
            Some(s) => RawSpanCountsSource::CandidateSpans(s),
            None => RawSpanCountsSource::None,
        }
    } else {
        RawSpanCountsSource::None
    };
    ledger.docs_processed += 1;
    ledger.total_p6_candidates += ws.total_p6_candidates as u64;
    build_factorized_index_offline(&ws, cfg, raw_src, arena, &mut ledger)?;
    let (_, regime_mod) = evaluate_regime_zero_copy(cfg.regime_policy, &ws, arena);
    let index_build_ms = t_idx.elapsed().as_secs_f64() * 1000.0;

    let m = arena.candidates.len();
    arena.decisions.clear();
    arena.decisions.reserve(m);

    let mut acq_read_ns = 0u128;
    let mut elig_ns = 0u128;

    for i in 0..m {
        let target = arena.candidates[i];
        if !target.admitted_post_bc1() {
            let te0 = Instant::now();
            arena.decisions.push(finalize_single_decision(
                &target,
                0.0,
                [0.0; 4],
                false,
                0,
                0,
                cap,
                true,
            ));
            elig_ns += te0.elapsed().as_nanos();
            continue;
        }
        ledger.lookup_attempts += 1;
        if cfg.stopping.enable_at2_exact_eligibility
            && is_guaranteed_zero_delta_at2(&target, &cfg.sel_cfg, &regime_mod)
        {
            ledger.at2_exact_eligibility_exits += 1;
            let te0 = Instant::now();
            arena.decisions.push(finalize_single_decision(
                &target,
                0.0,
                [0.0; 4],
                false,
                0,
                0,
                cap,
                true,
            ));
            elig_ns += te0.elapsed().as_nanos();
            continue;
        }

        let ta0 = Instant::now();
        let (has_aq7, examined) =
            lazy_retrieve_offline(i, &ws, cfg, &regime_mod, arena, &mut ledger)?;
        acq_read_ns += ta0.elapsed().as_nanos();
        ledger.postings_examined += examined as u64;
        if examined > 0 || !arena.retrieved.is_empty() {
            ledger.active_postings_lookups += 1;
            ledger.fanout_samples.push(examined);
        }

        let te0 = Instant::now();
        let read_cnt = arena.retrieved.len() as u16;
        let (g, dz_t, abstained, used) = compute_delta_zero_alloc(
            &target,
            &arena.retrieved,
            &arena.competing_hyps_scratch,
            has_aq7,
            &cfg.sel_cfg,
            &regime_mod,
        );
        if abstained {
            ledger.abstained_conflicts += 1;
        }
        if g > 0.0 {
            ledger.corrections_applied += 1;
            ledger.witnesses_exercised += used as u64;
        }
        let dec = finalize_single_decision(&target, g, dz_t, abstained, read_cnt, used, cap, true);
        if dec.frozen_disposition != dec.post_disposition {
            ledger.dispositions_changed += 1;
        }
        arena.decisions.push(dec);
        elig_ns += te0.elapsed().as_nanos();
    }

    let kept_count = arena
        .decisions
        .iter()
        .filter(|d| d.post_disposition.is_admitted_entity())
        .count();
    ledger.peak_arena_bytes = arena.allocated_bytes();

    let t_rst = Instant::now();
    arena.reset();
    arena.verify_clean()?;
    let reset_ms = t_rst.elapsed().as_secs_f64() * 1000.0;

    let total_end_to_end_ms = t_all.elapsed().as_secs_f64() * 1000.0;
    let timings = DemandSubStageTimings {
        base_e3_ms,
        fastdoc_delta_ms,
        index_build_ms,
        lazy_acq_read_ms: acq_read_ns as f64 / 1_000_000.0,
        elig_finalize_ms: elig_ns as f64 / 1_000_000.0,
        reset_ms,
        total_end_to_end_ms,
        fastdoc_plus_reset_ms: fastdoc_delta_ms + reset_ms,
    };
    Ok((timings, ledger, kept_count))
}

// ============================================================================
// 12. Unit Tests (u32 overflow, UTF-8 slicing, key collision, AT1/AT2, reset)
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;
    use crate::head_abi::HeadSpecificConfig;
    use crate::lifecycle::execute_document_lifecycle;

    fn test_capsule() -> ComposedCapsule {
        ComposedCapsule {
            name: "UNIT_TEST_CAP".to_string(),
            cfg: HeadSpecificConfig::DV7_COMPOSED_DEFAULT,
            dim_base: 1,
            dim_adm: 1,
            dim_typ: 1,
            dim_onto: 1,
            w_e: vec![0.0],
            b_e: 0.0,
            w_t: vec![[0.0; 4]],
            b_t: [0.0; 4],
            w_u: vec![0.0],
            b_u: 0.0,
            cal_scale: 1.0,
            cal_shift: 0.0,
            tau_exist: 0.24,
            tau_u: 0.50,
            tau_defer: 0.40,
        }
    }

    fn mk_op_cand(
        idx: usize,
        text: &str,
        needle: &str,
        occ: usize,
        sent_id: u32,
        disp: RecognitionDisposition,
        best_tp: f64,
        second_tp: f64,
    ) -> OperationalCandidate {
        let mut start = 0usize;
        let mut found = 0usize;
        for k in 0..=occ {
            let pos = text[start..].find(needle).expect("needle in text");
            found = start + pos;
            if k < occ {
                start = found + needle.len();
            }
        }
        let end = found + needle.len();
        let best_t = match disp {
            RecognitionDisposition::EntityTyped(c) => c,
            _ => EntityClass::Person,
        };
        let mut r_probs = [(1.0 - best_tp - second_tp).max(0.01) / 2.0; 4];
        r_probs[best_t.index()] = best_tp;
        r_probs[(best_t.index() + 1) % 4] = second_tp;
        let mut z_t = [0.0f64; 4];
        for k in 0..4 {
            z_t[k] = r_probs[k].max(1e-6).ln();
        }
        OperationalCandidate {
            cand_idx: idx,
            start_byte: found as u32,
            end_byte: end as u32,
            tok_start: idx as u32 * 2,
            tok_end: idx as u32 * 2 + needle.split_whitespace().count().max(1) as u32,
            sentence_id: sent_id,
            paragraph_id: 0,
            section_id: 0,
            surface: needle.to_string(),
            p6_origin_mask: 1,
            p6_pattern_id: 0,
            z_e: 1.5,
            q: 0.85,
            z_t,
            r_probs,
            z_u: 2.0,
            u: 0.90,
            best_type: best_t,
            best_type_prob: best_tp,
            second_type_prob: second_tp,
            admitted_pre_bc1: true,
            bc1_suppressed: false,
            admitted_post_bc1: true,
            frozen_disposition: disp,
            feature_digest_u64: idx as u64,
            base_feat_count: 8,
            rf3_feat_count: 1,
            rf1_feat_count: 1,
        }
    }

    #[test]
    fn checked_u32_and_witness_handle_reject_overflow() {
        assert_eq!(checked_u32("offset", 0), Ok(0));
        assert_eq!(checked_u32("offset", u32::MAX as usize), Ok(u32::MAX));
        assert!(matches!(
            checked_u32("offset", (u32::MAX as usize) + 1),
            Err(DemandError::SpanOffsetOverflow {
                field: "offset",
                ..
            })
        ));
        assert_eq!(
            WitnessHandle::try_from_usize(0),
            Ok(WitnessHandle(0))
        );
        assert!(matches!(
            WitnessHandle::try_from_usize(u32::MAX as usize),
            Err(DemandError::CandidateIndexOverflow { .. })
        ));
        assert!(matches!(
            WitnessHandle::try_from_usize((u32::MAX as usize) + 10),
            Err(DemandError::CandidateIndexOverflow { .. })
        ));
    }

    #[test]
    fn unicode_utf8_span_slicing_rejects_interior_codepoint_boundaries() {
        let text = "Café Résumé in Zürich — Dr. José Álvarez met 大阪 Corp.";
        let cafe_end = "Café".len() as u32;
        assert_eq!(validate_utf8_span(text, 0, cafe_end), Ok("Café"));
        // 'é' is 2 bytes at index 3..5; slicing at byte 4 splits UTF-8 codepoint!
        assert!(matches!(
            validate_utf8_span(text, 0, 4),
            Err(DemandError::InvalidUtf8Boundary { start: 0, end: 4 })
        ));
        assert!(matches!(
            validate_utf8_span(text, 10, 5),
            Err(DemandError::InvalidSpanRange { .. })
        ));
        assert!(matches!(
            validate_utf8_span(text, 0, (text.len() + 1) as u32),
            Err(DemandError::InvalidSpanRange { .. })
        ));
        // Valid multi-byte Japanese span
        let osaka_start = text.find("大阪").unwrap() as u32;
        let osaka_end = osaka_start + "大阪".len() as u32;
        assert_eq!(validate_utf8_span(text, osaka_start, osaka_end), Ok("大阪"));
    }

    #[test]
    fn interner_is_immune_to_64bit_hash_collisions_and_resets_cleanly() {
        let mut interner = SurfaceInterner::with_capacity(8, 64);
        // Force identical 64-bit hash for every single key!
        interner.force_hash = Some(0xDEAD_BEEF_CAFE_BABE);

        let id_a = interner.intern_str("Northbridge").unwrap();
        let id_b = interner.intern_str("Southbridge").unwrap();
        let id_c = interner.intern_str("Zürich").unwrap();
        let id_a2 = interner.intern_str("Northbridge").unwrap();

        assert_eq!(id_a, id_a2);
        assert_ne!(id_a, id_b);
        assert_ne!(id_a, id_c);
        assert_ne!(id_b, id_c);
        assert_eq!(interner.resolve(id_a), "Northbridge");
        assert_eq!(interner.resolve(id_b), "Southbridge");
        assert_eq!(interner.resolve(id_c), "Zürich");
        assert_eq!(interner.lookup_str("Northbridge"), Some(id_a));
        assert_eq!(interner.lookup_str("Southbridge"), Some(id_b));
        assert_eq!(interner.lookup_str("Missing"), None);

        let cap_before = interner.allocated_bytes();
        interner.reset();
        assert!(interner.is_empty());
        assert_eq!(interner.lookup_str("Northbridge"), None);
        assert_eq!(interner.allocated_bytes(), cap_before); // Retained capacity, zero free churn!
    }

    #[test]
    fn at1_and_at2_achieve_zero_decision_diffs_vs_phase_b_offline_and_causal() {
        let text = "World Health Organization (WHO) briefed Dr. Elena Vance. Vance met WHO in Geneva. Geneva hosted UnknownThing.";
        let c0 = mk_op_cand(
            0,
            text,
            "World Health Organization",
            0,
            0,
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.90,
            0.05,
        );
        let c1 = mk_op_cand(
            1,
            text,
            "WHO",
            0,
            0,
            RecognitionDisposition::EntityTypeUnknown,
            0.35,
            0.30,
        );
        let c2 = mk_op_cand(
            2,
            text,
            "Dr. Elena Vance",
            0,
            0,
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.88,
            0.06,
        );
        let c3 = mk_op_cand(
            3,
            text,
            "Vance",
            1,
            1,
            RecognitionDisposition::EntityTypeUnknown,
            0.34,
            0.31,
        );
        let c4 = mk_op_cand(
            4,
            text,
            "WHO",
            1,
            1,
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.52,
            0.35,
        );
        let c5 = mk_op_cand(
            5,
            text,
            "Geneva",
            0,
            1,
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.92,
            0.03,
        );
        let c6 = mk_op_cand(
            6,
            text,
            "Geneva",
            1,
            2,
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.85,
            0.05,
        );
        let c7 = mk_op_cand(
            7,
            text,
            "UnknownThing",
            0,
            2,
            RecognitionDisposition::EntityTypeUnknown,
            0.33,
            0.30,
        );

        let doc = OperationalDocument {
            doc_id: "unit_doc".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 56), (57, 81), (82, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0, c1, c2, c3, c4, c5, c6, c7],
        };
        let cap = test_capsule();

        for mode in [ExecutionMode::OfflineSymmetric, ExecutionMode::CausalPrefixOnly] {
            let reg_cfg = RegisterConfig::for_comparator(
                RegisterComparator::Dr7BoundedMultiWitness,
                mode,
            );
            let sel_cfg =
                EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
            let ref_out = execute_document_lifecycle(
                &doc,
                &cap,
                true,
                reg_cfg,
                sel_cfg,
                RegimePolicy::Rg3ContinuousRegimeModulated,
                PINNED_DVRVGEN2_GENERATION_ID,
                PINNED_DVRVGEN2_SHA256,
            )
            .expect("phase B ref succeeds");

            let mut arena = DemandScratchArena::new();
            let mut ledger = AttentionExpenditureLedger::default();
            let dd_cfg = DemandConfig::dd3_cap3_exact(mode);
            let ws = borrow_from_operational_doc(&doc, &mut arena).unwrap();
            execute_demand_prepared(
                &ws,
                &cap,
                true,
                &dd_cfg,
                RawSpanCountsSource::OperationalCandidates(&doc.candidates),
                PINNED_DVRVGEN2_GENERATION_ID,
                PINNED_DVRVGEN2_SHA256,
                &mut arena,
                &mut ledger,
            )
            .expect("demand engine succeeds");

            assert_eq!(arena.decisions.len(), ref_out.post_candidates.len());
            for (d, r) in arena.decisions.iter().zip(ref_out.post_candidates.iter()) {
                assert_eq!(
                    d.post_disposition, r.post_disposition,
                    "mode={:?} cand={} mismatch",
                    mode, d.cand_idx
                );
                assert!(
                    (d.post_best_tp - r.post_best_tp).abs() < 1e-12,
                    "mode={:?} cand={} prob mismatch",
                    mode,
                    d.cand_idx
                );
            }
            // Verify AT2 exited confident Geneva/Organization/Vance spans, and AT1 exited UnknownThing!
            assert!(ledger.at2_exact_eligibility_exits >= 3);
            assert!(ledger.at1_empty_bucket_exits >= 1);

            // Verify arena reset cleanliness & capacity retention
            let cap_before_reset = arena.allocated_bytes();
            arena.reset();
            assert_eq!(arena.active_keys(), 0);
            assert_eq!(arena.active_witnesses(), 0);
            assert!(arena.verify_clean().is_ok());
            assert_eq!(arena.allocated_bytes(), cap_before_reset);
        }
    }

    #[test]
    fn csr_postings_are_position_sorted_and_reuse_capacity_on_reset() {
        let mut csr = CsrPostings::default();
        csr.push_pair(1, WitnessHandle(2));
        csr.push_pair(0, WitnessHandle(5));
        csr.push_pair(1, WitnessHandle(9));
        csr.push_pair(1, WitnessHandle(14));
        csr.push_pair(0, WitnessHandle(21));
        csr.finalize(3);

        assert_eq!(csr.get(0), &[WitnessHandle(5), WitnessHandle(21)]);
        assert_eq!(
            csr.get(1),
            &[WitnessHandle(2), WitnessHandle(9), WitnessHandle(14)]
        );
        assert!(csr.get(2).is_empty());
        assert!(csr.get(99).is_empty());
        assert_eq!(csr.total_entries(), 5);

        let bytes_before = csr.allocated_bytes();
        csr.reset();
        assert_eq!(csr.total_entries(), 0);
        assert!(csr.get(0).is_empty());
        assert_eq!(csr.allocated_bytes(), bytes_before);
    }

    #[test]
    fn dd4_aq7_derives_only_from_aq0_and_aq2_zero_excluded_channels() {
        let text = "World Health Organization (WHO) visited WHO. WHO, a global agency, met WHO.";
        let c0 = mk_op_cand(
            0,
            text,
            "World Health Organization",
            0,
            0,
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.90,
            0.04,
        );
        let c1 = mk_op_cand(
            1,
            text,
            "WHO",
            0,
            0,
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.55,
            0.35,
        );
        let c2 = mk_op_cand(
            2,
            text,
            "WHO",
            1,
            0,
            RecognitionDisposition::EntityTypeUnknown,
            0.34,
            0.30,
        );
        let c3 = mk_op_cand(
            3,
            text,
            "WHO",
            2,
            1,
            RecognitionDisposition::EntityTypeUnknown,
            0.33,
            0.31,
        );
        let doc = OperationalDocument {
            doc_id: "dd4_unit".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 44), (45, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0, c1, c2, c3],
        };
        let cap = test_capsule();
        let cfg = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric);
        let mut arena = DemandScratchArena::new();
        let mut ledger = AttentionExpenditureLedger::default();
        let ws = borrow_from_operational_doc(&doc, &mut arena).unwrap();
        execute_demand_prepared(
            &ws,
            &cap,
            true,
            &cfg,
            RawSpanCountsSource::None,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut ledger,
        )
        .unwrap();

        // Excluded channels AQ1, AQ3, AQ4, AQ5, AQ6 must derive ZERO relationships under DD4!
        assert_eq!(ledger.relationships_derived_by_rule[AcquisitionRule::Aq1CaseNormalized as usize], 0);
        assert_eq!(ledger.relationships_derived_by_rule[AcquisitionRule::Aq3IntroDefinition as usize], 0);
        assert_eq!(ledger.relationships_derived_by_rule[AcquisitionRule::Aq4StructuralContainment as usize], 0);
        assert_eq!(ledger.relationships_derived_by_rule[AcquisitionRule::Aq5SuperEntityRelation as usize], 0);
        assert_eq!(ledger.relationships_derived_by_rule[AcquisitionRule::Aq6RepeatedContextualCompat as usize], 0);
        // Active channels AQ0 + AQ2 + AQ7 must fire cleanly!
        assert!(ledger.relationships_derived_by_rule[AcquisitionRule::Aq0ExactSurface as usize] > 0);
        assert!(ledger.relationships_derived_by_rule[AcquisitionRule::Aq2ExplicitAlias as usize] > 0);
        assert!(ledger.relationships_derived_by_rule[AcquisitionRule::Aq7CompetingContradictory as usize] > 0);
    }
}
