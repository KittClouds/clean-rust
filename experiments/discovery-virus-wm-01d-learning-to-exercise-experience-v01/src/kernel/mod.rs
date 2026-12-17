//! DV-RV-01 Exact Execution Kernel (`EK-K2` OpenAddr, `EK-K3` DenseHybrid,
//! `FR3` SharedDocBaseUnaryCache, Zero-Alloc `RF3`/`RF1`, and Deferred `OperationalExact`).
//!
//! Preserves 100% bit/decision-exactness against `head_abi::ComposedCapsule::execute_hashmap_undeferred_ref`
//! on DV VII's composed 35,123-feature 3-namespace architecture (`Base + RF3 + RF1`).

use std::time::Instant;

use crate::candidates::CandidateSpan;
use crate::corpus_synth::EntityClass;
use crate::features::{pack_key, DocContext, FeatureLane};
use crate::head_abi::{ComposedCapsule, ExecutedSpan, HeadSpecificConfig, HeadSpecificUniverse};
use crate::kernel_m2::{stable_log_softmax_4, stable_sigmoid, RecognitionDisposition};
use crate::token::TokenSpan;

/// Sentinel for absent feature IDs in flat and open-addressed lookup tables.
pub const EMPTY_FID: u32 = u32::MAX;

const OOV_SENTINEL: u32 = 0x0FFF_FFFE;
const BOS_SENTINEL: u32 = 0x0FFF_FFFD;
const EOS_SENTINEL: u32 = 0x0FFF_FFFC;

/// Unary Base feature slot indices in `SharedDocBaseUnaryCache` and `DenseHybridTable`.
pub const UNARY_C0_SURF0: usize = 0;
pub const UNARY_C0_SURF1: usize = 1;
pub const UNARY_C1_L1: usize = 2;
pub const UNARY_C1_L2: usize = 3;
pub const UNARY_C1_L3: usize = 4;
pub const UNARY_C1_R1: usize = 5;
pub const UNARY_C1_R2: usize = 6;
pub const UNARY_C1_R3: usize = 7;
pub const UNARY_C3_WORD: usize = 8;
pub const UNARY_C4_WORD: usize = 9;
pub const NUM_UNARY_SLOTS: usize = 10;

/// SplitMix64 `mix64` hash mixer for `EK-K2`-style open-addressed tables.
#[inline(always)]
pub const fn mix64(mut x: u64) -> u64 {
    x ^= x >> 30;
    x = x.wrapping_mul(0xbf58_476d_1ce4_e5b9);
    x ^= x >> 27;
    x = x.wrapping_mul(0x94d0_49bb_1331_11eb);
    x ^= x >> 31;
    x
}

/// FNV-1a tagged 64-bit key hash matching `head_abi::fnv1a_tag` bit-for-bit.
#[inline(always)]
pub fn fnv1a_tag(tag: u64, bytes: &[u8]) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64 ^ tag.wrapping_mul(0x9e37_79b9_7f4a_7c15);
    for &b in bytes {
        h ^= b as u64;
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    h
}

#[inline(always)]
fn fnv1a_init(tag: u64) -> u64 {
    0xcbf2_9ce4_8422_2325u64 ^ tag.wrapping_mul(0x9e37_79b9_7f4a_7c15)
}

#[inline(always)]
fn fnv1a_step(mut h: u64, byte: u8) -> u64 {
    h ^= byte as u64;
    h.wrapping_mul(0x1000_0000_01b3)
}

#[inline(always)]
fn known_or_oov(norm_id: u32, base_vocab_len: u32) -> u32 {
    if norm_id < base_vocab_len {
        norm_id
    } else {
        OOV_SENTINEL
    }
}

/// Co-located AoS slot for `OpenAddrTable` (`EMPTY_FID` marks unoccupied slots).
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct OpenAddrSlot {
    pub key: u64,
    pub fid: u32,
}

/// `EK-K2` open-addressed hash table (`mix64`, linear probing, `EMPTY_FID` sentinel, load <= 40%).
#[derive(Clone, Debug)]
pub struct OpenAddrTable {
    pub slots: Vec<OpenAddrSlot>,
    pub mask: usize,
    pub len: usize,
}

impl OpenAddrTable {
    pub fn build(entries: &[(u64, u32)]) -> Self {
        let count = entries.len();
        // Guarantee strict <= 40% load factor: cap > 2.5 * count.
        let min_cap = (count.saturating_mul(5) / 2).saturating_add(1);
        let cap = min_cap.next_power_of_two().max(16);
        let mask = cap - 1;
        let mut slots = vec![
            OpenAddrSlot {
                key: 0,
                fid: EMPTY_FID,
            };
            cap
        ];
        let mut inserted = 0usize;

        for &(k, v) in entries {
            debug_assert_ne!(v, EMPTY_FID, "EMPTY_FID cannot be stored as a valid fid");
            if v == EMPTY_FID {
                continue;
            }
            let mut idx = (mix64(k) as usize) & mask;
            loop {
                let s = slots[idx];
                if s.fid == EMPTY_FID {
                    slots[idx] = OpenAddrSlot { key: k, fid: v };
                    inserted += 1;
                    break;
                }
                if s.key == k {
                    slots[idx].fid = v;
                    break;
                }
                idx = (idx + 1) & mask;
            }
        }

        Self {
            slots,
            mask,
            len: inserted,
        }
    }

    pub fn build_from_keys_offset(keys: &[u64], offset: u32) -> Self {
        let count = keys.len();
        let min_cap = (count.saturating_mul(5) / 2).saturating_add(1);
        let cap = min_cap.next_power_of_two().max(16);
        let mask = cap - 1;
        let mut slots = vec![
            OpenAddrSlot {
                key: 0,
                fid: EMPTY_FID,
            };
            cap
        ];
        let mut inserted = 0usize;
        for (i, &k) in keys.iter().enumerate() {
            let v = offset + i as u32;
            debug_assert_ne!(v, EMPTY_FID);
            let mut idx = (mix64(k) as usize) & mask;
            loop {
                let s = slots[idx];
                if s.fid == EMPTY_FID {
                    slots[idx] = OpenAddrSlot { key: k, fid: v };
                    inserted += 1;
                    break;
                }
                if s.key == k {
                    slots[idx].fid = v;
                    break;
                }
                idx = (idx + 1) & mask;
            }
        }
        Self {
            slots,
            mask,
            len: inserted,
        }
    }

    #[inline(always)]
    pub fn get_fid(&self, key: u64) -> u32 {
        let mut idx = (mix64(key) as usize) & self.mask;
        loop {
            let s = self.slots[idx];
            if s.fid == EMPTY_FID {
                return EMPTY_FID;
            }
            if s.key == key {
                return s.fid;
            }
            idx = (idx + 1) & self.mask;
        }
    }

    #[inline(always)]
    pub fn get(&self, key: u64) -> Option<u32> {
        let fid = self.get_fid(key);
        if fid == EMPTY_FID {
            None
        } else {
            Some(fid)
        }
    }

    pub fn capacity(&self) -> usize {
        self.slots.len()
    }

    pub fn load_factor(&self) -> f64 {
        self.len as f64 / self.slots.len().max(1) as f64
    }

    pub fn byte_size(&self) -> usize {
        self.slots.len() * std::mem::size_of::<OpenAddrSlot>()
    }
}

/// Separate per-namespace `OpenAddrTable` bundle (`Base`, `RF3`, `RF1`).
#[derive(Clone, Debug)]
pub struct PerNamespaceTables {
    pub base: OpenAddrTable,
    pub rf3: OpenAddrTable,
    pub rf1: OpenAddrTable,
}

impl PerNamespaceTables {
    pub fn build_from_universe(univ: &HeadSpecificUniverse) -> Self {
        Self {
            base: OpenAddrTable::build_from_keys_offset(&univ.base_keys, 0),
            rf3: OpenAddrTable::build_from_keys_offset(&univ.rf3_keys, univ.dim_base as u32),
            rf1: OpenAddrTable::build_from_keys_offset(&univ.rf1_keys, univ.dim_base as u32),
        }
    }

    pub fn byte_size(&self) -> usize {
        self.base.byte_size() + self.rf3.byte_size() + self.rf1.byte_size()
    }
}

/// Shared single-table slot mapping a 64-bit feature key across all 3 namespaces (`Base`, `RF3`, `RF1`).
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct UnifiedSlot {
    pub key: u64,
    pub base_id: u32,
    pub rf3_id: u32,
    pub rf1_id: u32,
}

impl UnifiedSlot {
    const EMPTY: Self = Self {
        key: 0,
        base_id: EMPTY_FID,
        rf3_id: EMPTY_FID,
        rf1_id: EMPTY_FID,
    };

    #[inline(always)]
    fn is_empty(&self) -> bool {
        self.base_id == EMPTY_FID && self.rf3_id == EMPTY_FID && self.rf1_id == EMPTY_FID
    }
}

/// Optional shared single `UnifiedOpenAddrTable` (`mix64`, load <= 40%) across `Base + RF3 + RF1`.
#[derive(Clone, Debug)]
pub struct UnifiedOpenAddrTable {
    pub slots: Vec<UnifiedSlot>,
    pub mask: usize,
    pub unique_len: usize,
}

impl UnifiedOpenAddrTable {
    pub fn build_from_universe(univ: &HeadSpecificUniverse) -> Self {
        let total_upper = univ.base_keys.len() + univ.rf3_keys.len() + univ.rf1_keys.len();
        let min_cap = (total_upper.saturating_mul(5) / 2).saturating_add(1);
        let cap = min_cap.next_power_of_two().max(16);
        let mask = cap - 1;
        let mut slots = vec![UnifiedSlot::EMPTY; cap];
        let mut unique_len = 0usize;

        let mut insert = |key: u64, ns: u8, fid: u32| {
            debug_assert_ne!(fid, EMPTY_FID);
            let mut idx = (mix64(key) as usize) & mask;
            loop {
                let s = &mut slots[idx];
                if s.is_empty() {
                    *s = UnifiedSlot {
                        key,
                        base_id: if ns == 0 { fid } else { EMPTY_FID },
                        rf3_id: if ns == 1 { fid } else { EMPTY_FID },
                        rf1_id: if ns == 2 { fid } else { EMPTY_FID },
                    };
                    unique_len += 1;
                    break;
                }
                if s.key == key {
                    match ns {
                        0 => s.base_id = fid,
                        1 => s.rf3_id = fid,
                        _ => s.rf1_id = fid,
                    }
                    break;
                }
                idx = (idx + 1) & mask;
            }
        };

        for (i, &k) in univ.base_keys.iter().enumerate() {
            insert(k, 0, i as u32);
        }
        for (i, &k) in univ.rf3_keys.iter().enumerate() {
            insert(k, 1, (univ.dim_base + i) as u32);
        }
        for (i, &k) in univ.rf1_keys.iter().enumerate() {
            insert(k, 2, (univ.dim_base + i) as u32);
        }

        Self {
            slots,
            mask,
            unique_len,
        }
    }

    #[inline(always)]
    pub fn get_slot(&self, key: u64) -> Option<&UnifiedSlot> {
        let mut idx = (mix64(key) as usize) & self.mask;
        loop {
            let s = &self.slots[idx];
            if s.is_empty() {
                return None;
            }
            if s.key == key {
                return Some(s);
            }
            idx = (idx + 1) & self.mask;
        }
    }

    #[inline(always)]
    pub fn get_base_fid(&self, key: u64) -> u32 {
        self.get_slot(key).map_or(EMPTY_FID, |s| s.base_id)
    }

    #[inline(always)]
    pub fn get_rf3_fid(&self, key: u64) -> u32 {
        self.get_slot(key).map_or(EMPTY_FID, |s| s.rf3_id)
    }

    #[inline(always)]
    pub fn get_rf1_fid(&self, key: u64) -> u32 {
        self.get_slot(key).map_or(EMPTY_FID, |s| s.rf1_id)
    }

    pub fn capacity(&self) -> usize {
        self.slots.len()
    }

    pub fn load_factor(&self) -> f64 {
        self.unique_len as f64 / self.slots.len().max(1) as f64
    }

    pub fn byte_size(&self) -> usize {
        self.slots.len() * std::mem::size_of::<UnifiedSlot>()
    }
}

#[inline(always)]
const fn unary_slot_for(lane: u8, kind: u8) -> Option<usize> {
    match (lane, kind) {
        (1, 0) => Some(UNARY_C0_SURF0),
        (1, 1) => Some(UNARY_C0_SURF1),
        (2, 0) => Some(UNARY_C1_L1),
        (2, 1) => Some(UNARY_C1_L2),
        (2, 2) => Some(UNARY_C1_L3),
        (2, 3) => Some(UNARY_C1_R1),
        (2, 4) => Some(UNARY_C1_R2),
        (2, 5) => Some(UNARY_C1_R3),
        (4, 1) => Some(UNARY_C3_WORD),
        (5, 0) => Some(UNARY_C4_WORD),
        _ => None,
    }
}

const MAX_DENSE_VOCAB_CAP: u32 = 131_072;

/// `EK-K3`-style exact bijective dense lookup for `C0Shape` + unary vocab IDs in `Base`,
/// paired with `OpenAddrTable` for sparse/pair `Base` keys + `RF3` + `RF1`.
#[derive(Clone, Debug)]
pub struct DenseHybridTable {
    pub c0_k0: [u32; 7],
    pub c0_k1: [u32; 256],
    pub c0_k2: [u32; 256],
    pub c0_k3: [u32; 4],
    pub c0_k4: [u32; 4],
    pub c0_k5: [u32; 6],
    pub dense_vocab_cap: u32,
    /// Layout: `0..dense_vocab_cap` = known vocab IDs,
    /// `dense_vocab_cap` = `OOV_SENTINEL`, `+1` = `BOS_SENTINEL`, `+2` = `EOS_SENTINEL`.
    pub unary_dense: Vec<[u32; NUM_UNARY_SLOTS]>,
    pub sparse_base: OpenAddrTable,
    pub rf3: OpenAddrTable,
    pub rf1: OpenAddrTable,
}

impl DenseHybridTable {
    pub fn build_from_universe(univ: &HeadSpecificUniverse) -> Self {
        let mut dense_vocab_cap = 0u32;
        for &k in &univ.base_keys {
            let lane = (k >> 60) as u8;
            let kind = ((k >> 56) & 0xF) as u8;
            let a = ((k >> 28) & 0x0FFF_FFFF) as u32;
            let b = (k & 0x0FFF_FFFF) as u32;
            if b == 0
                && unary_slot_for(lane, kind).is_some()
                && a < EOS_SENTINEL
                && a < MAX_DENSE_VOCAB_CAP
            {
                dense_vocab_cap = dense_vocab_cap.max(a + 1);
            }
        }

        let mut c0_k0 = [EMPTY_FID; 7];
        let mut c0_k1 = [EMPTY_FID; 256];
        let mut c0_k2 = [EMPTY_FID; 256];
        let mut c0_k3 = [EMPTY_FID; 4];
        let mut c0_k4 = [EMPTY_FID; 4];
        let mut c0_k5 = [EMPTY_FID; 6];
        let mut unary_dense = vec![[EMPTY_FID; NUM_UNARY_SLOTS]; dense_vocab_cap as usize + 3];
        let mut sparse_entries: Vec<(u64, u32)> = Vec::new();

        for (i, &k) in univ.base_keys.iter().enumerate() {
            let fid = i as u32;
            let lane = (k >> 60) as u8;
            let kind = ((k >> 56) & 0xF) as u8;
            let a = ((k >> 28) & 0x0FFF_FFFF) as u32;
            let b = (k & 0x0FFF_FFFF) as u32;

            if lane == 0 {
                match kind {
                    0 if a < 7 && b == 0 => c0_k0[a as usize] = fid,
                    1 if a < 256 && b == 0 => c0_k1[a as usize] = fid,
                    2 if a < 256 && b == 0 => c0_k2[a as usize] = fid,
                    3 if a < 2 && b < 2 => c0_k3[(a * 2 + b) as usize] = fid,
                    4 if a < 2 && b < 2 => c0_k4[(a * 2 + b) as usize] = fid,
                    5 if a < 3 && b < 2 => c0_k5[(a * 2 + b) as usize] = fid,
                    _ => sparse_entries.push((k, fid)),
                }
            } else if b == 0 {
                if let Some(slot_idx) = unary_slot_for(lane, kind) {
                    if a < dense_vocab_cap {
                        unary_dense[a as usize][slot_idx] = fid;
                    } else if a == OOV_SENTINEL {
                        unary_dense[dense_vocab_cap as usize][slot_idx] = fid;
                    } else if a == BOS_SENTINEL {
                        unary_dense[dense_vocab_cap as usize + 1][slot_idx] = fid;
                    } else if a == EOS_SENTINEL {
                        unary_dense[dense_vocab_cap as usize + 2][slot_idx] = fid;
                    } else {
                        sparse_entries.push((k, fid));
                    }
                } else {
                    sparse_entries.push((k, fid));
                }
            } else {
                sparse_entries.push((k, fid));
            }
        }

        Self {
            c0_k0,
            c0_k1,
            c0_k2,
            c0_k3,
            c0_k4,
            c0_k5,
            dense_vocab_cap,
            unary_dense,
            sparse_base: OpenAddrTable::build(&sparse_entries),
            rf3: OpenAddrTable::build_from_keys_offset(&univ.rf3_keys, univ.dim_base as u32),
            rf1: OpenAddrTable::build_from_keys_offset(&univ.rf1_keys, univ.dim_base as u32),
        }
    }

    #[inline(always)]
    pub fn unary_row(&self, kid: u32) -> Option<&[u32; NUM_UNARY_SLOTS]> {
        if kid < self.dense_vocab_cap {
            Some(&self.unary_dense[kid as usize])
        } else if kid == OOV_SENTINEL {
            Some(&self.unary_dense[self.dense_vocab_cap as usize])
        } else if kid == BOS_SENTINEL {
            Some(&self.unary_dense[self.dense_vocab_cap as usize + 1])
        } else if kid == EOS_SENTINEL {
            Some(&self.unary_dense[self.dense_vocab_cap as usize + 2])
        } else {
            None
        }
    }

    #[inline(always)]
    pub fn get_base_fid(&self, key: u64) -> u32 {
        let lane = (key >> 60) as u8;
        let kind = ((key >> 56) & 0xF) as u8;
        let a = ((key >> 28) & 0x0FFF_FFFF) as u32;
        let b = (key & 0x0FFF_FFFF) as u32;

        if lane == 0 {
            return match kind {
                0 if a < 7 && b == 0 => self.c0_k0[a as usize],
                1 if a < 256 && b == 0 => self.c0_k1[a as usize],
                2 if a < 256 && b == 0 => self.c0_k2[a as usize],
                3 if a < 2 && b < 2 => self.c0_k3[(a * 2 + b) as usize],
                4 if a < 2 && b < 2 => self.c0_k4[(a * 2 + b) as usize],
                5 if a < 3 && b < 2 => self.c0_k5[(a * 2 + b) as usize],
                _ => self.sparse_base.get_fid(key),
            };
        }
        if b == 0 {
            if let Some(slot_idx) = unary_slot_for(lane, kind) {
                if let Some(row) = self.unary_row(a) {
                    return row[slot_idx];
                }
                if a < MAX_DENSE_VOCAB_CAP {
                    return EMPTY_FID;
                }
            }
        }
        self.sparse_base.get_fid(key)
    }

    #[inline(always)]
    pub fn get_base(&self, key: u64) -> Option<u32> {
        let fid = self.get_base_fid(key);
        if fid == EMPTY_FID {
            None
        } else {
            Some(fid)
        }
    }

    #[inline(always)]
    pub fn get_rf3_fid(&self, key: u64) -> u32 {
        self.rf3.get_fid(key)
    }

    #[inline(always)]
    pub fn get_rf1_fid(&self, key: u64) -> u32 {
        self.rf1.get_fid(key)
    }

    pub fn byte_size(&self) -> usize {
        std::mem::size_of::<[u32; 7]>()
            + std::mem::size_of::<[u32; 256]>() * 2
            + std::mem::size_of::<[u32; 4]>() * 2
            + std::mem::size_of::<[u32; 6]>()
            + self.unary_dense.len() * std::mem::size_of::<[u32; NUM_UNARY_SLOTS]>()
            + self.sparse_base.byte_size()
            + self.rf3.byte_size()
            + self.rf1.byte_size()
    }
}

/// Precomputed L1-resident `RF3` shape-only tables (`0xA301`, `0xA302`, `0xA303`).
/// Shape domain is strictly `{0, 1, 2, 3, 4, 9}` mapped to `0..6`.
#[derive(Clone, Debug)]
pub struct Rf3ShapeTables {
    pub a301: [[u32; 6]; 6],
    pub a302: [[u32; 6]; 6],
    pub a303: Box<[u32; 1296]>,
    pub a301_keys: [[u64; 6]; 6],
    pub a302_keys: [[u64; 6]; 6],
    pub a303_keys: Box<[u64; 1296]>,
}

const RF3_SHAPES: [u8; 6] = [0, 1, 2, 3, 4, 9];

#[inline(always)]
const fn rf3_shape_slot(s: u8) -> usize {
    if s <= 4 {
        s as usize
    } else {
        5
    }
}

impl Rf3ShapeTables {
    pub fn build<F: Fn(u64) -> u32>(lookup_rf3: F) -> Self {
        let mut a301 = [[EMPTY_FID; 6]; 6];
        let mut a302 = [[EMPTY_FID; 6]; 6];
        let mut a303 = Box::new([EMPTY_FID; 1296]);
        let mut a301_keys = [[0u64; 6]; 6];
        let mut a302_keys = [[0u64; 6]; 6];
        let mut a303_keys = Box::new([0u64; 1296]);

        for (i, &s1) in RF3_SHAPES.iter().enumerate() {
            for (j, &s2) in RF3_SHAPES.iter().enumerate() {
                let k1 = fnv1a_tag(0xA301, &[s1, s2]);
                a301_keys[i][j] = k1;
                a301[i][j] = lookup_rf3(k1);

                let k2 = fnv1a_tag(0xA302, &[s1, s2]);
                a302_keys[i][j] = k2;
                a302[i][j] = lookup_rf3(k2);

                for (k, &s3) in RF3_SHAPES.iter().enumerate() {
                    for (l, &s4) in RF3_SHAPES.iter().enumerate() {
                        let idx = ((i * 6 + j) * 6 + k) * 6 + l;
                        let k3 = fnv1a_tag(0xA303, &[s1, s2, s3, s4]);
                        a303_keys[idx] = k3;
                        a303[idx] = lookup_rf3(k3);
                    }
                }
            }
        }

        Self {
            a301,
            a302,
            a303,
            a301_keys,
            a302_keys,
            a303_keys,
        }
    }

    pub fn byte_size(&self) -> usize {
        std::mem::size_of::<[[u32; 6]; 6]>() * 2
            + std::mem::size_of::<[u32; 1296]>()
            + std::mem::size_of::<[[u64; 6]; 6]>() * 2
            + std::mem::size_of::<[u64; 1296]>()
    }
}

/// Selectable exact lookup representation for benchmarking & execution.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LookupBackend {
    PerNamespaceOpenAddr,
    UnifiedOpenAddr,
    DenseHybrid,
}

impl LookupBackend {
    pub const ALL: [Self; 3] = [
        Self::PerNamespaceOpenAddr,
        Self::UnifiedOpenAddr,
        Self::DenseHybrid,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::PerNamespaceOpenAddr => "EK_K2_PER_NS_OPEN_ADDR",
            Self::UnifiedOpenAddr => "EK_K2_UNIFIED_OPEN_ADDR",
            Self::DenseHybrid => "EK_K3_DENSE_HYBRID",
        }
    }
}

#[derive(Clone, Debug)]
pub enum KernelLookup {
    PerNamespace(PerNamespaceTables),
    Unified(UnifiedOpenAddrTable),
    DenseHybrid(DenseHybridTable),
}

/// Compiled runtime lookup structure bound to a frozen `HeadSpecificUniverse`.
#[derive(Clone, Debug)]
pub struct KernelTables {
    pub backend: LookupBackend,
    pub lookup: KernelLookup,
    pub rf3_shapes: Rf3ShapeTables,
    pub dim_base: usize,
    pub dim_rf3: usize,
    pub dim_rf1: usize,
}

impl KernelTables {
    pub fn build(univ: &HeadSpecificUniverse, backend: LookupBackend) -> Self {
        let lookup = match backend {
            LookupBackend::PerNamespaceOpenAddr => {
                KernelLookup::PerNamespace(PerNamespaceTables::build_from_universe(univ))
            }
            LookupBackend::UnifiedOpenAddr => {
                KernelLookup::Unified(UnifiedOpenAddrTable::build_from_universe(univ))
            }
            LookupBackend::DenseHybrid => {
                KernelLookup::DenseHybrid(DenseHybridTable::build_from_universe(univ))
            }
        };
        let rf3_shapes = match &lookup {
            KernelLookup::PerNamespace(t) => Rf3ShapeTables::build(|k| t.rf3.get_fid(k)),
            KernelLookup::Unified(t) => Rf3ShapeTables::build(|k| t.get_rf3_fid(k)),
            KernelLookup::DenseHybrid(t) => Rf3ShapeTables::build(|k| t.get_rf3_fid(k)),
        };
        Self {
            backend,
            lookup,
            rf3_shapes,
            dim_base: univ.dim_base,
            dim_rf3: univ.dim_rf3,
            dim_rf1: univ.dim_rf1,
        }
    }

    #[inline(always)]
    pub fn get_base_fid(&self, key: u64) -> u32 {
        match &self.lookup {
            KernelLookup::PerNamespace(t) => t.base.get_fid(key),
            KernelLookup::Unified(t) => t.get_base_fid(key),
            KernelLookup::DenseHybrid(t) => t.get_base_fid(key),
        }
    }

    #[inline(always)]
    pub fn get_rf3_fid(&self, key: u64) -> u32 {
        match &self.lookup {
            KernelLookup::PerNamespace(t) => t.rf3.get_fid(key),
            KernelLookup::Unified(t) => t.get_rf3_fid(key),
            KernelLookup::DenseHybrid(t) => t.get_rf3_fid(key),
        }
    }

    #[inline(always)]
    pub fn get_rf1_fid(&self, key: u64) -> u32 {
        match &self.lookup {
            KernelLookup::PerNamespace(t) => t.rf1.get_fid(key),
            KernelLookup::Unified(t) => t.get_rf1_fid(key),
            KernelLookup::DenseHybrid(t) => t.get_rf1_fid(key),
        }
    }

    #[inline(always)]
    pub fn c0_shape_fid(&self, kind: u8, a: u32, b: u32) -> u32 {
        if let KernelLookup::DenseHybrid(d) = &self.lookup {
            match kind {
                0 if a < 7 && b == 0 => return d.c0_k0[a as usize],
                1 if a < 256 && b == 0 => return d.c0_k1[a as usize],
                2 if a < 256 && b == 0 => return d.c0_k2[a as usize],
                3 if a < 2 && b < 2 => return d.c0_k3[(a * 2 + b) as usize],
                4 if a < 2 && b < 2 => return d.c0_k4[(a * 2 + b) as usize],
                5 if a < 3 && b < 2 => return d.c0_k5[(a * 2 + b) as usize],
                _ => {}
            }
        }
        self.get_base_fid(pack_key(FeatureLane::C0Shape, kind, a, b))
    }

    #[inline(always)]
    pub fn sparse_base_fid(&self, key: u64) -> u32 {
        match &self.lookup {
            KernelLookup::PerNamespace(t) => t.base.get_fid(key),
            KernelLookup::Unified(t) => t.get_base_fid(key),
            KernelLookup::DenseHybrid(t) => t.sparse_base.get_fid(key),
        }
    }

    pub fn lookup_bytes(&self) -> usize {
        let core = match &self.lookup {
            KernelLookup::PerNamespace(t) => t.byte_size(),
            KernelLookup::Unified(t) => t.byte_size(),
            KernelLookup::DenseHybrid(t) => t.byte_size(),
        };
        core + self.rf3_shapes.byte_size()
    }
}

#[inline]
fn rf3_tok_shape(s: &str) -> u8 {
    let mut chs = s.chars();
    match chs.next() {
        Some(c) if c.is_uppercase() => {
            if s.chars().all(|x| !x.is_lowercase()) {
                2
            } else {
                1
            }
        }
        Some(c) if c.is_ascii_digit() => 3,
        Some(c) if !c.is_alphanumeric() => 4,
        _ => 0,
    }
}

/// `FR3` shared document cache: pre-resolves Base unary tokens ONCE per document token
/// (`C0Surface 0/1`, `C1Window 0..5`, `C3Sentence 1`, `C4Section 0`) AND precomputes
/// zero-alloc `RF3` shape + prefix hashes, preserving exact left-to-right IEEE-754 `f64` sum order.
#[derive(Clone, Debug, Default)]
pub struct SharedDocBaseUnaryCache {
    pub unary_fids: Vec<[u32; NUM_UNARY_SLOTS]>,
    pub idf_weights: Vec<f32>,
    pub rf3_shape: Vec<u8>,
    pub rf3_a304_prefix: Vec<u64>,
    pub rf3_a305_prefix: Vec<u64>,
    pub bos_c1: [u32; 3],
    pub eos_c1: [u32; 3],
    pub base_vocab_len: u32,
}

impl SharedDocBaseUnaryCache {
    pub fn new() -> Self {
        Self::default()
    }

    #[inline]
    fn resolve_unary_slow(tables: &KernelTables, kid: u32) -> [u32; NUM_UNARY_SLOTS] {
        [
            tables.get_base_fid(pack_key(FeatureLane::C0Surface, 0, kid, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C0Surface, 1, kid, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 0, kid, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 1, kid, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 2, kid, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 3, kid, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 4, kid, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 5, kid, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C3Sentence, 1, kid, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C4Section, 0, kid, 0)),
        ]
    }

    pub fn prepare(
        &mut self,
        text: &str,
        tokens: &[TokenSpan],
        base_vocab_len: u32,
        idf: &[f32],
        tables: &KernelTables,
    ) {
        let n = tokens.len();
        self.base_vocab_len = base_vocab_len;
        self.unary_fids.clear();
        self.unary_fids.reserve(n);
        self.idf_weights.clear();
        self.idf_weights.reserve(n);
        self.rf3_shape.clear();
        self.rf3_shape.reserve(n);
        self.rf3_a304_prefix.clear();
        self.rf3_a304_prefix.reserve(n);
        self.rf3_a305_prefix.clear();
        self.rf3_a305_prefix.reserve(n);

        self.bos_c1 = [
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 0, BOS_SENTINEL, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 1, BOS_SENTINEL, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 2, BOS_SENTINEL, 0)),
        ];
        self.eos_c1 = [
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 3, EOS_SENTINEL, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 4, EOS_SENTINEL, 0)),
            tables.get_base_fid(pack_key(FeatureLane::C1Window, 5, EOS_SENTINEL, 0)),
        ];

        let oov_unary = match &tables.lookup {
            KernelLookup::DenseHybrid(d) => *d.unary_row(OOV_SENTINEL).unwrap_or(&[EMPTY_FID; NUM_UNARY_SLOTS]),
            _ => Self::resolve_unary_slow(tables, OOV_SENTINEL),
        };

        let init_304 = fnv1a_init(0xA304);
        let init_305 = fnv1a_init(0xA305);

        match &tables.lookup {
            KernelLookup::DenseHybrid(d) => {
                for tok in tokens {
                    let row = if tok.norm_id < base_vocab_len {
                        if let Some(r) = d.unary_row(tok.norm_id) {
                            *r
                        } else if tok.norm_id < MAX_DENSE_VOCAB_CAP {
                            [EMPTY_FID; NUM_UNARY_SLOTS]
                        } else {
                            Self::resolve_unary_slow(tables, tok.norm_id)
                        }
                    } else {
                        oov_unary
                    };
                    self.unary_fids.push(row);
                    self.idf_weights
                        .push(idf.get(tok.norm_id as usize).copied().unwrap_or(1.0));
                    let s = &text[tok.start_byte as usize..tok.end_byte as usize];
                    self.rf3_shape.push(rf3_tok_shape(s));
                    let mut h4 = init_304;
                    let mut h5 = init_305;
                    for &b in s.as_bytes() {
                        let lb = b.to_ascii_lowercase();
                        h4 = fnv1a_step(h4, lb);
                        h5 = fnv1a_step(h5, lb);
                    }
                    self.rf3_a304_prefix.push(fnv1a_step(h4, b'|'));
                    self.rf3_a305_prefix.push(fnv1a_step(h5, b'|'));
                }
            }
            _ => {
                for tok in tokens {
                    let row = if tok.norm_id < base_vocab_len {
                        Self::resolve_unary_slow(tables, tok.norm_id)
                    } else {
                        oov_unary
                    };
                    self.unary_fids.push(row);
                    self.idf_weights
                        .push(idf.get(tok.norm_id as usize).copied().unwrap_or(1.0));
                    let s = &text[tok.start_byte as usize..tok.end_byte as usize];
                    self.rf3_shape.push(rf3_tok_shape(s));
                    let mut h4 = init_304;
                    let mut h5 = init_305;
                    for &b in s.as_bytes() {
                        let lb = b.to_ascii_lowercase();
                        h4 = fnv1a_step(h4, lb);
                        h5 = fnv1a_step(h5, lb);
                    }
                    self.rf3_a304_prefix.push(fnv1a_step(h4, b'|'));
                    self.rf3_a305_prefix.push(fnv1a_step(h5, b'|'));
                }
            }
        }
    }
}

/// Reusable bounded scratch space for `OperationalExact` (zero `scratch_base` on rejects).
#[derive(Clone, Debug, Default)]
pub struct KernelScratch {
    pub doc_cache: SharedDocBaseUnaryCache,
    pub outs: Vec<ExecutedSpan>,
    pub out_tok_bounds: Vec<(u32, u32)>,
    pub active: Vec<bool>,
    pub kept_outs: Vec<ExecutedSpan>,
}

impl KernelScratch {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn scratch_bytes(&self) -> usize {
        self.doc_cache.unary_fids.capacity() * std::mem::size_of::<[u32; NUM_UNARY_SLOTS]>()
            + self.doc_cache.idf_weights.capacity() * 4
            + self.doc_cache.rf3_shape.capacity()
            + self.doc_cache.rf3_a304_prefix.capacity() * 16
            + self.outs.capacity() * std::mem::size_of::<ExecutedSpan>()
            + self.out_tok_bounds.capacity() * 8
            + self.active.capacity()
            + self.kept_outs.capacity() * std::mem::size_of::<ExecutedSpan>()
    }
}

/// Emit `Base` `(fid, value)` pairs using `SharedDocBaseUnaryCache` + `KernelTables`
/// in the **EXACT** left-to-right order of `crate::features::emit_candidate_features`.
#[inline]
pub fn emit_base_cached_fids<F: FnMut(u32, f32)>(
    ctx: &DocContext<'_>,
    doc_cache: &SharedDocBaseUnaryCache,
    tables: &KernelTables,
    cand: &CandidateSpan,
    mut emit: F,
) {
    let ts = cand.tok_start as usize;
    let te = cand.tok_end as usize;
    let tokens = ctx.tokens;
    if ts >= te || te > tokens.len() {
        return;
    }
    let sid = (cand.sentence_id as usize).min(ctx.sent_token_bounds.len().saturating_sub(1));
    let (s_start, s_end) = ctx.sent_token_bounds[sid];
    let base = ctx.base_vocab_len;

    // 1. C0_SHAPE (kinds 0..=5 in exact order)
    let len_bucket = (te - ts).min(6) as u32;
    let f0 = tables.c0_shape_fid(0, len_bucket, 0);
    if f0 != EMPTY_FID {
        emit(f0, 1.0);
    }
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
    let f1 = tables.c0_shape_fid(1, first_shape, 0);
    if f1 != EMPTY_FID {
        emit(f1, 1.0);
    }
    let f2 = tables.c0_shape_fid(2, last_shape, 0);
    if f2 != EMPTY_FID {
        emit(f2, 1.0);
    }
    let f3 = tables.c0_shape_fid(3, u32::from(all_title), u32::from(all_lower));
    if f3 != EMPTY_FID {
        emit(f3, 1.0);
    }
    let f4 = tables.c0_shape_fid(4, u32::from(ts == s_start), u32::from(te == s_end));
    if f4 != EMPTY_FID {
        emit(f4, 1.0);
    }
    let oov_bucket = if oov_cnt == 0 {
        0
    } else if oov_cnt < (te - ts) {
        1
    } else {
        2
    };
    let f5 = tables.c0_shape_fid(5, oov_bucket, u32::from(any_digit));
    if f5 != EMPTY_FID {
        emit(f5, 1.0);
    }

    // 2. C0_SURFACE (kinds 0, 1, 2 in exact order)
    let mut prev_id: Option<u32> = None;
    for (pos_in_span, abs_idx) in (ts..te).enumerate() {
        let tid = known_or_oov(tokens[abs_idx].norm_id, base);
        let fid0 = doc_cache.unary_fids[abs_idx][UNARY_C0_SURF0];
        if fid0 != EMPTY_FID {
            emit(fid0, 1.0);
        }
        if pos_in_span == 0 {
            let fid1 = doc_cache.unary_fids[abs_idx][UNARY_C0_SURF1];
            if fid1 != EMPTY_FID {
                emit(fid1, 1.0);
            }
        }
        if let Some(p) = prev_id {
            let fid2 = tables.sparse_base_fid(pack_key(FeatureLane::C0Surface, 2, p, tid));
            if fid2 != EMPTY_FID {
                emit(fid2, 1.0);
            }
        }
        prev_id = Some(tid);
    }

    // Left / right boundary tokens inside sentence (shared by C1 and C2)
    let (l1, fid_l1) = if ts > s_start {
        (
            known_or_oov(tokens[ts - 1].norm_id, base),
            doc_cache.unary_fids[ts - 1][UNARY_C1_L1],
        )
    } else {
        (BOS_SENTINEL, doc_cache.bos_c1[0])
    };
    let (l2, fid_l2) = if ts > s_start + 1 {
        (
            known_or_oov(tokens[ts - 2].norm_id, base),
            doc_cache.unary_fids[ts - 2][UNARY_C1_L2],
        )
    } else {
        (BOS_SENTINEL, doc_cache.bos_c1[1])
    };
    let fid_l3 = if ts > s_start + 2 {
        doc_cache.unary_fids[ts - 3][UNARY_C1_L3]
    } else {
        doc_cache.bos_c1[2]
    };
    let (r1, fid_r1) = if te < s_end {
        (
            known_or_oov(tokens[te].norm_id, base),
            doc_cache.unary_fids[te][UNARY_C1_R1],
        )
    } else {
        (EOS_SENTINEL, doc_cache.eos_c1[0])
    };
    let (r2, fid_r2) = if te + 1 < s_end {
        (
            known_or_oov(tokens[te + 1].norm_id, base),
            doc_cache.unary_fids[te + 1][UNARY_C1_R2],
        )
    } else {
        (EOS_SENTINEL, doc_cache.eos_c1[1])
    };
    let fid_r3 = if te + 2 < s_end {
        doc_cache.unary_fids[te + 2][UNARY_C1_R3]
    } else {
        doc_cache.eos_c1[2]
    };

    // 3. C1_WINDOW
    if fid_l1 != EMPTY_FID {
        emit(fid_l1, 1.0);
    }
    if fid_l2 != EMPTY_FID {
        emit(fid_l2, 0.7);
    }
    if fid_l3 != EMPTY_FID {
        emit(fid_l3, 0.5);
    }
    if fid_r1 != EMPTY_FID {
        emit(fid_r1, 1.0);
    }
    if fid_r2 != EMPTY_FID {
        emit(fid_r2, 0.7);
    }
    if fid_r3 != EMPTY_FID {
        emit(fid_r3, 0.5);
    }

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
    let f_c1_6 = tables.sparse_base_fid(pack_key(FeatureLane::C1Window, 6, l1_shape, r1_shape));
    if f_c1_6 != EMPTY_FID {
        emit(f_c1_6, 1.0);
    }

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
    let f_c1_7 = tables.sparse_base_fid(pack_key(
        FeatureLane::C1Window,
        7,
        r_comma,
        l_quote | (r_quote << 1),
    ));
    if f_c1_7 != EMPTY_FID {
        emit(f_c1_7, 1.0);
    }

    // 4. C2_FRAME
    let f_c2_0 = tables.sparse_base_fid(pack_key(FeatureLane::C2Frame, 0, l1, r1));
    if f_c2_0 != EMPTY_FID {
        emit(f_c2_0, 1.0);
    }
    let f_c2_1 = tables.sparse_base_fid(pack_key(FeatureLane::C2Frame, 1, l2, l1));
    if f_c2_1 != EMPTY_FID {
        emit(f_c2_1, 1.0);
    }
    let f_c2_2 = tables.sparse_base_fid(pack_key(FeatureLane::C2Frame, 2, r1, r2));
    if f_c2_2 != EMPTY_FID {
        emit(f_c2_2, 1.0);
    }
    let f_c2_3 = tables.sparse_base_fid(pack_key(FeatureLane::C2Frame, 3, l2, r1));
    if f_c2_3 != EMPTY_FID {
        emit(f_c2_3, 0.8);
    }
    let f_c2_4 = tables.sparse_base_fid(pack_key(FeatureLane::C2Frame, 4, l1, r2));
    if f_c2_4 != EMPTY_FID {
        emit(f_c2_4, 0.8);
    }
    if ctx.sent_negated[sid] {
        let f_c2_5 = tables.sparse_base_fid(pack_key(FeatureLane::C2Frame, 5, 1, 0));
        if f_c2_5 != EMPTY_FID {
            emit(f_c2_5, 1.0);
        }
    }
    if cand.pattern_id != u32::MAX {
        let f_c2_6 = tables.sparse_base_fid(pack_key(FeatureLane::C2Frame, 6, cand.pattern_id, 0));
        if f_c2_6 != EMPTY_FID {
            emit(f_c2_6, 0.8);
        }
    }

    // 5. C3_SENTENCE
    let len_bin = ((s_end - s_start) / 6).min(15) as u32;
    let f_c3_0 = tables.sparse_base_fid(pack_key(FeatureLane::C3Sentence, 0, len_bin, 0));
    if f_c3_0 != EMPTY_FID {
        emit(f_c3_0, 1.0);
    }
    let bag_scale = 1.0 / ((s_end - s_start).saturating_sub(te - ts).max(1) as f32).sqrt();
    for abs_idx in s_start..s_end {
        if abs_idx >= ts && abs_idx < te {
            continue;
        }
        let fid = doc_cache.unary_fids[abs_idx][UNARY_C3_WORD];
        if fid != EMPTY_FID {
            let w = (0.35 * doc_cache.idf_weights[abs_idx] * bag_scale).min(0.8);
            emit(fid, w);
        }
    }

    // 6. C4_SECTION
    let target_sec = ctx.sent_to_section[sid];
    let lo_s = sid.saturating_sub(2);
    let hi_s = (sid + 2).min(ctx.sent_token_bounds.len().saturating_sub(1));
    let mut sec_tok_cnt = 0usize;
    for s_idx in lo_s..=hi_s {
        if ctx.sent_to_section[s_idx] != target_sec && (s_idx as isize - sid as isize).abs() > 1 {
            continue;
        }
        let (b0, b1) = ctx.sent_token_bounds[s_idx];
        sec_tok_cnt += b1.saturating_sub(b0);
    }
    let sec_scale = 1.0 / (sec_tok_cnt.saturating_sub(te - ts).max(1) as f32).sqrt();
    for s_idx in lo_s..=hi_s {
        if ctx.sent_to_section[s_idx] != target_sec && (s_idx as isize - sid as isize).abs() > 1 {
            continue;
        }
        let (b0, b1) = ctx.sent_token_bounds[s_idx];
        for abs_idx in b0..b1 {
            if abs_idx >= ts && abs_idx < te {
                continue;
            }
            let fid = doc_cache.unary_fids[abs_idx][UNARY_C4_WORD];
            if fid != EMPTY_FID {
                let w = (0.25 * doc_cache.idf_weights[abs_idx] * sec_scale).min(0.5);
                emit(fid, w);
            }
        }
    }
}

/// Zero-allocation `RF3` emission using precomputed doc shapes + prefix hashes and `Rf3ShapeTables`.
#[inline]
pub fn emit_rf3_zero_alloc<F: FnMut(u32, f32)>(
    doc_cache: &SharedDocBaseUnaryCache,
    tables: &KernelTables,
    cand: &CandidateSpan,
    mut emit: F,
) {
    let ts = cand.tok_start as usize;
    let te = cand.tok_end as usize;
    let n_toks = doc_cache.rf3_shape.len();

    let ls = if ts > 0 { doc_cache.rf3_shape[ts - 1] } else { 9 };
    let rs = if te < n_toks { doc_cache.rf3_shape[te] } else { 9 };
    let fs = if ts < n_toks { doc_cache.rf3_shape[ts] } else { 9 };
    let es = if te > 0 && te - 1 < n_toks {
        doc_cache.rf3_shape[te - 1]
    } else {
        9
    };

    let il = rf3_shape_slot(ls);
    let ifs = rf3_shape_slot(fs);
    let ies = rf3_shape_slot(es);
    let ir = rf3_shape_slot(rs);

    let f1 = tables.rf3_shapes.a301[il][ifs];
    if f1 != EMPTY_FID {
        emit(f1, 0.8);
    }
    let f2 = tables.rf3_shapes.a302[ies][ir];
    if f2 != EMPTY_FID {
        emit(f2, 0.8);
    }
    let idx3 = ((il * 6 + ifs) * 6 + ies) * 6 + ir;
    let f3 = tables.rf3_shapes.a303[idx3];
    if f3 != EMPTY_FID {
        emit(f3, 0.8);
    }

    if ts > 0 {
        let k4 = fnv1a_step(doc_cache.rf3_a304_prefix[ts - 1], fs);
        let f4 = tables.get_rf3_fid(k4);
        if f4 != EMPTY_FID {
            emit(f4, 0.7);
        }
    }
    if te < n_toks {
        let k5 = fnv1a_step(doc_cache.rf3_a305_prefix[te], es);
        let f5 = tables.get_rf3_fid(k5);
        if f5 != EMPTY_FID {
            emit(f5, 0.7);
        }
    }
}

/// Zero-alloc-style `RF3` emission WITH `(key, fid, value)` for `DiagnosticAllHeads`.
#[inline]
pub fn emit_rf3_diag<F: FnMut(u64, u32, f32)>(
    doc_cache: &SharedDocBaseUnaryCache,
    tables: &KernelTables,
    cand: &CandidateSpan,
    mut emit: F,
) {
    let ts = cand.tok_start as usize;
    let te = cand.tok_end as usize;
    let n_toks = doc_cache.rf3_shape.len();

    let ls = if ts > 0 { doc_cache.rf3_shape[ts - 1] } else { 9 };
    let rs = if te < n_toks { doc_cache.rf3_shape[te] } else { 9 };
    let fs = if ts < n_toks { doc_cache.rf3_shape[ts] } else { 9 };
    let es = if te > 0 && te - 1 < n_toks {
        doc_cache.rf3_shape[te - 1]
    } else {
        9
    };

    let il = rf3_shape_slot(ls);
    let ifs = rf3_shape_slot(fs);
    let ies = rf3_shape_slot(es);
    let ir = rf3_shape_slot(rs);

    let f1 = tables.rf3_shapes.a301[il][ifs];
    if f1 != EMPTY_FID {
        emit(tables.rf3_shapes.a301_keys[il][ifs], f1, 0.8);
    }
    let f2 = tables.rf3_shapes.a302[ies][ir];
    if f2 != EMPTY_FID {
        emit(tables.rf3_shapes.a302_keys[ies][ir], f2, 0.8);
    }
    let idx3 = ((il * 6 + ifs) * 6 + ies) * 6 + ir;
    let f3 = tables.rf3_shapes.a303[idx3];
    if f3 != EMPTY_FID {
        emit(tables.rf3_shapes.a303_keys[idx3], f3, 0.8);
    }

    if ts > 0 {
        let k4 = fnv1a_step(doc_cache.rf3_a304_prefix[ts - 1], fs);
        let f4 = tables.get_rf3_fid(k4);
        if f4 != EMPTY_FID {
            emit(k4, f4, 0.7);
        }
    }
    if te < n_toks {
        let k5 = fnv1a_step(doc_cache.rf3_a305_prefix[te], es);
        let f5 = tables.get_rf3_fid(k5);
        if f5 != EMPTY_FID {
            emit(k5, f5, 0.7);
        }
    }
}

/// Stack-allocated `[u8; 256]` `RF1` feature emitter (with exact heap fallback if span > 256B),
/// producing bit-identical `(u64, f32)` keys & weights to `head_abi::emit_rf1_inline`.
#[inline]
pub fn emit_rf1_stack<F: FnMut(u64, f32)>(
    text: &str,
    cand: &CandidateSpan,
    mut emit: F,
) {
    let slice = text
        .get(cand.start_byte as usize..cand.end_byte as usize)
        .unwrap_or("");
    if slice.len() < 3 {
        return;
    }

    let mut emit_words = |lower: &str| {
        if lower.len() >= 3 {
            let first_w = lower.split_whitespace().next().unwrap_or("");
            let last_w = lower.split_whitespace().last().unwrap_or("");
            let fb = first_w.as_bytes();
            let lwb = last_w.as_bytes();
            if fb.len() >= 3 {
                emit(fnv1a_tag(0xA101, &fb[..2]), 0.7);
                emit(fnv1a_tag(0xA102, &fb[..3]), 0.7);
            }
            if lwb.len() >= 3 {
                emit(fnv1a_tag(0xA103, &lwb[lwb.len() - 2..]), 0.7);
                emit(fnv1a_tag(0xA104, &lwb[lwb.len() - 3..]), 0.8);
            }
            if lwb.len() >= 5 {
                emit(fnv1a_tag(0xA105, &lwb[lwb.len() - 4..]), 0.8);
            }
        }
    };

    let sb = slice.as_bytes();
    if sb.len() <= 256 {
        let mut buf = [0u8; 256];
        for i in 0..sb.len() {
            buf[i] = sb[i].to_ascii_lowercase();
        }
        if let Ok(lower) = std::str::from_utf8(&buf[..sb.len()]) {
            emit_words(lower);
            return;
        }
    }
    let lower = slice.to_ascii_lowercase();
    emit_words(&lower);
}

/// Core `OperationalExact` execution over pre-prepared document context and candidate lattice.
///
/// Hot `w_e` scan (`Base + RF3`) executes WITHOUT writing `scratch_base` on rejected candidates.
/// Only when `q >= tau_exist` are conditional typing (`Base + RF1`) and ontology (`U4`) evaluated,
/// followed by exact `BC1` boundary filtering and deferral policy.
#[allow(clippy::too_many_arguments)]
pub fn execute_operational_prepared(
    text: &str,
    ctx: &DocContext<'_>,
    spans: &[CandidateSpan],
    cap: &ComposedCapsule,
    tables: &KernelTables,
    scratch: &mut KernelScratch,
    use_deferral: bool,
    time_cap_ms: f64,
    t0: Instant,
) -> (Vec<ExecutedSpan>, usize, u64, bool) {
    let n_cands = spans.len();
    if t0.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
        return (Vec::new(), n_cands, 0, true);
    }

    scratch.doc_cache.prepare(
        text,
        ctx.tokens,
        ctx.base_vocab_len,
        ctx.idf,
        tables,
    );
    scratch.outs.clear();
    scratch.out_tok_bounds.clear();
    scratch.active.clear();
    scratch.kept_outs.clear();

    let eval_rf1 = cap.cfg.typ_rf1 || (cap.cfg.onto_rf1 && cap.cfg.use_u4);

    for (ci, c) in spans.iter().enumerate() {
        if (ci & 255) == 0 && t0.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
            return (Vec::new(), n_cands, 0, true);
        }

        // Pass 1: Hot scalar admission scan (`Base + RF3`), ZERO scratch_base writes!
        let mut z_e = cap.b_e as f64;
        emit_base_cached_fids(ctx, &scratch.doc_cache, tables, c, |fid, v| {
            z_e += cap.w_e[fid as usize] as f64 * (v as f64);
        });
        if cap.cfg.adm_rf3 {
            emit_rf3_zero_alloc(&scratch.doc_cache, tables, c, |fid, v| {
                z_e += cap.w_e[fid as usize] as f64 * (v as f64);
            });
        }

        let q = cap.apply_exist_prob(z_e);
        if q < cap.tau_exist {
            continue;
        }

        // Pass 2 (~10% survivors): Deferred conditional typing + ontology (`Base + RF1`)
        let mut z_t = [
            cap.b_t[0] as f64,
            cap.b_t[1] as f64,
            cap.b_t[2] as f64,
            cap.b_t[3] as f64,
        ];
        let mut z_u = cap.b_u as f64;
        emit_base_cached_fids(ctx, &scratch.doc_cache, tables, c, |fid, v| {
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

        let disp = if cap.cfg.use_u4 && u < cap.tau_u {
            RecognitionDisposition::EntityOutOfOntology
        } else if use_deferral && bp < cap.tau_defer {
            RecognitionDisposition::EntityTypeUnknown
        } else {
            RecognitionDisposition::EntityTyped(EntityClass::from_index(bt))
        };

        scratch.outs.push(ExecutedSpan {
            start_byte: c.start_byte,
            end_byte: c.end_byte,
            q,
            u,
            best_t: bt,
            best_tp: bp,
            disposition: disp,
        });
        scratch.out_tok_bounds.push((c.tok_start, c.tok_end));
        scratch.active.push(true);
    }

    if cap.cfg.use_bc1 && !scratch.outs.is_empty() {
        for i in 0..scratch.outs.len() {
            if scratch.out_tok_bounds[i].1.saturating_sub(scratch.out_tok_bounds[i].0) >= 4 {
                for j in 0..scratch.outs.len() {
                    if i == j || !scratch.active[j] {
                        continue;
                    }
                    if scratch.outs[i].start_byte <= scratch.outs[j].start_byte
                        && scratch.outs[j].end_byte <= scratch.outs[i].end_byte
                        && scratch.outs[j].q > scratch.outs[i].q + 0.08
                    {
                        scratch.active[i] = false;
                        break;
                    }
                }
            }
        }
    }

    let mut fp = 0u64;
    for (idx, o) in scratch.outs.iter().enumerate() {
        if scratch.active[idx] {
            fp = fp.wrapping_mul(131).wrapping_add(o.start_byte as u64);
            scratch.kept_outs.push(o.clone());
        }
    }

    (std::mem::take(&mut scratch.kept_outs), n_cands, fp, false)
}

/// Build an explicit `HeadSpecificConfig` override for `OA10` (deferral off) vs frozen DV VII (`deferral on`).
#[inline]
pub fn config_with_deferral(base: HeadSpecificConfig, use_deferral: bool) -> HeadSpecificConfig {
    HeadSpecificConfig {
        use_deferral,
        ..base
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::{BTreeMap, BTreeSet, HashMap};
    use std::path::Path;

    use crate::consumer_l0::{NaturalDoc, NaturalObs};
    use crate::corpus_synth::{generate_population, SeedBudget};
    use crate::features::{emit_candidate_features, LaneMask};
    use crate::frontier_and_eval::RidgeSystem;
    use crate::head_abi::emit_rf3_inline;
    use crate::normalize;
    use crate::stage_l1_access::PrecomputedNaturalDoc;
    use crate::stage_r3_r4_r5::{emit_rf_extra_features, RfConfig};
    use crate::token::{tokenize_canonical_with_policy, SentencePolicy};

    fn synth_to_natural_doc(doc: &crate::corpus_synth::SynthDoc) -> NaturalDoc {
        let obs = doc
            .mentions
            .iter()
            .enumerate()
            .map(|(mi, m)| NaturalObs {
                observation_id: format!("obs_{}_{}", doc.doc_id, mi),
                start_byte: m.start_byte,
                end_byte: m.end_byte,
                native_label: m.label.as_str().to_string(),
                mapped_type: if m.label.is_entity() {
                    Some(m.label)
                } else {
                    None
                },
                entity_target: Some(m.label.is_entity()),
                entity_supervision_available: true,
                type_supervision_available: m.label.is_entity(),
                ontology_supported: Some(m.label.is_entity()),
                annotation_authority: "SYNTH".to_string(),
                coverage_status: "EXACT".to_string(),
                native_scope_status: "IN_TASK".to_string(),
                mention_kind: "NAMED".to_string(),
                nesting_depth: 0,
            })
            .collect();
        NaturalDoc {
            document_id: doc.doc_id.clone(),
            document_content_sha256: String::new(),
            text: doc.text.clone(),
            coordinate_origin: "UTF8".to_string(),
            source_coordinate_origin: "UTF8".to_string(),
            annotation_contract_id: "TEST".to_string(),
            source_annotation_contract_id: "TEST".to_string(),
            source_id: "SYNTH".to_string(),
            genre: "SYNTH".to_string(),
            reconciled_license: "CC0".to_string(),
            license_use_tier: "DEV".to_string(),
            partition: "acquisition".to_string(),
            root_id: doc.root_id.clone(),
            source_token_count: 0,
            observations: obs,
            boundary_relations: Vec::new(),
        }
    }

    fn make_synthetic_universe_and_capsule() -> (HeadSpecificUniverse, ComposedCapsule, RidgeSystem) {
        let pop = generate_population(101);
        let sys = RidgeSystem::build(&pop, SeedBudget::S32);
        let pre_docs: Vec<PrecomputedNaturalDoc> = pop
            .docs
            .iter()
            .take(16)
            .map(|d| PrecomputedNaturalDoc::build(synth_to_natural_doc(d), &sys))
            .collect();

        let univ = HeadSpecificUniverse::build_from_acq_docs(&pre_docs, &sys, 2);
        let dim_adm = univ.dim_adm(true);
        let dim_typ = univ.dim_typ(true);
        let dim_onto = univ.dim_onto(false);

        let mut w_e = vec![0.0f32; dim_adm];
        for (i, w) in w_e.iter_mut().enumerate() {
            *w = (((i as i32 * 37) % 101) - 50) as f32 * 0.015;
        }
        let mut w_t = vec![[0.0f32; 4]; dim_typ];
        for (i, row) in w_t.iter_mut().enumerate() {
            for (c, cell) in row.iter_mut().enumerate() {
                *cell = ((((i * 17 + c * 31) as i32) % 89) - 44) as f32 * 0.012;
            }
        }
        let mut w_u = vec![0.0f32; dim_onto];
        for (i, w) in w_u.iter_mut().enumerate() {
            *w = (((i as i32 * 23) % 73) - 36) as f32 * 0.01;
        }

        let cap = ComposedCapsule {
            name: "SYNTH_TEST".to_string(),
            cfg: HeadSpecificConfig::DV7_COMPOSED_DEFAULT,
            dim_base: univ.dim_base,
            dim_adm,
            dim_typ,
            dim_onto,
            w_e,
            b_e: -0.35,
            w_t,
            b_t: [0.05, -0.02, 0.03, -0.06],
            w_u,
            b_u: 0.45,
            cal_scale: 1.15,
            cal_shift: -0.1,
            tau_exist: 0.24,
            tau_u: 0.50,
            tau_defer: 0.40,
        };
        (univ, cap, sys)
    }

    #[test]
    fn open_addr_unified_and_dense_hybrid_match_universe_100pct() {
        let (univ, _, _) = make_synthetic_universe_and_capsule();
        let per_ns = PerNamespaceTables::build_from_universe(&univ);
        assert!(per_ns.base.load_factor() <= 0.40);
        assert!(per_ns.rf3.load_factor() <= 0.40);
        assert!(per_ns.rf1.load_factor() <= 0.40);

        let unified = UnifiedOpenAddrTable::build_from_universe(&univ);
        assert!(unified.load_factor() <= 0.40);

        let dense = DenseHybridTable::build_from_universe(&univ);
        assert!(dense.sparse_base.load_factor() <= 0.40);

        for (i, &k) in univ.base_keys.iter().enumerate() {
            let expected = Some(i as u32);
            assert_eq!(univ.map_base.get(k), expected);
            assert_eq!(per_ns.base.get(k), expected);
            assert_eq!(unified.get_base_fid(k), i as u32);
            assert_eq!(dense.get_base(k), expected);
        }
        for (i, &k) in univ.rf3_keys.iter().enumerate() {
            let expected = (univ.dim_base + i) as u32;
            assert_eq!(per_ns.rf3.get(k), Some(expected));
            assert_eq!(unified.get_rf3_fid(k), expected);
            assert_eq!(dense.get_rf3_fid(k), expected);
        }
        for (i, &k) in univ.rf1_keys.iter().enumerate() {
            let expected = (univ.dim_base + i) as u32;
            assert_eq!(per_ns.rf1.get(k), Some(expected));
            assert_eq!(unified.get_rf1_fid(k), expected);
            assert_eq!(dense.get_rf1_fid(k), expected);
        }

        // Probe misses across all lanes
        for probe in 0..2000u64 {
            let k = mix64(probe ^ 0xDEAD_BEEF_CAFE_BABE);
            assert_eq!(per_ns.base.get(k), univ.map_base.get(k));
            assert_eq!(dense.get_base(k), univ.map_base.get(k));
            assert_eq!(unified.get_base_fid(k), univ.map_base.get(k).unwrap_or(EMPTY_FID));
            assert_eq!(per_ns.rf3.get(k), univ.map_rf3.get(k));
            assert_eq!(unified.get_rf3_fid(k), univ.map_rf3.get(k).unwrap_or(EMPTY_FID));
            assert_eq!(per_ns.rf1.get(k), univ.map_rf1.get(k));
            assert_eq!(unified.get_rf1_fid(k), univ.map_rf1.get(k).unwrap_or(EMPTY_FID));
        }

        // Verify u64::MAX key edge case in OpenAddrTable with EMPTY_FID sentinel
        let edge_tbl = OpenAddrTable::build(&[(u64::MAX, 42), (0, 7)]);
        assert_eq!(edge_tbl.get(u64::MAX), Some(42));
        assert_eq!(edge_tbl.get(0), Some(7));
        assert_eq!(edge_tbl.get(1), None);
    }

    #[test]
    fn zero_alloc_rf3_and_stack_rf1_match_reference_bit_for_bit() {
        let pop = generate_population(101);
        let sys = RidgeSystem::build(&pop, SeedBudget::S32);
        let (univ, _, _) = make_synthetic_universe_and_capsule();
        let tables = KernelTables::build(&univ, LookupBackend::DenseHybrid);

        let text = concat!(
            "\u{201C}Inspector Elena Vance,\u{201D} said Dr. Marcus Chen\u{2014}near caf\u{00E9} R\u{00E9}sum\u{00E9} & \u{00DC}BER Corp.\n\n",
            "Northbridge Harbor Authority approved an extraordinarily long multi-word organizational span ",
            "exceeding two hundred fifty six bytes so that the heap fallback path in emit_rf1_stack ",
            "is exercised identically alongside short Unicode tokens like Zürich and São Paulo in 2026!"
        );
        let policy = SentencePolicy::UnicodeClosingQuotes;
        let (canon, offsets) = normalize::canonicalize(text);
        let mut vocab = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);

        let mut spans = Vec::new();
        for i in 0..toks.len() {
            for len in 1..=6usize {
                if i + len <= toks.len() && toks[i].sentence_id == toks[i + len - 1].sentence_id {
                    spans.push(CandidateSpan {
                        start_byte: toks[i].start_byte,
                        end_byte: toks[i + len - 1].end_byte,
                        tok_start: i as u32,
                        tok_end: (i + len) as u32,
                        sentence_id: toks[i].sentence_id,
                        origin: crate::candidates::CandidateOrigin::ExhaustiveEnum,
                        pattern_id: u32::MAX,
                    });
                }
            }
        }
        // Also add >256B span to test fallback path
        if toks.len() >= 10 {
            spans.push(CandidateSpan {
                start_byte: 0,
                end_byte: text.len() as u32,
                tok_start: 0,
                tok_end: toks.len() as u32,
                sentence_id: 0,
                origin: crate::candidates::CandidateOrigin::ExhaustiveEnum,
                pattern_id: u32::MAX,
            });
        }

        let mut doc_cache = SharedDocBaseUnaryCache::new();
        doc_cache.prepare(text, &toks, sys.proposer.vocab.base_len(), &sys.idf, &tables);

        let nat_doc = NaturalDoc {
            document_id: "unicode_test".to_string(),
            document_content_sha256: String::new(),
            text: text.to_string(),
            coordinate_origin: "UTF8".to_string(),
            source_coordinate_origin: "UTF8".to_string(),
            annotation_contract_id: "TEST".to_string(),
            source_annotation_contract_id: "TEST".to_string(),
            source_id: "unicode_test".to_string(),
            genre: "TEST".to_string(),
            reconciled_license: "CC0".to_string(),
            license_use_tier: "DEV".to_string(),
            partition: "acquisition".to_string(),
            root_id: "unicode_test".to_string(),
            source_token_count: toks.len(),
            observations: Vec::new(),
            boundary_relations: Vec::new(),
        };
        let pre = PrecomputedNaturalDoc {
            doc: nat_doc,
            toks: toks.clone(),
            sents: sents.clone(),
            p0_spans: Vec::new(),
            p6_spans: spans.clone(),
            lidx: crate::features_m4::LocalCandidateIndex::build(&spans),
            gold_typed_map: BTreeMap::new(),
            gold_any_entity_set: BTreeSet::new(),
            gold_ooo_set: BTreeSet::new(),
            out_of_task_spans: BTreeSet::new(),
            nested_named_inner_set: BTreeSet::new(),
        };

        for cand in &spans {
            // RF3 parity
            let mut ref3 = Vec::new();
            emit_rf3_inline(text, &toks, cand, |k, v| {
                if let Some(fid) = univ.map_rf3.get(k) {
                    ref3.push((fid, v));
                }
            });
            let mut fast3 = Vec::new();
            emit_rf3_zero_alloc(&doc_cache, &tables, cand, |fid, v| {
                fast3.push((fid, v));
            });
            assert_eq!(ref3.len(), fast3.len());
            for (a, b) in ref3.iter().zip(fast3.iter()) {
                assert_eq!(a.0, b.0);
                assert_eq!(a.1.to_bits(), b.1.to_bits());
            }

            // RF1 parity
            let mut ref1 = Vec::new();
            emit_rf_extra_features(&pre, cand, RfConfig::RF1, &mut ref1);
            let mut fast1 = Vec::new();
            emit_rf1_stack(text, cand, |k, v| fast1.push((k, v)));
            assert_eq!(ref1.len(), fast1.len());
            for (a, b) in ref1.iter().zip(fast1.iter()) {
                assert_eq!(a.0, b.0);
                assert_eq!(a.1.to_bits(), b.1.to_bits());
            }
        }
    }

    #[test]
    fn kernel_backends_match_hashmap_ref_zero_diff_on_unicode_and_shortrun() {
        let (univ, cap, sys) = make_synthetic_universe_and_capsule();
        let mut hm_base = HashMap::with_capacity(univ.base_keys.len() * 2);
        for (i, &k) in univ.base_keys.iter().enumerate() {
            hm_base.insert(k, i as u32);
        }
        let mut hm_rf3 = HashMap::with_capacity(univ.rf3_keys.len() * 2 + 1);
        for (i, &k) in univ.rf3_keys.iter().enumerate() {
            hm_rf3.insert(k, (univ.dim_base + i) as u32);
        }
        let mut hm_rf1 = HashMap::with_capacity(univ.rf1_keys.len() * 2 + 1);
        for (i, &k) in univ.rf1_keys.iter().enumerate() {
            hm_rf1.insert(k, (univ.dim_base + i) as u32);
        }

        let unicode_doc = concat!(
            "\u{201C}Inspector Elena Vance,\u{201D} said Dr. Marcus Chen at Northbridge Tower.\n\n",
            "Zurich Bank and Kyoto Observatory reviewed caf\u{00E9} r\u{00E9}sum\u{00E9} records ",
            "without never confusing Harbor Basin Authority or Sofia Alvarez in Geneva."
        );
        let shortrun_path = Path::new(r"C:\code land\clean-rust\docs\shortrun.md");
        let mut docs: Vec<String> = vec![unicode_doc.to_string()];
        if shortrun_path.exists() {
            docs.push(std::fs::read_to_string(shortrun_path).unwrap());
        }

        let policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;

        for doc in &docs {
            let (ref_outs, ref_cands, ref_fp, ref_stp) =
                cap.execute_hashmap_undeferred_ref(doc, &sys, &hm_base, &hm_rf3, &hm_rf1, 30_000.0);
            assert!(!ref_stp);

            let (canon, offsets) = normalize::canonicalize(doc);
            let mut vocab = sys.proposer.vocab.fork();
            let (toks, sents) = tokenize_canonical_with_policy(doc, &canon, &offsets, &mut vocab, policy);
            let raw = sys.propose_p6_raw(doc, &toks, policy, -4.0, true, true, true);
            let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
            let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
            let ctx = DocContext::build(
                doc,
                &toks,
                &sents,
                sys.proposer.vocab.base_len(),
                &sys.idf,
                &sys.proposer.vocab,
            );

            for backend in LookupBackend::ALL {
                let tables = KernelTables::build(&univ, backend);
                let mut scratch = KernelScratch::new();
                let (outs, cands, fp, stp) = execute_operational_prepared(
                    doc,
                    &ctx,
                    &spans,
                    &cap,
                    &tables,
                    &mut scratch,
                    cap.cfg.use_deferral,
                    30_000.0,
                    Instant::now(),
                );
                assert!(!stp);
                assert_eq!(cands, ref_cands);
                assert_eq!(fp, ref_fp);
                assert_eq!(outs.len(), ref_outs.len());
                for (a, b) in outs.iter().zip(ref_outs.iter()) {
                    assert_eq!(a.start_byte, b.start_byte);
                    assert_eq!(a.end_byte, b.end_byte);
                    assert_eq!(a.disposition, b.disposition);
                    assert_eq!(a.best_t, b.best_t);
                    assert_eq!(a.q.to_bits(), b.q.to_bits(), "q bit-exactness mismatch");
                    assert_eq!(a.u.to_bits(), b.u.to_bits(), "u bit-exactness mismatch");
                    assert_eq!(
                        a.best_tp.to_bits(),
                        b.best_tp.to_bits(),
                        "best_tp bit-exactness mismatch"
                    );
                }

                // Also verify Base cache matches emit_candidate_features bit-for-bit
                if let Some(first_c) = spans.first() {
                    let mut ref_b = Vec::new();
                    emit_candidate_features(&ctx, first_c, LaneMask::ALL, |k, v| {
                        if let Some(&fid) = hm_base.get(&k) {
                            ref_b.push((fid, v));
                        }
                    });
                    let mut fast_b = Vec::new();
                    emit_base_cached_fids(&ctx, &scratch.doc_cache, &tables, first_c, |fid, v| {
                        fast_b.push((fid, v));
                    });
                    assert_eq!(ref_b.len(), fast_b.len());
                    for (x, y) in ref_b.iter().zip(fast_b.iter()) {
                        assert_eq!(x.0, y.0);
                        assert_eq!(x.1.to_bits(), y.1.to_bits());
                    }
                }
            }
        }
    }

    #[test]
    fn frozen_dv7_capsule_shortrun_exact_parity_when_present() {
        let cap_path = Path::new(crate::DV7_FROZEN_CAP_PATH);
        let shortrun_path = Path::new(r"C:\code land\clean-rust\docs\shortrun.md");
        if !cap_path.exists() || !shortrun_path.exists() {
            return;
        }
        let cap_bytes = std::fs::read(cap_path).unwrap();
        let (univ, cap) = ComposedCapsule::deserialize_binary(&cap_bytes).unwrap();
        assert_eq!(univ.dim_base, 15_343);
        assert_eq!(univ.dim_rf3, 10_465);
        assert_eq!(univ.dim_rf1, 9_315);
        assert_eq!(univ.dim_base + univ.dim_rf3 + univ.dim_rf1, 35_123);

        let pop = generate_population(101);
        let sys = RidgeSystem::build(&pop, SeedBudget::S32);
        let text = std::fs::read_to_string(shortrun_path).unwrap();

        let mut hm_base = HashMap::with_capacity(univ.base_keys.len() * 2);
        for (i, &k) in univ.base_keys.iter().enumerate() {
            hm_base.insert(k, i as u32);
        }
        let mut hm_rf3 = HashMap::with_capacity(univ.rf3_keys.len() * 2 + 1);
        for (i, &k) in univ.rf3_keys.iter().enumerate() {
            hm_rf3.insert(k, (univ.dim_base + i) as u32);
        }
        let mut hm_rf1 = HashMap::with_capacity(univ.rf1_keys.len() * 2 + 1);
        for (i, &k) in univ.rf1_keys.iter().enumerate() {
            hm_rf1.insert(k, (univ.dim_base + i) as u32);
        }

        let (ref_outs, ref_cands, ref_fp, ref_stp) =
            cap.execute_hashmap_undeferred_ref(&text, &sys, &hm_base, &hm_rf3, &hm_rf1, 30_000.0);
        assert!(!ref_stp);

        let policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;
        let (canon, offsets) = normalize::canonicalize(&text);
        let mut vocab = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_canonical_with_policy(&text, &canon, &offsets, &mut vocab, policy);
        let raw = sys.propose_p6_raw(&text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        let ctx = DocContext::build(
            &text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );

        for backend in LookupBackend::ALL {
            let tables = KernelTables::build(&univ, backend);
            let mut scratch = KernelScratch::new();
            let (outs, cands, fp, stp) = execute_operational_prepared(
                &text,
                &ctx,
                &spans,
                &cap,
                &tables,
                &mut scratch,
                cap.cfg.use_deferral,
                30_000.0,
                Instant::now(),
            );
            assert!(!stp);
            assert_eq!(cands, ref_cands);
            assert_eq!(fp, ref_fp);
            assert_eq!(outs.len(), ref_outs.len());
            for (a, b) in outs.iter().zip(ref_outs.iter()) {
                assert_eq!(a.start_byte, b.start_byte);
                assert_eq!(a.end_byte, b.end_byte);
                assert_eq!(a.disposition, b.disposition);
                assert_eq!(a.best_t, b.best_t);
                assert_eq!(a.q.to_bits(), b.q.to_bits());
                assert_eq!(a.u.to_bits(), b.u.to_bits());
                assert_eq!(a.best_tp.to_bits(), b.best_tp.to_bits());
            }
        }
    }

    #[test]
    fn frozen_dv7_abi_accounting_and_latency_audit_when_present() {
        let cap_path = Path::new(crate::DV7_FROZEN_CAP_PATH);
        let shortrun_path = Path::new(r"C:\code land\clean-rust\docs\shortrun.md");
        if !cap_path.exists() || !shortrun_path.exists() {
            return;
        }
        let cap_bytes = std::fs::read(cap_path).unwrap();
        let (univ, cap) = ComposedCapsule::deserialize_binary(&cap_bytes).unwrap();
        let pop = generate_population(101);
        let sys = RidgeSystem::build(&pop, SeedBudget::S32);
        let text = std::fs::read_to_string(shortrun_path).unwrap();

        let per_ns = KernelTables::build(&univ, LookupBackend::PerNamespaceOpenAddr);
        let unified = KernelTables::build(&univ, LookupBackend::UnifiedOpenAddr);
        let dense = KernelTables::build(&univ, LookupBackend::DenseHybrid);

        assert!(per_ns.lookup_bytes() <= 5 * 1024 * 1024);
        assert!(unified.lookup_bytes() <= 5 * 1024 * 1024);
        assert!(dense.lookup_bytes() <= 5 * 1024 * 1024);

        let mut hm_base = HashMap::with_capacity(univ.base_keys.len() * 2);
        for (i, &k) in univ.base_keys.iter().enumerate() {
            hm_base.insert(k, i as u32);
        }
        let mut hm_rf3 = HashMap::with_capacity(univ.rf3_keys.len() * 2 + 1);
        for (i, &k) in univ.rf3_keys.iter().enumerate() {
            hm_rf3.insert(k, (univ.dim_base + i) as u32);
        }
        let mut hm_rf1 = HashMap::with_capacity(univ.rf1_keys.len() * 2 + 1);
        for (i, &k) in univ.rf1_keys.iter().enumerate() {
            hm_rf1.insert(k, (univ.dim_base + i) as u32);
        }

        let mut scratch_base = Vec::with_capacity(64);
        let t_hm = Instant::now();
        let (_, n_cands, fp_hm, _) =
            cap.execute_hashmap_undeferred_ref(&text, &sys, &hm_base, &hm_rf3, &hm_rf1, 30_000.0);
        let hm_ms = t_hm.elapsed().as_secs_f64() * 1000.0;

        let t_flat = Instant::now();
        let (outs_flat, _, fp_flat, _) =
            cap.execute_flat_deferred(&text, &sys, &univ, &mut scratch_base, 30_000.0);
        let flat_ms = t_flat.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(fp_flat, fp_hm);

        let mut engine_per_ns = crate::recognition::ExactRecognitionEngine::new(
            &univ,
            LookupBackend::PerNamespaceOpenAddr,
        );
        let mut engine_unified = crate::recognition::ExactRecognitionEngine::new(
            &univ,
            LookupBackend::UnifiedOpenAddr,
        );
        let mut engine_dense = crate::recognition::ExactRecognitionEngine::new(
            &univ,
            LookupBackend::DenseHybrid,
        );

        let out_per_ns = engine_per_ns.execute_operational(&text, &sys, &cap, true, 30_000.0);
        let out_unified = engine_unified.execute_operational(&text, &sys, &cap, true, 30_000.0);
        let out_dense = engine_dense.execute_operational(&text, &sys, &cap, true, 30_000.0);

        assert_eq!(out_per_ns.fingerprint_u64, fp_hm);
        assert_eq!(out_unified.fingerprint_u64, fp_hm);
        assert_eq!(out_dense.fingerprint_u64, fp_hm);
        assert_eq!(out_dense.spans.len(), outs_flat.len());

        eprintln!(
            "DV7_ABI_AUDIT cands={} outs={} fp={} per_ns_bytes={} unified_bytes={} dense_bytes={} scratch_bytes={} hm_ms={:.3} flat_ms={:.3} per_ns_ms={:.3} unified_ms={:.3} dense_ms={:.3}",
            n_cands,
            outs_flat.len(),
            fp_hm,
            per_ns.lookup_bytes(),
            unified.lookup_bytes(),
            dense.lookup_bytes(),
            engine_dense.active_scratch_bytes(),
            hm_ms,
            flat_ms,
            out_per_ns.elapsed_ms,
            out_unified.elapsed_ms,
            out_dense.elapsed_ms,
        );
    }
}
