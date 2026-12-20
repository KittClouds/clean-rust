//! DV-EK-01 Core Exact Kernel (`EK0..EK3`, `EK6` Portable ABI & Allocation Instrumentation).
//!
//! Preserves exact 6-channel K3 semantics (`0` decision mismatches):
//! - `EK1` exact full-key lookup tables (`EK-K0` SipHash, `EK-K1` Sorted full-key array,
//!   `EK-K2` Verified Mix64 open-addressed flat table, `EK-K3` Dense structural/unary + `EK-K2` fallback)
//! - `EK2` dependency-directed scheduling (`FullEager`, `DeferredAfterAdmission`, `DeferredPastBc3`)
//! - `EK3` feature reuse strategies (`FR0` un-fused, `FR1` doc retained sparse IDs,
//!   `FR2` admission-then-reemit fused `W_t+U4`, `FR3` shared doc/sentence/window unary FID cache)
//! - `EK6` `PortableRecognitionGenerationV1` binary format & explicit parity guard for future `DV VII`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};

use crate::candidates::CandidateSpan;
use crate::corpus_synth::NUM_CLASSES;
use crate::features::{pack_key, DocContext, FeatureLane, LaneMask};
use crate::features_m4::{
    emit_c5_boundary_features, emit_extended_features, ExtFeatureConfig, LocalCandidateIndex,
};
use crate::kernel_m2::{stable_sigmoid, MultiHeadSparseModel, RecognitionDisposition};
use crate::learners_m1::{obs_group_for_span, CalibratedPolicy, PairwiseBoundaryCompat};
use crate::sha256;
use crate::stage_r3_r4_r5::FrozenOntologyHead;

pub const OOV_SENTINEL: u32 = 0x0FFF_FFFE;
const BOS_SENTINEL: u32 = 0x0FFF_FFFD;
const EOS_SENTINEL: u32 = 0x0FFF_FFFC;
const EMPTY_FID: u32 = u32::MAX;

// -----------------------------------------------------------------------------
// Zero-dependency single-threaded allocation counter (wrap System when enabled)
// -----------------------------------------------------------------------------

pub static ALLOC_TRACKING_ACTIVE: AtomicBool = AtomicBool::new(false);
pub static ALLOC_COUNT: AtomicUsize = AtomicUsize::new(0);
pub static ALLOC_BYTES: AtomicUsize = AtomicUsize::new(0);
pub static ALLOC_PEAK_LIVE_BYTES: AtomicUsize = AtomicUsize::new(0);
pub static ALLOC_LIVE_BYTES: AtomicUsize = AtomicUsize::new(0);

pub struct CountingAllocator;

unsafe impl GlobalAlloc for CountingAllocator {
    #[inline]
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let ptr = System.alloc(layout);
        if !ptr.is_null() && ALLOC_TRACKING_ACTIVE.load(Ordering::Relaxed) {
            ALLOC_COUNT.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(layout.size(), Ordering::Relaxed);
            let live = ALLOC_LIVE_BYTES.fetch_add(layout.size(), Ordering::Relaxed) + layout.size();
            let mut peak = ALLOC_PEAK_LIVE_BYTES.load(Ordering::Relaxed);
            while live > peak {
                match ALLOC_PEAK_LIVE_BYTES.compare_exchange_weak(
                    peak,
                    live,
                    Ordering::Relaxed,
                    Ordering::Relaxed,
                ) {
                    Ok(_) => break,
                    Err(cur) => peak = cur,
                }
            }
        }
        ptr
    }

    #[inline]
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        if ALLOC_TRACKING_ACTIVE.load(Ordering::Relaxed) {
            let cur = ALLOC_LIVE_BYTES.load(Ordering::Relaxed);
            let _ = ALLOC_LIVE_BYTES.compare_exchange(
                cur,
                cur.saturating_sub(layout.size()),
                Ordering::Relaxed,
                Ordering::Relaxed,
            );
        }
        System.dealloc(ptr, layout);
    }

    #[inline]
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let new_ptr = System.realloc(ptr, layout, new_size);
        if !new_ptr.is_null() && ALLOC_TRACKING_ACTIVE.load(Ordering::Relaxed) {
            ALLOC_COUNT.fetch_add(1, Ordering::Relaxed);
            if new_size >= layout.size() {
                let diff = new_size - layout.size();
                ALLOC_BYTES.fetch_add(diff, Ordering::Relaxed);
                let live = ALLOC_LIVE_BYTES.fetch_add(diff, Ordering::Relaxed) + diff;
                let mut peak = ALLOC_PEAK_LIVE_BYTES.load(Ordering::Relaxed);
                while live > peak {
                    match ALLOC_PEAK_LIVE_BYTES.compare_exchange_weak(
                        peak,
                        live,
                        Ordering::Relaxed,
                        Ordering::Relaxed,
                    ) {
                        Ok(_) => break,
                        Err(cur) => peak = cur,
                    }
                }
            } else {
                let diff = layout.size() - new_size;
                let cur = ALLOC_LIVE_BYTES.load(Ordering::Relaxed);
                let _ = ALLOC_LIVE_BYTES.compare_exchange(
                    cur,
                    cur.saturating_sub(diff),
                    Ordering::Relaxed,
                    Ordering::Relaxed,
                );
            }
        }
        new_ptr
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct AllocSnapshot {
    pub alloc_count: usize,
    pub alloc_bytes: usize,
    pub peak_live_delta_bytes: usize,
}

pub fn measure_allocs<F: FnOnce() -> R, R>(f: F) -> (R, AllocSnapshot) {
    ALLOC_COUNT.store(0, Ordering::SeqCst);
    ALLOC_BYTES.store(0, Ordering::SeqCst);
    ALLOC_LIVE_BYTES.store(0, Ordering::SeqCst);
    ALLOC_PEAK_LIVE_BYTES.store(0, Ordering::SeqCst);
    ALLOC_TRACKING_ACTIVE.store(true, Ordering::SeqCst);
    let r = f();
    ALLOC_TRACKING_ACTIVE.store(false, Ordering::SeqCst);
    let snap = AllocSnapshot {
        alloc_count: ALLOC_COUNT.load(Ordering::SeqCst),
        alloc_bytes: ALLOC_BYTES.load(Ordering::SeqCst),
        peak_live_delta_bytes: ALLOC_PEAK_LIVE_BYTES.load(Ordering::SeqCst),
    };
    (r, snap)
}

// -----------------------------------------------------------------------------
// EK1 Exact Lookup Architectures (Zero Lossy Key Merging!)
// -----------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LookupArch {
    EkK0SipHash,
    EkK1SortedBinary,
    EkK2OpenAddrFlat,
    EkK3DenseHybrid,
}

impl LookupArch {
    pub const ALL: [Self; 4] = [
        Self::EkK0SipHash,
        Self::EkK1SortedBinary,
        Self::EkK2OpenAddrFlat,
        Self::EkK3DenseHybrid,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::EkK0SipHash => "EK-K0_SIPHASH_MAP",
            Self::EkK1SortedBinary => "EK-K1_SORTED_BINARY",
            Self::EkK2OpenAddrFlat => "EK-K2_OPEN_ADDR_FLAT",
            Self::EkK3DenseHybrid => "EK-K3_DENSE_HYBRID",
        }
    }
}

/// Fast deterministic splitmix64 mixer (never drops key equality verification!).
#[inline]
pub fn mix64(mut k: u64) -> u64 {
    k = k.wrapping_mul(0x9E37_79B9_7F4A_7C15);
    k ^= k >> 30;
    k = k.wrapping_mul(0xBF58_476D_1CE4_E5B9);
    k ^= k >> 27;
    k
}

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct FlatSlot {
    pub key: u64,
    pub fid: u32,
    pub _pad: u32,
}

impl Default for FlatSlot {
    #[inline]
    fn default() -> Self {
        Self {
            key: 0,
            fid: EMPTY_FID,
            _pad: 0,
        }
    }
}

/// `EK-K2`: Verified flat linear-probing full-key table (load factor <= 40%).
/// Uses `fid == u32::MAX` (`EMPTY_FID`) as sentinel so ALL `u64` keys including `0` and `u64::MAX`
/// are represented cleanly without reservation or collision ambiguity.
#[derive(Clone, Debug)]
pub struct OpenAddrTable {
    pub slots: Vec<FlatSlot>,
    pub mask: usize,
    pub len: usize,
    pub max_probe_len: usize,
}

impl OpenAddrTable {
    pub fn build(entries: &[(u64, u32)]) -> Self {
        let min_cap = ((entries.len() * 10) / 4).max(16);
        let cap = min_cap.next_power_of_two();
        let mask = cap - 1;
        let mut slots = vec![FlatSlot::default(); cap];
        let mut max_probe_len = 0usize;

        for &(key, fid) in entries {
            debug_assert_ne!(fid, EMPTY_FID, "fid must be < u32::MAX");
            let mut idx = (mix64(key) as usize) & mask;
            let mut probe = 1usize;
            loop {
                let s = &mut slots[idx];
                if s.fid == EMPTY_FID {
                    s.key = key;
                    s.fid = fid;
                    max_probe_len = max_probe_len.max(probe);
                    break;
                }
                if s.key == key {
                    s.fid = fid;
                    max_probe_len = max_probe_len.max(probe);
                    break;
                }
                idx = (idx + 1) & mask;
                probe += 1;
            }
        }
        Self {
            slots,
            mask,
            len: entries.len(),
            max_probe_len,
        }
    }

    #[inline(always)]
    pub fn get(&self, key: u64) -> Option<u32> {
        let mut idx = (mix64(key) as usize) & self.mask;
        loop {
            // Safety check is elided cleanly by `& self.mask` because slots.len() == mask + 1.
            let s = self.slots[idx];
            if s.fid == EMPTY_FID {
                return None;
            }
            if s.key == key {
                return Some(s.fid);
            }
            idx = (idx + 1) & self.mask;
        }
    }

    pub fn bytes(&self) -> usize {
        self.slots.len() * std::mem::size_of::<FlatSlot>()
    }
}

/// `EK-K1`: Immutable sorted full-key slice (`(u64, u32)` packed keys/values split or tuple).
#[derive(Clone, Debug)]
pub struct SortedKeyTable {
    pub keys: Vec<u64>,
    pub fids: Vec<u32>,
}

impl SortedKeyTable {
    pub fn build(entries: &[(u64, u32)]) -> Self {
        let mut pairs = entries.to_vec();
        pairs.sort_unstable_by_key(|&(k, _)| k);
        let keys = pairs.iter().map(|&(k, _)| k).collect();
        let fids = pairs.iter().map(|&(_, v)| v).collect();
        Self { keys, fids }
    }

    #[inline]
    pub fn get(&self, key: u64) -> Option<u32> {
        match self.keys.binary_search(&key) {
            Ok(i) => Some(self.fids[i]),
            Err(_) => None,
        }
    }

    pub fn bytes(&self) -> usize {
        self.keys.len() * 12
    }
}

/// `EK-K3`: Exact bijection direct-index array for enumerated structural/single-token keys
/// paired with `OpenAddrTable` (`EK-K2`) for pairs/rare/custom keys.
#[derive(Clone, Debug)]
pub struct DenseHybridTable {
    pub base_vocab_len: u32,
    pub dense_enabled: bool,
    pub dense: Vec<u32>,
    pub sparse: OpenAddrTable,
}

impl DenseHybridTable {
    #[inline]
    fn tok_slot(id: u32, base: u32) -> Option<usize> {
        if id < base {
            Some(id as usize)
        } else if id == OOV_SENTINEL {
            Some(base as usize)
        } else if id == BOS_SENTINEL {
            Some(base as usize + 1)
        } else if id == EOS_SENTINEL {
            Some(base as usize + 2)
        } else {
            None
        }
    }

    /// Exact bijective dense slot mapping for enumerated `C0..C4` structural & unary token keys.
    /// Verifies ALL 64 bits of `k` so two distinct `u64` keys can NEVER collide onto the same slot.
    #[inline]
    pub fn dense_slot(k: u64, base: u32) -> Option<usize> {
        let lane = ((k >> 60) & 0xF) as u8;
        let kind = ((k >> 56) & 0xF) as u8;
        let a = ((k >> 28) & 0x0FFF_FFFF) as u32;
        let b = (k & 0x0FFF_FFFF) as u32;
        let s = base as usize + 3;
        match lane {
            // Lane 0: C0Shape (533 slots)
            0 => match (kind, a, b) {
                (0, 0..=6, 0) => Some(a as usize),
                (1, 0..=255, 0) => Some(7 + a as usize),
                (2, 0..=255, 0) => Some(263 + a as usize),
                (3, 0..=1, 0..=1) => Some(519 + (a as usize) * 2 + (b as usize)),
                (4, 0..=1, 0..=1) => Some(523 + (a as usize) * 2 + (b as usize)),
                (5, 0..=2, 0..=1) => Some(527 + (a as usize) * 2 + (b as usize)),
                _ => None,
            },
            // Small bounded misc structural keys (offset 533, 153 slots -> ends at 686)
            2 if kind == 7 && a <= 1 && b <= 3 => Some(533 + (a as usize) * 4 + (b as usize)),
            3 if kind == 5 && a == 1 && b == 0 => Some(541),
            3 if kind == 6 && a < 128 && b == 0 => Some(542 + a as usize),
            4 if kind == 0 && a <= 15 && b == 0 => Some(670 + a as usize),
            // Unary vocab-indexed slices (10 * S starting at 686)
            1 if (kind == 0 || kind == 1) && b == 0 => {
                let ts = Self::tok_slot(a, base)?;
                Some(686 + (kind as usize) * s + ts)
            }
            2 if kind <= 5 && b == 0 => {
                let ts = Self::tok_slot(a, base)?;
                Some(686 + (2 + kind as usize) * s + ts)
            }
            4 if kind == 1 && b == 0 => {
                let ts = Self::tok_slot(a, base)?;
                Some(686 + 8 * s + ts)
            }
            5 if kind == 0 && b == 0 => {
                let ts = Self::tok_slot(a, base)?;
                Some(686 + 9 * s + ts)
            }
            _ => None,
        }
    }

    pub fn build(entries: &[(u64, u32)], base_vocab_len: u32) -> Self {
        let dense_enabled = base_vocab_len <= 65_536;
        let dense_len = if dense_enabled {
            686 + 10 * (base_vocab_len as usize + 3)
        } else {
            0
        };
        let mut dense = vec![EMPTY_FID; dense_len];
        let mut sparse_entries = Vec::new();
        for &(k, fid) in entries {
            if dense_enabled {
                if let Some(slot) = Self::dense_slot(k, base_vocab_len) {
                    debug_assert_eq!(dense[slot], EMPTY_FID, "duplicate dense slot");
                    dense[slot] = fid;
                    continue;
                }
            }
            sparse_entries.push((k, fid));
        }
        Self {
            base_vocab_len,
            dense_enabled,
            dense,
            sparse: OpenAddrTable::build(&sparse_entries),
        }
    }

    #[inline(always)]
    pub fn get(&self, k: u64) -> Option<u32> {
        if self.dense_enabled {
            if let Some(slot) = Self::dense_slot(k, self.base_vocab_len) {
                let fid = self.dense[slot];
                return if fid == EMPTY_FID { None } else { Some(fid) };
            }
        }
        self.sparse.get(k)
    }

    pub fn bytes(&self) -> usize {
        self.dense.len() * 4 + self.sparse.bytes()
    }
}

// -----------------------------------------------------------------------------
// EK2 Dependency-Directed Scheduling & EK3 Feature Reuse
// -----------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ScheduleMode {
    /// Score all 5 channels eagerly; score U4 only on admitted (matching R7 `K3`).
    FullEager5ChPlusU4,
    /// `EK2` deferred: score hot `w_e` (`f32`) first; ONLY compute `W_t[0..4]` + `U4` when `q >= tau`.
    DeferredAfterAdmission,
    /// Diagnostic mode: forces all 6 channels computed on every candidate (`diagnostic_full_scores`).
    DiagnosticAll6Ch,
}

impl ScheduleMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::FullEager5ChPlusU4 => "FULL_EAGER_5CH",
            Self::DeferredAfterAdmission => "DEFERRED_ADMITTED_ONLY",
            Self::DiagnosticAll6Ch => "DIAGNOSTIC_ALL_6CH",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ReuseMode {
    /// `FR0`: Separate un-fused streams (`w_e`, then `W_t` when needed, then `U4` separately).
    Fr0SeparateHeads,
    /// `FR1`: Pre-resolve document sparse `(fid, val)` once per candidate into retained `Vec`s.
    Fr1RetainedDocFids,
    /// `FR2`: Zero scratch write on `w_e`; single fused re-emission of `W_t + U4` for admitted.
    Fr2AdmitThenReemitFused,
    /// `FR3`: Shared per-doc unary/context token FID cache + deferred fused `W_t + U4` re-emission.
    Fr3SharedDocUnaryAndFused,
}

impl ReuseMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Fr0SeparateHeads => "FR0_SEPARATE_HEADS",
            Self::Fr1RetainedDocFids => "FR1_RETAINED_DOC_FIDS",
            Self::Fr2AdmitThenReemitFused => "FR2_REEMIT_FUSED",
            Self::Fr3SharedDocUnaryAndFused => "FR3_SHARED_DOC_UNARY",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BoundaryMode {
    Bc0Unfiltered,
    Bc3Pairwise,
}

impl BoundaryMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Bc0Unfiltered => "BC0",
            Self::Bc3Pairwise => "BC3",
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct KernelArmConfig {
    pub name: &'static str,
    pub lookup: LookupArch,
    pub schedule: ScheduleMode,
    pub reuse: ReuseMode,
    pub boundary: BoundaryMode,
    /// Match `execute_r7_arm`'s `(10, 10)` vs real `(known_feats, total_feats)` support ratio.
    pub use_exact_support_ratio: bool,
    /// When `true` and `boundary == Bc3Pairwise` and `schedule == DeferredAfterAdmission`,
    /// defers `W_t + U4` until AFTER `BC3` pairwise suppression (requires surviving output-only semantics).
    pub defer_past_bc3: bool,
}

// -----------------------------------------------------------------------------
// EK6 Portable Versioned Recognition Generation (`PortableRecognitionGenerationV1`)
// -----------------------------------------------------------------------------

pub const PORTABLE_GEN_MAGIC: &[u8; 8] = b"DVEKGEN1";
pub const PORTABLE_GEN_VERSION: u32 = 1;
pub const PORTABLE_FEATURE_ABI_VERSION: u32 = 1;

#[derive(Clone)]
pub struct PortableRecognitionGenerationV1 {
    pub version: u32,
    pub feature_abi_version: u32,
    pub origin_tag: String,
    pub parity_verified: bool,
    pub base_vocab_len: u32,
    pub lane_mask_bits: u16,
    pub ext_cfg_flags: u8,
    pub keys: Vec<u64>,
    pub w_e: Vec<f32>,
    pub w_t: Vec<[f32; 4]>,
    pub w_u: Vec<f64>,
    pub bias_e: f64,
    pub bias_t: [f64; 4],
    pub bias_u: f64,
    pub tau_u: f64,
    pub cal: CalibratedPolicy,
    pub bc3: PairwiseBoundaryCompat,
}

impl PortableRecognitionGenerationV1 {
    pub fn from_parent_components(
        origin_tag: &str,
        model: &MultiHeadSparseModel,
        onto: &FrozenOntologyHead,
        cal: &CalibratedPolicy,
        bc3: &PairwiseBoundaryCompat,
        base_vocab_len: u32,
        parity_verified: bool,
    ) -> Self {
        let n = model.weights.len();
        let mut keys = vec![0u64; n];
        let mut valid = vec![false; n];
        for (&k, &fid) in &model.feat_map {
            let i = fid as usize;
            if i < n {
                keys[i] = k;
                valid[i] = true;
            }
        }
        // Deterministic ordering invariant check: if sorted by fid `0..n`, every index has a key.
        debug_assert!(valid.iter().all(|&v| v));
        let w_e: Vec<f32> = model.weights.iter().map(|r| r[0]).collect();
        let w_t: Vec<[f32; 4]> = model
            .weights
            .iter()
            .map(|r| [r[1], r[2], r[3], r[4]])
            .collect();
        let mut w_u = onto.w_u.clone();
        w_u.resize(n, 0.0);
        let cfg = model.ext_cfg;
        let ext_cfg_flags = u8::from(cfg.case_invariant_shape)
            | (u8::from(cfg.char_affixes) << 1)
            | (u8::from(cfg.context_backoff) << 2)
            | (u8::from(cfg.mask_surface_identity) << 3)
            | (u8::from(cfg.mask_orthography) << 4)
            | (u8::from(cfg.boundary_relations_c5) << 5);

        Self {
            version: PORTABLE_GEN_VERSION,
            feature_abi_version: PORTABLE_FEATURE_ABI_VERSION,
            origin_tag: origin_tag.to_string(),
            parity_verified,
            base_vocab_len,
            lane_mask_bits: model.lane_mask.0,
            ext_cfg_flags,
            keys,
            w_e,
            w_t,
            w_u,
            bias_e: model.bias[0],
            bias_t: [model.bias[1], model.bias[2], model.bias[3], model.bias[4]],
            bias_u: onto.b_u,
            tau_u: onto.tau_u,
            cal: cal.clone(),
            bc3: bc3.clone(),
        }
    }

    pub fn ext_cfg(&self) -> ExtFeatureConfig {
        ExtFeatureConfig {
            case_invariant_shape: (self.ext_cfg_flags & 1) != 0,
            char_affixes: (self.ext_cfg_flags & 2) != 0,
            context_backoff: (self.ext_cfg_flags & 4) != 0,
            mask_surface_identity: (self.ext_cfg_flags & 8) != 0,
            mask_orthography: (self.ext_cfg_flags & 16) != 0,
            boundary_relations_c5: (self.ext_cfg_flags & 32) != 0,
        }
    }

    pub fn to_parent_components(
        &self,
    ) -> (
        MultiHeadSparseModel,
        FrozenOntologyHead,
        CalibratedPolicy,
        PairwiseBoundaryCompat,
    ) {
        let mut feat_map = HashMap::with_capacity(self.keys.len());
        for (i, &k) in self.keys.iter().enumerate() {
            feat_map.insert(k, i as u32);
        }
        let mut weights = Vec::with_capacity(self.keys.len());
        let mut flat_weights = Vec::with_capacity(self.keys.len() * NUM_CLASSES);
        for i in 0..self.keys.len() {
            let row = [
                self.w_e[i],
                self.w_t[i][0],
                self.w_t[i][1],
                self.w_t[i][2],
                self.w_t[i][3],
            ];
            weights.push(row);
            flat_weights.extend_from_slice(&row);
        }
        let model = MultiHeadSparseModel {
            feat_map,
            weights,
            bias: [
                self.bias_e,
                self.bias_t[0],
                self.bias_t[1],
                self.bias_t[2],
                self.bias_t[3],
            ],
            flat_weights,
            lane_mask: LaneMask(self.lane_mask_bits),
            ext_cfg: self.ext_cfg(),
            known_feature_total: self.keys.len(),
        };
        let onto = FrozenOntologyHead {
            w_u: self.w_u.clone(),
            b_u: self.bias_u,
            train_ms: 0.0,
            examples_used: 0,
            tau_u: self.tau_u,
        };
        (model, onto, self.cal.clone(), self.bc3.clone())
    }

    pub fn serialize_bytes(&self) -> Vec<u8> {
        let mut buf = Vec::with_capacity(256 + self.keys.len() * 36);
        let push_u32 = |b: &mut Vec<u8>, v: u32| b.extend_from_slice(&v.to_le_bytes());
        let push_u64 = |b: &mut Vec<u8>, v: u64| b.extend_from_slice(&v.to_le_bytes());
        let push_f32 = |b: &mut Vec<u8>, v: f32| b.extend_from_slice(&v.to_le_bytes());
        let push_f64 = |b: &mut Vec<u8>, v: f64| b.extend_from_slice(&v.to_le_bytes());
        let push_str = |b: &mut Vec<u8>, s: &str| {
            push_u32(b, s.len() as u32);
            b.extend_from_slice(s.as_bytes());
        };

        buf.extend_from_slice(PORTABLE_GEN_MAGIC);
        push_u32(&mut buf, self.version);
        push_u32(&mut buf, self.feature_abi_version);
        push_str(&mut buf, &self.origin_tag);
        buf.push(u8::from(self.parity_verified));
        push_u32(&mut buf, self.base_vocab_len);
        buf.extend_from_slice(&self.lane_mask_bits.to_le_bytes());
        buf.push(self.ext_cfg_flags);
        push_u64(&mut buf, self.keys.len() as u64);

        for i in 0..self.keys.len() {
            push_u64(&mut buf, self.keys[i]);
            push_f32(&mut buf, self.w_e[i]);
            for j in 0..4 {
                push_f32(&mut buf, self.w_t[i][j]);
            }
            push_f64(&mut buf, self.w_u[i]);
        }

        push_f64(&mut buf, self.bias_e);
        for j in 0..4 {
            push_f64(&mut buf, self.bias_t[j]);
        }
        push_f64(&mut buf, self.bias_u);
        push_f64(&mut buf, self.tau_u);

        push_str(&mut buf, &self.cal.name);
        push_f64(&mut buf, self.cal.scale);
        push_f64(&mut buf, self.cal.shift);
        push_f64(&mut buf, self.cal.tau_exist);
        push_f64(&mut buf, self.cal.tau_type);
        push_f64(&mut buf, self.cal.min_feature_support_ratio);
        for j in 0..4 {
            push_f64(&mut buf, self.cal.group_taus[j]);
            push_u64(&mut buf, self.cal.group_counts[j] as u64);
        }

        for j in 0..7 {
            push_f64(&mut buf, self.bc3.w_pair[j]);
        }
        push_f64(&mut buf, self.bc3.bias);
        push_f64(&mut buf, self.bc3.suppress_threshold);

        let digest_hex = sha256::hex(&sha256::digest(&buf));
        buf.extend_from_slice(digest_hex.as_bytes());
        buf
    }

    pub fn deserialize_bytes(data: &[u8]) -> Result<Self, String> {
        if data.len() < 8 + 64 {
            return Err("truncated portable generation buffer".to_string());
        }
        let body_len = data.len() - 64;
        let expected_hex =
            std::str::from_utf8(&data[body_len..]).map_err(|e| format!("checksum utf8: {e}"))?;
        let actual_hex = sha256::hex(&sha256::digest(&data[..body_len]));
        if actual_hex != expected_hex {
            return Err(format!(
                "portable generation checksum mismatch: got {actual_hex}, expected {expected_hex}"
            ));
        }

        let b = &data[..body_len];
        if &b[0..8] != PORTABLE_GEN_MAGIC {
            return Err("invalid DVEKGEN1 magic".to_string());
        }
        let mut pos = 8usize;
        let read_u8 = |p: &mut usize| -> Result<u8, String> {
            let v = *b.get(*p).ok_or("eof u8")?;
            *p += 1;
            Ok(v)
        };
        let read_u16 = |p: &mut usize| -> Result<u16, String> {
            let sl = b.get(*p..*p + 2).ok_or("eof u16")?;
            *p += 2;
            Ok(u16::from_le_bytes([sl[0], sl[1]]))
        };
        let read_u32 = |p: &mut usize| -> Result<u32, String> {
            let sl = b.get(*p..*p + 4).ok_or("eof u32")?;
            *p += 4;
            Ok(u32::from_le_bytes([sl[0], sl[1], sl[2], sl[3]]))
        };
        let read_u64 = |p: &mut usize| -> Result<u64, String> {
            let sl = b.get(*p..*p + 8).ok_or("eof u64")?;
            *p += 8;
            Ok(u64::from_le_bytes(sl.try_into().unwrap()))
        };
        let read_f32 = |p: &mut usize| -> Result<f32, String> {
            let sl = b.get(*p..*p + 4).ok_or("eof f32")?;
            *p += 4;
            Ok(f32::from_le_bytes([sl[0], sl[1], sl[2], sl[3]]))
        };
        let read_f64 = |p: &mut usize| -> Result<f64, String> {
            let sl = b.get(*p..*p + 8).ok_or("eof f64")?;
            *p += 8;
            Ok(f64::from_le_bytes(sl.try_into().unwrap()))
        };
        let read_str = |p: &mut usize| -> Result<String, String> {
            let len = read_u32(p)? as usize;
            let sl = b.get(*p..*p + len).ok_or("eof str")?;
            *p += len;
            String::from_utf8(sl.to_vec()).map_err(|e| format!("utf8 str: {e}"))
        };

        let version = read_u32(&mut pos)?;
        if version != PORTABLE_GEN_VERSION {
            return Err(format!("unsupported portable gen version: {version}"));
        }
        let feature_abi_version = read_u32(&mut pos)?;
        if feature_abi_version != PORTABLE_FEATURE_ABI_VERSION {
            return Err(format!(
                "incompatible feature ABI version: {feature_abi_version}"
            ));
        }
        let origin_tag = read_str(&mut pos)?;
        let parity_verified = read_u8(&mut pos)? != 0;
        let base_vocab_len = read_u32(&mut pos)?;
        let lane_mask_bits = read_u16(&mut pos)?;
        let ext_cfg_flags = read_u8(&mut pos)?;
        let n = read_u64(&mut pos)? as usize;

        let mut keys = Vec::with_capacity(n);
        let mut w_e = Vec::with_capacity(n);
        let mut w_t = Vec::with_capacity(n);
        let mut w_u = Vec::with_capacity(n);
        for _ in 0..n {
            keys.push(read_u64(&mut pos)?);
            w_e.push(read_f32(&mut pos)?);
            let t0 = read_f32(&mut pos)?;
            let t1 = read_f32(&mut pos)?;
            let t2 = read_f32(&mut pos)?;
            let t3 = read_f32(&mut pos)?;
            w_t.push([t0, t1, t2, t3]);
            w_u.push(read_f64(&mut pos)?);
        }

        let bias_e = read_f64(&mut pos)?;
        let bias_t = [
            read_f64(&mut pos)?,
            read_f64(&mut pos)?,
            read_f64(&mut pos)?,
            read_f64(&mut pos)?,
        ];
        let bias_u = read_f64(&mut pos)?;
        let tau_u = read_f64(&mut pos)?;

        let cal_name = read_str(&mut pos)?;
        let scale = read_f64(&mut pos)?;
        let shift = read_f64(&mut pos)?;
        let tau_exist = read_f64(&mut pos)?;
        let tau_type = read_f64(&mut pos)?;
        let min_feature_support_ratio = read_f64(&mut pos)?;
        let mut group_taus = [0.5; 4];
        let mut group_counts = [0usize; 4];
        for j in 0..4 {
            group_taus[j] = read_f64(&mut pos)?;
            group_counts[j] = read_u64(&mut pos)? as usize;
        }
        let cal = CalibratedPolicy {
            name: cal_name,
            scale,
            shift,
            tau_exist,
            tau_type,
            min_feature_support_ratio,
            group_taus,
            group_counts,
        };

        let mut w_pair = [0.0; 7];
        for w_p in &mut w_pair {
            *w_p = read_f64(&mut pos)?;
        }
        let bc_bias = read_f64(&mut pos)?;
        let suppress_threshold = read_f64(&mut pos)?;
        let bc3 = PairwiseBoundaryCompat {
            w_pair,
            bias: bc_bias,
            suppress_threshold,
        };

        Ok(Self {
            version,
            feature_abi_version,
            origin_tag,
            parity_verified,
            base_vocab_len,
            lane_mask_bits,
            ext_cfg_flags,
            keys,
            w_e,
            w_t,
            w_u,
            bias_e,
            bias_t,
            bias_u,
            tau_u,
            cal,
            bc3,
        })
    }

    pub fn serialized_payload_bytes(&self) -> usize {
        self.serialize_bytes().len()
    }
}

// -----------------------------------------------------------------------------
// Compiled Exact Kernel Engine
// -----------------------------------------------------------------------------

pub enum ExactLookupIndex {
    EkK0(HashMap<u64, u32>),
    EkK1(SortedKeyTable),
    EkK2(OpenAddrTable),
    EkK3(DenseHybridTable),
}

impl ExactLookupIndex {
    pub fn build(arch: LookupArch, keys: &[u64], base_vocab_len: u32) -> Self {
        let entries: Vec<(u64, u32)> = keys
            .iter()
            .enumerate()
            .map(|(i, &k)| (k, i as u32))
            .collect();
        match arch {
            LookupArch::EkK0SipHash => {
                let mut m = HashMap::with_capacity(entries.len());
                for (k, fid) in entries {
                    m.insert(k, fid);
                }
                Self::EkK0(m)
            }
            LookupArch::EkK1SortedBinary => Self::EkK1(SortedKeyTable::build(&entries)),
            LookupArch::EkK2OpenAddrFlat => Self::EkK2(OpenAddrTable::build(&entries)),
            LookupArch::EkK3DenseHybrid => {
                Self::EkK3(DenseHybridTable::build(&entries, base_vocab_len))
            }
        }
    }

    #[inline(always)]
    pub fn get(&self, key: u64) -> Option<u32> {
        match self {
            Self::EkK0(m) => m.get(&key).copied(),
            Self::EkK1(t) => t.get(key),
            Self::EkK2(t) => t.get(key),
            Self::EkK3(t) => t.get(key),
        }
    }

    pub fn table_bytes(&self) -> usize {
        match self {
            Self::EkK0(m) => m.capacity() * 16 + m.len() * 12,
            Self::EkK1(t) => t.bytes(),
            Self::EkK2(t) => t.bytes(),
            Self::EkK3(t) => t.bytes(),
        }
    }
}

pub struct CompiledExactKernel {
    pub lookup: ExactLookupIndex,
    pub lookup_arch: LookupArch,
    pub lane_mask: LaneMask,
    pub ext_cfg: ExtFeatureConfig,
    pub base_vocab_len: u32,
    pub w_e: Vec<f32>,
    pub w_t: Vec<[f32; 4]>,
    pub w_packed_5: Vec<[f32; 5]>,
    pub w_u: Vec<f64>,
    pub bias_e: f64,
    pub bias_t: [f64; 4],
    pub bias_u: f64,
    pub tau_u: f64,
    pub cal: CalibratedPolicy,
    pub bc3: PairwiseBoundaryCompat,
}

impl CompiledExactKernel {
    pub fn compile(gen: &PortableRecognitionGenerationV1, arch: LookupArch) -> Self {
        let lookup = ExactLookupIndex::build(arch, &gen.keys, gen.base_vocab_len);
        let mut w_packed_5 = Vec::with_capacity(gen.keys.len());
        for i in 0..gen.keys.len() {
            w_packed_5.push([
                gen.w_e[i],
                gen.w_t[i][0],
                gen.w_t[i][1],
                gen.w_t[i][2],
                gen.w_t[i][3],
            ]);
        }
        Self {
            lookup,
            lookup_arch: arch,
            lane_mask: LaneMask(gen.lane_mask_bits),
            ext_cfg: gen.ext_cfg(),
            base_vocab_len: gen.base_vocab_len,
            w_e: gen.w_e.clone(),
            w_t: gen.w_t.clone(),
            w_packed_5,
            w_u: gen.w_u.clone(),
            bias_e: gen.bias_e,
            bias_t: gen.bias_t,
            bias_u: gen.bias_u,
            tau_u: gen.tau_u,
            cal: gen.cal.clone(),
            bc3: gen.bc3.clone(),
        }
    }
}

/// Shared per-document token FID pre-resolution cache (`FR3`).
/// Pre-resolves unary token keys (`C0Surface` k=0/1, `C1Window` k=0..5, `C3Sentence` k=1,
/// `C4Section` k=0) ONCE per token `0..tokens.len()` without altering exact feature emission order!
pub struct SharedDocUnaryCache {
    pub tok_c0_u: Vec<u32>,
    pub tok_c0_first: Vec<u32>,
    pub tok_c1_l1: Vec<u32>,
    pub tok_c1_l2: Vec<u32>,
    pub tok_c1_l3: Vec<u32>,
    pub tok_c1_r1: Vec<u32>,
    pub tok_c1_r2: Vec<u32>,
    pub tok_c1_r3: Vec<u32>,
    pub tok_c3: Vec<u32>,
    pub tok_c3_idf_035: Vec<f32>,
    pub tok_c4: Vec<u32>,
    pub tok_c4_idf_025: Vec<f32>,
    pub bos_c1: [u32; 3],
    pub eos_c1: [u32; 3],
    pub oov_extras: (u32, u32, u32, u32, u32, u32, u32, u32, u32, u32),
}

impl SharedDocUnaryCache {
    #[inline]
    fn known_or_oov(norm_id: u32, base: u32) -> u32 {
        if norm_id < base {
            norm_id
        } else {
            OOV_SENTINEL
        }
    }

    pub fn build(ctx: &DocContext<'_>, idx: &ExactLookupIndex) -> Self {
        let n = ctx.tokens.len();
        let base = ctx.base_vocab_len;
        let look = |lane: FeatureLane, kind: u8, tid: u32| -> u32 {
            idx.get(pack_key(lane, kind, tid, 0)).unwrap_or(EMPTY_FID)
        };
        let oov_extras = (
            look(FeatureLane::C0Surface, 0, OOV_SENTINEL),
            look(FeatureLane::C0Surface, 1, OOV_SENTINEL),
            look(FeatureLane::C1Window, 0, OOV_SENTINEL),
            look(FeatureLane::C1Window, 1, OOV_SENTINEL),
            look(FeatureLane::C1Window, 2, OOV_SENTINEL),
            look(FeatureLane::C1Window, 3, OOV_SENTINEL),
            look(FeatureLane::C1Window, 4, OOV_SENTINEL),
            look(FeatureLane::C1Window, 5, OOV_SENTINEL),
            look(FeatureLane::C3Sentence, 1, OOV_SENTINEL),
            look(FeatureLane::C4Section, 0, OOV_SENTINEL),
        );
        let bos_c1 = [
            look(FeatureLane::C1Window, 0, BOS_SENTINEL),
            look(FeatureLane::C1Window, 1, BOS_SENTINEL),
            look(FeatureLane::C1Window, 2, BOS_SENTINEL),
        ];
        let eos_c1 = [
            look(FeatureLane::C1Window, 3, EOS_SENTINEL),
            look(FeatureLane::C1Window, 4, EOS_SENTINEL),
            look(FeatureLane::C1Window, 5, EOS_SENTINEL),
        ];

        let mut tok_c0_u = vec![EMPTY_FID; n];
        let mut tok_c0_first = vec![EMPTY_FID; n];
        let mut tok_c1_l1 = vec![EMPTY_FID; n];
        let mut tok_c1_l2 = vec![EMPTY_FID; n];
        let mut tok_c1_l3 = vec![EMPTY_FID; n];
        let mut tok_c1_r1 = vec![EMPTY_FID; n];
        let mut tok_c1_r2 = vec![EMPTY_FID; n];
        let mut tok_c1_r3 = vec![EMPTY_FID; n];
        let mut tok_c3 = vec![EMPTY_FID; n];
        let mut tok_c3_idf_035 = vec![0.0f32; n];
        let mut tok_c4 = vec![EMPTY_FID; n];
        let mut tok_c4_idf_025 = vec![0.0f32; n];

        for (i, tok) in ctx.tokens.iter().enumerate() {
            let tid = Self::known_or_oov(tok.norm_id, base);
            if tid == OOV_SENTINEL {
                tok_c0_u[i] = oov_extras.0;
                tok_c0_first[i] = oov_extras.1;
                tok_c1_l1[i] = oov_extras.2;
                tok_c1_l2[i] = oov_extras.3;
                tok_c1_l3[i] = oov_extras.4;
                tok_c1_r1[i] = oov_extras.5;
                tok_c1_r2[i] = oov_extras.6;
                tok_c1_r3[i] = oov_extras.7;
                tok_c3[i] = oov_extras.8;
                tok_c4[i] = oov_extras.9;
            } else {
                tok_c0_u[i] = look(FeatureLane::C0Surface, 0, tid);
                tok_c0_first[i] = look(FeatureLane::C0Surface, 1, tid);
                tok_c1_l1[i] = look(FeatureLane::C1Window, 0, tid);
                tok_c1_l2[i] = look(FeatureLane::C1Window, 1, tid);
                tok_c1_l3[i] = look(FeatureLane::C1Window, 2, tid);
                tok_c1_r1[i] = look(FeatureLane::C1Window, 3, tid);
                tok_c1_r2[i] = look(FeatureLane::C1Window, 4, tid);
                tok_c1_r3[i] = look(FeatureLane::C1Window, 5, tid);
                tok_c3[i] = look(FeatureLane::C3Sentence, 1, tid);
                tok_c4[i] = look(FeatureLane::C4Section, 0, tid);
            }
            let idfw = ctx.idf.get(tok.norm_id as usize).copied().unwrap_or(1.0);
            tok_c3_idf_035[i] = 0.35 * idfw;
            tok_c4_idf_025[i] = 0.25 * idfw;
        }

        Self {
            tok_c0_u,
            tok_c0_first,
            tok_c1_l1,
            tok_c1_l2,
            tok_c1_l3,
            tok_c1_r1,
            tok_c1_r2,
            tok_c1_r3,
            tok_c3,
            tok_c3_idf_035,
            tok_c4,
            tok_c4_idf_025,
            bos_c1,
            eos_c1,
            oov_extras,
        }
    }

    pub fn bytes(&self) -> usize {
        self.tok_c0_u.len() * (10 * 4 + 2 * 4)
    }
}

/// Emit resolved `(Option<fid>, value)` pairs in the **exact bit-identical order** of
/// `emit_candidate_features`, eliminating 90%+ of key packing and table lookups for `FR3`.
#[inline]
#[allow(clippy::too_many_arguments)]
pub fn emit_resolved_with_cache<F>(
    ctx: &DocContext<'_>,
    cand: &CandidateSpan,
    mask: LaneMask,
    cfg: ExtFeatureConfig,
    lidx: Option<&LocalCandidateIndex>,
    ci: usize,
    idx: &ExactLookupIndex,
    cache: &SharedDocUnaryCache,
    mut emit: F,
) where
    F: FnMut(Option<u32>, f32),
{
    if cfg.case_invariant_shape
        || cfg.char_affixes
        || cfg.context_backoff
        || cfg.mask_surface_identity
        || cfg.mask_orthography
    {
        // Clean safe fallback for non-PARENT_EXACT future configs (e.g. generalized extensions):
        emit_extended_features(ctx, cand, mask, cfg, None, |k, v| emit(idx.get(k), v));
        if cfg.boundary_relations_c5 {
            if let Some(li) = lidx {
                emit_c5_boundary_features(li, ci, cand, |k, v| emit(idx.get(k), v));
            }
        }
        return;
    }

    let ts = cand.tok_start as usize;
    let te = cand.tok_end as usize;
    let tokens = ctx.tokens;
    if ts >= te || te > tokens.len() {
        return;
    }
    let sid = (cand.sentence_id as usize).min(ctx.sent_token_bounds.len().saturating_sub(1));
    let (s_start, s_end) = ctx.sent_token_bounds[sid];
    let base = ctx.base_vocab_len;

    if mask.contains(FeatureLane::C0Shape) {
        let len_bucket = (te - ts).min(6) as u32;
        emit(
            idx.get(pack_key(FeatureLane::C0Shape, 0, len_bucket, 0)),
            1.0,
        );

        let first_shape = tokens[ts].shape as u32;
        let last_shape = tokens[te - 1].shape as u32;
        let mut all_title = true;
        let mut all_lower = true;
        let mut any_digit = false;
        let mut oov_cnt = 0usize;
        for t in &tokens[ts..te] {
            if (t.shape & crate::token::SHAPE_UPPER_START) == 0 {
                all_title = false;
            }
            if (t.shape & (crate::token::SHAPE_UPPER_START | crate::token::SHAPE_ALL_UPPER)) != 0 {
                all_lower = false;
            }
            if (t.shape & crate::token::SHAPE_HAS_DIGIT) != 0 {
                any_digit = true;
            }
            if t.norm_id >= base {
                oov_cnt += 1;
            }
        }
        emit(
            idx.get(pack_key(FeatureLane::C0Shape, 1, first_shape, 0)),
            1.0,
        );
        emit(
            idx.get(pack_key(FeatureLane::C0Shape, 2, last_shape, 0)),
            1.0,
        );
        emit(
            idx.get(pack_key(
                FeatureLane::C0Shape,
                3,
                u32::from(all_title),
                u32::from(all_lower),
            )),
            1.0,
        );
        emit(
            idx.get(pack_key(
                FeatureLane::C0Shape,
                4,
                u32::from(ts == s_start),
                u32::from(te == s_end),
            )),
            1.0,
        );
        let oov_bucket = if oov_cnt == 0 {
            0
        } else if oov_cnt < (te - ts) {
            1
        } else {
            2
        };
        emit(
            idx.get(pack_key(
                FeatureLane::C0Shape,
                5,
                oov_bucket,
                u32::from(any_digit),
            )),
            1.0,
        );
    }

    if mask.contains(FeatureLane::C0Surface) {
        let mut prev_id: Option<u32> = None;
        for (pos_in_span, t) in tokens[ts..te].iter().enumerate() {
            let abs_i = ts + pos_in_span;
            let f0 = cache.tok_c0_u[abs_i];
            emit(if f0 == EMPTY_FID { None } else { Some(f0) }, 1.0);
            if pos_in_span == 0 {
                let f1 = cache.tok_c0_first[abs_i];
                emit(if f1 == EMPTY_FID { None } else { Some(f1) }, 1.0);
            }
            let tid = SharedDocUnaryCache::known_or_oov(t.norm_id, base);
            if let Some(p) = prev_id {
                emit(idx.get(pack_key(FeatureLane::C0Surface, 2, p, tid)), 1.0);
            }
            prev_id = Some(tid);
        }
    }

    let opt = |f: u32| if f == EMPTY_FID { None } else { Some(f) };

    if mask.contains(FeatureLane::C1Window) {
        emit(
            opt(if ts > s_start {
                cache.tok_c1_l1[ts - 1]
            } else {
                cache.bos_c1[0]
            }),
            1.0,
        );
        emit(
            opt(if ts > s_start + 1 {
                cache.tok_c1_l2[ts - 2]
            } else {
                cache.bos_c1[1]
            }),
            0.7,
        );
        emit(
            opt(if ts > s_start + 2 {
                cache.tok_c1_l3[ts - 3]
            } else {
                cache.bos_c1[2]
            }),
            0.5,
        );
        emit(
            opt(if te < s_end {
                cache.tok_c1_r1[te]
            } else {
                cache.eos_c1[0]
            }),
            1.0,
        );
        emit(
            opt(if te + 1 < s_end {
                cache.tok_c1_r2[te + 1]
            } else {
                cache.eos_c1[1]
            }),
            0.7,
        );
        emit(
            opt(if te + 2 < s_end {
                cache.tok_c1_r3[te + 2]
            } else {
                cache.eos_c1[2]
            }),
            0.5,
        );

        let l1_shape = if ts > s_start {
            tokens[ts - 1].shape as u32
        } else {
            255
        };
        let r1_shape = if te < s_end {
            tokens[te].shape as u32
        } else {
            255
        };
        emit(
            idx.get(pack_key(FeatureLane::C1Window, 6, l1_shape, r1_shape)),
            1.0,
        );

        let before = ctx
            .text
            .as_bytes()
            .get(..cand.start_byte as usize)
            .unwrap_or(&[]);
        let after = ctx
            .text
            .as_bytes()
            .get(cand.end_byte as usize..)
            .unwrap_or(&[]);
        let r_comma = u32::from(after.first().copied() == Some(b','));
        let l_quote =
            u32::from(before.ends_with("\u{201C}".as_bytes()) || before.last() == Some(&b'"'));
        let r_quote = u32::from(
            after.starts_with(".\u{201D}".as_bytes())
                || after.starts_with("\u{201D}".as_bytes())
                || after.starts_with("\"".as_bytes()),
        );
        emit(
            idx.get(pack_key(
                FeatureLane::C1Window,
                7,
                r_comma,
                l_quote | (r_quote << 1),
            )),
            1.0,
        );
    }

    if mask.has_bits(LaneMask::C2_TOKEN_PAIRS) {
        let l1 = if ts > s_start {
            SharedDocUnaryCache::known_or_oov(tokens[ts - 1].norm_id, base)
        } else {
            BOS_SENTINEL
        };
        let l2 = if ts > s_start + 1 {
            SharedDocUnaryCache::known_or_oov(tokens[ts - 2].norm_id, base)
        } else {
            BOS_SENTINEL
        };
        let r1 = if te < s_end {
            SharedDocUnaryCache::known_or_oov(tokens[te].norm_id, base)
        } else {
            EOS_SENTINEL
        };
        let r2 = if te + 1 < s_end {
            SharedDocUnaryCache::known_or_oov(tokens[te + 1].norm_id, base)
        } else {
            EOS_SENTINEL
        };
        emit(idx.get(pack_key(FeatureLane::C2Frame, 0, l1, r1)), 1.0);
        emit(idx.get(pack_key(FeatureLane::C2Frame, 1, l2, l1)), 1.0);
        emit(idx.get(pack_key(FeatureLane::C2Frame, 2, r1, r2)), 1.0);
        emit(idx.get(pack_key(FeatureLane::C2Frame, 3, l2, r1)), 0.8);
        emit(idx.get(pack_key(FeatureLane::C2Frame, 4, l1, r2)), 0.8);
    }
    if mask.has_bits(LaneMask::C2_NEGATION) && ctx.sent_negated[sid] {
        emit(idx.get(pack_key(FeatureLane::C2Frame, 5, 1, 0)), 1.0);
    }
    if mask.has_bits(LaneMask::C2_PATTERN_ID) && cand.pattern_id != u32::MAX {
        emit(
            idx.get(pack_key(FeatureLane::C2Frame, 6, cand.pattern_id, 0)),
            0.8,
        );
    }

    if mask.contains(FeatureLane::C3Sentence) {
        let len_bin = ((s_end - s_start) / 6).min(15) as u32;
        emit(
            idx.get(pack_key(FeatureLane::C3Sentence, 0, len_bin, 0)),
            1.0,
        );
        let bag_scale = 1.0 / ((s_end - s_start).saturating_sub(te - ts).max(1) as f32).sqrt();
        for abs_idx in s_start..s_end {
            if abs_idx >= ts && abs_idx < te {
                continue;
            }
            let w = (cache.tok_c3_idf_035[abs_idx] * bag_scale).min(0.8);
            emit(opt(cache.tok_c3[abs_idx]), w);
        }
    }

    if mask.contains(FeatureLane::C4Section) {
        let target_sec = ctx.sent_to_section[sid];
        let lo_s = sid.saturating_sub(2);
        let hi_s = (sid + 2).min(ctx.sent_token_bounds.len().saturating_sub(1));
        let mut sec_tok_cnt = 0usize;
        for s_idx in lo_s..=hi_s {
            if ctx.sent_to_section[s_idx] != target_sec && (s_idx as isize - sid as isize).abs() > 1
            {
                continue;
            }
            let (b0, b1) = ctx.sent_token_bounds[s_idx];
            sec_tok_cnt += b1.saturating_sub(b0);
        }
        let sec_scale = 1.0 / (sec_tok_cnt.saturating_sub(te - ts).max(1) as f32).sqrt();
        for s_idx in lo_s..=hi_s {
            if ctx.sent_to_section[s_idx] != target_sec && (s_idx as isize - sid as isize).abs() > 1
            {
                continue;
            }
            let (b0, b1) = ctx.sent_token_bounds[s_idx];
            for abs_idx in b0..b1 {
                if abs_idx >= ts && abs_idx < te {
                    continue;
                }
                let w = (cache.tok_c4_idf_025[abs_idx] * sec_scale).min(0.5);
                emit(opt(cache.tok_c4[abs_idx]), w);
            }
        }
    }
}

// -----------------------------------------------------------------------------
// Exact Document Recognition Output & Detailed Decision Trace (for EK4 Parity!)
// -----------------------------------------------------------------------------

#[derive(Clone, Debug, PartialEq)]
pub struct CandidateTrace {
    pub start_byte: u32,
    pub end_byte: u32,
    pub known_feats: usize,
    pub total_feats: usize,
    pub z_e: f64,
    pub q: f64,
    pub disposition: RecognitionDisposition,
    pub type_conf: f64,
    pub active_after_bc: bool,
    pub u_onto: Option<f64>,
    pub z_t_opt: Option<[f64; 4]>,
}

#[derive(Clone, Debug)]
pub struct DocKernelOutput {
    pub num_candidates: usize,
    pub active_count: usize,
    pub span_fingerprint: u64,
    pub traces: Option<Vec<CandidateTrace>>,
    pub lookup_cache_bytes: usize,
}

impl CompiledExactKernel {
    #[inline]
    fn emit_and_lookup<F>(
        &self,
        ctx: &DocContext<'_>,
        cand: &CandidateSpan,
        lidx: Option<&LocalCandidateIndex>,
        ci: usize,
        mut f: F,
    ) where
        F: FnMut(Option<u32>, f32),
    {
        emit_extended_features(ctx, cand, self.lane_mask, self.ext_cfg, None, |k, v| {
            f(self.lookup.get(k), v);
        });
        if self.ext_cfg.boundary_relations_c5 {
            if let Some(li) = lidx {
                emit_c5_boundary_features(li, ci, cand, |k, v| {
                    f(self.lookup.get(k), v);
                });
            }
        }
    }

    pub fn execute_document(
        &self,
        arm: KernelArmConfig,
        text: &str,
        ctx: &DocContext<'_>,
        spans: &[CandidateSpan],
        lidx: &LocalCandidateIndex,
        record_traces: bool,
    ) -> DocKernelOutput {
        let mut active = Vec::with_capacity(spans.len());
        let mut qs = Vec::with_capacity(spans.len());
        let mut traces = if record_traces {
            Some(Vec::with_capacity(spans.len()))
        } else {
            None
        };

        let doc_cache = if arm.reuse == ReuseMode::Fr3SharedDocUnaryAndFused {
            Some(SharedDocUnaryCache::build(ctx, &self.lookup))
        } else {
            None
        };
        let lookup_cache_bytes = doc_cache.as_ref().map_or(0, SharedDocUnaryCache::bytes);

        if arm.reuse == ReuseMode::Fr1RetainedDocFids {
            // `FR1`: Retain resolved `(fid, v)` + `(known, total)` up front per candidate across the doc.
            type CandFeatsEntry = (Vec<(u32, f32)>, usize, usize);
            let mut per_cand: Vec<CandFeatsEntry> = Vec::with_capacity(spans.len());
            for (ci, c) in spans.iter().enumerate() {
                let mut fids = Vec::with_capacity(64);
                let mut known = 0usize;
                let mut total = 0usize;
                self.emit_and_lookup(ctx, c, Some(lidx), ci, |fid_opt, v| {
                    total += 1;
                    if let Some(fid) = fid_opt {
                        known += 1;
                        fids.push((fid, v));
                    }
                });
                per_cand.push((fids, known, total));
            }
            for (ci, c) in spans.iter().enumerate() {
                let (ref fids, known, total) = per_cand[ci];
                let mut z_e = self.bias_e;
                for &(fid, v) in fids {
                    z_e += (self.w_e[fid as usize] as f64) * (v as f64);
                }
                let og = obs_group_for_span(text, c, Some(lidx), ci);
                let q = self.cal.apply_exist_prob(z_e);
                let tau = if self.cal.group_counts[og.min(3)] >= 20 {
                    self.cal.group_taus[og.min(3)]
                } else {
                    self.cal.tau_exist
                };

                let (sk, st) = if arm.use_exact_support_ratio {
                    (known, total)
                } else {
                    (10, 10)
                };

                let mut disp = RecognitionDisposition::NonEntity;
                let mut type_conf = 0.0;
                let mut u_val = None;
                let mut z_t_opt = None;

                if arm.schedule == ScheduleMode::FullEager5ChPlusU4
                    || arm.schedule == ScheduleMode::DiagnosticAll6Ch
                {
                    let mut z_t = self.bias_t;
                    for &(fid, v) in fids {
                        let wt = self.w_t[fid as usize];
                        let fv = v as f64;
                        z_t[0] += (wt[0] as f64) * fv;
                        z_t[1] += (wt[1] as f64) * fv;
                        z_t[2] += (wt[2] as f64) * fv;
                        z_t[3] += (wt[3] as f64) * fv;
                    }
                    let (d, qd, tc) = self.cal.decide_disposition(z_e, z_t, sk, st, og);
                    disp = d;
                    type_conf = tc;
                    z_t_opt = Some(z_t);
                    debug_assert!((qd - q).abs() < 1e-12);
                    if d.is_admitted_entity() || arm.schedule == ScheduleMode::DiagnosticAll6Ch {
                        let mut z_u = self.bias_u;
                        for &(fid, v) in fids {
                            z_u += self.w_u[fid as usize] * (v as f64);
                        }
                        u_val = Some(stable_sigmoid(z_u).unwrap_or(0.5));
                    }
                } else if q >= tau {
                    // Deferred: compute W_t and U4 strictly from retained fids!
                    let mut z_t = self.bias_t;
                    let mut z_u = self.bias_u;
                    for &(fid, v) in fids {
                        let i = fid as usize;
                        let wt = self.w_t[i];
                        let fv = v as f64;
                        z_t[0] += (wt[0] as f64) * fv;
                        z_t[1] += (wt[1] as f64) * fv;
                        z_t[2] += (wt[2] as f64) * fv;
                        z_t[3] += (wt[3] as f64) * fv;
                        z_u += self.w_u[i] * fv;
                    }
                    let (d, _, tc) = self.cal.decide_disposition(z_e, z_t, sk, st, og);
                    disp = d;
                    type_conf = tc;
                    z_t_opt = Some(z_t);
                    u_val = Some(stable_sigmoid(z_u).unwrap_or(0.5));
                }

                let is_adm = disp.is_admitted_entity();
                active.push(is_adm);
                qs.push(q);
                if let Some(ref mut tr) = traces {
                    tr.push(CandidateTrace {
                        start_byte: c.start_byte,
                        end_byte: c.end_byte,
                        known_feats: known,
                        total_feats: total,
                        z_e,
                        q,
                        disposition: disp,
                        type_conf,
                        active_after_bc: is_adm,
                        u_onto: u_val,
                        z_t_opt,
                    });
                }
            }
        } else if arm.defer_past_bc3
            && arm.boundary == BoundaryMode::Bc3Pairwise
            && arm.schedule == ScheduleMode::DeferredAfterAdmission
        {
            // Experimental EK2-B: evaluate w_e ONLY -> BC3 -> evaluate W_t + U4 only for surviving active entities!
            let mut z_es = Vec::with_capacity(spans.len());
            let mut kn_tot = Vec::with_capacity(spans.len());
            for (ci, c) in spans.iter().enumerate() {
                let mut z_e = self.bias_e;
                let mut known = 0usize;
                let mut total = 0usize;
                if let Some(ref cache) = doc_cache {
                    emit_resolved_with_cache(
                        ctx,
                        c,
                        self.lane_mask,
                        self.ext_cfg,
                        Some(lidx),
                        ci,
                        &self.lookup,
                        cache,
                        |fid_opt, v| {
                            total += 1;
                            if let Some(fid) = fid_opt {
                                known += 1;
                                z_e += (self.w_e[fid as usize] as f64) * (v as f64);
                            }
                        },
                    );
                } else {
                    self.emit_and_lookup(ctx, c, Some(lidx), ci, |fid_opt, v| {
                        total += 1;
                        if let Some(fid) = fid_opt {
                            known += 1;
                            z_e += (self.w_e[fid as usize] as f64) * (v as f64);
                        }
                    });
                }
                let og = obs_group_for_span(text, c, Some(lidx), ci);
                let q = self.cal.apply_exist_prob(z_e);
                let tau = if self.cal.group_counts[og.min(3)] >= 20 {
                    self.cal.group_taus[og.min(3)]
                } else {
                    self.cal.tau_exist
                };
                active.push(q >= tau);
                qs.push(q);
                z_es.push((z_e, og));
                kn_tot.push((known, total));
            }

            // Apply BC3 first (zero dependence on W_t or U4!).
            let mut order: Vec<usize> = (0..spans.len()).filter(|&i| active[i]).collect();
            order.sort_unstable_by_key(|&i| (spans[i].start_byte, spans[i].end_byte));
            for pa in 0..order.len() {
                let i = order[pa];
                for &j in order.iter().skip(pa + 1) {
                    if spans[j].start_byte >= spans[i].end_byte {
                        break;
                    }
                    if self
                        .bc3
                        .should_suppress_a_for_b(&spans[i], qs[i], &spans[j], qs[j])
                    {
                        active[i] = false;
                    }
                    if self
                        .bc3
                        .should_suppress_a_for_b(&spans[j], qs[j], &spans[i], qs[i])
                    {
                        active[j] = false;
                    }
                }
            }

            // Evaluate W_t + U4 STRICTLY on BC3-surviving active entities!
            for (ci, c) in spans.iter().enumerate() {
                let (z_e, og) = z_es[ci];
                let (known, total) = kn_tot[ci];
                let mut disp = RecognitionDisposition::NonEntity;
                let mut type_conf = 0.0;
                let mut u_val = None;
                let mut z_t_opt = None;
                if active[ci] {
                    let mut z_t = self.bias_t;
                    let mut z_u = self.bias_u;
                    if let Some(ref cache) = doc_cache {
                        emit_resolved_with_cache(
                            ctx,
                            c,
                            self.lane_mask,
                            self.ext_cfg,
                            Some(lidx),
                            ci,
                            &self.lookup,
                            cache,
                            |fid_opt, v| {
                                if let Some(fid) = fid_opt {
                                    let i = fid as usize;
                                    let wt = self.w_t[i];
                                    let fv = v as f64;
                                    z_t[0] += (wt[0] as f64) * fv;
                                    z_t[1] += (wt[1] as f64) * fv;
                                    z_t[2] += (wt[2] as f64) * fv;
                                    z_t[3] += (wt[3] as f64) * fv;
                                    z_u += self.w_u[i] * fv;
                                }
                            },
                        );
                    } else {
                        self.emit_and_lookup(ctx, c, Some(lidx), ci, |fid_opt, v| {
                            if let Some(fid) = fid_opt {
                                let i = fid as usize;
                                let wt = self.w_t[i];
                                let fv = v as f64;
                                z_t[0] += (wt[0] as f64) * fv;
                                z_t[1] += (wt[1] as f64) * fv;
                                z_t[2] += (wt[2] as f64) * fv;
                                z_t[3] += (wt[3] as f64) * fv;
                                z_u += self.w_u[i] * fv;
                            }
                        });
                    }
                    let (sk, st) = if arm.use_exact_support_ratio {
                        (known, total)
                    } else {
                        (10, 10)
                    };
                    let (d, _, tc) = self.cal.decide_disposition(z_e, z_t, sk, st, og);
                    disp = d;
                    type_conf = tc;
                    z_t_opt = Some(z_t);
                    u_val = Some(stable_sigmoid(z_u).unwrap_or(0.5));
                    std::hint::black_box(&disp);
                    std::hint::black_box(u_val);
                }
                if let Some(ref mut tr) = traces {
                    tr.push(CandidateTrace {
                        start_byte: c.start_byte,
                        end_byte: c.end_byte,
                        known_feats: known,
                        total_feats: total,
                        z_e,
                        q: qs[ci],
                        disposition: disp,
                        type_conf,
                        active_after_bc: active[ci],
                        u_onto: u_val,
                        z_t_opt,
                    });
                }
            }

            let out_cnt = active.iter().filter(|&&b| b).count();
            let mut fp = 0u64;
            for (ci, c) in spans.iter().enumerate() {
                if active[ci] {
                    fp = fp.wrapping_mul(131).wrapping_add(c.start_byte as u64);
                }
            }
            return DocKernelOutput {
                num_candidates: spans.len(),
                active_count: out_cnt,
                span_fingerprint: fp,
                traces,
                lookup_cache_bytes,
            };
        } else {
            // Standard candidate loop for FullEager5ChPlusU4, DeferredAfterAdmission, DiagnosticAll6Ch,
            // covering FR0 (separate streams), FR2 (admitted fused re-emit), FR3 (doc cache + fused re-emit).
            for (ci, c) in spans.iter().enumerate() {
                let og = obs_group_for_span(text, c, Some(lidx), ci);
                let mut known = 0usize;
                let mut total = 0usize;
                let mut z_e = self.bias_e;
                let mut z_t = self.bias_t;
                let mut u_val = None;
                let mut z_t_opt = None;

                let (d, q, tc) = match arm.schedule {
                    ScheduleMode::FullEager5ChPlusU4 | ScheduleMode::DiagnosticAll6Ch => {
                        if let Some(ref cache) = doc_cache {
                            emit_resolved_with_cache(
                                ctx,
                                c,
                                self.lane_mask,
                                self.ext_cfg,
                                Some(lidx),
                                ci,
                                &self.lookup,
                                cache,
                                |fid_opt, v| {
                                    total += 1;
                                    if let Some(fid) = fid_opt {
                                        known += 1;
                                        let w = self.w_packed_5[fid as usize];
                                        let fv = v as f64;
                                        z_e += (w[0] as f64) * fv;
                                        z_t[0] += (w[1] as f64) * fv;
                                        z_t[1] += (w[2] as f64) * fv;
                                        z_t[2] += (w[3] as f64) * fv;
                                        z_t[3] += (w[4] as f64) * fv;
                                    }
                                },
                            );
                        } else {
                            self.emit_and_lookup(ctx, c, Some(lidx), ci, |fid_opt, v| {
                                total += 1;
                                if let Some(fid) = fid_opt {
                                    known += 1;
                                    let w = self.w_packed_5[fid as usize];
                                    let fv = v as f64;
                                    z_e += (w[0] as f64) * fv;
                                    z_t[0] += (w[1] as f64) * fv;
                                    z_t[1] += (w[2] as f64) * fv;
                                    z_t[2] += (w[3] as f64) * fv;
                                    z_t[3] += (w[4] as f64) * fv;
                                }
                            });
                        }
                        z_t_opt = Some(z_t);
                        let (sk, st) = if arm.use_exact_support_ratio {
                            (known, total)
                        } else {
                            (10, 10)
                        };
                        let res = self.cal.decide_disposition(z_e, z_t, sk, st, og);
                        if res.0.is_admitted_entity()
                            || arm.schedule == ScheduleMode::DiagnosticAll6Ch
                        {
                            let mut z_u = self.bias_u;
                            if let Some(ref cache) = doc_cache {
                                emit_resolved_with_cache(
                                    ctx,
                                    c,
                                    self.lane_mask,
                                    self.ext_cfg,
                                    Some(lidx),
                                    ci,
                                    &self.lookup,
                                    cache,
                                    |fid_opt, v| {
                                        if let Some(fid) = fid_opt {
                                            z_u += self.w_u[fid as usize] * (v as f64);
                                        }
                                    },
                                );
                            } else {
                                self.emit_and_lookup(ctx, c, Some(lidx), ci, |fid_opt, v| {
                                    if let Some(fid) = fid_opt {
                                        z_u += self.w_u[fid as usize] * (v as f64);
                                    }
                                });
                            }
                            u_val = Some(stable_sigmoid(z_u).unwrap_or(0.5));
                        }
                        res
                    }
                    ScheduleMode::DeferredAfterAdmission => {
                        // Hot phase 1: score admission `w_e` (`f32`) ONLY.
                        if let Some(ref cache) = doc_cache {
                            emit_resolved_with_cache(
                                ctx,
                                c,
                                self.lane_mask,
                                self.ext_cfg,
                                Some(lidx),
                                ci,
                                &self.lookup,
                                cache,
                                |fid_opt, v| {
                                    total += 1;
                                    if let Some(fid) = fid_opt {
                                        known += 1;
                                        z_e += (self.w_e[fid as usize] as f64) * (v as f64);
                                    }
                                },
                            );
                        } else {
                            self.emit_and_lookup(ctx, c, Some(lidx), ci, |fid_opt, v| {
                                total += 1;
                                if let Some(fid) = fid_opt {
                                    known += 1;
                                    z_e += (self.w_e[fid as usize] as f64) * (v as f64);
                                }
                            });
                        }

                        let q = self.cal.apply_exist_prob(z_e);
                        let tau = if self.cal.group_counts[og.min(3)] >= 20 {
                            self.cal.group_taus[og.min(3)]
                        } else {
                            self.cal.tau_exist
                        };
                        if q < tau {
                            (RecognitionDisposition::NonEntity, q, 0.0)
                        } else {
                            let mut z_u = self.bias_u;
                            if arm.reuse == ReuseMode::Fr0SeparateHeads {
                                // `FR0` un-fused: compute `W_t` in pass 2 and `U4` in pass 3.
                                self.emit_and_lookup(ctx, c, Some(lidx), ci, |fid_opt, v| {
                                    if let Some(fid) = fid_opt {
                                        let wt = self.w_t[fid as usize];
                                        let fv = v as f64;
                                        z_t[0] += (wt[0] as f64) * fv;
                                        z_t[1] += (wt[1] as f64) * fv;
                                        z_t[2] += (wt[2] as f64) * fv;
                                        z_t[3] += (wt[3] as f64) * fv;
                                    }
                                });
                                self.emit_and_lookup(ctx, c, Some(lidx), ci, |fid_opt, v| {
                                    if let Some(fid) = fid_opt {
                                        z_u += self.w_u[fid as usize] * (v as f64);
                                    }
                                });
                            } else if let Some(ref cache) = doc_cache {
                                // `FR3`: fused `W_t + U4` pass using pre-resolved unary doc cache.
                                emit_resolved_with_cache(
                                    ctx,
                                    c,
                                    self.lane_mask,
                                    self.ext_cfg,
                                    Some(lidx),
                                    ci,
                                    &self.lookup,
                                    cache,
                                    |fid_opt, v| {
                                        if let Some(fid) = fid_opt {
                                            let i = fid as usize;
                                            let wt = self.w_t[i];
                                            let fv = v as f64;
                                            z_t[0] += (wt[0] as f64) * fv;
                                            z_t[1] += (wt[1] as f64) * fv;
                                            z_t[2] += (wt[2] as f64) * fv;
                                            z_t[3] += (wt[3] as f64) * fv;
                                            z_u += self.w_u[i] * fv;
                                        }
                                    },
                                );
                            } else {
                                // `FR2`: fused `W_t + U4` single re-emission pass for admitted only!
                                self.emit_and_lookup(ctx, c, Some(lidx), ci, |fid_opt, v| {
                                    if let Some(fid) = fid_opt {
                                        let i = fid as usize;
                                        let wt = self.w_t[i];
                                        let fv = v as f64;
                                        z_t[0] += (wt[0] as f64) * fv;
                                        z_t[1] += (wt[1] as f64) * fv;
                                        z_t[2] += (wt[2] as f64) * fv;
                                        z_t[3] += (wt[3] as f64) * fv;
                                        z_u += self.w_u[i] * fv;
                                    }
                                });
                            }
                            z_t_opt = Some(z_t);
                            u_val = Some(stable_sigmoid(z_u).unwrap_or(0.5));
                            let (sk, st) = if arm.use_exact_support_ratio {
                                (known, total)
                            } else {
                                (10, 10)
                            };
                            self.cal.decide_disposition(z_e, z_t, sk, st, og)
                        }
                    }
                };

                std::hint::black_box(u_val);
                let is_adm = d.is_admitted_entity();
                active.push(is_adm);
                qs.push(q);
                if let Some(ref mut tr) = traces {
                    tr.push(CandidateTrace {
                        start_byte: c.start_byte,
                        end_byte: c.end_byte,
                        known_feats: known,
                        total_feats: total,
                        z_e,
                        q,
                        disposition: d,
                        type_conf: tc,
                        active_after_bc: is_adm,
                        u_onto: u_val,
                        z_t_opt,
                    });
                }
            }
        }

        if arm.boundary == BoundaryMode::Bc3Pairwise {
            let mut order: Vec<usize> = (0..spans.len()).filter(|&i| active[i]).collect();
            order.sort_unstable_by_key(|&i| (spans[i].start_byte, spans[i].end_byte));
            for pa in 0..order.len() {
                let i = order[pa];
                for &j in order.iter().skip(pa + 1) {
                    if spans[j].start_byte >= spans[i].end_byte {
                        break;
                    }
                    if self
                        .bc3
                        .should_suppress_a_for_b(&spans[i], qs[i], &spans[j], qs[j])
                    {
                        active[i] = false;
                    }
                    if self
                        .bc3
                        .should_suppress_a_for_b(&spans[j], qs[j], &spans[i], qs[i])
                    {
                        active[j] = false;
                    }
                }
            }
            if let Some(ref mut tr) = traces {
                for (ci, &act) in active.iter().enumerate() {
                    tr[ci].active_after_bc = act;
                }
            }
        }

        let mut out_cnt = 0usize;
        let mut fp = 0u64;
        for (ci, c) in spans.iter().enumerate() {
            if active[ci] {
                out_cnt += 1;
                fp = fp.wrapping_mul(131).wrapping_add(c.start_byte as u64);
            }
        }
        DocKernelOutput {
            num_candidates: spans.len(),
            active_count: out_cnt,
            span_fingerprint: fp,
            traces,
            lookup_cache_bytes,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_lookup_tables_adversarial_keys_and_empty_rows() {
        let empty_entries: Vec<(u64, u32)> = Vec::new();
        let e_k2 = OpenAddrTable::build(&empty_entries);
        let e_k1 = SortedKeyTable::build(&empty_entries);
        let e_k3 = DenseHybridTable::build(&empty_entries, 128);
        assert_eq!(e_k2.get(0), None);
        assert_eq!(e_k2.get(u64::MAX), None);
        assert_eq!(e_k1.get(0), None);
        assert_eq!(e_k3.get(0), None);
        assert_eq!(e_k3.get(u64::MAX), None);

        // Construct deliberate hash collisions modulo table size AND extreme edge keys `0` & `u64::MAX`!
        let mut entries: Vec<(u64, u32)> = vec![
            (0u64, 0),
            (1u64, 1),
            (u64::MAX, 2),
            (u64::MAX - 1, 3),
            (pack_key(FeatureLane::C0Shape, 0, 3, 0), 4),
            (pack_key(FeatureLane::C1Window, 0, 12, 0), 5),
            (pack_key(FeatureLane::C2Frame, 0, 12, 99), 6),
            (pack_key(FeatureLane::C3Sentence, 1, OOV_SENTINEL, 0), 7),
        ];
        // Add keys sharing low 10 bits of mix64 with key `4` to force linear probing chains.
        let target_low = mix64(entries[4].0) & 63;
        let mut extra = 0xDEAD_0000u64;
        let mut fid = 8u32;
        while fid < 40 {
            if (mix64(extra) & 63) == target_low {
                entries.push((extra, fid));
                fid += 1;
            }
            extra += 1;
        }

        let map: HashMap<u64, u32> = entries.iter().copied().collect();
        let k1 = SortedKeyTable::build(&entries);
        let k2 = OpenAddrTable::build(&entries);
        let k3 = DenseHybridTable::build(&entries, 128);

        for &(k, v) in &entries {
            assert_eq!(map.get(&k).copied(), Some(v));
            assert_eq!(k1.get(k), Some(v));
            assert_eq!(k2.get(k), Some(v));
            assert_eq!(k3.get(k), Some(v));
        }
        // Negative OOV checks: neighbors of every key must NOT false-hit!
        for &(k, _) in &entries {
            let mut probe = k.wrapping_add(1);
            if !map.contains_key(&probe) {
                assert_eq!(k1.get(probe), None);
                assert_eq!(k2.get(probe), None);
                assert_eq!(k3.get(probe), None);
            }
            probe = k ^ (1u64 << 63);
            if !map.contains_key(&probe) {
                assert_eq!(k1.get(probe), None);
                assert_eq!(k2.get(probe), None);
                assert_eq!(k3.get(probe), None);
            }
        }
    }
}
