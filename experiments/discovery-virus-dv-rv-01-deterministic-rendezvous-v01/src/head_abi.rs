//! Stage C1 · Head-Specific Feature ABI, Open-Addressed Flat Lookup,
//! Exact-Equivalent Deferred Execution, and Binary Capsule Serialization.
//!
//! Eliminates DV VI's two primary inference/representational bottlenecks with ZERO semantic drift:
//! 1. Decouples admission (`U_adm = U_base + L_RF3`) from conditional typing (`U_typ = U_base + L_RF1`)
//!    so `RF3` allocates zero `W_t` weights and `RF1` allocates zero `w_e` weights.
//! 2. Replaces `std::collections::HashMap<u64, u32>` SipHash lookups with `OpenHashU64ToU32`
//!    (dense linear-probing Fibonacci table, load <= 0.50, zero SipHash) and defers
//!    4-channel `W_t` + `RF1` + `U4` execution strictly to candidates surviving scalar admission.

use std::collections::{BTreeMap, BTreeSet, HashMap};

use crate::candidates::{CandidateOrigin, CandidateSpan};
use crate::corpus_synth::EntityClass;
use crate::features::{emit_candidate_features, DocContext, LaneMask};
use crate::features_m4::LocalCandidateIndex;
use crate::frontier_and_eval::RidgeSystem;
use crate::kernel_m2::{
    stable_log_softmax_4, stable_sigmoid, RecognitionDisposition,
};
use crate::learners_m1::obs_group_for_span;
use crate::normalize;
use crate::sha256;
use crate::stage_a::token_bounds_for_mention;
use crate::stage_l1_access::PrecomputedNaturalDoc;
use crate::stage_r3_r4_r5::{emit_rf_extra_features, RfConfig};
use crate::token::{tokenize_canonical_with_policy, SentencePolicy};

/// Dense open-addressed `u64 -> u32` lookup table (Fibonacci multiply-shift + linear probing).
#[derive(Clone, Debug)]
pub struct OpenHashU64ToU32 {
    pub keys: Vec<u64>,
    pub vals: Vec<u32>,
    pub mask: usize,
    pub shift: u32,
    pub len: usize,
    pub max_key_val: Option<u32>,
}

impl OpenHashU64ToU32 {
    pub fn build(entries: &[(u64, u32)]) -> Self {
        let count = entries.len();
        let cap = (count.saturating_mul(2).saturating_add(1))
            .next_power_of_two()
            .max(16);
        let shift = 64 - cap.trailing_zeros();
        let mask = cap - 1;
        let mut keys = vec![u64::MAX; cap];
        let mut vals = vec![0u32; cap];
        let mut max_key_val = None;

        for &(k, v) in entries {
            if k == u64::MAX {
                max_key_val = Some(v);
                continue;
            }
            let mut idx = (k.wrapping_mul(0x9E37_79B9_7F4A_7C15) >> shift) as usize & mask;
            loop {
                let slot_k = keys[idx];
                if slot_k == u64::MAX {
                    keys[idx] = k;
                    vals[idx] = v;
                    break;
                } else if slot_k == k {
                    vals[idx] = v;
                    break;
                }
                idx = (idx + 1) & mask;
            }
        }

        Self {
            keys,
            vals,
            mask,
            shift,
            len: count,
            max_key_val,
        }
    }

    #[inline(always)]
    pub fn get(&self, key: u64) -> Option<u32> {
        if key == u64::MAX {
            return self.max_key_val;
        }
        let mut idx = (key.wrapping_mul(0x9E37_79B9_7F4A_7C15) >> self.shift) as usize & self.mask;
        loop {
            let slot_k = self.keys[idx];
            if slot_k == key {
                return Some(self.vals[idx]);
            }
            if slot_k == u64::MAX {
                return None;
            }
            idx = (idx + 1) & self.mask;
        }
    }

    pub fn byte_size(&self) -> usize {
        self.keys.len() * 8 + self.vals.len() * 4
    }
}

/// Frozen acquisition-only head-specific feature universe built strictly from `acq_4096`.
#[derive(Clone, Debug)]
pub struct HeadSpecificUniverse {
    pub base_keys: Vec<u64>,
    pub rf3_keys: Vec<u64>,
    pub rf1_keys: Vec<u64>,
    pub map_base: OpenHashU64ToU32,
    pub map_rf3: OpenHashU64ToU32,
    pub map_rf1: OpenHashU64ToU32,
    pub dim_base: usize,
    pub dim_rf3: usize,
    pub dim_rf1: usize,
    pub base_sha256: String,
    pub rf3_sha256: String,
    pub rf1_sha256: String,
    pub min_df_ext: usize,
    pub rf3_vs_rf1_overlap: usize,
    pub rf3_vs_base_overlap: usize,
    pub rf1_vs_base_overlap: usize,
}

impl HeadSpecificUniverse {
    pub fn build_from_acq_docs(
        acq_docs: &[PrecomputedNaturalDoc],
        sys: &RidgeSystem,
        min_df_ext: usize,
    ) -> Self {
        let mut base_set = BTreeSet::new();
        let mut rf3_df: BTreeMap<u64, usize> = BTreeMap::new();
        let mut rf1_df: BTreeMap<u64, usize> = BTreeMap::new();

        for pre in acq_docs {
            let ctx = pre.doc_ctx(sys);
            let mut collect_span = |cand: &CandidateSpan| {
                emit_candidate_features(&ctx, cand, LaneMask::ALL, |k, _| {
                    base_set.insert(k);
                });
                let mut tmp3 = Vec::with_capacity(8);
                emit_rf_extra_features(pre, cand, RfConfig::RF3, &mut tmp3);
                let mut seen3 = BTreeSet::new();
                for (k, _) in tmp3 {
                    if seen3.insert(k) {
                        *rf3_df.entry(k).or_insert(0) += 1;
                    }
                }
                let mut tmp1 = Vec::with_capacity(8);
                emit_rf_extra_features(pre, cand, RfConfig::RF1, &mut tmp1);
                let mut seen1 = BTreeSet::new();
                for (k, _) in tmp1 {
                    if seen1.insert(k) {
                        *rf1_df.entry(k).or_insert(0) += 1;
                    }
                }
            };

            for c in &pre.p6_spans {
                collect_span(c);
            }
            for o in &pre.doc.observations {
                if !o.entity_supervision_available {
                    continue;
                }
                if let Some((ts, te)) =
                    token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte)
                {
                    let cand = CandidateSpan {
                        start_byte: o.start_byte,
                        end_byte: o.end_byte,
                        tok_start: ts as u32,
                        tok_end: te as u32,
                        sentence_id: pre.toks[ts].sentence_id,
                        origin: CandidateOrigin::GoldOracle,
                        pattern_id: u32::MAX,
                    };
                    collect_span(&cand);
                }
            }
        }

        let base_keys: Vec<u64> = base_set.iter().copied().collect();
        let mut rf3_keys = Vec::new();
        let mut rf3_base_ov = 0usize;
        for (k, df) in &rf3_df {
            if *df >= min_df_ext {
                if base_set.contains(k) {
                    rf3_base_ov += 1;
                } else {
                    rf3_keys.push(*k);
                }
            }
        }
        let mut rf1_keys = Vec::new();
        let mut rf1_base_ov = 0usize;
        for (k, df) in &rf1_df {
            if *df >= min_df_ext {
                if base_set.contains(k) {
                    rf1_base_ov += 1;
                } else {
                    rf1_keys.push(*k);
                }
            }
        }
        let rf1_set: BTreeSet<u64> = rf1_keys.iter().copied().collect();
        let rf3_rf1_ov = rf3_keys.iter().filter(|k| rf1_set.contains(k)).count();

        let hash_keys = |ks: &[u64]| -> String {
            let mut bytes = Vec::with_capacity(ks.len() * 8);
            for k in ks {
                bytes.extend_from_slice(&k.to_le_bytes());
            }
            sha256::digest_hex(&bytes)
        };

        let dim_base = base_keys.len().max(1);
        let dim_rf3 = rf3_keys.len();
        let dim_rf1 = rf1_keys.len();

        let base_entries: Vec<(u64, u32)> = base_keys
            .iter()
            .enumerate()
            .map(|(i, &k)| (k, i as u32))
            .collect();
        let rf3_entries: Vec<(u64, u32)> = rf3_keys
            .iter()
            .enumerate()
            .map(|(i, &k)| (k, (dim_base + i) as u32))
            .collect();
        let rf1_entries: Vec<(u64, u32)> = rf1_keys
            .iter()
            .enumerate()
            .map(|(i, &k)| (k, (dim_base + i) as u32))
            .collect();

        Self {
            base_sha256: hash_keys(&base_keys),
            rf3_sha256: hash_keys(&rf3_keys),
            rf1_sha256: hash_keys(&rf1_keys),
            base_keys,
            rf3_keys,
            rf1_keys,
            map_base: OpenHashU64ToU32::build(&base_entries),
            map_rf3: OpenHashU64ToU32::build(&rf3_entries),
            map_rf1: OpenHashU64ToU32::build(&rf1_entries),
            dim_base,
            dim_rf3,
            dim_rf1,
            min_df_ext,
            rf3_vs_rf1_overlap: rf3_rf1_ov,
            rf3_vs_base_overlap: rf3_base_ov,
            rf1_vs_base_overlap: rf1_base_ov,
        }
    }

    pub fn from_raw_key_vecs(base_keys: Vec<u64>, rf3_keys: Vec<u64>, rf1_keys: Vec<u64>, min_df_ext: usize) -> Self {
        let base_set: BTreeSet<u64> = base_keys.iter().copied().collect();
        let rf1_set: BTreeSet<u64> = rf1_keys.iter().copied().collect();
        let rf3_rf1_ov = rf3_keys.iter().filter(|k| rf1_set.contains(k)).count();
        let rf3_base_ov = rf3_keys.iter().filter(|k| base_set.contains(k)).count();
        let rf1_base_ov = rf1_keys.iter().filter(|k| base_set.contains(k)).count();
        let hash_keys = |ks: &[u64]| -> String {
            let mut bytes = Vec::with_capacity(ks.len() * 8);
            for k in ks {
                bytes.extend_from_slice(&k.to_le_bytes());
            }
            sha256::digest_hex(&bytes)
        };
        let dim_base = base_keys.len().max(1);
        let dim_rf3 = rf3_keys.len();
        let dim_rf1 = rf1_keys.len();
        let base_entries: Vec<(u64, u32)> = base_keys.iter().enumerate().map(|(i, &k)| (k, i as u32)).collect();
        let rf3_entries: Vec<(u64, u32)> = rf3_keys.iter().enumerate().map(|(i, &k)| (k, (dim_base + i) as u32)).collect();
        let rf1_entries: Vec<(u64, u32)> = rf1_keys.iter().enumerate().map(|(i, &k)| (k, (dim_base + i) as u32)).collect();
        Self {
            base_sha256: hash_keys(&base_keys),
            rf3_sha256: hash_keys(&rf3_keys),
            rf1_sha256: hash_keys(&rf1_keys),
            base_keys,
            rf3_keys,
            rf1_keys,
            map_base: OpenHashU64ToU32::build(&base_entries),
            map_rf3: OpenHashU64ToU32::build(&rf3_entries),
            map_rf1: OpenHashU64ToU32::build(&rf1_entries),
            dim_base,
            dim_rf3,
            dim_rf1,
            min_df_ext,
            rf3_vs_rf1_overlap: rf3_rf1_ov,
            rf3_vs_base_overlap: rf3_base_ov,
            rf1_vs_base_overlap: rf1_base_ov,
        }
    }

    pub fn dim_adm(&self, adm_rf3: bool) -> usize {
        self.dim_base + if adm_rf3 { self.dim_rf3 } else { 0 }
    }

    pub fn dim_typ(&self, typ_rf1: bool) -> usize {
        self.dim_base + if typ_rf1 { self.dim_rf1 } else { 0 }
    }

    pub fn dim_onto(&self, onto_rf1: bool) -> usize {
        self.dim_base + if onto_rf1 { self.dim_rf1 } else { 0 }
    }

    pub fn extract_adm_fids(
        &self,
        pre: &PrecomputedNaturalDoc,
        ctx: &DocContext<'_>,
        cand: &CandidateSpan,
        adm_rf3: bool,
    ) -> Vec<(u32, f32)> {
        let mut out = Vec::with_capacity(48);
        emit_candidate_features(ctx, cand, LaneMask::ALL, |k, v| {
            if let Some(fid) = self.map_base.get(k) {
                out.push((fid, v));
            }
        });
        if adm_rf3 {
            let mut tmp3 = Vec::with_capacity(8);
            emit_rf_extra_features(pre, cand, RfConfig::RF3, &mut tmp3);
            for (k, v) in tmp3 {
                if let Some(fid) = self.map_rf3.get(k) {
                    out.push((fid, v));
                }
            }
        }
        out
    }

    pub fn extract_typ_fids(
        &self,
        pre: &PrecomputedNaturalDoc,
        ctx: &DocContext<'_>,
        cand: &CandidateSpan,
        typ_rf1: bool,
    ) -> Vec<(u32, f32)> {
        let mut out = Vec::with_capacity(48);
        emit_candidate_features(ctx, cand, LaneMask::ALL, |k, v| {
            if let Some(fid) = self.map_base.get(k) {
                out.push((fid, v));
            }
        });
        if typ_rf1 {
            let mut tmp1 = Vec::with_capacity(8);
            emit_rf_extra_features(pre, cand, RfConfig::RF1, &mut tmp1);
            for (k, v) in tmp1 {
                if let Some(fid) = self.map_rf1.get(k) {
                    out.push((fid, v));
                }
            }
        }
        out
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct HeadSpecificConfig {
    pub adm_rf3: bool,
    pub typ_rf1: bool,
    pub onto_rf1: bool,
    pub use_bc1: bool,
    pub use_u4: bool,
    pub use_deferral: bool,
}

impl HeadSpecificConfig {
    pub const DV7_COMPOSED_DEFAULT: Self = Self {
        adm_rf3: true,
        typ_rf1: true,
        onto_rf1: false,
        use_bc1: true,
        use_u4: true,
        use_deferral: true,
    };
}

/// Complete serialized + runtime execution capsule for DV VII.
#[derive(Clone, Debug)]
pub struct ComposedCapsule {
    pub name: String,
    pub cfg: HeadSpecificConfig,
    pub dim_base: usize,
    pub dim_adm: usize,
    pub dim_typ: usize,
    pub dim_onto: usize,
    pub w_e: Vec<f32>,
    pub b_e: f32,
    pub w_t: Vec<[f32; 4]>,
    pub b_t: [f32; 4],
    pub w_u: Vec<f32>,
    pub b_u: f32,
    pub cal_scale: f64,
    pub cal_shift: f64,
    pub tau_exist: f64,
    pub tau_u: f64,
    pub tau_defer: f64,
}

#[derive(Clone, Debug)]
pub struct StateAccounting {
    pub base_lookup_bytes: usize,
    pub rf3_lookup_bytes: usize,
    pub rf1_lookup_bytes: usize,
    pub base_key_table_bytes: usize,
    pub rf3_key_table_bytes: usize,
    pub rf1_key_table_bytes: usize,
    pub w_e_bytes: usize,
    pub w_t_bytes: usize,
    pub w_u_bytes: usize,
    pub boundary_and_cal_bytes: usize,
    pub provenance_bytes: usize,
    pub candidate_gen_p6_bytes: usize,
    pub serialized_capsule_bytes: usize,
    pub activation_scratch_bytes: usize,
    pub active_execution_total_bytes: usize,
}

#[derive(Clone, Debug)]
pub struct ExecutedSpan {
    pub start_byte: u32,
    pub end_byte: u32,
    pub q: f64,
    pub u: f64,
    pub best_t: usize,
    pub best_tp: f64,
    pub disposition: RecognitionDisposition,
}

impl ComposedCapsule {
    #[inline]
    pub fn apply_exist_prob(&self, z_e: f64) -> f64 {
        stable_sigmoid(self.cal_scale * z_e + self.cal_shift).unwrap_or(0.5)
    }

    pub fn state_accounting(&self, univ: &HeadSpecificUniverse, sys: &RidgeSystem) -> StateAccounting {
        let base_key_table_bytes = univ.dim_base * 8;
        let rf3_key_table_bytes = if self.cfg.adm_rf3 { univ.dim_rf3 * 8 } else { 0 };
        let rf1_key_table_bytes = if self.cfg.typ_rf1 || self.cfg.onto_rf1 {
            univ.dim_rf1 * 8
        } else {
            0
        };
        let base_lookup_bytes = univ.map_base.byte_size();
        let rf3_lookup_bytes = if self.cfg.adm_rf3 {
            univ.map_rf3.byte_size()
        } else {
            0
        };
        let rf1_lookup_bytes = if self.cfg.typ_rf1 || self.cfg.onto_rf1 {
            univ.map_rf1.byte_size()
        } else {
            0
        };
        let w_e_bytes = self.w_e.len() * 4 + 4;
        let w_t_bytes = self.w_t.len() * 16 + 16;
        let w_u_bytes = self.w_u.len() * 4 + 12;
        let boundary_and_cal_bytes = 64 + 128;
        let provenance_bytes = 512;
        let candidate_gen_p6_bytes =
            131_072 + 8_192 + (sys.proposer.vocab.base_len() as usize) * 32;
        let serialized_capsule_bytes = base_key_table_bytes
            + rf3_key_table_bytes
            + rf1_key_table_bytes
            + w_e_bytes
            + w_t_bytes
            + w_u_bytes
            + boundary_and_cal_bytes
            + provenance_bytes;
        let activation_scratch_bytes = 65_536;
        let active_execution_total_bytes = serialized_capsule_bytes
            + base_lookup_bytes
            + rf3_lookup_bytes
            + rf1_lookup_bytes
            + candidate_gen_p6_bytes
            + activation_scratch_bytes;

        StateAccounting {
            base_lookup_bytes,
            rf3_lookup_bytes,
            rf1_lookup_bytes,
            base_key_table_bytes,
            rf3_key_table_bytes,
            rf1_key_table_bytes,
            w_e_bytes,
            w_t_bytes,
            w_u_bytes,
            boundary_and_cal_bytes,
            provenance_bytes,
            candidate_gen_p6_bytes,
            serialized_capsule_bytes,
            activation_scratch_bytes,
            active_execution_total_bytes,
        }
    }

    /// Exact-equivalent CPU-only single-threaded inference using `OpenHashU64ToU32` + deferred `W_t`/`U4`.
    pub fn execute_flat_deferred(
        &self,
        text: &str,
        sys: &RidgeSystem,
        univ: &HeadSpecificUniverse,
        scratch_base: &mut Vec<(u32, f32)>,
        time_cap_ms: f64,
    ) -> (Vec<ExecutedSpan>, usize, u64, bool) {
        let t0 = std::time::Instant::now();
        let policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;
        let (canon, offsets) = normalize::canonicalize(text);
        let mut vocab = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);

        let raw = sys.propose_p6_raw(text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        let n_cands = spans.len();
        if t0.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
            return (Vec::new(), n_cands, 0, true);
        }

        let ctx = DocContext::build(
            text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let _lidx = LocalCandidateIndex::build(&spans);

        let mut outs: Vec<ExecutedSpan> = Vec::with_capacity(n_cands / 8 + 16);
        let mut active: Vec<bool> = Vec::new();
        let mut out_tok_bounds: Vec<(u32, u32)> = Vec::new();
        let mut tmp_rf1: Vec<(u64, f32)> = Vec::with_capacity(8);

        for (ci, c) in spans.iter().enumerate() {
            if (ci & 255) == 0 && t0.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
                return (Vec::new(), n_cands, 0, true);
            }
            scratch_base.clear();
            let mut z_e = self.b_e as f64;
            emit_candidate_features(&ctx, c, LaneMask::ALL, |k, v| {
                if let Some(fid) = univ.map_base.get(k) {
                    z_e += self.w_e[fid as usize] as f64 * (v as f64);
                    scratch_base.push((fid, v));
                }
            });
            if self.cfg.adm_rf3 {
                emit_rf3_inline(text, &toks, c, |k, v| {
                    if let Some(fid) = univ.map_rf3.get(k) {
                        z_e += self.w_e[fid as usize] as f64 * (v as f64);
                    }
                });
            }
            let q = self.apply_exist_prob(z_e);
            if q < self.tau_exist {
                continue;
            }

            // Admitted survivor: evaluate W_t (`U_base` hot from `scratch_base` + `L_RF1`) and `U4`!
            let mut z_t = [
                self.b_t[0] as f64,
                self.b_t[1] as f64,
                self.b_t[2] as f64,
                self.b_t[3] as f64,
            ];
            let mut z_u = self.b_u as f64;
            for &(fid, v) in scratch_base.iter() {
                let fv = v as f64;
                let row = self.w_t[fid as usize];
                z_t[0] += row[0] as f64 * fv;
                z_t[1] += row[1] as f64 * fv;
                z_t[2] += row[2] as f64 * fv;
                z_t[3] += row[3] as f64 * fv;
                z_u += self.w_u[fid as usize] as f64 * fv;
            }
            if self.cfg.typ_rf1 || (self.cfg.onto_rf1 && self.cfg.use_u4) {
                tmp_rf1.clear();
                emit_rf1_inline(text, c, &mut tmp_rf1);
                for &(k, v) in &tmp_rf1 {
                    if let Some(fid) = univ.map_rf1.get(k) {
                        let fv = v as f64;
                        if self.cfg.typ_rf1 {
                            let row = self.w_t[fid as usize];
                            z_t[0] += row[0] as f64 * fv;
                            z_t[1] += row[1] as f64 * fv;
                            z_t[2] += row[2] as f64 * fv;
                            z_t[3] += row[3] as f64 * fv;
                        }
                        if self.cfg.onto_rf1 && self.cfg.use_u4 {
                            z_u += self.w_u[fid as usize] as f64 * fv;
                        }
                    }
                }
            }

            let u = if self.cfg.use_u4 {
                stable_sigmoid(z_u).unwrap_or(0.5)
            } else {
                1.0
            };
            let (r_probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
            let (bt, bp) = (0..4)
                .map(|k| (k, r_probs[k]))
                .max_by(|a, b| a.1.total_cmp(&b.1))
                .unwrap_or((0, 0.25));

            let disp = if self.cfg.use_u4 && u < self.tau_u {
                RecognitionDisposition::EntityOutOfOntology
            } else if self.cfg.use_deferral && bp < self.tau_defer {
                RecognitionDisposition::EntityTypeUnknown
            } else {
                RecognitionDisposition::EntityTyped(EntityClass::from_index(bt))
            };

            outs.push(ExecutedSpan {
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                q,
                u,
                best_t: bt,
                best_tp: bp,
                disposition: disp,
            });
            out_tok_bounds.push((c.tok_start, c.tok_end));
            active.push(true);
        }

        if self.cfg.use_bc1 && !outs.is_empty() {
            for i in 0..outs.len() {
                if out_tok_bounds[i].1.saturating_sub(out_tok_bounds[i].0) >= 4 {
                    for j in 0..outs.len() {
                        if i == j || !active[j] {
                            continue;
                        }
                        if outs[i].start_byte <= outs[j].start_byte
                            && outs[j].end_byte <= outs[i].end_byte
                            && outs[j].q > outs[i].q + 0.08
                        {
                            active[i] = false;
                            break;
                        }
                    }
                }
            }
        }

        let mut kept_outs = Vec::with_capacity(outs.len());
        let mut fp = 0u64;
        for (idx, o) in outs.into_iter().enumerate() {
            if active[idx] {
                fp = fp.wrapping_mul(131).wrapping_add(o.start_byte as u64);
                kept_outs.push(o);
            }
        }
        let _ = obs_group_for_span;
        (kept_outs, n_cands, fp, false)
    }

    /// Reference un-deferred `HashMap<u64, u32>` path over EVERY candidate (for parity verification & A/B bench).
    pub fn execute_hashmap_undeferred_ref(
        &self,
        text: &str,
        sys: &RidgeSystem,
        hm_base: &HashMap<u64, u32>,
        hm_rf3: &HashMap<u64, u32>,
        hm_rf1: &HashMap<u64, u32>,
        time_cap_ms: f64,
    ) -> (Vec<ExecutedSpan>, usize, u64, bool) {
        let t0 = std::time::Instant::now();
        let policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;
        let (canon, offsets) = normalize::canonicalize(text);
        let mut vocab = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);

        let raw = sys.propose_p6_raw(text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        let n_cands = spans.len();
        if t0.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
            return (Vec::new(), n_cands, 0, true);
        }

        let ctx = DocContext::build(
            text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let _lidx = LocalCandidateIndex::build(&spans);

        let mut raw_outs: Vec<ExecutedSpan> = Vec::new();
        let mut out_tok_bounds: Vec<(u32, u32)> = Vec::new();
        let mut active: Vec<bool> = Vec::new();
        let mut tmp_rf1 = Vec::with_capacity(8);

        for (ci, c) in spans.iter().enumerate() {
            if (ci & 255) == 0 && t0.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
                return (Vec::new(), n_cands, 0, true);
            }
            let mut z_e = self.b_e as f64;
            let mut z_t = [
                self.b_t[0] as f64,
                self.b_t[1] as f64,
                self.b_t[2] as f64,
                self.b_t[3] as f64,
            ];
            let mut z_u = self.b_u as f64;

            emit_candidate_features(&ctx, c, LaneMask::ALL, |k, v| {
                if let Some(&fid) = hm_base.get(&k) {
                    let fv = v as f64;
                    z_e += self.w_e[fid as usize] as f64 * fv;
                    let row = self.w_t[fid as usize];
                    z_t[0] += row[0] as f64 * fv;
                    z_t[1] += row[1] as f64 * fv;
                    z_t[2] += row[2] as f64 * fv;
                    z_t[3] += row[3] as f64 * fv;
                    z_u += self.w_u[fid as usize] as f64 * fv;
                }
            });
            if self.cfg.adm_rf3 {
                emit_rf3_inline(text, &toks, c, |k, v| {
                    if let Some(&fid) = hm_rf3.get(&k) {
                        z_e += self.w_e[fid as usize] as f64 * (v as f64);
                    }
                });
            }
            if self.cfg.typ_rf1 || (self.cfg.onto_rf1 && self.cfg.use_u4) {
                tmp_rf1.clear();
                emit_rf1_inline(text, c, &mut tmp_rf1);
                for &(k, v) in &tmp_rf1 {
                    if let Some(&fid) = hm_rf1.get(&k) {
                        let fv = v as f64;
                        if self.cfg.typ_rf1 {
                            let row = self.w_t[fid as usize];
                            z_t[0] += row[0] as f64 * fv;
                            z_t[1] += row[1] as f64 * fv;
                            z_t[2] += row[2] as f64 * fv;
                            z_t[3] += row[3] as f64 * fv;
                        }
                        if self.cfg.onto_rf1 && self.cfg.use_u4 {
                            z_u += self.w_u[fid as usize] as f64 * fv;
                        }
                    }
                }
            }

            let q = self.apply_exist_prob(z_e);
            if q < self.tau_exist {
                continue;
            }
            let u = if self.cfg.use_u4 {
                stable_sigmoid(z_u).unwrap_or(0.5)
            } else {
                1.0
            };
            let (r_probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
            let (bt, bp) = (0..4)
                .map(|k| (k, r_probs[k]))
                .max_by(|a, b| a.1.total_cmp(&b.1))
                .unwrap_or((0, 0.25));
            let disp = if self.cfg.use_u4 && u < self.tau_u {
                RecognitionDisposition::EntityOutOfOntology
            } else if self.cfg.use_deferral && bp < self.tau_defer {
                RecognitionDisposition::EntityTypeUnknown
            } else {
                RecognitionDisposition::EntityTyped(EntityClass::from_index(bt))
            };
            raw_outs.push(ExecutedSpan {
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                q,
                u,
                best_t: bt,
                best_tp: bp,
                disposition: disp,
            });
            out_tok_bounds.push((c.tok_start, c.tok_end));
            active.push(true);
        }

        if self.cfg.use_bc1 && !raw_outs.is_empty() {
            for i in 0..raw_outs.len() {
                if out_tok_bounds[i].1.saturating_sub(out_tok_bounds[i].0) >= 4 {
                    for j in 0..raw_outs.len() {
                        if i == j || !active[j] {
                            continue;
                        }
                        if raw_outs[i].start_byte <= raw_outs[j].start_byte
                            && raw_outs[j].end_byte <= raw_outs[i].end_byte
                            && raw_outs[j].q > raw_outs[i].q + 0.08
                        {
                            active[i] = false;
                            break;
                        }
                    }
                }
            }
        }

        let mut kept_outs = Vec::with_capacity(raw_outs.len());
        let mut fp = 0u64;
        for (idx, o) in raw_outs.into_iter().enumerate() {
            if active[idx] {
                fp = fp.wrapping_mul(131).wrapping_add(o.start_byte as u64);
                kept_outs.push(o);
            }
        }
        (kept_outs, n_cands, fp, false)
    }

    pub fn serialize_binary(&self, univ: &HeadSpecificUniverse) -> Vec<u8> {
        let mut buf = Vec::with_capacity(self.capsule_bytes_only(univ));
        buf.extend_from_slice(b"DV7CAP01");
        let flags: u32 = (self.cfg.adm_rf3 as u32)
            | ((self.cfg.typ_rf1 as u32) << 1)
            | ((self.cfg.onto_rf1 as u32) << 2)
            | ((self.cfg.use_bc1 as u32) << 3)
            | ((self.cfg.use_u4 as u32) << 4)
            | ((self.cfg.use_deferral as u32) << 5);
        buf.extend_from_slice(&flags.to_le_bytes());
        buf.extend_from_slice(&(univ.min_df_ext as u32).to_le_bytes());
        buf.extend_from_slice(&(univ.base_keys.len() as u32).to_le_bytes());
        buf.extend_from_slice(&(univ.rf3_keys.len() as u32).to_le_bytes());
        buf.extend_from_slice(&(univ.rf1_keys.len() as u32).to_le_bytes());
        buf.extend_from_slice(&(self.w_e.len() as u32).to_le_bytes());
        buf.extend_from_slice(&(self.w_t.len() as u32).to_le_bytes());
        buf.extend_from_slice(&(self.w_u.len() as u32).to_le_bytes());

        for k in &univ.base_keys {
            buf.extend_from_slice(&k.to_le_bytes());
        }
        for k in &univ.rf3_keys {
            buf.extend_from_slice(&k.to_le_bytes());
        }
        for k in &univ.rf1_keys {
            buf.extend_from_slice(&k.to_le_bytes());
        }
        for w in &self.w_e {
            buf.extend_from_slice(&w.to_le_bytes());
        }
        buf.extend_from_slice(&self.b_e.to_le_bytes());
        for row in &self.w_t {
            for c in row {
                buf.extend_from_slice(&c.to_le_bytes());
            }
        }
        for c in &self.b_t {
            buf.extend_from_slice(&c.to_le_bytes());
        }
        for w in &self.w_u {
            buf.extend_from_slice(&w.to_le_bytes());
        }
        buf.extend_from_slice(&self.b_u.to_le_bytes());
        buf.extend_from_slice(&self.cal_scale.to_le_bytes());
        buf.extend_from_slice(&self.cal_shift.to_le_bytes());
        buf.extend_from_slice(&self.tau_exist.to_le_bytes());
        buf.extend_from_slice(&self.tau_u.to_le_bytes());
        buf.extend_from_slice(&self.tau_defer.to_le_bytes());

        let digest = sha256::digest(&buf);
        buf.extend_from_slice(&digest);
        buf
    }

    pub fn deserialize_binary(bytes: &[u8]) -> Result<(HeadSpecificUniverse, Self), String> {
        if bytes.len() < 8 + 7 * 4 + 32 {
            return Err("capsule too short".to_string());
        }
        if &bytes[..8] != b"DV7CAP01" {
            return Err("bad capsule magic".to_string());
        }
        let body = &bytes[..bytes.len() - 32];
        let expected_sha = &bytes[bytes.len() - 32..];
        let actual_sha = sha256::digest(body);
        if actual_sha != expected_sha {
            return Err("capsule sha256 integrity mismatch".to_string());
        }

        let mut pos = 8usize;
        let read_u32 = |p: &mut usize| -> Result<u32, String> {
            let sl = body.get(*p..*p + 4).ok_or("eof u32")?;
            *p += 4;
            Ok(u32::from_le_bytes([sl[0], sl[1], sl[2], sl[3]]))
        };
        let read_f32 = |p: &mut usize| -> Result<f32, String> {
            let sl = body.get(*p..*p + 4).ok_or("eof f32")?;
            *p += 4;
            Ok(f32::from_le_bytes([sl[0], sl[1], sl[2], sl[3]]))
        };
        let read_u64 = |p: &mut usize| -> Result<u64, String> {
            let sl = body.get(*p..*p + 8).ok_or("eof u64")?;
            *p += 8;
            Ok(u64::from_le_bytes([sl[0], sl[1], sl[2], sl[3], sl[4], sl[5], sl[6], sl[7]]))
        };
        let read_f64 = |p: &mut usize| -> Result<f64, String> {
            let sl = body.get(*p..*p + 8).ok_or("eof f64")?;
            *p += 8;
            Ok(f64::from_le_bytes([sl[0], sl[1], sl[2], sl[3], sl[4], sl[5], sl[6], sl[7]]))
        };

        let flags = read_u32(&mut pos)?;
        let cfg = HeadSpecificConfig {
            adm_rf3: (flags & 1) != 0,
            typ_rf1: (flags & 2) != 0,
            onto_rf1: (flags & 4) != 0,
            use_bc1: (flags & 8) != 0,
            use_u4: (flags & 16) != 0,
            use_deferral: (flags & 32) != 0,
        };
        let min_df = read_u32(&mut pos)? as usize;
        let n_base = read_u32(&mut pos)? as usize;
        let n_rf3 = read_u32(&mut pos)? as usize;
        let n_rf1 = read_u32(&mut pos)? as usize;
        let n_we = read_u32(&mut pos)? as usize;
        let n_wt = read_u32(&mut pos)? as usize;
        let n_wu = read_u32(&mut pos)? as usize;

        let mut base_keys = Vec::with_capacity(n_base);
        for _ in 0..n_base {
            base_keys.push(read_u64(&mut pos)?);
        }
        let mut rf3_keys = Vec::with_capacity(n_rf3);
        for _ in 0..n_rf3 {
            rf3_keys.push(read_u64(&mut pos)?);
        }
        let mut rf1_keys = Vec::with_capacity(n_rf1);
        for _ in 0..n_rf1 {
            rf1_keys.push(read_u64(&mut pos)?);
        }
        let mut w_e = Vec::with_capacity(n_we);
        for _ in 0..n_we {
            w_e.push(read_f32(&mut pos)?);
        }
        let b_e = read_f32(&mut pos)?;
        let mut w_t = Vec::with_capacity(n_wt);
        for _ in 0..n_wt {
            w_t.push([
                read_f32(&mut pos)?,
                read_f32(&mut pos)?,
                read_f32(&mut pos)?,
                read_f32(&mut pos)?,
            ]);
        }
        let b_t = [
            read_f32(&mut pos)?,
            read_f32(&mut pos)?,
            read_f32(&mut pos)?,
            read_f32(&mut pos)?,
        ];
        let mut w_u = Vec::with_capacity(n_wu);
        for _ in 0..n_wu {
            w_u.push(read_f32(&mut pos)?);
        }
        let b_u = read_f32(&mut pos)?;
        let cal_scale = read_f64(&mut pos)?;
        let cal_shift = read_f64(&mut pos)?;
        let tau_exist = read_f64(&mut pos)?;
        let tau_u = read_f64(&mut pos)?;
        let tau_defer = read_f64(&mut pos)?;

        let univ = HeadSpecificUniverse::from_raw_key_vecs(base_keys, rf3_keys, rf1_keys, min_df);
        let cap = Self {
            name: "DV7_FROZEN_COMPOSED".to_string(),
            cfg,
            dim_base: univ.dim_base,
            dim_adm: univ.dim_adm(cfg.adm_rf3),
            dim_typ: univ.dim_typ(cfg.typ_rf1),
            dim_onto: univ.dim_onto(cfg.onto_rf1),
            w_e,
            b_e,
            w_t,
            b_t,
            w_u,
            b_u,
            cal_scale,
            cal_shift,
            tau_exist,
            tau_u,
            tau_defer,
        };
        Ok((univ, cap))
    }
}

#[inline]
fn fnv1a_tag(tag: u64, bytes: &[u8]) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64 ^ tag.wrapping_mul(0x9e37_79b9_7f4a_7c15);
    for &b in bytes {
        h ^= b as u64;
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    h
}

#[inline]
fn emit_rf1_inline(text: &str, cand: &CandidateSpan, out: &mut Vec<(u64, f32)>) {
    let slice = text
        .get(cand.start_byte as usize..cand.end_byte as usize)
        .unwrap_or("");
    if slice.len() < 3 {
        return;
    }
    let lower = slice.to_ascii_lowercase();
    let lb = lower.as_bytes();
    if lb.len() >= 3 {
        let first_w = lower.split_whitespace().next().unwrap_or("");
        let last_w = lower.split_whitespace().last().unwrap_or("");
        let fb = first_w.as_bytes();
        let lwb = last_w.as_bytes();
        if fb.len() >= 3 {
            out.push((fnv1a_tag(0xA101, &fb[..2]), 0.7));
            out.push((fnv1a_tag(0xA102, &fb[..3]), 0.7));
        }
        if lwb.len() >= 3 {
            out.push((fnv1a_tag(0xA103, &lwb[lwb.len() - 2..]), 0.7));
            out.push((fnv1a_tag(0xA104, &lwb[lwb.len() - 3..]), 0.8));
        }
        if lwb.len() >= 5 {
            out.push((fnv1a_tag(0xA105, &lwb[lwb.len() - 4..]), 0.8));
        }
    }
}

#[inline]
pub fn emit_rf3_inline<F: FnMut(u64, f32)>(
    text: &str,
    toks: &[crate::token::TokenSpan],
    cand: &CandidateSpan,
    mut emit: F,
) {
    let tok_lower = |idx: usize| -> String {
        let t = toks[idx];
        text[t.start_byte as usize..t.end_byte as usize].to_ascii_lowercase()
    };
    let tok_shape = |idx: usize| -> u8 {
        let t = toks[idx];
        let s = &text[t.start_byte as usize..t.end_byte as usize];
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
    };
    let ts = cand.tok_start as usize;
    let te = cand.tok_end as usize;
    let ls = if ts > 0 { tok_shape(ts - 1) } else { 9 };
    let rs = if te < toks.len() { tok_shape(te) } else { 9 };
    let fs = if ts < toks.len() { tok_shape(ts) } else { 9 };
    let es = if te > 0 && te - 1 < toks.len() {
        tok_shape(te - 1)
    } else {
        9
    };
    emit(fnv1a_tag(0xA301, &[ls, fs]), 0.8);
    emit(fnv1a_tag(0xA302, &[es, rs]), 0.8);
    emit(fnv1a_tag(0xA303, &[ls, fs, es, rs]), 0.8);
    if ts > 0 {
        let lt = tok_lower(ts - 1);
        let mut buf = lt.into_bytes();
        buf.push(b'|');
        buf.push(fs);
        emit(fnv1a_tag(0xA304, &buf), 0.7);
    }
    if te < toks.len() {
        let rt = tok_lower(te);
        let mut buf = rt.into_bytes();
        buf.push(b'|');
        buf.push(es);
        emit(fnv1a_tag(0xA305, &buf), 0.7);
    }
}

/// Exact zero-bug `state_accounting` without placeholder trick (used cleanly via `state_accounting(&univ, &sys)`).
impl ComposedCapsule {
    pub fn capsule_bytes_only(&self, univ: &HeadSpecificUniverse) -> usize {
        let base_key_table_bytes = univ.dim_base * 8;
        let rf3_key_table_bytes = if self.cfg.adm_rf3 { univ.dim_rf3 * 8 } else { 0 };
        let rf1_key_table_bytes = if self.cfg.typ_rf1 || self.cfg.onto_rf1 {
            univ.dim_rf1 * 8
        } else {
            0
        };
        let w_e_bytes = self.w_e.len() * 4 + 4;
        let w_t_bytes = self.w_t.len() * 16 + 16;
        let w_u_bytes = self.w_u.len() * 4 + 12;
        base_key_table_bytes
            + rf3_key_table_bytes
            + rf1_key_table_bytes
            + w_e_bytes
            + w_t_bytes
            + w_u_bytes
            + 64
            + 128
            + 512
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn open_hash_matches_hashmap() {
        let entries: Vec<(u64, u32)> = (0..5000u64)
            .map(|i| (i.wrapping_mul(0x517c_c1b7_2722_0a95) ^ 0x1234, i as u32))
            .collect();
        let mut hm = HashMap::new();
        for &(k, v) in &entries {
            hm.insert(k, v);
        }
        let oh = OpenHashU64ToU32::build(&entries);
        for &(k, v) in &entries {
            assert_eq!(oh.get(k), Some(v));
        }
        for probe in 10_000..11_000u64 {
            assert_eq!(oh.get(probe), hm.get(&probe).copied());
        }
    }
}
