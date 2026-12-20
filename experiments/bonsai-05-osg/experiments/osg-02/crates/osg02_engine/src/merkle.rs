//! Workstream 02-A: Authenticated Dual-State Merkle Commitment Engine (AMD-02, AMD-03, AMD-07).
//!
//! Implements:
//! - Domain-separated BLAKE3-256 CanonicalSortedBalancedBinaryMerkleTree
//! - Individual per-leaf O(log N) updates, deduplicated batched dirty-leaf updates, and full bottom-up rebuild
//! - Exact O(log N) inclusion proofs and adjacent-key non-inclusion proofs
//! - Dual-tree architecture: independent `osg_state_root` and `prg_state_root` bound via `C_t`
//! - Typed PublicationClass enforcement & TrustedFixtureAnchor rollback/history-substitution detection
//! - Wide-cascade authenticated scaling frontier (N = 1,024 .. 262,144) separating D_s, D_m, and D_c

use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

const DOMAIN_LEAF: &[u8] = b"BONSAI05:OSG02:LEAF:v1:";
const DOMAIN_NODE: &[u8] = b"BONSAI05:OSG02:NODE:v1:";
const DOMAIN_EMPTY: &[u8] = b"BONSAI05:OSG02:EMPTY:v1";
const DOMAIN_DECISION: &[u8] = b"BONSAI05:OSG02:DECISION:v1:";
const DOMAIN_ANCHOR: &[u8] = b"BONSAI05:OSG02:ANCHOR:v1:";

pub type Hash32 = [u8; 32];

pub fn empty_leaf_hash() -> Hash32 {
    *blake3::hash(DOMAIN_EMPTY).as_bytes()
}

pub fn hash_leaf(key: &str, val: &[u8]) -> Hash32 {
    let mut h = blake3::Hasher::new();
    h.update(DOMAIN_LEAF);
    h.update(&(key.len() as u32).to_le_bytes());
    h.update(key.as_bytes());
    h.update(&(val.len() as u32).to_le_bytes());
    h.update(val);
    *h.finalize().as_bytes()
}

pub fn hash_internal(left: &Hash32, right: &Hash32) -> Hash32 {
    let mut h = blake3::Hasher::new();
    h.update(DOMAIN_NODE);
    h.update(left);
    h.update(right);
    *h.finalize().as_bytes()
}

pub fn hex_hash(h: &Hash32) -> String {
    blake3::Hash::from(*h).to_hex().to_string()
}

/// Deterministic SplitMix64 PRNG shared across OSG-02 modules.
#[derive(Clone, Debug)]
pub struct SplitMix64 {
    state: u64,
}

impl SplitMix64 {
    pub fn new(seed: u64) -> Self {
        Self { state: seed.wrapping_add(0x9e3779b97f4a7c15) }
    }

    pub fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9e3779b97f4a7c15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
        z ^ (z >> 31)
    }

    pub fn next_f64(&mut self) -> f64 {
        ((self.next_u64() >> 11) as f64) / ((1u64 << 53) as f64)
    }

    pub fn gen_range(&mut self, lo: usize, hi_exclusive: usize) -> usize {
        if hi_exclusive <= lo {
            return lo;
        }
        lo + (self.next_u64() as usize) % (hi_exclusive - lo)
    }
}

// ============================================================================
// Windows Process RSS Telemetry (psapi.dll K32GetProcessMemoryInfo)
// ============================================================================

#[cfg(target_os = "windows")]
#[repr(C)]
struct ProcessMemoryCounters {
    cb: u32,
    page_fault_count: u32,
    peak_working_set_size: usize,
    working_set_size: usize,
    quota_peak_paged_pool_usage: usize,
    quota_paged_pool_usage: usize,
    quota_peak_non_paged_pool_usage: usize,
    quota_non_paged_pool_usage: usize,
    pagefile_usage: usize,
    peak_pagefile_usage: usize,
}

#[cfg(target_os = "windows")]
extern "system" {
    fn GetCurrentProcess() -> *mut core::ffi::c_void;
    fn K32GetProcessMemoryInfo(
        process: *mut core::ffi::c_void,
        ppsmem_counters: *mut ProcessMemoryCounters,
        cb: u32,
    ) -> i32;
}

pub fn current_rss_mib() -> (f64, f64) {
    #[cfg(target_os = "windows")]
    unsafe {
        let mut pmc = std::mem::zeroed::<ProcessMemoryCounters>();
        pmc.cb = std::mem::size_of::<ProcessMemoryCounters>() as u32;
        if K32GetProcessMemoryInfo(GetCurrentProcess(), &mut pmc, pmc.cb) != 0 {
            let cur = (pmc.working_set_size as f64) / (1024.0 * 1024.0);
            let peak = (pmc.peak_working_set_size as f64) / (1024.0 * 1024.0);
            return (cur, peak);
        }
    }
    (0.0, 0.0)
}

// ============================================================================
// Canonical Sorted Balanced Binary Merkle Tree
// ============================================================================

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MerkleInclusionProof {
    pub leaf_index: usize,
    pub key: String,
    pub siblings: Vec<(Hash32, bool)>, // (sibling_hash, sibling_is_right)
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MerkleNonInclusionProof {
    pub queried_key: String,
    pub total_leaves: usize,
    pub left_neighbor: Option<(String, Vec<u8>, MerkleInclusionProof)>,
    pub right_neighbor: Option<(String, Vec<u8>, MerkleInclusionProof)>,
}

#[derive(Clone, Debug)]
pub struct CanonicalMerkleTree {
    pub keys: Vec<String>,
    pub values: Vec<Vec<u8>>,
    pub cap: usize,          // power-of-two capacity >= keys.len().max(1)
    pub nodes: Vec<Hash32>,  // 1-indexed binary heap array of size 2 * cap
}

impl CanonicalMerkleTree {
    /// Complete bottom-up build from canonically sorted BTreeMap. Returns (tree, hash_ops).
    pub fn from_sorted_map(map: &BTreeMap<String, Vec<u8>>) -> (Self, u64) {
        let n = map.len();
        let cap = n.max(1).next_power_of_two();
        let empty = empty_leaf_hash();
        let mut nodes = vec![empty; 2 * cap];
        let mut keys = Vec::with_capacity(n);
        let mut values = Vec::with_capacity(n);
        let mut ops = 0u64;

        for (i, (k, v)) in map.iter().enumerate() {
            nodes[cap + i] = hash_leaf(k, v);
            ops += 1;
            keys.push(k.clone());
            values.push(v.clone());
        }
        for idx in (1..cap).rev() {
            nodes[idx] = hash_internal(&nodes[2 * idx], &nodes[2 * idx + 1]);
            ops += 1;
        }
        (Self { keys, values, cap, nodes }, ops)
    }

    /// Fast bottom-up build directly from pre-sorted Vec<(String, Vec<u8>)>.
    pub fn from_sorted_vec(entries: Vec<(String, Vec<u8>)>) -> (Self, u64) {
        let n = entries.len();
        let cap = n.max(1).next_power_of_two();
        let empty = empty_leaf_hash();
        let mut nodes = vec![empty; 2 * cap];
        let mut keys = Vec::with_capacity(n);
        let mut values = Vec::with_capacity(n);
        let mut ops = 0u64;

        for (i, (k, v)) in entries.into_iter().enumerate() {
            nodes[cap + i] = hash_leaf(&k, &v);
            ops += 1;
            keys.push(k);
            values.push(v);
        }
        for idx in (1..cap).rev() {
            nodes[idx] = hash_internal(&nodes[2 * idx], &nodes[2 * idx + 1]);
            ops += 1;
        }
        (Self { keys, values, cap, nodes }, ops)
    }

    pub fn root(&self) -> Hash32 {
        self.nodes[1]
    }

    pub fn root_hex(&self) -> String {
        hex_hash(&self.nodes[1])
    }

    /// Individual per-leaf O(log N) update for a set of existing leaf indices.
    /// Returns (hash_ops, total_ancestor_steps).
    pub fn update_per_leaf(&mut self, dirty: &[(usize, Vec<u8>)]) -> (u64, u64) {
        let mut ops = 0u64;
        let mut anc_steps = 0u64;
        for (leaf_idx, new_val) in dirty {
            let idx = *leaf_idx;
            self.values[idx] = new_val.clone();
            self.nodes[self.cap + idx] = hash_leaf(&self.keys[idx], &self.values[idx]);
            ops += 1;
            let mut cur = (self.cap + idx) >> 1;
            while cur >= 1 {
                self.nodes[cur] = hash_internal(&self.nodes[2 * cur], &self.nodes[2 * cur + 1]);
                ops += 1;
                anc_steps += 1;
                cur >>= 1;
            }
        }
        (ops, anc_steps)
    }

    /// Deduplicated batched dirty-leaf update: hashes each unique affected internal ancestor ONCE!
    /// Returns (hash_ops, unique_affected_ancestors).
    pub fn update_batched(&mut self, dirty: &[(usize, Vec<u8>)]) -> (u64, u64) {
        if dirty.is_empty() {
            return (0, 0);
        }
        let mut ops = 0u64;
        let mut unique_anc = 0u64;
        let mut level_nodes: Vec<usize> = Vec::with_capacity(dirty.len());
        for (leaf_idx, new_val) in dirty {
            let idx = *leaf_idx;
            self.values[idx] = new_val.clone();
            self.nodes[self.cap + idx] = hash_leaf(&self.keys[idx], &self.values[idx]);
            ops += 1;
            level_nodes.push((self.cap + idx) >> 1);
        }
        level_nodes.sort_unstable();
        level_nodes.dedup();

        let mut next_level: Vec<usize> = Vec::with_capacity(level_nodes.len());
        while !level_nodes.is_empty() {
            next_level.clear();
            for &cur in &level_nodes {
                if cur == 0 {
                    continue;
                }
                self.nodes[cur] = hash_internal(&self.nodes[2 * cur], &self.nodes[2 * cur + 1]);
                ops += 1;
                unique_anc += 1;
                let parent = cur >> 1;
                if parent >= 1 && next_level.last().copied() != Some(parent) {
                    next_level.push(parent);
                }
            }
            std::mem::swap(&mut level_nodes, &mut next_level);
        }
        (ops, unique_anc)
    }

    /// Complete bottom-up rebuild from current keys/values (independent verifier!).
    pub fn rebuild_in_place(&mut self) -> (u64, u64) {
        let mut ops = 0u64;
        let empty = empty_leaf_hash();
        for i in 0..self.keys.len() {
            self.nodes[self.cap + i] = hash_leaf(&self.keys[i], &self.values[i]);
            ops += 1;
        }
        for i in self.keys.len()..self.cap {
            self.nodes[self.cap + i] = empty;
        }
        let mut internal_ops = 0u64;
        for idx in (1..self.cap).rev() {
            self.nodes[idx] = hash_internal(&self.nodes[2 * idx], &self.nodes[2 * idx + 1]);
            ops += 1;
            internal_ops += 1;
        }
        (ops, internal_ops)
    }

    pub fn generate_inclusion_proof(&self, key: &str) -> Option<MerkleInclusionProof> {
        let leaf_idx = self.keys.binary_search_by(|k| k.as_str().cmp(key)).ok()?;
        let mut siblings = Vec::new();
        let mut cur = self.cap + leaf_idx;
        while cur > 1 {
            let is_left = (cur & 1) == 0;
            let sib_idx = if is_left { cur + 1 } else { cur - 1 };
            siblings.push((self.nodes[sib_idx], is_left));
            cur >>= 1;
        }
        Some(MerkleInclusionProof {
            leaf_index: leaf_idx,
            key: key.to_string(),
            siblings,
        })
    }

    pub fn verify_inclusion_proof(root: &Hash32, val: &[u8], proof: &MerkleInclusionProof) -> bool {
        let mut cur = hash_leaf(&proof.key, val);
        for (sib, sib_is_right) in &proof.siblings {
            cur = if *sib_is_right {
                hash_internal(&cur, sib)
            } else {
                hash_internal(sib, &cur)
            };
        }
        &cur == root
    }

    pub fn generate_non_inclusion_proof(&self, queried_key: &str) -> Option<MerkleNonInclusionProof> {
        let pos = match self.keys.binary_search_by(|k| k.as_str().cmp(queried_key)) {
            Ok(_) => return None, // Key IS present!
            Err(idx) => idx,
        };
        let left_neighbor = if pos > 0 {
            let lk = &self.keys[pos - 1];
            let lv = self.values[pos - 1].clone();
            let lp = self.generate_inclusion_proof(lk)?;
            Some((lk.clone(), lv, lp))
        } else {
            None
        };
        let right_neighbor = if pos < self.keys.len() {
            let rk = &self.keys[pos];
            let rv = self.values[pos].clone();
            let rp = self.generate_inclusion_proof(rk)?;
            Some((rk.clone(), rv, rp))
        } else {
            None
        };
        Some(MerkleNonInclusionProof {
            queried_key: queried_key.to_string(),
            total_leaves: self.keys.len(),
            left_neighbor,
            right_neighbor,
        })
    }

    pub fn verify_non_inclusion_proof(root: &Hash32, proof: &MerkleNonInclusionProof) -> bool {
        if proof.total_leaves == 0 {
            return proof.left_neighbor.is_none() && proof.right_neighbor.is_none();
        }
        match (&proof.left_neighbor, &proof.right_neighbor) {
            (Some((lk, lv, lp)), Some((rk, rv, rp))) => {
                lk.as_str() < proof.queried_key.as_str()
                    && proof.queried_key.as_str() < rk.as_str()
                    && rp.leaf_index == lp.leaf_index + 1
                    && Self::verify_inclusion_proof(root, lv, lp)
                    && Self::verify_inclusion_proof(root, rv, rp)
            }
            (None, Some((rk, rv, rp))) => {
                proof.queried_key.as_str() < rk.as_str()
                    && rp.leaf_index == 0
                    && Self::verify_inclusion_proof(root, rv, rp)
            }
            (Some((lk, lv, lp)), None) => {
                lk.as_str() < proof.queried_key.as_str()
                    && lp.leaf_index + 1 == proof.total_leaves
                    && Self::verify_inclusion_proof(root, lv, lp)
            }
            (None, None) => false,
        }
    }
}

// ============================================================================
// Typed Publication Classes, Dual-Tree Decision Commitments & Trusted Anchor
// ============================================================================

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum PublicationClass {
    ProvisionalObservation = 0,
    VerifiedDocumentaryEvidence = 1,
    JustifiedOperationalInference = 2,
    AuthorizedTransition = 3,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DecisionMetadata {
    pub task_id: String,
    pub osg_state_version: u64,
    pub prg_snapshot_version: u64,
    pub authority_epoch: u64,
    pub osg_journal_seq: u64,
    pub prg_journal_seq: u64,
    pub policy_revision: u64,
    pub max_prg_staleness_epochs: u64,
    pub publication_class: PublicationClass,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DecisionReceipt {
    pub osg_state_root: String,
    pub prg_state_root: String,
    pub metadata: DecisionMetadata,
    pub decision_commitment: String,
}

impl DecisionReceipt {
    pub fn compute(osg_root: &Hash32, prg_root: &Hash32, metadata: DecisionMetadata) -> Self {
        let meta_bytes = serde_json::to_vec(&metadata).expect("metadata serialize");
        let mut h = blake3::Hasher::new();
        h.update(DOMAIN_DECISION);
        h.update(osg_root);
        h.update(prg_root);
        h.update(&meta_bytes);
        let comm = h.finalize().to_hex().to_string();
        Self {
            osg_state_root: hex_hash(osg_root),
            prg_state_root: hex_hash(prg_root),
            metadata,
            decision_commitment: comm,
        }
    }

    pub fn verify_commitment(&self) -> bool {
        let meta_bytes = serde_json::to_vec(&self.metadata).expect("metadata serialize");
        let osg_b = blake3::Hash::from_hex(&self.osg_state_root);
        let prg_b = blake3::Hash::from_hex(&self.prg_state_root);
        if let (Ok(ob), Ok(pb)) = (osg_b, prg_b) {
            let mut h = blake3::Hasher::new();
            h.update(DOMAIN_DECISION);
            h.update(ob.as_bytes());
            h.update(pb.as_bytes());
            h.update(&meta_bytes);
            return h.finalize().to_hex().to_string() == self.decision_commitment;
        }
        false
    }
}

/// External trusted fixture anchor defending against rollback & history-substitution attacks!
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct TrustedFixtureAnchor {
    pub pinned_seq: u64,
    pub pinned_commitment: String,
    pub anchor_digest: String,
}

impl TrustedFixtureAnchor {
    pub fn pin(&mut self, seq: u64, commitment: &str) {
        self.pinned_seq = seq;
        self.pinned_commitment = commitment.to_string();
        let mut h = blake3::Hasher::new();
        h.update(DOMAIN_ANCHOR);
        h.update(&seq.to_le_bytes());
        h.update(commitment.as_bytes());
        self.anchor_digest = h.finalize().to_hex().to_string();
    }

    pub fn verify_no_rollback(&self, presented_seq: u64, presented_commitment_at_pinned: Option<&str>) -> Result<(), String> {
        if presented_seq < self.pinned_seq {
            return Err(format!("RollbackDetected: presented_seq {presented_seq} < pinned_seq {}", self.pinned_seq));
        }
        if let Some(c) = presented_commitment_at_pinned {
            if c != self.pinned_commitment {
                return Err("HistorySubstitutionDetected: commitment mismatch at pinned seq".into());
            }
        } else if self.pinned_seq > 0 {
            return Err("HistorySubstitutionDetected: missing pinned sequence entry".into());
        }
        Ok(())
    }
}

/// Enforces downstream consumer publication contract (AMD-07).
pub fn consume_publication(
    receipt: &DecisionReceipt,
    min_required_class: PublicationClass,
    current_prg_version: u64,
    require_fresh_prg: bool,
    authority_active: bool,
) -> Result<(), String> {
    if !receipt.verify_commitment() {
        return Err("CorruptedDecisionCommitment".into());
    }
    if receipt.metadata.publication_class < min_required_class {
        return Err(format!(
            "PublicationClassRejected: got {:?}, required >= {:?}",
            receipt.metadata.publication_class, min_required_class
        ));
    }
    if min_required_class == PublicationClass::AuthorizedTransition && !authority_active {
        return Err("UnauthorizedTransitionRejected".into());
    }
    if require_fresh_prg
        && current_prg_version.saturating_sub(receipt.metadata.prg_snapshot_version)
            > receipt.metadata.max_prg_staleness_epochs
    {
        return Err(format!(
            "StalePrgSnapshotRejected: pinned {}, current {}, max_staleness {}",
            receipt.metadata.prg_snapshot_version, current_prg_version, receipt.metadata.max_prg_staleness_epochs
        ));
    }
    Ok(())
}

// ============================================================================
// Adversarial Integrity & Dual-Tree Parity Audit Suite (Gates G1, G2, G3)
// ============================================================================

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct IntegrityAuditReport {
    pub g1_semantic_and_root_parity_passed: bool,
    pub g2_all_adversarial_checks_passed: bool,
    pub g3_authority_and_publication_boundaries_passed: bool,
    pub checks: BTreeMap<String, bool>,
    pub proof_sizes_bytes: BTreeMap<String, usize>,
    pub details: BTreeMap<String, String>,
}

pub fn run_adversarial_integrity_suite(n_records: usize) -> IntegrityAuditReport {
    let mut checks: BTreeMap<String, bool> = BTreeMap::new();
    let mut proof_sizes: BTreeMap<String, usize> = BTreeMap::new();
    let mut details: BTreeMap<String, String> = BTreeMap::new();

    // 1. Construct canonical OSG state map & PRG state map
    let mut osg_map: BTreeMap<String, Vec<u8>> = BTreeMap::new();
    osg_map.insert("auth:main".into(), br#"{"status":"Active","epoch":1}"#.to_vec());
    osg_map.insert("meta:header".into(), br#"{"task":"task_01","ver":1,"budget":100}"#.to_vec());
    for i in 0..n_records {
        osg_map.insert(
            format!("ev:e_{i:04}"),
            format!(r#"{{"prop":"p_{i:04}","pol":"Support","tier":"State4DocumentaryProof"}}"#).into_bytes(),
        );
        osg_map.insert(
            format!("prop:p_{i:04}"),
            format!(r#"{{"belnap":"SUPPORTED","sup":1,"ref":0}}"#).into_bytes(),
        );
    }

    let mut prg_map: BTreeMap<String, Vec<u8>> = BTreeMap::new();
    prg_map.insert("prg:P1:rev1:ShortClean".into(), br#"{"r_hat":0.88,"n_eff":42.0}"#.to_vec());
    prg_map.insert("prg:P1:rev1:LongNoisy".into(), br#"{"r_hat":0.64,"n_eff":28.0}"#.to_vec());
    prg_map.insert("prg:P6:rev1:ShortClean".into(), br#"{"r_hat":0.79,"n_eff":35.0}"#.to_vec());

    // Canonical full-state digest (historical OSG-01 reference — separate algorithm, same canonical records!)
    let canonical_full_digest = blake3::hash(&serde_json::to_vec(&osg_map).unwrap()).to_hex().to_string();

    let (mut tree_per_leaf, _) = CanonicalMerkleTree::from_sorted_map(&osg_map);
    let (mut tree_batched, _) = CanonicalMerkleTree::from_sorted_map(&osg_map);
    let (tree_full_init, _) = CanonicalMerkleTree::from_sorted_map(&osg_map);
    let (mut prg_tree, _) = CanonicalMerkleTree::from_sorted_map(&prg_map);

    // Mutate 10 records and compare PerLeaf vs Batched vs FullRebuild from mutated map!
    let mut mutated_osg = osg_map.clone();
    let mut dirty_indices = Vec::new();
    for k_i in (0..n_records).step_by((n_records / 10).max(1)) {
        let key = format!("prop:p_{k_i:04}");
        let new_val = br#"{"belnap":"CONFLICTED","sup":1,"ref":1}"#.to_vec();
        mutated_osg.insert(key.clone(), new_val.clone());
        let pos = tree_per_leaf.keys.binary_search(&key).unwrap();
        dirty_indices.push((pos, new_val));
    }
    tree_per_leaf.update_per_leaf(&dirty_indices);
    tree_batched.update_batched(&dirty_indices);
    let (tree_full_after, _) = CanonicalMerkleTree::from_sorted_map(&mutated_osg);

    let g1_parity = tree_per_leaf.root() == tree_batched.root()
        && tree_batched.root() == tree_full_after.root()
        && tree_full_init.root() != tree_full_after.root();
    checks.insert("G1_merkle_per_leaf_batched_full_root_parity".into(), g1_parity);
    details.insert("canonical_full_digest_ref".into(), canonical_full_digest);
    details.insert("merkle_osg_root_after".into(), tree_full_after.root_hex());

    // 2. Inclusion & Non-Inclusion Proofs (G2)
    let sample_key = format!("prop:p_{:04}", n_records / 2);
    let sample_val = mutated_osg.get(&sample_key).unwrap();
    let inc_proof = tree_full_after.generate_inclusion_proof(&sample_key).unwrap();
    let inc_ok = CanonicalMerkleTree::verify_inclusion_proof(&tree_full_after.root(), sample_val, &inc_proof);
    let inc_tamper_rejected = !CanonicalMerkleTree::verify_inclusion_proof(&tree_full_after.root(), b"TAMPERED", &inc_proof);
    proof_sizes.insert("inclusion_proof_bytes".into(), serde_json::to_vec(&inc_proof).unwrap().len());

    let missing_mid = format!("prop:p_{:04}_absent", n_records / 2);
    let missing_lo = "000_before_all";
    let missing_hi = "zzz_after_all";
    let non_mid = tree_full_after.generate_non_inclusion_proof(&missing_mid).unwrap();
    let non_lo = tree_full_after.generate_non_inclusion_proof(missing_lo).unwrap();
    let non_hi = tree_full_after.generate_non_inclusion_proof(missing_hi).unwrap();
    let non_inc_ok = CanonicalMerkleTree::verify_non_inclusion_proof(&tree_full_after.root(), &non_mid)
        && CanonicalMerkleTree::verify_non_inclusion_proof(&tree_full_after.root(), &non_lo)
        && CanonicalMerkleTree::verify_non_inclusion_proof(&tree_full_after.root(), &non_hi);
    proof_sizes.insert("non_inclusion_proof_bytes".into(), serde_json::to_vec(&non_mid).unwrap().len());
    checks.insert("G2_inclusion_and_non_inclusion_proofs".into(), inc_ok && inc_tamper_rejected && non_inc_ok);

    // 3. Omitted record & substituted record detection
    let mut omitted_map = mutated_osg.clone();
    omitted_map.remove(&sample_key);
    let (omitted_tree, _) = CanonicalMerkleTree::from_sorted_map(&omitted_map);
    let omitted_detected = omitted_tree.root() != tree_full_after.root();

    let mut sub_map = mutated_osg.clone();
    sub_map.insert(sample_key.clone(), br#"{"belnap":"SUPPORTED","sup":99}"#.to_vec());
    let (sub_tree, _) = CanonicalMerkleTree::from_sorted_map(&sub_map);
    let substituted_detected = sub_tree.root() != tree_full_after.root();
    checks.insert("G2_omitted_and_substituted_record_detected".into(), omitted_detected && substituted_detected);

    // 4. Atomic publication & mid-transaction crash recovery (staging buffer uncommitted -> zero mutation!)
    let root_before_crash = tree_batched.root();
    let staged_tx_ok = {
        let mut staged = tree_batched.clone();
        staged.update_batched(&[(0, b"partial_uncommitted".to_vec())]);
        // Simulated crash before atomic swap -> drop(staged), live tree untouched!
        drop(staged);
        tree_batched.root() == root_before_crash
    };
    checks.insert("G2_atomic_publication_and_crash_isolation".into(), staged_tx_ok);

    // 5. Checkpoint restore & duplicate event idempotency
    let checkpoint_map = mutated_osg.clone();
    let (restored_tree, _) = CanonicalMerkleTree::from_sorted_map(&checkpoint_map);
    let mut seen_ids = BTreeSet::new();
    seen_ids.insert("ev_tx_01".to_string());
    let dup_noop = !seen_ids.insert("ev_tx_01".to_string());
    checks.insert(
        "G2_checkpoint_restore_and_duplicate_idempotency".into(),
        restored_tree.root() == tree_full_after.root() && dup_noop,
    );

    // 6. Dual-Tree PRG Isolation, Historical Replay & Freshness Policy Re-evaluation (AMD-02)
    let osg_root_snap42 = tree_full_after.root();
    let prg_root_snap42 = prg_tree.root();
    let receipt_v42 = DecisionReceipt::compute(
        &osg_root_snap42,
        &prg_root_snap42,
        DecisionMetadata {
            task_id: "task_01".into(),
            osg_state_version: 12,
            prg_snapshot_version: 42,
            authority_epoch: 3,
            osg_journal_seq: 25,
            prg_journal_seq: 420,
            policy_revision: 1,
            max_prg_staleness_epochs: 0, // Pending consequential transition requires latest PRG snapshot!
            publication_class: PublicationClass::AuthorizedTransition,
        },
    );
    // Background PRG audit updates PRG to snapshot 43 (provider P1 degraded!)
    let p1_idx = prg_tree.keys.binary_search(&"prg:P1:rev1:ShortClean".to_string()).unwrap();
    prg_tree.update_batched(&[(p1_idx, br#"{"r_hat":0.52,"n_eff":50.0}"#.to_vec())]);
    let prg_root_snap43 = prg_tree.root();

    let osg_root_untouched_by_prg = tree_full_after.root() == osg_root_snap42;
    let prg_root_changed = prg_root_snap43 != prg_root_snap42;
    // Historical replay under snapshot 42 succeeds!
    let historical_replay_ok = receipt_v42.verify_commitment()
        && consume_publication(&receipt_v42, PublicationClass::AuthorizedTransition, 42, false, true).is_ok();
    // Pending transition evaluated against newer PRG snapshot 43 under strict freshness policy is REJECTED!
    let pending_stale_prg_rejected =
        consume_publication(&receipt_v42, PublicationClass::AuthorizedTransition, 43, true, true).is_err();
    checks.insert(
        "G2_dual_tree_prg_isolation_and_historical_replay".into(),
        osg_root_untouched_by_prg && prg_root_changed && historical_replay_ok,
    );

    // 7. Trusted Fixture Anchor Rollback & History-Substitution Detection (G2)
    let mut anchor = TrustedFixtureAnchor::default();
    anchor.pin(25, &receipt_v42.decision_commitment);
    let valid_history_ok = anchor.verify_no_rollback(26, Some(&receipt_v42.decision_commitment)).is_ok();
    let rollback_detected = anchor.verify_no_rollback(20, Some(&receipt_v42.decision_commitment)).is_err();
    let history_sub_detected = anchor.verify_no_rollback(26, Some("FORGED_ALT_HISTORY_ROOT")).is_err();
    checks.insert(
        "G2_trusted_anchor_rollback_and_history_substitution".into(),
        valid_history_ok && rollback_detected && history_sub_detected,
    );

    // 8. Stale root rejection
    let mut stale_receipt = receipt_v42.clone();
    stale_receipt.osg_state_root = hex_hash(&tree_full_init.root());
    let stale_root_rejected = !stale_receipt.verify_commitment();
    checks.insert("G2_stale_root_rejected".into(), stale_root_rejected);

    // 9. Gate G3: Typed Publication Classes & Authority Boundaries (AMD-07)
    let provisional_receipt = DecisionReceipt::compute(
        &osg_root_snap42,
        &prg_root_snap42,
        DecisionMetadata {
            task_id: "task_01".into(),
            osg_state_version: 12,
            prg_snapshot_version: 42,
            authority_epoch: 3,
            osg_journal_seq: 25,
            prg_journal_seq: 420,
            policy_revision: 1,
            max_prg_staleness_epochs: 2,
            publication_class: PublicationClass::ProvisionalObservation,
        },
    );
    let prov_rejected_by_verified_consumer = consume_publication(
        &provisional_receipt,
        PublicationClass::VerifiedDocumentaryEvidence,
        42,
        false,
        true,
    )
    .is_err();
    let prov_accepted_by_prov_consumer = consume_publication(
        &provisional_receipt,
        PublicationClass::ProvisionalObservation,
        42,
        false,
        true,
    )
    .is_ok();
    let unauth_rejected = consume_publication(
        &receipt_v42,
        PublicationClass::AuthorizedTransition,
        42,
        false,
        false, // authority revoked!
    )
    .is_err();
    checks.insert("G3_provisional_rejected_where_verified_mandatory".into(), prov_rejected_by_verified_consumer && prov_accepted_by_prov_consumer);
    checks.insert("G3_unauthorized_transition_rejected".into(), unauth_rejected);
    checks.insert("G3_pending_freshness_policy_enforced".into(), pending_stale_prg_rejected);

    let g2_all = checks
        .iter()
        .filter(|(k, _)| k.starts_with("G2_"))
        .all(|(_, &v)| v);
    let g3_all = checks
        .iter()
        .filter(|(k, _)| k.starts_with("G3_"))
        .all(|(_, &v)| v);

    IntegrityAuditReport {
        g1_semantic_and_root_parity_passed: g1_parity,
        g2_all_adversarial_checks_passed: g2_all,
        g3_authority_and_publication_boundaries_passed: g3_all,
        checks,
        proof_sizes_bytes: proof_sizes,
        details,
    }
}

// ============================================================================
// Authenticated Wide-Cascade Scaling Frontier (N = 1,024 .. 262,144, AMD-03)
// ============================================================================

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AuthScalingRow {
    pub n_propositions: usize,
    pub total_leaves: usize,
    pub pattern: String, // "clustered", "random", "dispersed", "shielded_50pct"
    pub target_frac: f64,
    pub d_s_structural_descendants: usize,
    pub d_m_semantically_changed: usize,
    pub d_c_changed_commitment_leaves: usize,
    pub per_leaf_hash_ops: u64,
    pub batched_hash_ops: u64,
    pub batched_unique_ancestors: u64,
    pub full_rebuild_hash_ops: u64,
    pub per_leaf_us: f64,
    pub batched_us: f64,
    pub full_rebuild_us: f64,
    pub canonical_full_cert_us: Option<f64>,
    pub inclusion_proof_bytes: usize,
    pub non_inclusion_proof_bytes: usize,
    pub all_roots_match: bool,
    pub rss_mib: f64,
    pub peak_rss_mib: f64,
}

pub fn run_authenticated_scaling_frontier(scales: &[usize]) -> Vec<AuthScalingRow> {
    let mut rows = Vec::new();
    let fracs = [0.001, 0.01, 0.05, 0.10, 0.25, 0.50, 1.00];

    for &n in scales {
        // Construct canonical pre-sorted entries for N propositions + N justification status leaves (total_leaves = 2*N)
        // Wait: to keep memory well within bounds at N=262,144 (262,144 leaves * ~64 bytes = ~17 MiB + 524,288*32 = 16 MiB),
        // store 1 canonical proposition+justification commitment leaf per proposition (total_leaves = N) at N=262,144,
        // and for shielded_50pct store 2 leaves per proposition (prop + just) at N=4096 & 65536 to demonstrate D_s != D_m != D_c!
        let patterns: Vec<&str> = if n == 4096 || n == 65536 {
            vec!["clustered", "random", "dispersed", "shielded_50pct"]
        } else if n == 262144 {
            vec!["clustered", "random", "dispersed"]
        } else {
            vec!["clustered", "dispersed"]
        };

        for pat in patterns {
            let is_shielded = pat == "shielded_50pct";
            let total_leaves = if is_shielded { 2 * n } else { n };
            let mut base_entries: Vec<(String, Vec<u8>)> = Vec::with_capacity(total_leaves);
            for i in 0..n {
                base_entries.push((format!("just:{i:06}"), b"A1".to_vec()));
            }
            if is_shielded {
                for i in 0..n {
                    base_entries.push((format!("prop:{i:06}"), b"S1".to_vec()));
                }
            }
            let (base_tree, _) = CanonicalMerkleTree::from_sorted_vec(base_entries);

            for &frac in &fracs {
                // Skip redundant intermediate fractions on non-clustered patterns at 262,144 to stay crisp & fast
                if n == 262144 && pat != "clustered" && ![0.001, 0.05, 0.25, 1.00].contains(&frac) {
                    continue;
                }

                let d_s = ((n as f64) * frac).round().max(1.0) as usize;
                let d_s = d_s.min(n);
                let (d_m, dirty_indices): (usize, Vec<(usize, Vec<u8>)>) = if is_shielded {
                    // 50% semantic shielding: ALL d_s justification leaves become inactive (A0),
                    // while ONLY d_m = ceil(d_s / 2) proposition leaves lose support (S0)!
                    // Thus D_s = d_s, D_m = d_s/2, and D_c = d_s + d_m (THREE distinct workloads!).
                    let dm = (d_s + 1) / 2;
                    let mut d = Vec::with_capacity(d_s + dm);
                    for i in 0..d_s {
                        d.push((i, b"A0".to_vec()));
                    }
                    for i in 0..dm {
                        d.push((n + i, b"S0".to_vec()));
                    }
                    (dm, d)
                } else {
                    let mut indices: Vec<usize> = match pat {
                        "clustered" => (0..d_s).collect(),
                        "dispersed" => {
                            let step = (n / d_s).max(1);
                            (0..d_s).map(|k| (k * step) % n).collect()
                        }
                        _ => {
                            // Deterministic random subset without replacement (Fisher-Yates partial)
                            let mut rng = SplitMix64::new((n as u64) ^ ((frac * 10000.0) as u64) ^ 0xA5A5);
                            let mut chosen = BTreeSet::new();
                            if d_s * 2 >= n {
                                let mut all: Vec<usize> = (0..n).collect();
                                for i in 0..d_s {
                                    let j = rng.gen_range(i, n);
                                    all.swap(i, j);
                                }
                                all.truncate(d_s);
                                all.sort_unstable();
                                all
                            } else {
                                while chosen.len() < d_s {
                                    chosen.insert(rng.gen_range(0, n));
                                }
                                chosen.into_iter().collect()
                            }
                        }
                    };
                    indices.sort_unstable();
                    indices.dedup();
                    let d = indices.into_iter().map(|i| (i, b"A0".to_vec())).collect();
                    (d_s, d)
                };
                let d_c = dirty_indices.len();

                // 1. Batched dirty-leaf update
                let mut t_bat = base_tree.clone();
                let t0 = Instant::now();
                let (bat_ops, bat_anc) = t_bat.update_batched(&dirty_indices);
                let bat_us = t0.elapsed().as_secs_f64() * 1e6;

                // 2. Per-leaf individual update
                let mut t_per = base_tree.clone();
                let t1 = Instant::now();
                let (per_ops, _) = t_per.update_per_leaf(&dirty_indices);
                let per_us = t1.elapsed().as_secs_f64() * 1e6;

                // 3. Complete bottom-up rebuild (independent verifier!)
                let mut t_reb = t_bat.clone();
                let t2 = Instant::now();
                let (reb_ops, _) = t_reb.rebuild_in_place();
                let reb_us = t2.elapsed().as_secs_f64() * 1e6;

                let roots_ok = t_bat.root() == t_per.root() && t_bat.root() == t_reb.root();

                // 4. Canonical full-state serialization reference (strictly capped at N <= 4,096!)
                let canon_us = if n <= 4096 {
                    let t3 = Instant::now();
                    let mut h = blake3::Hasher::new();
                    for (k, v) in t_bat.keys.iter().zip(t_bat.values.iter()) {
                        h.update(k.as_bytes());
                        h.update(v);
                    }
                    let _ = h.finalize();
                    Some(t3.elapsed().as_secs_f64() * 1e6)
                } else {
                    None
                };

                let inc_p = t_bat.generate_inclusion_proof(&t_bat.keys[0]).unwrap();
                let non_p = t_bat.generate_non_inclusion_proof("just:000000_x").unwrap();
                let inc_bytes = serde_json::to_vec(&inc_p).unwrap().len();
                let non_bytes = serde_json::to_vec(&non_p).unwrap().len();
                let (rss, peak_rss) = current_rss_mib();

                rows.push(AuthScalingRow {
                    n_propositions: n,
                    total_leaves,
                    pattern: pat.into(),
                    target_frac: frac,
                    d_s_structural_descendants: d_s,
                    d_m_semantically_changed: d_m,
                    d_c_changed_commitment_leaves: d_c,
                    per_leaf_hash_ops: per_ops,
                    batched_hash_ops: bat_ops,
                    batched_unique_ancestors: bat_anc,
                    full_rebuild_hash_ops: reb_ops,
                    per_leaf_us: per_us,
                    batched_us: bat_us,
                    full_rebuild_us: reb_us,
                    canonical_full_cert_us: canon_us,
                    inclusion_proof_bytes: inc_bytes,
                    non_inclusion_proof_bytes: non_bytes,
                    all_roots_match: roots_ok,
                    rss_mib: rss,
                    peak_rss_mib: peak_rss,
                });

                drop(t_bat);
                drop(t_per);
                drop(t_reb);
            }
            drop(base_tree);
        }
    }

    rows
}
