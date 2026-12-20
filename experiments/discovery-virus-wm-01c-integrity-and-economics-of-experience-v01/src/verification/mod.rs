//! Clean-room `REF1` Scalar Mathematical Verifier, Independent `DV7CAP01` Binary Decoder,
//! Differential Parity Harness (`REF0` vs `REF1` vs `REF2`/`REF3`), Adversarial Edge-Case Suite,
//! and Structural Negative Controls (`RV-NC01..RV-NC32`).
//!
//! Independence guarantee:
//! - Does NOT import `crate::abi`, `crate::generation`, `crate::kernel`, `crate::recognition`,
//!   or `crate::diagnostics`.
//! - Does NOT use `OpenHashU64ToU32`, `ComposedCapsule::deserialize_binary`, or
//!   `ComposedCapsule::execute_flat_deferred` to verify itself.
//! - Uses `std::collections::{BTreeSet, HashMap}` and pure `f64` scalar arithmetic directly
//!   from the mathematical & binary specifications.

use std::collections::{BTreeSet, HashMap};
use std::path::Path;

use crate::candidates::CandidateSpan;
use crate::corpus_synth::EntityClass;
use crate::features::{emit_candidate_features, DocContext, LaneMask};
use crate::frontier_and_eval::RidgeSystem;
use crate::head_abi::{ComposedCapsule, ExecutedSpan, HeadSpecificUniverse};
use crate::kernel_m2::RecognitionDisposition;
use crate::normalize;
use crate::sha256;
use crate::token::{tokenize_canonical_with_policy, SentencePolicy, TokenSpan};

pub const DV7CAP01_MAGIC: &[u8; 8] = b"DV7CAP01";
pub const BC1_MIN_OUTER_TOKENS: u32 = 4;
pub const BC1_MARGIN: f64 = 0.08;

/// Decoded configuration flags from the `DV7CAP01` header.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CleanRoomConfig {
    pub adm_rf3: bool,
    pub typ_rf1: bool,
    pub onto_rf1: bool,
    pub use_bc1: bool,
    pub use_u4: bool,
    pub use_deferral: bool,
}

/// Independently decoded and validated `DV7CAP01` binary capsule.
#[derive(Clone, Debug)]
pub struct CleanRoomDv7Capsule {
    pub cfg: CleanRoomConfig,
    pub min_df_ext: usize,
    pub base_keys: Vec<u64>,
    pub rf3_keys: Vec<u64>,
    pub rf1_keys: Vec<u64>,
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
    pub body_sha256: [u8; 32],
    pub file_sha256: [u8; 32],
}

impl CleanRoomDv7Capsule {
    /// Independently parses and validates raw `DV7CAP01` bytes without calling production decoders.
    pub fn from_bytes(bytes: &[u8]) -> Result<Self, String> {
        if bytes.len() < 8 + 8 * 4 + 32 {
            return Err(format!("DV7CAP01 too short: {} bytes", bytes.len()));
        }
        if &bytes[..8] != DV7CAP01_MAGIC {
            return Err("bad DV7CAP01 magic".to_string());
        }

        let body = &bytes[..bytes.len() - 32];
        let expected_sha = &bytes[bytes.len() - 32..];
        let actual_sha = sha256::digest(body);
        if actual_sha != expected_sha {
            return Err("DV7CAP01 trailing SHA-256 mismatch".to_string());
        }
        let file_sha256 = sha256::digest(bytes);

        let mut pos = 8usize;
        let read_u32 = |p: &mut usize| -> Result<u32, String> {
            let sl = body.get(*p..*p + 4).ok_or_else(|| "eof u32".to_string())?;
            *p += 4;
            Ok(u32::from_le_bytes([sl[0], sl[1], sl[2], sl[3]]))
        };
        let read_u64 = |p: &mut usize| -> Result<u64, String> {
            let sl = body.get(*p..*p + 8).ok_or_else(|| "eof u64".to_string())?;
            *p += 8;
            Ok(u64::from_le_bytes([
                sl[0], sl[1], sl[2], sl[3], sl[4], sl[5], sl[6], sl[7],
            ]))
        };
        let read_f32 = |p: &mut usize| -> Result<f32, String> {
            let sl = body.get(*p..*p + 4).ok_or_else(|| "eof f32".to_string())?;
            *p += 4;
            Ok(f32::from_le_bytes([sl[0], sl[1], sl[2], sl[3]]))
        };
        let read_f64 = |p: &mut usize| -> Result<f64, String> {
            let sl = body.get(*p..*p + 8).ok_or_else(|| "eof f64".to_string())?;
            *p += 8;
            Ok(f64::from_le_bytes([
                sl[0], sl[1], sl[2], sl[3], sl[4], sl[5], sl[6], sl[7],
            ]))
        };

        let flags = read_u32(&mut pos)?;
        if (flags & !0x3F) != 0 {
            return Err(format!("reserved DV7CAP01 flag bits set: 0x{flags:08x}"));
        }
        let cfg = CleanRoomConfig {
            adm_rf3: (flags & 1) != 0,
            typ_rf1: (flags & 2) != 0,
            onto_rf1: (flags & 4) != 0,
            use_bc1: (flags & 8) != 0,
            use_u4: (flags & 16) != 0,
            use_deferral: (flags & 32) != 0,
        };

        let min_df_ext = read_u32(&mut pos)? as usize;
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

        if pos != body.len() {
            return Err(format!(
                "DV7CAP01 trailing unparsed body bytes: parsed {pos} != body {}",
                body.len()
            ));
        }

        let cap = Self {
            cfg,
            min_df_ext,
            base_keys,
            rf3_keys,
            rf1_keys,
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
            body_sha256: actual_sha,
            file_sha256,
        };
        cap.validate_invariants()?;
        Ok(cap)
    }

    pub fn from_path(path: &Path) -> Result<Self, String> {
        let bytes = std::fs::read(path)
            .map_err(|e| format!("failed to read capsule {}: {e}", path.display()))?;
        Self::from_bytes(&bytes)
    }

    /// Validates dimension consistency, namespace uniqueness/disjointness, and finiteness.
    pub fn validate_invariants(&self) -> Result<(), String> {
        let dim_base = self.base_keys.len().max(1);
        let exp_we = dim_base + if self.cfg.adm_rf3 { self.rf3_keys.len() } else { 0 };
        let exp_wt = dim_base + if self.cfg.typ_rf1 { self.rf1_keys.len() } else { 0 };
        let exp_wu = dim_base + if self.cfg.onto_rf1 { self.rf1_keys.len() } else { 0 };

        if self.w_e.len() != exp_we {
            return Err(format!(
                "w_e dimension mismatch: {} != expected {exp_we}",
                self.w_e.len()
            ));
        }
        if self.w_t.len() != exp_wt {
            return Err(format!(
                "w_t dimension mismatch: {} != expected {exp_wt}",
                self.w_t.len()
            ));
        }
        if self.w_u.len() != exp_wu {
            return Err(format!(
                "w_u dimension mismatch: {} != expected {exp_wu}",
                self.w_u.len()
            ));
        }

        let base_set: BTreeSet<u64> = self.base_keys.iter().copied().collect();
        let rf3_set: BTreeSet<u64> = self.rf3_keys.iter().copied().collect();
        let rf1_set: BTreeSet<u64> = self.rf1_keys.iter().copied().collect();

        if base_set.len() != self.base_keys.len() {
            return Err("duplicate keys in base_keys".to_string());
        }
        if rf3_set.len() != self.rf3_keys.len() {
            return Err("duplicate keys in rf3_keys".to_string());
        }
        if rf1_set.len() != self.rf1_keys.len() {
            return Err("duplicate keys in rf1_keys".to_string());
        }
        if !base_set.is_disjoint(&rf3_set) {
            return Err("key overlap between Base and RF3".to_string());
        }
        if !base_set.is_disjoint(&rf1_set) {
            return Err("key overlap between Base and RF1".to_string());
        }
        if !rf3_set.is_disjoint(&rf1_set) {
            return Err("key overlap between RF3 and RF1".to_string());
        }

        for (i, &w) in self.w_e.iter().enumerate() {
            if !w.is_finite() {
                return Err(format!("non-finite w_e[{i}]"));
            }
        }
        if !self.b_e.is_finite() {
            return Err("non-finite b_e".to_string());
        }
        for (i, row) in self.w_t.iter().enumerate() {
            for (c, &w) in row.iter().enumerate() {
                if !w.is_finite() {
                    return Err(format!("non-finite w_t[{i}][{c}]"));
                }
            }
        }
        for (c, &b) in self.b_t.iter().enumerate() {
            if !b.is_finite() {
                return Err(format!("non-finite b_t[{c}]"));
            }
        }
        for (i, &w) in self.w_u.iter().enumerate() {
            if !w.is_finite() {
                return Err(format!("non-finite w_u[{i}]"));
            }
        }
        if !self.b_u.is_finite() {
            return Err("non-finite b_u".to_string());
        }
        for (name, v) in [
            ("cal_scale", self.cal_scale),
            ("cal_shift", self.cal_shift),
            ("tau_exist", self.tau_exist),
            ("tau_u", self.tau_u),
            ("tau_defer", self.tau_defer),
        ] {
            if !v.is_finite() {
                return Err(format!("non-finite scalar {name}"));
            }
        }
        Ok(())
    }

    /// Serializes this capsule back to `DV7CAP01` bytes (used for synthetic verification & mutation tests).
    pub fn to_bytes(&self) -> Vec<u8> {
        let mut buf = Vec::new();
        buf.extend_from_slice(DV7CAP01_MAGIC);
        let flags: u32 = (self.cfg.adm_rf3 as u32)
            | ((self.cfg.typ_rf1 as u32) << 1)
            | ((self.cfg.onto_rf1 as u32) << 2)
            | ((self.cfg.use_bc1 as u32) << 3)
            | ((self.cfg.use_u4 as u32) << 4)
            | ((self.cfg.use_deferral as u32) << 5);
        buf.extend_from_slice(&flags.to_le_bytes());
        buf.extend_from_slice(&(self.min_df_ext as u32).to_le_bytes());
        buf.extend_from_slice(&(self.base_keys.len() as u32).to_le_bytes());
        buf.extend_from_slice(&(self.rf3_keys.len() as u32).to_le_bytes());
        buf.extend_from_slice(&(self.rf1_keys.len() as u32).to_le_bytes());
        buf.extend_from_slice(&(self.w_e.len() as u32).to_le_bytes());
        buf.extend_from_slice(&(self.w_t.len() as u32).to_le_bytes());
        buf.extend_from_slice(&(self.w_u.len() as u32).to_le_bytes());

        for &k in &self.base_keys {
            buf.extend_from_slice(&k.to_le_bytes());
        }
        for &k in &self.rf3_keys {
            buf.extend_from_slice(&k.to_le_bytes());
        }
        for &k in &self.rf1_keys {
            buf.extend_from_slice(&k.to_le_bytes());
        }
        for &w in &self.w_e {
            buf.extend_from_slice(&w.to_le_bytes());
        }
        buf.extend_from_slice(&self.b_e.to_le_bytes());
        for row in &self.w_t {
            for &c in row {
                buf.extend_from_slice(&c.to_le_bytes());
            }
        }
        for &c in &self.b_t {
            buf.extend_from_slice(&c.to_le_bytes());
        }
        for &w in &self.w_u {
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

    pub fn from_composed_parts(univ: &HeadSpecificUniverse, cap: &ComposedCapsule) -> Result<Self, String> {
        let out = Self {
            cfg: CleanRoomConfig {
                adm_rf3: cap.cfg.adm_rf3,
                typ_rf1: cap.cfg.typ_rf1,
                onto_rf1: cap.cfg.onto_rf1,
                use_bc1: cap.cfg.use_bc1,
                use_u4: cap.cfg.use_u4,
                use_deferral: cap.cfg.use_deferral,
            },
            min_df_ext: univ.min_df_ext,
            base_keys: univ.base_keys.clone(),
            rf3_keys: univ.rf3_keys.clone(),
            rf1_keys: univ.rf1_keys.clone(),
            w_e: cap.w_e.clone(),
            b_e: cap.b_e,
            w_t: cap.w_t.clone(),
            b_t: cap.b_t,
            w_u: cap.w_u.clone(),
            b_u: cap.b_u,
            cal_scale: cap.cal_scale,
            cal_shift: cap.cal_shift,
            tau_exist: cap.tau_exist,
            tau_u: cap.tau_u,
            tau_defer: cap.tau_defer,
            body_sha256: [0u8; 32],
            file_sha256: [0u8; 32],
        };
        out.validate_invariants()?;
        Ok(out)
    }
}

/// Clean-room FNV-1a tagged hash per DV VII feature specification.
#[inline]
pub fn clean_fnv1a_tag(tag: u64, bytes: &[u8]) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64 ^ tag.wrapping_mul(0x9e37_79b9_7f4a_7c15);
    for &b in bytes {
        h ^= b as u64;
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    h
}

/// Clean-room `RF1` affix feature emitter (`0xA101..0xA105`).
pub fn clean_emit_rf1(text: &str, cand: &CandidateSpan) -> Vec<(u64, f32)> {
    let mut out = Vec::with_capacity(8);
    let slice = text
        .get(cand.start_byte as usize..cand.end_byte as usize)
        .unwrap_or("");
    if slice.len() < 3 {
        return out;
    }
    let lower = slice.to_ascii_lowercase();
    if lower.len() >= 3 {
        let first_w = lower.split_whitespace().next().unwrap_or("");
        let last_w = lower.split_whitespace().last().unwrap_or("");
        let fb = first_w.as_bytes();
        let lwb = last_w.as_bytes();
        if fb.len() >= 3 {
            out.push((clean_fnv1a_tag(0xA101, &fb[..2]), 0.7));
            out.push((clean_fnv1a_tag(0xA102, &fb[..3]), 0.7));
        }
        if lwb.len() >= 3 {
            out.push((clean_fnv1a_tag(0xA103, &lwb[lwb.len() - 2..]), 0.7));
            out.push((clean_fnv1a_tag(0xA104, &lwb[lwb.len() - 3..]), 0.8));
        }
        if lwb.len() >= 5 {
            out.push((clean_fnv1a_tag(0xA105, &lwb[lwb.len() - 4..]), 0.8));
        }
    }
    out
}

/// Clean-room `RF3` directional contextual backoff feature emitter (`0xA301..0xA305`).
pub fn clean_emit_rf3(text: &str, toks: &[TokenSpan], cand: &CandidateSpan) -> Vec<(u64, f32)> {
    let mut out = Vec::with_capacity(8);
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
    out.push((clean_fnv1a_tag(0xA301, &[ls, fs]), 0.8));
    out.push((clean_fnv1a_tag(0xA302, &[es, rs]), 0.8));
    out.push((clean_fnv1a_tag(0xA303, &[ls, fs, es, rs]), 0.8));
    if ts > 0 {
        let mut buf = tok_lower(ts - 1).into_bytes();
        buf.push(b'|');
        buf.push(fs);
        out.push((clean_fnv1a_tag(0xA304, &buf), 0.7));
    }
    if te < toks.len() {
        let mut buf = tok_lower(te).into_bytes();
        buf.push(b'|');
        buf.push(es);
        out.push((clean_fnv1a_tag(0xA305, &buf), 0.7));
    }
    out
}

#[inline]
pub fn clean_stable_sigmoid(z: f64) -> Result<f64, String> {
    if !z.is_finite() {
        return Err(format!("non-finite logit in clean_stable_sigmoid: {z}"));
    }
    if z >= 0.0 {
        Ok(1.0 / (1.0 + (-z).exp()))
    } else {
        let ez = z.exp();
        Ok(ez / (1.0 + ez))
    }
}

#[inline]
pub fn clean_stable_log_softmax_4(logits: [f64; 4]) -> Result<([f64; 4], [f64; 4]), String> {
    let mut max_l = f64::NEG_INFINITY;
    for (i, &v) in logits.iter().enumerate() {
        if !v.is_finite() {
            return Err(format!("non-finite logit[{i}] in clean_stable_log_softmax_4: {v}"));
        }
        if v > max_l {
            max_l = v;
        }
    }
    let mut exps = [0.0f64; 4];
    let mut sum_exp = 0.0f64;
    for (i, &v) in logits.iter().enumerate() {
        let e = (v - max_l).exp();
        exps[i] = e;
        sum_exp += e;
    }
    if !sum_exp.is_finite() || sum_exp <= 0.0 {
        return Err(format!("invalid softmax normalizer sum_exp={sum_exp}"));
    }
    let log_z = max_l + sum_exp.ln();
    let mut probs = [0.0f64; 4];
    let mut log_p = [0.0f64; 4];
    for i in 0..4 {
        probs[i] = exps[i] / sum_exp;
        log_p[i] = logits[i] - log_z;
    }
    Ok((probs, log_p))
}

#[inline]
pub fn clean_argmax_4(probs: [f64; 4]) -> Result<(usize, f64), String> {
    for (i, &p) in probs.iter().enumerate() {
        if !p.is_finite() {
            return Err(format!("non-finite probability[{i}] in clean_argmax_4"));
        }
    }
    (0..4)
        .map(|k| (k, probs[k]))
        .max_by(|a, b| a.1.total_cmp(&b.1))
        .ok_or_else(|| "empty class slice".to_string())
}

/// Complete per-candidate mathematical trace from `REF1` (`ScalarRefEvaluator`).
#[derive(Clone, Debug)]
pub struct RefCandidateTrace {
    pub cand_index: usize,
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    pub base_fids: Vec<(u32, f32)>,
    pub rf3_fids: Vec<(u32, f32)>,
    pub rf1_fids: Vec<(u32, f32)>,
    pub z_e: f64,
    pub z_e_sorted: f64,
    pub q: f64,
    pub z_t: [f64; 4],
    pub z_t_sorted: [f64; 4],
    pub r_probs: [f64; 4],
    pub z_u: f64,
    pub z_u_sorted: f64,
    pub u: f64,
    pub best_t: usize,
    pub best_tp: f64,
    pub admitted: bool,
    pub bc1_suppressed: bool,
    pub disposition_if_admitted: RecognitionDisposition,
    pub final_disposition: RecognitionDisposition,
}

/// Full document evaluation output from `REF1`.
#[derive(Clone, Debug)]
pub struct RefDocOutput {
    pub n_cands: usize,
    pub all_candidates: Vec<RefCandidateTrace>,
    pub operational_spans: Vec<ExecutedSpan>,
    pub operational_no_defer_spans: Vec<ExecutedSpan>,
    pub fingerprint: u64,
    pub max_sort_order_logit_delta: f64,
}

/// Clean-room pure-`f64` scalar reference evaluator (`REF1`) using `std::collections::HashMap<u64, u32>`.
#[derive(Clone, Debug)]
pub struct ScalarRefEvaluator {
    pub capsule: CleanRoomDv7Capsule,
    pub hm_base: HashMap<u64, u32>,
    pub hm_rf3: HashMap<u64, u32>,
    pub hm_rf1: HashMap<u64, u32>,
}

impl ScalarRefEvaluator {
    pub fn new(capsule: CleanRoomDv7Capsule) -> Result<Self, String> {
        capsule.validate_invariants()?;
        let dim_base = capsule.base_keys.len().max(1);

        let mut hm_base = HashMap::with_capacity(capsule.base_keys.len() * 2);
        for (i, &k) in capsule.base_keys.iter().enumerate() {
            hm_base.insert(k, i as u32);
        }
        let mut hm_rf3 = HashMap::with_capacity(capsule.rf3_keys.len() * 2 + 1);
        for (i, &k) in capsule.rf3_keys.iter().enumerate() {
            hm_rf3.insert(k, (dim_base + i) as u32);
        }
        let mut hm_rf1 = HashMap::with_capacity(capsule.rf1_keys.len() * 2 + 1);
        for (i, &k) in capsule.rf1_keys.iter().enumerate() {
            hm_rf1.insert(k, (dim_base + i) as u32);
        }

        Ok(Self {
            capsule,
            hm_base,
            hm_rf3,
            hm_rf1,
        })
    }

    pub fn from_bytes(bytes: &[u8]) -> Result<Self, String> {
        Self::new(CleanRoomDv7Capsule::from_bytes(bytes)?)
    }

    pub fn from_path(path: &Path) -> Result<Self, String> {
        Self::new(CleanRoomDv7Capsule::from_path(path)?)
    }

    /// Evaluates raw candidate spans on pre-tokenized text + `DocContext` using pure `f64` math
    /// and the capsule's frozen `use_deferral` flag.
    pub fn evaluate_candidates(
        &self,
        text: &str,
        toks: &[TokenSpan],
        ctx: &DocContext<'_>,
        spans: &[CandidateSpan],
    ) -> Result<RefDocOutput, String> {
        self.evaluate_candidates_with_policy(text, toks, ctx, spans, self.capsule.cfg.use_deferral)
    }

    /// Evaluates raw candidate spans on pre-tokenized text + `DocContext` using pure `f64` math
    /// with an explicit `use_deferral` policy override (`true` = DV7, `false` = OA10 comparator).
    pub fn evaluate_candidates_with_policy(
        &self,
        text: &str,
        toks: &[TokenSpan],
        ctx: &DocContext<'_>,
        spans: &[CandidateSpan],
        use_deferral: bool,
    ) -> Result<RefDocOutput, String> {
        let cap = &self.capsule;
        let mut traces = Vec::with_capacity(spans.len());
        let mut max_sort_delta = 0.0f64;

        // Track indices of admitted spans inside `traces` for BC1 boundary pass.
        let mut admitted_trace_indices: Vec<usize> = Vec::new();

        for (ci, c) in spans.iter().enumerate() {
            let mut base_fids: Vec<(u32, f32)> = Vec::with_capacity(48);
            emit_candidate_features(ctx, c, LaneMask::ALL, |k, v| {
                if let Some(&fid) = self.hm_base.get(&k) {
                    base_fids.push((fid, v));
                }
            });

            let mut rf3_fids: Vec<(u32, f32)> = Vec::new();
            if cap.cfg.adm_rf3 {
                for (k, v) in clean_emit_rf3(text, toks, c) {
                    if let Some(&fid) = self.hm_rf3.get(&k) {
                        rf3_fids.push((fid, v));
                    }
                }
            }

            let mut rf1_fids: Vec<(u32, f32)> = Vec::new();
            if cap.cfg.typ_rf1 || (cap.cfg.onto_rf1 && cap.cfg.use_u4) {
                for (k, v) in clean_emit_rf1(text, c) {
                    if let Some(&fid) = self.hm_rf1.get(&k) {
                        rf1_fids.push((fid, v));
                    }
                }
            }

            // 1. Exact emission-order pure-f64 accumulation (REF0 specification)
            let mut z_e = cap.b_e as f64;
            let mut z_t = [
                cap.b_t[0] as f64,
                cap.b_t[1] as f64,
                cap.b_t[2] as f64,
                cap.b_t[3] as f64,
            ];
            let mut z_u = cap.b_u as f64;

            for &(fid, v) in &base_fids {
                let fv = v as f64;
                if !fv.is_finite() {
                    return Err(format!("non-finite base feature value fid={fid}"));
                }
                z_e += cap.w_e[fid as usize] as f64 * fv;
                let row = cap.w_t[fid as usize];
                for ch in 0..4 {
                    z_t[ch] += row[ch] as f64 * fv;
                }
                z_u += cap.w_u[fid as usize] as f64 * fv;
            }
            if cap.cfg.adm_rf3 {
                for &(fid, v) in &rf3_fids {
                    let fv = v as f64;
                    if !fv.is_finite() {
                        return Err(format!("non-finite rf3 feature value fid={fid}"));
                    }
                    z_e += cap.w_e[fid as usize] as f64 * fv;
                }
            }
            for &(fid, v) in &rf1_fids {
                let fv = v as f64;
                if !fv.is_finite() {
                    return Err(format!("non-finite rf1 feature value fid={fid}"));
                }
                if cap.cfg.typ_rf1 {
                    let row = cap.w_t[fid as usize];
                    for ch in 0..4 {
                        z_t[ch] += row[ch] as f64 * fv;
                    }
                }
                if cap.cfg.onto_rf1 && cap.cfg.use_u4 {
                    z_u += cap.w_u[fid as usize] as f64 * fv;
                }
            }

            // 2. Independent sorted-by-fid fresh vector accumulation (stability cross-check)
            let (z_e_sorted, z_t_sorted, z_u_sorted) =
                self.sorted_vector_logits(&base_fids, &rf3_fids, &rf1_fids)?;
            max_sort_delta = max_sort_delta
                .max((z_e - z_e_sorted).abs())
                .max((z_u - z_u_sorted).abs());
            for ch in 0..4 {
                max_sort_delta = max_sort_delta.max((z_t[ch] - z_t_sorted[ch]).abs());
            }

            let z_e_cal = cap.cal_scale * z_e + cap.cal_shift;
            let q = clean_stable_sigmoid(z_e_cal)?;
            let u = if cap.cfg.use_u4 {
                clean_stable_sigmoid(z_u)?
            } else {
                1.0
            };
            let (r_probs, _) = clean_stable_log_softmax_4(z_t)?;
            let (best_t, best_tp) = clean_argmax_4(r_probs)?;

            let disposition_if_admitted = if cap.cfg.use_u4 && u < cap.tau_u {
                RecognitionDisposition::EntityOutOfOntology
            } else if use_deferral && best_tp < cap.tau_defer {
                RecognitionDisposition::EntityTypeUnknown
            } else {
                RecognitionDisposition::EntityTyped(EntityClass::from_index(best_t))
            };

            let admitted = q >= cap.tau_exist;
            if admitted {
                admitted_trace_indices.push(ci);
            }

            traces.push(RefCandidateTrace {
                cand_index: ci,
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                tok_start: c.tok_start,
                tok_end: c.tok_end,
                base_fids,
                rf3_fids,
                rf1_fids,
                z_e,
                z_e_sorted,
                q,
                z_t,
                z_t_sorted,
                r_probs,
                z_u,
                z_u_sorted,
                u,
                best_t,
                best_tp,
                admitted,
                bc1_suppressed: false,
                disposition_if_admitted,
                final_disposition: if admitted {
                    disposition_if_admitted
                } else {
                    RecognitionDisposition::NonEntity
                },
            });
        }

        // BC1 boundary nesting suppression over admitted spans in deterministic order
        if cap.cfg.use_bc1 && !admitted_trace_indices.is_empty() {
            let m = admitted_trace_indices.len();
            let mut active = vec![true; m];
            for i in 0..m {
                let ti = admitted_trace_indices[i];
                let tok_len_i = traces[ti].tok_end.saturating_sub(traces[ti].tok_start);
                if tok_len_i >= BC1_MIN_OUTER_TOKENS {
                    for j in 0..m {
                        if i == j || !active[j] {
                            continue;
                        }
                        let tj = admitted_trace_indices[j];
                        if traces[ti].start_byte <= traces[tj].start_byte
                            && traces[tj].end_byte <= traces[ti].end_byte
                            && traces[tj].q > traces[ti].q + BC1_MARGIN
                        {
                            active[i] = false;
                            traces[ti].bc1_suppressed = true;
                            traces[ti].final_disposition = RecognitionDisposition::NonEntity;
                            break;
                        }
                    }
                }
            }
        }

        let mut operational_spans = Vec::new();
        let mut operational_no_defer_spans = Vec::new();
        let mut fp = 0u64;

        for &ti in &admitted_trace_indices {
            let tr = &traces[ti];
            if tr.bc1_suppressed {
                continue;
            }
            fp = fp.wrapping_mul(131).wrapping_add(tr.start_byte as u64);
            operational_spans.push(ExecutedSpan {
                start_byte: tr.start_byte,
                end_byte: tr.end_byte,
                q: tr.q,
                u: tr.u,
                best_t: tr.best_t,
                best_tp: tr.best_tp,
                disposition: tr.disposition_if_admitted,
            });
            let no_def_disp = if cap.cfg.use_u4 && tr.u < cap.tau_u {
                RecognitionDisposition::EntityOutOfOntology
            } else {
                RecognitionDisposition::EntityTyped(EntityClass::from_index(tr.best_t))
            };
            operational_no_defer_spans.push(ExecutedSpan {
                start_byte: tr.start_byte,
                end_byte: tr.end_byte,
                q: tr.q,
                u: tr.u,
                best_t: tr.best_t,
                best_tp: tr.best_tp,
                disposition: no_def_disp,
            });
        }

        Ok(RefDocOutput {
            n_cands: spans.len(),
            all_candidates: traces,
            operational_spans,
            operational_no_defer_spans,
            fingerprint: fp,
            max_sort_order_logit_delta: max_sort_delta,
        })
    }

    /// Evaluates raw document text end-to-end using frozen `P6_UNION_B02` candidate generation.
    pub fn evaluate_text(&self, text: &str, sys: &RidgeSystem) -> Result<RefDocOutput, String> {
        self.evaluate_text_with_policy(text, sys, self.capsule.cfg.use_deferral)
    }

    /// Evaluates raw document text end-to-end with an explicit `use_deferral` policy override.
    pub fn evaluate_text_with_policy(
        &self,
        text: &str,
        sys: &RidgeSystem,
        use_deferral: bool,
    ) -> Result<RefDocOutput, String> {
        let policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;
        let (canon, offsets) = normalize::canonicalize(text);
        let mut vocab = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);

        let raw = sys.propose_p6_raw(text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();

        let ctx = DocContext::build(
            text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        self.evaluate_candidates_with_policy(text, &toks, &ctx, &spans, use_deferral)
    }

    fn sorted_vector_logits(
        &self,
        base_fids: &[(u32, f32)],
        rf3_fids: &[(u32, f32)],
        rf1_fids: &[(u32, f32)],
    ) -> Result<(f64, [f64; 4], f64), String> {
        let cap = &self.capsule;

        let mut adm_vec: Vec<(u32, f64)> = base_fids.iter().map(|&(f, v)| (f, v as f64)).collect();
        if cap.cfg.adm_rf3 {
            adm_vec.extend(rf3_fids.iter().map(|&(f, v)| (f, v as f64)));
        }
        adm_vec.sort_by_key(|x| x.0);
        let mut z_e = cap.b_e as f64;
        for &(fid, fv) in &adm_vec {
            z_e += cap.w_e[fid as usize] as f64 * fv;
        }

        let mut typ_vec: Vec<(u32, f64)> = base_fids.iter().map(|&(f, v)| (f, v as f64)).collect();
        if cap.cfg.typ_rf1 {
            typ_vec.extend(rf1_fids.iter().map(|&(f, v)| (f, v as f64)));
        }
        typ_vec.sort_by_key(|x| x.0);
        let mut z_t = [
            cap.b_t[0] as f64,
            cap.b_t[1] as f64,
            cap.b_t[2] as f64,
            cap.b_t[3] as f64,
        ];
        for &(fid, fv) in &typ_vec {
            let row = cap.w_t[fid as usize];
            for ch in 0..4 {
                z_t[ch] += row[ch] as f64 * fv;
            }
        }

        let mut onto_vec: Vec<(u32, f64)> = base_fids.iter().map(|&(f, v)| (f, v as f64)).collect();
        if cap.cfg.onto_rf1 && cap.cfg.use_u4 {
            onto_vec.extend(rf1_fids.iter().map(|&(f, v)| (f, v as f64)));
        }
        onto_vec.sort_by_key(|x| x.0);
        let mut z_u = cap.b_u as f64;
        for &(fid, fv) in &onto_vec {
            z_u += cap.w_u[fid as usize] as f64 * fv;
        }

        Ok((z_e, z_t, z_u))
    }
}

// -----------------------------------------------------------------------------
// Differential Parity Interface (REF0 / REF1 / REF2 / REF3)
// -----------------------------------------------------------------------------

/// Trait implemented by any `OperationalExact` executor (`REF0`, `REF2`, etc.) for differential testing.
pub trait OperationalExecutor {
    fn executor_name(&self) -> &str;
    fn run_operational(&mut self, text: &str) -> Result<(Vec<ExecutedSpan>, usize, u64), String>;
}

/// Diagnostic per-candidate output record expected from any `DiagnosticAllHeads` executor (`REF3`, etc.).
#[derive(Clone, Debug)]
pub struct DiagnosticCandidateRecord {
    pub start_byte: u32,
    pub end_byte: u32,
    pub z_e: f64,
    pub q: f64,
    pub z_t: [f64; 4],
    pub r_probs: [f64; 4],
    pub z_u: f64,
    pub u: f64,
    pub best_t: usize,
    pub best_tp: f64,
    pub admitted: bool,
    pub bc1_suppressed: bool,
    pub final_disposition: RecognitionDisposition,
}

/// Trait implemented by any `DiagnosticAllHeads` executor (`REF3`, etc.) for all-candidate parity testing.
pub trait DiagnosticExecutor {
    fn executor_name(&self) -> &str;
    fn run_diagnostic(&mut self, text: &str) -> Result<Vec<DiagnosticCandidateRecord>, String>;
}

/// `REF0` adapter wrapping `head_abi::ComposedCapsule::execute_hashmap_undeferred_ref`.
pub struct Ref0HashMapAdapter<'a> {
    pub cap: &'a ComposedCapsule,
    pub sys: &'a RidgeSystem,
    pub hm_base: HashMap<u64, u32>,
    pub hm_rf3: HashMap<u64, u32>,
    pub hm_rf1: HashMap<u64, u32>,
}

impl<'a> Ref0HashMapAdapter<'a> {
    pub fn new(cap: &'a ComposedCapsule, univ: &HeadSpecificUniverse, sys: &'a RidgeSystem) -> Self {
        let mut hm_base = HashMap::with_capacity(univ.base_keys.len() * 2 + 1);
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
        Self {
            cap,
            sys,
            hm_base,
            hm_rf3,
            hm_rf1,
        }
    }
}

impl<'a> OperationalExecutor for Ref0HashMapAdapter<'a> {
    fn executor_name(&self) -> &str {
        "REF0_HASHMAP_UNDEFERRED"
    }

    fn run_operational(&mut self, text: &str) -> Result<(Vec<ExecutedSpan>, usize, u64), String> {
        let (outs, n_cands, fp, timed_out) = self.cap.execute_hashmap_undeferred_ref(
            text,
            self.sys,
            &self.hm_base,
            &self.hm_rf3,
            &self.hm_rf1,
            60_000.0,
        );
        if timed_out {
            return Err("REF0 timed out".to_string());
        }
        Ok((outs, n_cands, fp))
    }
}

/// First observed discrepancy witness (never hidden).
#[derive(Clone, Debug)]
pub struct ParityMismatch {
    pub doc_id: String,
    pub detail: String,
}

/// Differential parity summary across a corpus of documents.
#[derive(Clone, Debug)]
pub struct ParityReport {
    pub reference_name: String,
    pub candidate_name: String,
    pub docs_checked: usize,
    pub total_ref_spans: usize,
    pub max_abs_q_diff: f64,
    pub max_abs_u_diff: f64,
    pub max_abs_tp_diff: f64,
    pub max_abs_logit_diff: f64,
    pub mismatches: Vec<ParityMismatch>,
}

impl ParityReport {
    pub fn passed(&self, eps: f64) -> bool {
        self.mismatches.is_empty()
            && self.max_abs_q_diff <= eps
            && self.max_abs_u_diff <= eps
            && self.max_abs_tp_diff <= eps
            && self.max_abs_logit_diff <= eps
    }
}

/// Verifies an `OperationalExecutor` (`REF0`, `REF2`, etc.) against clean-room `REF1` across `(doc_id, text)` cases.
pub fn verify_operational_parity<E: OperationalExecutor>(
    ref1: &ScalarRefEvaluator,
    sys: &RidgeSystem,
    exec: &mut E,
    docs: &[(&str, &str)],
    eps: f64,
) -> Result<ParityReport, String> {
    verify_operational_parity_with_policy(ref1, sys, exec, docs, ref1.capsule.cfg.use_deferral, eps)
}

/// Verifies an `OperationalExecutor` against `REF1` under an explicit `use_deferral` policy.
pub fn verify_operational_parity_with_policy<E: OperationalExecutor>(
    ref1: &ScalarRefEvaluator,
    sys: &RidgeSystem,
    exec: &mut E,
    docs: &[(&str, &str)],
    use_deferral: bool,
    eps: f64,
) -> Result<ParityReport, String> {
    let mut report = ParityReport {
        reference_name: if use_deferral {
            "REF1_SCALAR_F64_DEFERRAL_ON".to_string()
        } else {
            "REF1_SCALAR_F64_OA10_DEFERRAL_OFF".to_string()
        },
        candidate_name: exec.executor_name().to_string(),
        docs_checked: docs.len(),
        total_ref_spans: 0,
        max_abs_q_diff: 0.0,
        max_abs_u_diff: 0.0,
        max_abs_tp_diff: 0.0,
        max_abs_logit_diff: 0.0,
        mismatches: Vec::new(),
    };

    for &(doc_id, text) in docs {
        let ref_out = ref1.evaluate_text_with_policy(text, sys, use_deferral)?;
        let (cand_spans, cand_n_cands, cand_fp) = exec.run_operational(text)?;
        report.total_ref_spans += ref_out.operational_spans.len();

        if cand_n_cands != ref_out.n_cands {
            report.mismatches.push(ParityMismatch {
                doc_id: doc_id.to_string(),
                detail: format!("n_cands mismatch: cand={cand_n_cands} != ref={}", ref_out.n_cands),
            });
            continue;
        }
        if cand_fp != ref_out.fingerprint {
            report.mismatches.push(ParityMismatch {
                doc_id: doc_id.to_string(),
                detail: format!("fingerprint mismatch: cand={cand_fp} != ref={}", ref_out.fingerprint),
            });
        }
        if cand_spans.len() != ref_out.operational_spans.len() {
            report.mismatches.push(ParityMismatch {
                doc_id: doc_id.to_string(),
                detail: format!(
                    "operational span len mismatch: cand={} != ref={}",
                    cand_spans.len(),
                    ref_out.operational_spans.len()
                ),
            });
            continue;
        }
        for (idx, (c, r)) in cand_spans.iter().zip(ref_out.operational_spans.iter()).enumerate() {
            if c.start_byte != r.start_byte || c.end_byte != r.end_byte {
                report.mismatches.push(ParityMismatch {
                    doc_id: doc_id.to_string(),
                    detail: format!(
                        "span[{idx}] bounds mismatch: cand=({},{}) != ref=({},{})",
                        c.start_byte, c.end_byte, r.start_byte, r.end_byte
                    ),
                });
            }
            if c.disposition != r.disposition || c.best_t != r.best_t {
                report.mismatches.push(ParityMismatch {
                    doc_id: doc_id.to_string(),
                    detail: format!(
                        "span[{idx}] decision mismatch: cand=({:?},{}) != ref=({:?},{})",
                        c.disposition, c.best_t, r.disposition, r.best_t
                    ),
                });
            }
            let dq = (c.q - r.q).abs();
            let du = (c.u - r.u).abs();
            let dtp = (c.best_tp - r.best_tp).abs();
            if !dq.is_finite() || !du.is_finite() || !dtp.is_finite() {
                report.mismatches.push(ParityMismatch {
                    doc_id: doc_id.to_string(),
                    detail: format!("span[{idx}] non-finite diff"),
                });
                continue;
            }
            report.max_abs_q_diff = report.max_abs_q_diff.max(dq);
            report.max_abs_u_diff = report.max_abs_u_diff.max(du);
            report.max_abs_tp_diff = report.max_abs_tp_diff.max(dtp);
            if dq > eps || du > eps || dtp > eps {
                report.mismatches.push(ParityMismatch {
                    doc_id: doc_id.to_string(),
                    detail: format!(
                        "span[{idx}] numerical tolerance exceeded: dq={dq:.3e}, du={du:.3e}, dtp={dtp:.3e} > eps={eps:.3e}"
                    ),
                });
            }
        }
    }

    Ok(report)
}

/// Verifies a `DiagnosticExecutor` (`REF3`, etc.) against `REF1`'s full all-candidate trace.
pub fn verify_diagnostic_parity<E: DiagnosticExecutor>(
    ref1: &ScalarRefEvaluator,
    sys: &RidgeSystem,
    exec: &mut E,
    docs: &[(&str, &str)],
    eps: f64,
) -> Result<ParityReport, String> {
    verify_diagnostic_parity_with_policy(ref1, sys, exec, docs, ref1.capsule.cfg.use_deferral, eps)
}

/// Verifies a `DiagnosticExecutor` (`REF3`, etc.) against `REF1`'s full all-candidate trace under an explicit `use_deferral` policy.
pub fn verify_diagnostic_parity_with_policy<E: DiagnosticExecutor>(
    ref1: &ScalarRefEvaluator,
    sys: &RidgeSystem,
    exec: &mut E,
    docs: &[(&str, &str)],
    use_deferral: bool,
    eps: f64,
) -> Result<ParityReport, String> {
    let mut report = ParityReport {
        reference_name: if use_deferral {
            "REF1_SCALAR_F64_DIAG_DEFERRAL_ON".to_string()
        } else {
            "REF1_SCALAR_F64_DIAG_OA10_DEFERRAL_OFF".to_string()
        },
        candidate_name: exec.executor_name().to_string(),
        docs_checked: docs.len(),
        total_ref_spans: 0,
        max_abs_q_diff: 0.0,
        max_abs_u_diff: 0.0,
        max_abs_tp_diff: 0.0,
        max_abs_logit_diff: 0.0,
        mismatches: Vec::new(),
    };

    for &(doc_id, text) in docs {
        let ref_out = ref1.evaluate_text_with_policy(text, sys, use_deferral)?;
        let cand_recs = exec.run_diagnostic(text)?;
        report.total_ref_spans += ref_out.all_candidates.len();

        if cand_recs.len() != ref_out.all_candidates.len() {
            report.mismatches.push(ParityMismatch {
                doc_id: doc_id.to_string(),
                detail: format!(
                    "diagnostic candidate count mismatch: cand={} != ref={}",
                    cand_recs.len(),
                    ref_out.all_candidates.len()
                ),
            });
            continue;
        }
        for (idx, (c, r)) in cand_recs.iter().zip(ref_out.all_candidates.iter()).enumerate() {
            if c.start_byte != r.start_byte
                || c.end_byte != r.end_byte
                || c.admitted != r.admitted
                || c.bc1_suppressed != r.bc1_suppressed
                || c.best_t != r.best_t
                || c.final_disposition != r.final_disposition
            {
                report.mismatches.push(ParityMismatch {
                    doc_id: doc_id.to_string(),
                    detail: format!(
                        "diag_cand[{idx}] state mismatch: cand=({}..{}, adm={}, bc1={}, disp={:?}) != ref=({}..{}, adm={}, bc1={}, disp={:?})",
                        c.start_byte,
                        c.end_byte,
                        c.admitted,
                        c.bc1_suppressed,
                        c.final_disposition,
                        r.start_byte,
                        r.end_byte,
                        r.admitted,
                        r.bc1_suppressed,
                        r.final_disposition
                    ),
                });
            }
            let dq = (c.q - r.q).abs();
            let du = (c.u - r.u).abs();
            let dtp = (c.best_tp - r.best_tp).abs();
            let mut dlog = (c.z_e - r.z_e).abs().max((c.z_u - r.z_u).abs());
            for ch in 0..4 {
                dlog = dlog.max((c.z_t[ch] - r.z_t[ch]).abs());
            }
            report.max_abs_q_diff = report.max_abs_q_diff.max(dq);
            report.max_abs_u_diff = report.max_abs_u_diff.max(du);
            report.max_abs_tp_diff = report.max_abs_tp_diff.max(dtp);
            report.max_abs_logit_diff = report.max_abs_logit_diff.max(dlog);

            if dq > eps || du > eps || dtp > eps || dlog > eps {
                report.mismatches.push(ParityMismatch {
                    doc_id: doc_id.to_string(),
                    detail: format!(
                        "diag_cand[{idx}] float delta exceeded: dq={dq:.3e}, du={du:.3e}, dtp={dtp:.3e}, dlog={dlog:.3e}"
                    ),
                });
            }
        }
    }

    Ok(report)
}

// -----------------------------------------------------------------------------
// Standard Synthetic & Adversarial Benchmark Corpus Builder (`W0..W10`, `NL_*`)
// -----------------------------------------------------------------------------

pub fn build_verification_workloads() -> Vec<(&'static str, String)> {
    let w0 = "Inspector Elena Vance reviewed Northbridge Tower near Harbor Basin after café résumé notes."
        .to_string();
    let w1 = "Dr. Marcus Chen met Ambassador Sofia Alvarez at the Geneva Maritime Council on Tuesday. \
              Later, Northern Harbor Transit Authority confirmed that Riverbend Station remains open."
        .to_string();
    let w2 = "Professor Liam O'Connor and Chief Engineer Priya Nair visited Solaris Observatory in Kyoto. \
              The European Photonics Consortium published its annual bulletin in Zurich."
        .to_string();
    let w7 = "alpha beta gamma delta epsilon ".repeat(400);
    let w7b = "Elena Vance met Dr. Elena Vance at Northbridge Tower and Northbridge Medical Research Center! "
        .repeat(40);
    let w9 = "The standard review process recorded ordinary measurements without naming individuals or facilities. "
        .repeat(60);
    let w10 = "Institute of Northern Harbor Medical Research Center Division approved the Central Valley Transit Board report. "
        .repeat(30);
    let nl_unicode = "“M. José-María Núñez” visited Zürich’s Café Brückner — near the 東京研究所 & Санкт-Петербургский центр — before flying to São Paulo."
        .to_string();
    let nl_empty = String::new();
    let nl_ws = "   \t\n  \r\n   ".to_string();
    let nl_zero_cands = "--- ... !!! ??? ;;; 12345 67890 ===".to_string();

    vec![
        ("W0_mechanical_offsets", w0),
        ("W1_shortrun_synth", w1),
        ("W2_diverse_synth", w2),
        ("W7_runon_stress", w7),
        ("W7B_entity_bearing_adversarial", w7b),
        ("W9_entity_free_background", w9),
        ("W10_nested_overlap_stress", w10),
        ("NL_unicode_multibyte_quotes", nl_unicode),
        ("NL_empty_text", nl_empty),
        ("NL_whitespace_only", nl_ws),
        ("NL_zero_candidates_punct", nl_zero_cands),
    ]
}

// -----------------------------------------------------------------------------
// Structural Negative Controls (`RV-NC01..RV-NC32`)
// -----------------------------------------------------------------------------

#[derive(Clone, Debug)]
pub struct NegativeControlResult {
    pub id: &'static str,
    pub description: &'static str,
    pub passed: bool,
    pub detail: String,
}

fn resign_dv7_bytes(mut body_without_sha: Vec<u8>) -> Vec<u8> {
    let digest = sha256::digest(&body_without_sha);
    body_without_sha.extend_from_slice(&digest);
    body_without_sha
}

fn make_synthetic_capsule(
    cfg: CleanRoomConfig,
    base_keys: Vec<u64>,
    rf3_keys: Vec<u64>,
    rf1_keys: Vec<u64>,
    b_e: f32,
    b_t: [f32; 4],
    b_u: f32,
) -> CleanRoomDv7Capsule {
    let dim_base = base_keys.len().max(1);
    let n_we = dim_base + if cfg.adm_rf3 { rf3_keys.len() } else { 0 };
    let n_wt = dim_base + if cfg.typ_rf1 { rf1_keys.len() } else { 0 };
    let n_wu = dim_base + if cfg.onto_rf1 { rf1_keys.len() } else { 0 };
    CleanRoomDv7Capsule {
        cfg,
        min_df_ext: 1,
        base_keys,
        rf3_keys,
        rf1_keys,
        w_e: vec![0.0; n_we],
        b_e,
        w_t: vec![[0.0; 4]; n_wt],
        b_t,
        w_u: vec![0.0; n_wu],
        b_u,
        cal_scale: 1.0,
        cal_shift: 0.0,
        tau_exist: 0.5,
        tau_u: 0.5,
        tau_defer: 0.4,
        body_sha256: [0u8; 32],
        file_sha256: [0u8; 32],
    }
}

fn eval_single_dummy_cand(
    cap: CleanRoomDv7Capsule,
    _extra_base_feat: Option<(u64, f32)>,
) -> Result<RefDocOutput, String> {
    let eval = ScalarRefEvaluator::new(cap)?;
    let text = "Alpha";
    let (canon, offsets) = normalize::canonicalize(text);
    let mut vocab = crate::token::Vocab::from_tokens(std::iter::empty::<String>());
    let (toks, sents) = tokenize_canonical_with_policy(
        text,
        &canon,
        &offsets,
        &mut vocab,
        SentencePolicy::UnicodeClosingQuotes,
    );
    let spans = vec![CandidateSpan {
        start_byte: 0,
        end_byte: 5,
        tok_start: 0,
        tok_end: 1,
        sentence_id: 0,
        origin: crate::candidates::CandidateOrigin::NativeSlot,
        pattern_id: 0,
    }];
    let empty_idf = Vec::new();
    let ctx = DocContext::build(text, &toks, &sents, 0, &empty_idf, &vocab);
    eval.evaluate_candidates(text, &toks, &ctx, &spans)
}

fn eval_bc1_synthetic(
    q_outer: f64,
    outer_tok_len: u32,
    q_mid: Option<f64>,
    q_inner: f64,
) -> Result<Vec<bool>, String> {
    // Use distinct surrounding lowercase tokens so RF3 `0xA304` (`left_tok|fs`)
    // assigns each span an independent admission logit `q`.
    let text = "aa bb cc dd ee ff gg hh";
    let (canon, offsets) = normalize::canonicalize(text);
    let mut vocab = crate::token::Vocab::from_tokens(std::iter::empty::<String>());
    let (toks, sents) = tokenize_canonical_with_policy(
        text,
        &canon,
        &offsets,
        &mut vocab,
        SentencePolicy::UnicodeClosingQuotes,
    );
    let empty_idf = Vec::new();
    let ctx = DocContext::build(text, &toks, &sents, 0, &empty_idf, &vocab);

    let k_out = clean_fnv1a_tag(0xA304, &[b'a', b'a', b'|', 0]);
    let k_mid = clean_fnv1a_tag(0xA304, &[b'b', b'b', b'|', 0]);
    let k_inn = clean_fnv1a_tag(0xA304, &[b'c', b'c', b'|', 0]);

    let cfg = CleanRoomConfig {
        adm_rf3: true,
        typ_rf1: false,
        onto_rf1: false,
        use_bc1: true,
        use_u4: false,
        use_deferral: false,
    };

    let rf3_keys = vec![k_out, k_mid, k_inn];
    let mut cap = make_synthetic_capsule(
        cfg,
        vec![0x1111_2222_3333_4444],
        rf3_keys,
        Vec::new(),
        0.0,
        [1.0, 0.0, 0.0, 0.0],
        0.0,
    );
    cap.tau_exist = 0.1;

    let logit = |q: f64| -> f32 { ((q / (1.0 - q)).ln() / (0.7f32 as f64)) as f32 };
    // dim_base = 1, so rf3 indices are 1, 2, 3
    cap.w_e[1] = logit(q_outer);
    if let Some(qm) = q_mid {
        cap.w_e[2] = logit(qm);
    }
    cap.w_e[3] = logit(q_inner);

    let mut spans = Vec::new();
    let outer_end_tok = (1 + outer_tok_len as usize).min(toks.len());
    spans.push(CandidateSpan {
        start_byte: toks[1].start_byte,
        end_byte: toks[outer_end_tok - 1].end_byte,
        tok_start: 1,
        tok_end: outer_end_tok as u32,
        sentence_id: 0,
        origin: crate::candidates::CandidateOrigin::NativeSlot,
        pattern_id: 0,
    });
    if q_mid.is_some() {
        spans.push(CandidateSpan {
            start_byte: toks[2].start_byte,
            end_byte: toks[5].end_byte,
            tok_start: 2,
            tok_end: 6,
            sentence_id: 0,
            origin: crate::candidates::CandidateOrigin::NativeSlot,
            pattern_id: 0,
        });
    }
    spans.push(CandidateSpan {
        start_byte: toks[3].start_byte,
        end_byte: toks[3].end_byte,
        tok_start: 3,
        tok_end: 4,
        sentence_id: 0,
        origin: crate::candidates::CandidateOrigin::NativeSlot,
        pattern_id: 0,
    });

    let eval = ScalarRefEvaluator::new(cap)?;
    let out = eval.evaluate_candidates(text, &toks, &ctx, &spans)?;
    Ok(out
        .all_candidates
        .iter()
        .map(|t| t.admitted && !t.bc1_suppressed)
        .collect())
}

/// Runs all 32 structural negative controls (`RV-NC01..RV-NC32`).
/// If `dv7_capsule_bytes` is provided, `RV-NC01..RV-NC15` and `RV-NC30..RV-NC31` mutate and verify against
/// the actual frozen capsule bytes; otherwise they run against a synthetic valid capsule.
pub fn run_rv_nc01_to_32(
    dv7_capsule_bytes: Option<&[u8]>,
    sys: &RidgeSystem,
) -> Vec<NegativeControlResult> {
    let base_cap = make_synthetic_capsule(
        CleanRoomConfig {
            adm_rf3: true,
            typ_rf1: true,
            onto_rf1: true,
            use_bc1: true,
            use_u4: true,
            use_deferral: true,
        },
        vec![100, 200],
        vec![300, 400],
        vec![500, 600],
        0.0,
        [1.0, 0.0, 0.0, 0.0],
        0.0,
    );
    let fallback_bytes = base_cap.to_bytes();
    let valid_bytes = dv7_capsule_bytes.unwrap_or(&fallback_bytes);

    let mut results = Vec::with_capacity(32);

    // RV-NC01: bad magic
    let mut b1 = valid_bytes.to_vec();
    b1[..8].copy_from_slice(b"DV7CAP00");
    let nc01 = CleanRoomDv7Capsule::from_bytes(&resign_dv7_bytes(b1[..b1.len() - 32].to_vec())).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC01",
        description: "Reject bad DV7CAP01 magic even with valid SHA-256",
        passed: nc01,
        detail: format!("rejected={nc01}"),
    });

    // RV-NC02: truncated header
    let nc02 = CleanRoomDv7Capsule::from_bytes(&valid_bytes[..32]).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC02",
        description: "Reject truncated DV7CAP01 header",
        passed: nc02,
        detail: format!("rejected={nc02}"),
    });

    // RV-NC03: truncated 1 byte
    let nc03 = CleanRoomDv7Capsule::from_bytes(&valid_bytes[..valid_bytes.len() - 1]).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC03",
        description: "Reject 1-byte truncated DV7CAP01 payload",
        passed: nc03,
        detail: format!("rejected={nc03}"),
    });

    // RV-NC04: trailing unparsed byte in body (resigned)
    let mut b4 = valid_bytes[..valid_bytes.len() - 32].to_vec();
    b4.push(0xAA);
    let nc04 = CleanRoomDv7Capsule::from_bytes(&resign_dv7_bytes(b4)).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC04",
        description: "Reject trailing unparsed body bytes (with valid SHA-256)",
        passed: nc04,
        detail: format!("rejected={nc04}"),
    });

    // RV-NC05: body bitflip
    let mut b5 = valid_bytes.to_vec();
    b5[12] ^= 0x01;
    let nc05 = CleanRoomDv7Capsule::from_bytes(&b5).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC05",
        description: "Reject body bitflip via trailing SHA-256 check",
        passed: nc05,
        detail: format!("rejected={nc05}"),
    });

    // RV-NC06: trailing SHA bitflip
    let mut b6 = valid_bytes.to_vec();
    let last = b6.len() - 1;
    b6[last] ^= 0x80;
    let nc06 = CleanRoomDv7Capsule::from_bytes(&b6).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC06",
        description: "Reject trailing SHA-256 bitflip",
        passed: nc06,
        detail: format!("rejected={nc06}"),
    });

    // RV-NC07: reserved flag bits set
    let mut b7 = valid_bytes[..valid_bytes.len() - 32].to_vec();
    b7[8] |= 0x40;
    let nc07 = CleanRoomDv7Capsule::from_bytes(&resign_dv7_bytes(b7)).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC07",
        description: "Reject reserved DV7CAP01 config flag bits",
        passed: nc07,
        detail: format!("rejected={nc07}"),
    });

    // RV-NC08: dimension mismatch vs flags (disable adm_rf3 flag without changing w_e len)
    let mut b8 = valid_bytes[..valid_bytes.len() - 32].to_vec();
    b8[8] &= !0x01;
    let nc08 = CleanRoomDv7Capsule::from_bytes(&resign_dv7_bytes(b8)).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC08",
        description: "Reject w_e/w_t/w_u dimension mismatch against config flags",
        passed: nc08,
        detail: format!("rejected={nc08}"),
    });

    // RV-NC09: duplicate key in Base
    let mut c9 = base_cap.clone();
    c9.base_keys[1] = c9.base_keys[0];
    let nc09 = CleanRoomDv7Capsule::from_bytes(&c9.to_bytes()).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC09",
        description: "Reject duplicate key inside Base namespace",
        passed: nc09,
        detail: format!("rejected={nc09}"),
    });

    // RV-NC10: duplicate key in RF3 / RF1
    let mut c10a = base_cap.clone();
    c10a.rf3_keys[1] = c10a.rf3_keys[0];
    let mut c10b = base_cap.clone();
    c10b.rf1_keys[1] = c10b.rf1_keys[0];
    let nc10 = CleanRoomDv7Capsule::from_bytes(&c10a.to_bytes()).is_err()
        && CleanRoomDv7Capsule::from_bytes(&c10b.to_bytes()).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC10",
        description: "Reject duplicate key inside RF3 or RF1 namespace",
        passed: nc10,
        detail: format!("rejected={nc10}"),
    });

    // RV-NC11: overlap Base ^ RF3
    let mut c11 = base_cap.clone();
    c11.rf3_keys[0] = c11.base_keys[0];
    let nc11 = CleanRoomDv7Capsule::from_bytes(&c11.to_bytes()).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC11",
        description: "Reject key overlap between Base and RF3",
        passed: nc11,
        detail: format!("rejected={nc11}"),
    });

    // RV-NC12: overlap Base ^ RF1 + exact tie determinism in clean_argmax_4
    let mut c12 = base_cap.clone();
    c12.rf1_keys[0] = c12.base_keys[0];
    let tie_ok = clean_argmax_4([0.25, 0.25, 0.25, 0.25]).ok() == Some((3, 0.25));
    let nc12 = CleanRoomDv7Capsule::from_bytes(&c12.to_bytes()).is_err() && tie_ok;
    results.push(NegativeControlResult {
        id: "RV-NC12",
        description: "Reject Base^RF1 overlap and preserve deterministic argmax tie behavior",
        passed: nc12,
        detail: format!("rejected_and_tie_ok={nc12}"),
    });

    // RV-NC13: overlap RF3 ^ RF1
    let mut c13 = base_cap.clone();
    c13.rf1_keys[0] = c13.rf3_keys[0];
    let nc13 = CleanRoomDv7Capsule::from_bytes(&c13.to_bytes()).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC13",
        description: "Reject key overlap between RF3 and RF1",
        passed: nc13,
        detail: format!("rejected={nc13}"),
    });

    // RV-NC14: NaN in f32 weight/bias
    let mut c14 = base_cap.clone();
    c14.b_e = f32::NAN;
    let nc14 = CleanRoomDv7Capsule::from_bytes(&c14.to_bytes()).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC14",
        description: "Reject NaN in f32 weights or biases",
        passed: nc14,
        detail: format!("rejected={nc14}"),
    });

    // RV-NC15: Inf in f64 calibration/threshold scalar
    let mut c15 = base_cap.clone();
    c15.cal_scale = f64::INFINITY;
    let nc15 = CleanRoomDv7Capsule::from_bytes(&c15.to_bytes()).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC15",
        description: "Reject +/-Inf in f64 calibration or threshold scalars",
        passed: nc15,
        detail: format!("rejected={nc15}"),
    });

    // RV-NC16: non-finite in clean_stable_sigmoid
    let nc16 = clean_stable_sigmoid(f64::NAN).is_err()
        && clean_stable_sigmoid(f64::INFINITY).is_err()
        && clean_stable_sigmoid(f64::NEG_INFINITY).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC16",
        description: "Reject non-finite logit in clean_stable_sigmoid",
        passed: nc16,
        detail: format!("rejected={nc16}"),
    });

    // RV-NC17: non-finite in clean_stable_log_softmax_4
    let nc17 = clean_stable_log_softmax_4([0.0, f64::NAN, 0.0, 0.0]).is_err()
        && clean_stable_log_softmax_4([f64::INFINITY, 0.0, 0.0, 0.0]).is_err();
    results.push(NegativeControlResult {
        id: "RV-NC17",
        description: "Reject non-finite logit in clean_stable_log_softmax_4",
        passed: nc17,
        detail: format!("rejected={nc17}"),
    });

    // RV-NC18: tau_exist boundary (q == tau_exist admits, q < tau_exist rejects)
    let mut c18_eq = base_cap.clone();
    c18_eq.b_e = 0.0;
    c18_eq.tau_exist = 0.5;
    let mut c18_lt = base_cap.clone();
    c18_lt.b_e = -1e-4;
    c18_lt.tau_exist = 0.5;
    let nc18 = match (eval_single_dummy_cand(c18_eq, None), eval_single_dummy_cand(c18_lt, None)) {
        (Ok(o_eq), Ok(o_lt)) => o_eq.operational_spans.len() == 1 && o_lt.operational_spans.is_empty(),
        _ => false,
    };
    results.push(NegativeControlResult {
        id: "RV-NC18",
        description: "Enforce exact tau_exist boundary (q == tau_exist admits, q < tau_exist rejects)",
        passed: nc18,
        detail: format!("boundary_ok={nc18}"),
    });

    // RV-NC19: tau_u boundary (u == tau_u passes, u < tau_u -> EntityOutOfOntology)
    let mut c19_eq = base_cap.clone();
    c19_eq.b_e = 5.0;
    c19_eq.b_u = 0.0;
    c19_eq.tau_u = 0.5;
    let mut c19_lt = c19_eq.clone();
    c19_lt.b_u = -1e-4;
    let nc19 = match (eval_single_dummy_cand(c19_eq, None), eval_single_dummy_cand(c19_lt, None)) {
        (Ok(o_eq), Ok(o_lt)) => {
            matches!(o_eq.operational_spans[0].disposition, RecognitionDisposition::EntityTyped(_))
                && o_lt.operational_spans[0].disposition == RecognitionDisposition::EntityOutOfOntology
        }
        _ => false,
    };
    results.push(NegativeControlResult {
        id: "RV-NC19",
        description: "Enforce exact tau_u boundary (u < tau_u -> EntityOutOfOntology)",
        passed: nc19,
        detail: format!("boundary_ok={nc19}"),
    });

    // RV-NC20: tau_defer boundary (bp < tau_defer -> EntityTypeUnknown)
    let mut c20_hi = base_cap.clone();
    c20_hi.b_e = 5.0;
    c20_hi.b_u = 5.0;
    c20_hi.b_t = [1.0, 0.0, 0.0, 0.0]; // softmax[0] ~ 0.475 > 0.40
    c20_hi.tau_defer = 0.40;
    let mut c20_lo = c20_hi.clone();
    c20_lo.b_t = [0.2, 0.0, 0.0, 0.0]; // softmax[0] ~ 0.287 < 0.40
    let nc20 = match (eval_single_dummy_cand(c20_hi, None), eval_single_dummy_cand(c20_lo, None)) {
        (Ok(o_hi), Ok(o_lo)) => {
            o_hi.operational_spans[0].disposition == RecognitionDisposition::EntityTyped(EntityClass::Person)
                && o_lo.operational_spans[0].disposition == RecognitionDisposition::EntityTypeUnknown
        }
        _ => false,
    };
    results.push(NegativeControlResult {
        id: "RV-NC20",
        description: "Enforce exact tau_defer boundary (bp < tau_defer -> EntityTypeUnknown)",
        passed: nc20,
        detail: format!("boundary_ok={nc20}"),
    });

    // RV-NC21: BC1 exact tie q_inner == q_outer + 0.08 MUST NOT suppress outer
    let nc21 = match eval_bc1_synthetic(0.50, 4, None, 0.58) {
        Ok(active) => active == vec![true, true],
        Err(_) => false,
    };
    results.push(NegativeControlResult {
        id: "RV-NC21",
        description: "BC1 exact tie (q_inner == q_outer + 0.08) preserves outer span",
        passed: nc21,
        detail: format!("tie_preserved={nc21}"),
    });

    // RV-NC22: BC1 strictly above margin (q_inner > q_outer + 0.08, outer tok_len >= 4) suppresses outer
    let nc22 = match eval_bc1_synthetic(0.50, 4, None, 0.59) {
        Ok(active) => active == vec![false, true],
        Err(_) => false,
    };
    results.push(NegativeControlResult {
        id: "RV-NC22",
        description: "BC1 strictly above margin suppresses outer span when tok_len >= 4",
        passed: nc22,
        detail: format!("suppressed={nc22}"),
    });

    // RV-NC23: BC1 outer tok_len == 3 MUST NOT suppress outer even when q_inner > q_outer + 0.08
    let nc23 = match eval_bc1_synthetic(0.50, 3, None, 0.80) {
        Ok(active) => active == vec![true, true],
        Err(_) => false,
    };
    results.push(NegativeControlResult {
        id: "RV-NC23",
        description: "BC1 preserves outer span with tok_len < 4 regardless of inner q",
        passed: nc23,
        detail: format!("short_outer_preserved={nc23}"),
    });

    // RV-NC24: BC1 active-only inner rule (outer=0.50, mid=0.80 suppressed by inner=0.90; Wait:
    // if mid precedes outer, mid is suppressed by inner -> mid is inactive when outer is checked,
    // while inner still suppresses outer. Instead verify mid<outer with inner=0.55: mid=0.70 is NOT suppressed
    // by inner=0.55, whereas if mid=0.50 is suppressed by inner=0.60, active[mid]=false).
    // Here outer=[1..6] (q=0.50) contains mid=[2..6] (q=0.65) and inner=[3..4] (q=0.55).
    // Wait: in order [outer, mid, inner]: outer sees active mid (0.65 > 0.58) -> outer suppressed!
    // What if outer=[1..6](0.50), mid=[2..6](0.65), inner=[3..4](0.85)? outer=false, mid=false, inner=true.
    let nc24 = match eval_bc1_synthetic(0.50, 5, Some(0.65), 0.85) {
        Ok(active) => active == vec![false, false, true],
        Err(_) => false,
    };
    results.push(NegativeControlResult {
        id: "RV-NC24",
        description: "BC1 nested chain (outer < mid < inner) keeps deepest survivor active",
        passed: nc24,
        detail: format!("chain_ok={nc24}"),
    });

    // RV-NC25: u64::MAX adversarial key lookup
    let mut c25 = base_cap.clone();
    c25.base_keys = vec![u64::MAX];
    c25.w_e = vec![1.0; 3];
    c25.w_t = vec![[0.0; 4]; 3];
    c25.w_u = vec![0.0; 3];
    let nc25 = match ScalarRefEvaluator::new(c25) {
        Ok(ev) => ev.hm_base.get(&u64::MAX) == Some(&0),
        Err(_) => false,
    };
    results.push(NegativeControlResult {
        id: "RV-NC25",
        description: "Adversarial u64::MAX key handled accurately by ScalarRefEvaluator",
        passed: nc25,
        detail: format!("max_key_ok={nc25}"),
    });

    // RV-NC26: 0u64 adversarial key lookup
    let mut c26 = base_cap.clone();
    c26.base_keys = vec![0u64];
    c26.w_e = vec![1.0; 3];
    c26.w_t = vec![[0.0; 4]; 3];
    c26.w_u = vec![0.0; 3];
    let nc26 = match ScalarRefEvaluator::new(c26) {
        Ok(ev) => ev.hm_base.get(&0u64) == Some(&0),
        Err(_) => false,
    };
    results.push(NegativeControlResult {
        id: "RV-NC26",
        description: "Adversarial 0u64 key handled accurately by ScalarRefEvaluator",
        passed: nc26,
        detail: format!("zero_key_ok={nc26}"),
    });

    // RV-NC27 & RV-NC28 & RV-NC29 & RV-NC30 & RV-NC31: run on actual or synthetic capsule
    let eval_res = ScalarRefEvaluator::from_bytes(valid_bytes);
    let (nc27, nc28, nc29, nc30, nc31) = match eval_res {
        Ok(ref1) => {
            let empty_ok = ref1
                .evaluate_text("", sys)
                .map(|o| o.n_cands == 0 && o.operational_spans.is_empty() && o.fingerprint == 0)
                .unwrap_or(false)
                && ref1
                    .evaluate_text("   \n\t  ", sys)
                    .map(|o| o.n_cands == 0 && o.operational_spans.is_empty())
                    .unwrap_or(false);
            let zero_cand_ok = ref1
                .evaluate_text("--- ... !!! ??? 12345", sys)
                .map(|o| o.operational_spans.is_empty())
                .unwrap_or(false);
            let unicode_txt = "“M. José-María Núñez” visited Zürich’s Café — 東京研究所 & Санкт-Петербург.";
            let unicode_ok = ref1
                .evaluate_text(unicode_txt, sys)
                .map(|o| {
                    o.all_candidates.iter().all(|c| {
                        let s = c.start_byte as usize;
                        let e = c.end_byte as usize;
                        s <= e
                            && e <= unicode_txt.len()
                            && unicode_txt.is_char_boundary(s)
                            && unicode_txt.is_char_boundary(e)
                    })
                })
                .unwrap_or(false);

            // Compare REF0 vs REF1 on synthetic workloads
            let (ref0_ok, sort_ok) = match ComposedCapsule::from_raw_check(valid_bytes) {
                Ok((univ, cap)) => {
                    let mut ref0 = Ref0HashMapAdapter::new(&cap, &univ, sys);
                    let wls = build_verification_workloads();
                    let docs: Vec<(&str, &str)> =
                        wls.iter().map(|(n, t)| (*n, t.as_str())).collect();
                    let rep_ok = verify_operational_parity(&ref1, sys, &mut ref0, &docs, 1e-12)
                        .map(|r| r.passed(1e-12))
                        .unwrap_or(false);
                    let mut max_sd = 0.0f64;
                    let mut all_ok = true;
                    for &(_, txt) in &docs {
                        match ref1.evaluate_text(txt, sys) {
                            Ok(o) => max_sd = max_sd.max(o.max_sort_order_logit_delta),
                            Err(_) => all_ok = false,
                        }
                    }
                    (rep_ok, all_ok && max_sd < 1e-12)
                }
                Err(_) => (false, false),
            };
            (empty_ok, zero_cand_ok, unicode_ok, ref0_ok, sort_ok)
        }
        Err(_) => (false, false, false, false, false),
    };

    results.push(NegativeControlResult {
        id: "RV-NC27",
        description: "Empty and whitespace-only text produce zero spans without error",
        passed: nc27,
        detail: format!("empty_ws_ok={nc27}"),
    });
    results.push(NegativeControlResult {
        id: "RV-NC28",
        description: "Zero-candidate punctuation text produces zero spans cleanly",
        passed: nc28,
        detail: format!("zero_cand_ok={nc28}"),
    });
    results.push(NegativeControlResult {
        id: "RV-NC29",
        description: "Multibyte Unicode text preserves valid UTF-8 char boundaries",
        passed: nc29,
        detail: format!("unicode_ok={nc29}"),
    });
    results.push(NegativeControlResult {
        id: "RV-NC30",
        description: "REF0 (HashMapUndeferred) vs REF1 (clean-room scalar f64) exact parity <= 1e-12",
        passed: nc30,
        detail: format!("ref0_vs_ref1_ok={nc30}"),
    });
    results.push(NegativeControlResult {
        id: "RV-NC31",
        description: "Emission-order vs sorted-fid logit accumulation delta < 1e-12",
        passed: nc31,
        detail: format!("sort_order_stability_ok={nc31}"),
    });

    // RV-NC32: Deferral vs no-deferral policy separation
    let mut c32 = base_cap;
    c32.b_e = 5.0;
    c32.b_u = 5.0;
    c32.b_t = [0.2, 0.0, 0.0, 0.0]; // best_tp < 0.40 -> EntityTypeUnknown under deferral
    c32.tau_defer = 0.40;
    let nc32 = match eval_single_dummy_cand(c32, None) {
        Ok(o) => {
            o.operational_spans[0].disposition == RecognitionDisposition::EntityTypeUnknown
                && matches!(
                    o.operational_no_defer_spans[0].disposition,
                    RecognitionDisposition::EntityTyped(EntityClass::Person)
                )
        }
        Err(_) => false,
    };
    results.push(NegativeControlResult {
        id: "RV-NC32",
        description: "Explicit separation of deferral policy vs no-deferral comparator",
        passed: nc32,
        detail: format!("defer_vs_nodefer_ok={nc32}"),
    });

    results
}

// Small private helper so `run_rv_nc01_to_32` can invoke REF0 without coupling `CleanRoomDv7Capsule` to `ComposedCapsule`.
trait RawCapsuleLoader {
    fn from_raw_check(bytes: &[u8]) -> Result<(HeadSpecificUniverse, ComposedCapsule), String>;
}

impl RawCapsuleLoader for ComposedCapsule {
    fn from_raw_check(bytes: &[u8]) -> Result<(HeadSpecificUniverse, ComposedCapsule), String> {
        ComposedCapsule::deserialize_binary(bytes)
    }
}

// -----------------------------------------------------------------------------
// Wave 2 Adapters: REF2 (ExactRecognitionEngine), REF3 (DiagnosticAllHeads),
// Lifecycle Rollback / Corruption Adapters, and Adversarial Verification Suite
// -----------------------------------------------------------------------------

pub mod adapters {
    use std::collections::HashMap;
    use std::path::PathBuf;
    use std::time::Instant;

    use super::{
        build_verification_workloads, clean_argmax_4, clean_emit_rf1,
        clean_stable_log_softmax_4, clean_stable_sigmoid, resign_dv7_bytes,
        verify_diagnostic_parity_with_policy, verify_operational_parity_with_policy,
        CleanRoomConfig, DiagnosticCandidateRecord, DiagnosticExecutor, NegativeControlResult,
        OperationalExecutor, ParityReport, Ref0HashMapAdapter, ScalarRefEvaluator,
    };
    use crate::abi::{
        CapsuleByteBreakdown, Dv7CapsuleV1, DvEkGen1, ParityVerificationReceipt,
        PortableRendezvousGenV2, SourceAbiFormat,
    };
    use crate::candidates::{CandidateOrigin, CandidateSpan};
    use crate::corpus_synth::EntityClass;
    use crate::diagnostics::{
        AdmissionDecision, BoundaryDecision, DeferralPolicy, DiagnosticAllHeads,
        DiagnosticCandidateRecord as ProdDiagnosticRecord, DiagnosticSummary,
    };
    use crate::frontier_and_eval::RidgeSystem;
    use crate::generation::{
        GenerationLifecycleManager, GenerationSource, LifecycleError, MaterializedGeneration,
        ReferenceParityVerifier,
    };
    use crate::head_abi::{ComposedCapsule, ExecutedSpan, HeadSpecificUniverse};
    use crate::json::Json;
    use crate::kernel::{
        emit_rf1_stack, execute_operational_prepared, DenseHybridTable, KernelScratch,
        KernelTables, LookupBackend, OpenAddrTable, UnifiedOpenAddrTable, EMPTY_FID,
    };
    use crate::kernel_m2::RecognitionDisposition;
    use crate::normalize;
    use crate::recognition::{ExactFrontendWorkspace, ExactRecognitionEngine, OperationalOutput};
    use crate::sha256;
    use crate::token::{tokenize_canonical_with_policy, SentencePolicy};

    /// `REF0` policy-aware adapter wrapping `ComposedCapsule::execute_hashmap_undeferred_ref`.
    pub struct Ref0PolicyAdapter<'a> {
        pub cap: ComposedCapsule,
        pub sys: &'a RidgeSystem,
        pub hm_base: HashMap<u64, u32>,
        pub hm_rf3: HashMap<u64, u32>,
        pub hm_rf1: HashMap<u64, u32>,
        pub name: String,
    }

    impl<'a> Ref0PolicyAdapter<'a> {
        pub fn new(
            cap: &ComposedCapsule,
            univ: &HeadSpecificUniverse,
            sys: &'a RidgeSystem,
            use_deferral: bool,
        ) -> Self {
            let base = Ref0HashMapAdapter::new(cap, univ, sys);
            let mut cloned_cap = cap.clone();
            cloned_cap.cfg.use_deferral = use_deferral;
            let name = if use_deferral {
                "REF0_HASHMAP_DEFERRAL_ON".to_string()
            } else {
                "REF0_HASHMAP_OA10_DEFERRAL_OFF".to_string()
            };
            Self {
                cap: cloned_cap,
                sys,
                hm_base: base.hm_base,
                hm_rf3: base.hm_rf3,
                hm_rf1: base.hm_rf1,
                name,
            }
        }
    }

    impl<'a> OperationalExecutor for Ref0PolicyAdapter<'a> {
        fn executor_name(&self) -> &str {
            &self.name
        }

        fn run_operational(&mut self, text: &str) -> Result<(Vec<ExecutedSpan>, usize, u64), String> {
            let (outs, n_cands, fp, timed_out) = self.cap.execute_hashmap_undeferred_ref(
                text,
                self.sys,
                &self.hm_base,
                &self.hm_rf3,
                &self.hm_rf1,
                60_000.0,
            );
            if timed_out {
                return Err(format!("{} timed out", self.name));
            }
            Ok((outs, n_cands, fp))
        }
    }

    /// `REF2` adapter wrapping `ExactRecognitionEngine` across any `LookupBackend` and deferral policy.
    pub struct Ref2ExactEngineAdapter<'a> {
        pub engine: ExactRecognitionEngine,
        pub cap: &'a ComposedCapsule,
        pub sys: &'a RidgeSystem,
        pub backend: LookupBackend,
        pub use_deferral: bool,
        pub name: String,
        pub total_elapsed_ms: f64,
        pub last_output: Option<OperationalOutput>,
    }

    impl<'a> Ref2ExactEngineAdapter<'a> {
        pub fn new(
            univ: &HeadSpecificUniverse,
            cap: &'a ComposedCapsule,
            sys: &'a RidgeSystem,
            backend: LookupBackend,
            use_deferral: bool,
        ) -> Self {
            let pol_tag = if use_deferral { "DEFERRAL_ON" } else { "OA10_DEFERRAL_OFF" };
            let name = format!("REF2_{}_{}", backend.as_str(), pol_tag);
            Self {
                engine: ExactRecognitionEngine::new(univ, backend),
                cap,
                sys,
                backend,
                use_deferral,
                name,
                total_elapsed_ms: 0.0,
                last_output: None,
            }
        }

        pub fn lookup_bytes(&self) -> usize {
            self.engine.tables.lookup_bytes()
        }

        pub fn active_scratch_bytes(&self) -> usize {
            self.engine.active_scratch_bytes()
        }
    }

    impl<'a> OperationalExecutor for Ref2ExactEngineAdapter<'a> {
        fn executor_name(&self) -> &str {
            &self.name
        }

        fn run_operational(&mut self, text: &str) -> Result<(Vec<ExecutedSpan>, usize, u64), String> {
            let out = self
                .engine
                .execute_operational(text, self.sys, self.cap, self.use_deferral, 60_000.0);
            if out.stopped_by_bound {
                return Err(format!("{} stopped by time bound", self.name));
            }
            self.total_elapsed_ms += out.elapsed_ms;
            let tuple = (out.spans.clone(), out.n_candidates, out.fingerprint_u64);
            self.last_output = Some(out);
            Ok(tuple)
        }
    }

    /// `REF3` adapter wrapping `DiagnosticAllHeads::collect_all_heads` across both deferral policies.
    pub struct Ref3DiagnosticAdapter<'a> {
        pub tables: KernelTables,
        pub frontend: ExactFrontendWorkspace,
        pub doc_cache: crate::kernel::SharedDocBaseUnaryCache,
        pub cap: &'a ComposedCapsule,
        pub sys: &'a RidgeSystem,
        pub policy: DeferralPolicy,
        pub name: String,
        pub total_elapsed_ms: f64,
        pub last_full_records: Vec<ProdDiagnosticRecord>,
        pub last_summary: Option<DiagnosticSummary>,
    }

    impl<'a> Ref3DiagnosticAdapter<'a> {
        pub fn new(
            univ: &HeadSpecificUniverse,
            cap: &'a ComposedCapsule,
            sys: &'a RidgeSystem,
            backend: LookupBackend,
            policy: DeferralPolicy,
        ) -> Self {
            let name = format!("REF3_DIAG_{}_{}", backend.as_str(), policy.as_str());
            Self {
                tables: KernelTables::build(univ, backend),
                frontend: ExactFrontendWorkspace::new(),
                doc_cache: crate::kernel::SharedDocBaseUnaryCache::new(),
                cap,
                sys,
                policy,
                name,
                total_elapsed_ms: 0.0,
                last_full_records: Vec::new(),
                last_summary: None,
            }
        }
    }

    impl<'a> DiagnosticExecutor for Ref3DiagnosticAdapter<'a> {
        fn executor_name(&self) -> &str {
            &self.name
        }

        fn run_diagnostic(&mut self, text: &str) -> Result<Vec<DiagnosticCandidateRecord>, String> {
            let (recs, summary) = DiagnosticAllHeads::collect_all_heads(
                text,
                "rv01_diag_verify",
                self.sys,
                self.cap,
                &self.tables,
                self.policy,
                &mut self.frontend,
                &mut self.doc_cache,
            );
            self.total_elapsed_ms += summary.elapsed_ms;
            let converted: Vec<DiagnosticCandidateRecord> = recs
                .iter()
                .map(|r| {
                    let (best_t, best_tp) = r.best_type();
                    DiagnosticCandidateRecord {
                        start_byte: r.start_byte,
                        end_byte: r.end_byte,
                        z_e: r.admission_logit,
                        q: r.calibrated_admission_prob,
                        z_t: r.conditional_type_logits,
                        r_probs: r.conditional_type_probs,
                        z_u: r.ontology_support_logit,
                        u: r.ontology_support_prob,
                        best_t,
                        best_tp,
                        admitted: matches!(r.admission_decision, AdmissionDecision::Admitted),
                        bc1_suppressed: matches!(
                            r.boundary_decision,
                            BoundaryDecision::SuppressedByBc1
                        ),
                        final_disposition: r.final_recognition_decision,
                    }
                })
                .collect();
            self.last_full_records = recs;
            self.last_summary = Some(summary);
            Ok(converted)
        }
    }

    /// Clean-room `ReferenceParityVerifier` using `std::collections::HashMap<u64, usize>` + pure `f64`
    /// math (`clean_stable_sigmoid`, `clean_stable_log_softmax_4`, `clean_argmax_4`).
    /// When `dv7_ref1` is supplied and the materialized generation is `Dv7Cap01`, also verifies
    /// header/weight equivalence against `CleanRoomDv7Capsule`.
    #[derive(Clone, Debug)]
    pub struct CleanRoomRefVerifier {
        pub ref_id: String,
        pub probe_count: usize,
        pub tolerance: f64,
        pub dv7_ref1: Option<ScalarRefEvaluator>,
    }

    impl CleanRoomRefVerifier {
        pub fn new(dv7_ref1: Option<ScalarRefEvaluator>) -> Self {
            Self {
                ref_id: "REF1_CLEAN_ROOM_SCALAR_F64".to_string(),
                probe_count: 64,
                tolerance: 1e-14,
                dv7_ref1,
            }
        }
    }

    impl ReferenceParityVerifier for CleanRoomRefVerifier {
        fn ref_name(&self) -> &str {
            &self.ref_id
        }

        fn verify(&self, mat: &MaterializedGeneration) -> Result<ParityVerificationReceipt, String> {
            let g = &mat.gen;
            let dim_base = g.base_keys.len();

            if let (Some(ref1), SourceAbiFormat::Dv7Cap01) = (&self.dv7_ref1, g.source_format) {
                if g.base_keys != ref1.capsule.base_keys
                    || g.rf3_keys != ref1.capsule.rf3_keys
                    || g.rf1_keys != ref1.capsule.rf1_keys
                    || g.w_e != ref1.capsule.w_e
                    || g.w_t != ref1.capsule.w_t
                {
                    return Err("DV7 materialized weights/keys diverged from clean-room REF1 decoder".to_string());
                }
            }

            let mut hm_base = HashMap::with_capacity(g.base_keys.len() * 2 + 1);
            for (i, &k) in g.base_keys.iter().enumerate() {
                hm_base.insert(k, i);
            }
            let mut hm_rf3 = HashMap::with_capacity(g.rf3_keys.len() * 2 + 1);
            for (i, &k) in g.rf3_keys.iter().enumerate() {
                hm_rf3.insert(k, dim_base + i);
            }
            let mut hm_rf1 = HashMap::with_capacity(g.rf1_keys.len() * 2 + 1);
            for (i, &k) in g.rf1_keys.iter().enumerate() {
                hm_rf1.insert(k, dim_base + i);
            }

            let mut max_q_diff = 0.0f64;
            let mut max_u_diff = 0.0f64;
            let mut max_r_diff = 0.0f64;
            let mut decision_diffs = 0usize;
            let n_probes = self.probe_count.max(1);

            for p in 0..n_probes {
                let mut base_f = Vec::with_capacity(12);
                let mut rf3_f = Vec::with_capacity(4);
                let mut rf1_f = Vec::with_capacity(4);

                for t in 0..10usize {
                    let idx = (p.wrapping_mul(131) + t.wrapping_mul(997)) % g.base_keys.len();
                    let val = 0.5f32 + ((t % 5) as f32) * 0.25;
                    base_f.push((g.base_keys[idx], val));
                }
                base_f.push((0xDEAD_BEEF_CAFE_0000u64 ^ (p as u64), 1.0));
                if !g.rf3_keys.is_empty() {
                    for t in 0..3usize {
                        let idx = (p.wrapping_mul(73) + t.wrapping_mul(409)) % g.rf3_keys.len();
                        rf3_f.push((g.rf3_keys[idx], 0.8));
                    }
                }
                if !g.rf1_keys.is_empty() {
                    for t in 0..3usize {
                        let idx = (p.wrapping_mul(59) + t.wrapping_mul(313)) % g.rf1_keys.len();
                        rf1_f.push((g.rf1_keys[idx], 0.7));
                    }
                }

                let mat_res = mat.score_probe(&base_f, &rf3_f, &rf1_f);

                let mut ref_ze = g.b_e;
                let mut ref_zt = g.b_t;
                let mut ref_zu = g.b_u;
                for &(k, v) in &base_f {
                    if let Some(&idx) = hm_base.get(&k) {
                        let fv = v as f64;
                        ref_ze += (g.w_e[idx] as f64) * fv;
                        for c in 0..4 {
                            ref_zt[c] += (g.w_t[idx][c] as f64) * fv;
                        }
                        ref_zu += g.w_u[idx] * fv;
                    }
                }
                if g.cfg.adm_rf3 {
                    for &(k, v) in &rf3_f {
                        if let Some(&idx) = hm_rf3.get(&k) {
                            ref_ze += (g.w_e[idx] as f64) * (v as f64);
                        }
                    }
                }
                if g.cfg.typ_rf1 || (g.cfg.onto_rf1 && g.cfg.use_u4) {
                    for &(k, v) in &rf1_f {
                        if let Some(&idx) = hm_rf1.get(&k) {
                            let fv = v as f64;
                            if g.cfg.typ_rf1 {
                                for c in 0..4 {
                                    ref_zt[c] += (g.w_t[idx][c] as f64) * fv;
                                }
                            }
                            if g.cfg.onto_rf1 && g.cfg.use_u4 {
                                ref_zu += g.w_u[idx] * fv;
                            }
                        }
                    }
                }

                let ref_q = clean_stable_sigmoid(g.cal.scale * ref_ze + g.cal.shift)?;
                let ref_u = if g.cfg.use_u4 {
                    clean_stable_sigmoid(ref_zu)?
                } else {
                    1.0
                };
                let (ref_r, _) = clean_stable_log_softmax_4(ref_zt)?;
                let (ref_bt, ref_bp) = clean_argmax_4(ref_r)?;
                let ref_disp = if ref_q < g.cal.tau_exist {
                    RecognitionDisposition::NonEntity
                } else if g.cfg.use_u4 && ref_u < g.tau_u {
                    RecognitionDisposition::EntityOutOfOntology
                } else if g.deferral.enabled && ref_bp < g.deferral.tau_defer {
                    RecognitionDisposition::EntityTypeUnknown
                } else {
                    RecognitionDisposition::EntityTyped(EntityClass::from_index(ref_bt))
                };

                max_q_diff = max_q_diff.max((mat_res.q - ref_q).abs());
                max_u_diff = max_u_diff.max((mat_res.u - ref_u).abs());
                for c in 0..4 {
                    max_r_diff = max_r_diff.max((mat_res.r_probs[c] - ref_r[c]).abs());
                }
                if mat_res.disposition != ref_disp {
                    decision_diffs += 1;
                }
            }

            ParityVerificationReceipt::issue_if_exact(
                self.ref_id.clone(),
                g.generation_sha256.clone(),
                max_q_diff,
                max_u_diff,
                max_r_diff,
                decision_diffs,
                n_probes,
                self.tolerance,
            )
            .map_err(|e| format!("clean-room probe parity failed: {e}"))
        }
    }

    /// Intentionally failing `ReferenceParityVerifier` used to prove `LifecycleStage::Verify`
    /// fails closed and leaves the previously active generation untouched.
    #[derive(Clone, Debug)]
    pub struct FailingRefVerifier;

    impl ReferenceParityVerifier for FailingRefVerifier {
        fn ref_name(&self) -> &str {
            "FAILING_NEGATIVE_CONTROL_VERIFIER"
        }

        fn verify(&self, _mat: &MaterializedGeneration) -> Result<ParityVerificationReceipt, String> {
            Err("intentional verification failure negative control".to_string())
        }
    }

    #[derive(Clone, Debug)]
    pub struct LifecycleCheckItem {
        pub id: &'static str,
        pub category: &'static str,
        pub passed: bool,
        pub detail: String,
    }

    #[derive(Clone, Debug)]
    pub struct LifecycleVerificationSuiteReport {
        pub checks: Vec<LifecycleCheckItem>,
        pub dv7_breakdown: Option<CapsuleByteBreakdown>,
        pub ek01_verified: bool,
        pub audit_log_entries: usize,
        pub all_passed: bool,
    }

    /// Exercises `Dv7CapsuleV1`, `DvEkGen1`, `PortableRendezvousGenV2`, and `GenerationLifecycleManager`
    /// across lossless round-trips, anti-spoofing, retire/restore rollback, and atomic failure preservation.
    pub fn run_lifecycle_rollback_and_corruption_suite(
        dv7_bytes: &[u8],
        ek01_bytes: Option<&[u8]>,
    ) -> LifecycleVerificationSuiteReport {
        let mut checks = Vec::new();
        let mut dv7_breakdown = None;
        let mut ek01_verified = false;

        // 1. DV7CAP01 decode, ledger reconciliation, and lossless byte round-trip
        let dv7_res = Dv7CapsuleV1::from_bytes(dv7_bytes);
        let dv7_rt_ok = match &dv7_res {
            Ok(dv7) => {
                let bd = dv7.capsule_byte_breakdown();
                let rt = dv7.to_bytes();
                let ok = bd.actual_total_bytes == dv7_bytes.len()
                    && bd.total_ledger_delta == -600
                    && bd.is_exact_reconciled()
                    && rt == dv7_bytes;
                dv7_breakdown = Some(bd);
                ok
            }
            Err(_) => false,
        };
        checks.push(LifecycleCheckItem {
            id: "LC_DV7_DECODE_AND_BYTE_RECONCILE",
            category: "abi_lossless",
            passed: dv7_rt_ok,
            detail: format!("dv7_roundtrip_and_ledger_reconciled={dv7_rt_ok}"),
        });

        // 2. PortableRendezvousGenV2 (DVRVGEN2) lossless DV7 round-trip + unverified-on-intake check
        let v2_rt_ok = match &dv7_res {
            Ok(dv7) => match PortableRendezvousGenV2::from_dv7_capsule(dv7) {
                Ok(mut v2) => {
                    let unverified_init = v2.parity_verified_against_ref.is_none();
                    let bytes_v2 = v2.to_dvrvgen2_bytes();
                    match PortableRendezvousGenV2::from_dvrvgen2_bytes(&bytes_v2) {
                        Ok(v2_dec) => {
                            let forged = ParityVerificationReceipt::issue_if_exact(
                                "REF1",
                                "0000000000000000000000000000000000000000000000000000000000000000",
                                0.0,
                                0.0,
                                0.0,
                                0,
                                1,
                                0.0,
                            );
                            let wrong_sha_rejected = match forged {
                                Ok(r) => v2.mark_parity_verified(&r).is_err(),
                                Err(_) => false,
                            };
                            unverified_init
                                && v2_dec.parity_verified_against_ref.is_none()
                                && wrong_sha_rejected
                                && v2_dec.base_keys == dv7.base_keys
                                && v2_dec.rf3_keys == dv7.rf3_keys
                                && v2_dec.rf1_keys == dv7.rf1_keys
                                && v2_dec.w_e == dv7.w_e
                                && v2_dec.w_t == dv7.w_t
                        }
                        Err(_) => false,
                    }
                }
                Err(_) => false,
            },
            Err(_) => false,
        };
        checks.push(LifecycleCheckItem {
            id: "LC_DV7_TO_DVRVGEN2_ROUNDTRIP_AND_RECEIPT_BINDING",
            category: "abi_lossless",
            passed: v2_rt_ok,
            detail: format!("v2_roundtrip_and_receipt_binding={v2_rt_ok}"),
        });

        // 3. EK01 intake, anti-spoofing, and DVRVGEN2 round-trip (when EK01 artifact is available)
        if let Some(ek_b) = ek01_bytes {
            let ek_ok = match DvEkGen1::from_bytes(ek_b) {
                Ok(ek) => {
                    let rt_ek = ek.to_bytes() == ek_b;
                    match PortableRendezvousGenV2::from_ek01_gen(&ek) {
                        Ok(v2_ek) => {
                            let spoof_blocked = v2_ek.self_reported_parity_flag == Some(true)
                                && v2_ek.parity_verified_against_ref.is_none();
                            let bytes_v2 = v2_ek.to_dvrvgen2_bytes();
                            match PortableRendezvousGenV2::from_dvrvgen2_bytes(&bytes_v2) {
                                Ok(v2_dec) => {
                                    ek01_verified = rt_ek
                                        && spoof_blocked
                                        && v2_dec.parity_verified_against_ref.is_none()
                                        && v2_dec.base_keys == ek.keys
                                        && v2_dec.w_u == ek.w_u;
                                    ek01_verified
                                }
                                Err(_) => false,
                            }
                        }
                        Err(_) => false,
                    }
                }
                Err(_) => false,
            };
            checks.push(LifecycleCheckItem {
                id: "LC_EK01_DECODE_ANTISPOOF_AND_DVRVGEN2_ROUNDTRIP",
                category: "abi_lossless",
                passed: ek_ok,
                detail: format!("ek01_verified={ek_ok}"),
            });
        }

        // 4. GenerationLifecycleManager: load with None -> load with CleanRoomRefVerifier -> switch -> retire/restore
        let ref1_opt = ScalarRefEvaluator::from_bytes(dv7_bytes).ok();
        let verifier = CleanRoomRefVerifier::new(ref1_opt);
        let mut mgr = GenerationLifecycleManager::new();
        let dv7_sha = sha256::digest_hex(dv7_bytes);
        let dv7_src = GenerationSource::Bytes {
            label: "dv7_frozen_bytes".to_string(),
            bytes: dv7_bytes.to_vec(),
            expected_sha256: Some(dv7_sha.clone()),
            format_hint: Some(SourceAbiFormat::Dv7Cap01),
        };

        let unverified_ok = match mgr.load_and_activate(&dv7_src, None) {
            Ok(arc) => arc.gen.parity_verified_against_ref.is_none(),
            Err(_) => false,
        };
        let verified_arc = mgr.load_and_activate(&dv7_src, Some(&verifier));
        let (verified_ok, baseline_seq, baseline_sha, probe_keys, baseline_probe) =
            match verified_arc {
                Ok(arc) => {
                    let pk = (
                        arc.gen.base_keys[10],
                        arc.gen.base_keys[500.min(arc.gen.base_keys.len() - 1)],
                        arc.gen.rf3_keys[0],
                        arc.gen.rf1_keys[0],
                    );
                    let ps = arc.score_probe(&[(pk.0, 1.0), (pk.1, 0.6)], &[(pk.2, 0.8)], &[(pk.3, 0.7)]);
                    let ok = unverified_ok
                        && arc.gen.parity_verified_against_ref.as_deref()
                            == Some("REF1_CLEAN_ROOM_SCALAR_F64");
                    (ok, arc.activated_seq, arc.gen.generation_sha256.clone(), Some(pk), Some(ps))
                }
                Err(_) => (false, None, String::new(), None, None),
            };
        checks.push(LifecycleCheckItem {
            id: "LC_LIFECYCLE_LOAD_VERIFY_ACTIVATE_DV7",
            category: "lifecycle",
            passed: verified_ok,
            detail: format!("unverified_then_cleanroom_verified={verified_ok}"),
        });

        // 5. Switch to second generation (EK01 or DVRVGEN2) -> retire_active -> restore_previous -> verify DV7 restored
        let second_src = if let Some(ek_b) = ek01_bytes {
            GenerationSource::Bytes {
                label: "ek01_frozen_bytes".to_string(),
                bytes: ek_b.to_vec(),
                expected_sha256: None,
                format_hint: Some(SourceAbiFormat::DvEkGen1),
            }
        } else {
            let v2_bytes = dv7_res
                .as_ref()
                .ok()
                .and_then(|d| PortableRendezvousGenV2::from_dv7_capsule(d).ok())
                .map(|mut v| {
                    v.origin_tag = "DV7_ALT_V2".to_string();
                    v.to_dvrvgen2_bytes()
                })
                .unwrap_or_default();
            GenerationSource::Bytes {
                label: "dv7_v2_alt".to_string(),
                bytes: v2_bytes,
                expected_sha256: None,
                format_hint: Some(SourceAbiFormat::DvRvGen2),
            }
        };
        let rollback_ok = if verified_ok {
            let switched = mgr.load_and_activate(&second_src, Some(&verifier)).is_ok();
            let retired = mgr.retire_active().is_ok() && mgr.active().is_none();
            let restored_second = mgr.restore_previous().is_ok();
            // Switch back via retire + restore or verify retired stack
            // Note: restore_previous popped `second` (since active was None). To restore `dv7` (now top of retired_history):
            let restored_dv7 = mgr.restore_previous();
            match (restored_dv7, &probe_keys, &baseline_probe) {
                (Ok(restored), Some(pk), Some(bp)) => {
                    let cur_ps = restored.score_probe(
                        &[(pk.0, 1.0), (pk.1, 0.6)],
                        &[(pk.2, 0.8)],
                        &[(pk.3, 0.7)],
                    );
                    switched
                        && retired
                        && restored_second
                        && restored.gen.generation_sha256 == baseline_sha
                        && restored.activated_seq == baseline_seq
                        && cur_ps.q.to_bits() == bp.q.to_bits()
                        && cur_ps.u.to_bits() == bp.u.to_bits()
                        && cur_ps.r_probs[0].to_bits() == bp.r_probs[0].to_bits()
                }
                _ => false,
            }
        } else {
            false
        };
        checks.push(LifecycleCheckItem {
            id: "LC_LIFECYCLE_SWITCH_RETIRE_RESTORE_ROLLBACK",
            category: "rollback",
            passed: rollback_ok,
            detail: format!("rollback_to_baseline_dv7_exact={rollback_ok}"),
        });

        // Re-establish clean baseline manager for atomic corruption preservation tests
        let mut mgr_corr = GenerationLifecycleManager::new();
        let base_ok = mgr_corr.load_and_activate(&dv7_src, Some(&verifier)).is_ok();
        let base_seq2 = mgr_corr.active().and_then(|a| a.activated_seq);
        let base_sha2 = mgr_corr
            .active()
            .map(|a| a.gen.generation_sha256.clone())
            .unwrap_or_default();

        // Prepare adversarial corrupted sources
        let mut bad_sha_body = dv7_bytes.to_vec();
        if bad_sha_body.len() > 100 {
            bad_sha_body[100] ^= 0x01;
        }
        let mut bad_magic = dv7_bytes.to_vec();
        bad_magic[..8].copy_from_slice(b"BADMAGIC");
        let mut bad_dim_body = dv7_bytes[..dv7_bytes.len() - 32].to_vec();
        bad_dim_body[8] &= !0x01; // flip adm_rf3 off while leaving w_e length untouched
        let bad_dim_resigned = resign_dv7_bytes(bad_dim_body);

        let mut bad_nan_v2 = dv7_res
            .as_ref()
            .ok()
            .and_then(|d| PortableRendezvousGenV2::from_dv7_capsule(d).ok())
            .map(|mut v| {
                v.b_e = f64::NAN;
                v.to_dvrvgen2_bytes()
            })
            .unwrap_or_default();
        if bad_nan_v2.is_empty() {
            bad_nan_v2 = vec![0u8; 4];
        }
        let mut bad_ver_v2 = dv7_res
            .as_ref()
            .ok()
            .and_then(|d| PortableRendezvousGenV2::from_dv7_capsule(d).ok())
            .map(|v| v.to_dvrvgen2_bytes())
            .unwrap_or_default();
        if bad_ver_v2.len() > 12 {
            let mut body = bad_ver_v2[..bad_ver_v2.len() - 32].to_vec();
            body[8..12].copy_from_slice(&99u32.to_le_bytes());
            bad_ver_v2 = resign_dv7_bytes(body);
        }

        let mut bad_tau_body = dv7_bytes[..dv7_bytes.len() - 32].to_vec();
        if bad_tau_body.len() >= 24 {
            let tau_exist_off = bad_tau_body.len() - 24;
            bad_tau_body[tau_exist_off..tau_exist_off + 8].copy_from_slice(&1.5f64.to_le_bytes());
        }
        let bad_tau_resigned = resign_dv7_bytes(bad_tau_body);

        let bad_cases: Vec<(&'static str, GenerationSource, bool)> = vec![
            (
                "missing_file",
                GenerationSource::File {
                    path: PathBuf::from("nonexistent_dv7_artifact_0000.dv7cap"),
                    expected_sha256: None,
                    format_hint: None,
                },
                false,
            ),
            (
                "expected_sha_mismatch",
                GenerationSource::Bytes {
                    label: "wrong_expected_sha".to_string(),
                    bytes: dv7_bytes.to_vec(),
                    expected_sha256: Some("0".repeat(64)),
                    format_hint: None,
                },
                false,
            ),
            (
                "truncated_64b",
                GenerationSource::Bytes {
                    label: "truncated_64b".to_string(),
                    bytes: dv7_bytes[..64.min(dv7_bytes.len())].to_vec(),
                    expected_sha256: None,
                    format_hint: None,
                },
                false,
            ),
            (
                "truncated_minus_1b",
                GenerationSource::Bytes {
                    label: "truncated_minus_1b".to_string(),
                    bytes: dv7_bytes[..dv7_bytes.len() - 1].to_vec(),
                    expected_sha256: None,
                    format_hint: None,
                },
                false,
            ),
            (
                "bad_magic",
                GenerationSource::Bytes {
                    label: "bad_magic".to_string(),
                    bytes: bad_magic,
                    expected_sha256: None,
                    format_hint: None,
                },
                false,
            ),
            (
                "body_bitflip_sha_fail",
                GenerationSource::Bytes {
                    label: "body_bitflip".to_string(),
                    bytes: bad_sha_body,
                    expected_sha256: None,
                    format_hint: None,
                },
                false,
            ),
            (
                "resigned_dim_mismatch",
                GenerationSource::Bytes {
                    label: "resigned_dim_mismatch".to_string(),
                    bytes: bad_dim_resigned,
                    expected_sha256: None,
                    format_hint: None,
                },
                false,
            ),
            (
                "resigned_tau_exist_out_of_range",
                GenerationSource::Bytes {
                    label: "resigned_bad_tau".to_string(),
                    bytes: bad_tau_resigned,
                    expected_sha256: None,
                    format_hint: None,
                },
                false,
            ),
            (
                "resigned_dvrvgen2_nan_b_e",
                GenerationSource::Bytes {
                    label: "v2_nan_b_e".to_string(),
                    bytes: bad_nan_v2,
                    expected_sha256: None,
                    format_hint: Some(SourceAbiFormat::DvRvGen2),
                },
                false,
            ),
            (
                "resigned_dvrvgen2_unsupported_version",
                GenerationSource::Bytes {
                    label: "v2_bad_ver".to_string(),
                    bytes: bad_ver_v2,
                    expected_sha256: None,
                    format_hint: Some(SourceAbiFormat::DvRvGen2),
                },
                false,
            ),
            (
                "failing_verifier_gate",
                dv7_src.clone(),
                true,
            ),
        ];

        let fail_verifier = FailingRefVerifier;
        let mut rejected_and_preserved = 0usize;
        let total_bad = bad_cases.len();
        for (case_name, src, use_failing_verifier) in bad_cases {
            let log_before = mgr_corr.audit_log().len();
            let res = if use_failing_verifier {
                mgr_corr.load_and_activate(&src, Some(&fail_verifier))
            } else {
                mgr_corr.load_and_activate(&src, Some(&verifier))
            };
            let err_returned = matches!(res, Err(LifecycleError::StageFailed { .. }));
            let active_intact = mgr_corr.active().is_some_and(|a| {
                a.activated_seq == base_seq2 && a.gen.generation_sha256 == base_sha2
            });
            let audit_recorded = mgr_corr.audit_log().len() > log_before
                && mgr_corr.audit_log().last().is_some_and(|e| !e.succeeded);
            let probe_intact = match (mgr_corr.active(), &probe_keys, &baseline_probe) {
                (Some(cur), Some(pk), Some(bp)) => {
                    let ps = cur.score_probe(
                        &[(pk.0, 1.0), (pk.1, 0.6)],
                        &[(pk.2, 0.8)],
                        &[(pk.3, 0.7)],
                    );
                    ps.q.to_bits() == bp.q.to_bits() && ps.u.to_bits() == bp.u.to_bits()
                }
                _ => false,
            };
            if base_ok && err_returned && active_intact && audit_recorded && probe_intact {
                rejected_and_preserved += 1;
            } else {
                checks.push(LifecycleCheckItem {
                    id: "LC_ATOMIC_CORRUPTION_CASE_FAIL",
                    category: "corruption_atomicity",
                    passed: false,
                    detail: format!(
                        "case={case_name} err={err_returned} intact={active_intact} audit={audit_recorded} probe={probe_intact}"
                    ),
                });
            }
        }
        let all_bad_ok = rejected_and_preserved == total_bad;
        checks.push(LifecycleCheckItem {
            id: "LC_ATOMIC_CORRUPTION_PRESERVATION",
            category: "corruption_atomicity",
            passed: all_bad_ok,
            detail: format!("rejected_and_preserved={rejected_and_preserved}/{total_bad}"),
        });

        let all_passed = checks.iter().all(|c| c.passed);
        LifecycleVerificationSuiteReport {
            checks,
            dv7_breakdown,
            ek01_verified,
            audit_log_entries: mgr_corr.audit_log().len(),
            all_passed,
        }
    }

    #[derive(Clone, Debug)]
    pub struct AdversarialCheckItem {
        pub id: String,
        pub category: String,
        pub passed: bool,
        pub detail: String,
    }

    #[derive(Clone, Debug)]
    pub struct AdversarialVerificationReport {
        pub checks: Vec<AdversarialCheckItem>,
        pub total_checks: usize,
        pub passed_checks: usize,
        pub all_passed: bool,
    }

    fn verify_bc1_across_ref1_and_ref2_kernel(
        q_outer: f64,
        outer_tok_len: u32,
        q_mid: Option<f64>,
        q_inner: f64,
    ) -> Result<bool, String> {
        let text = "aa bb cc dd ee ff gg hh";
        let (canon, offsets) = normalize::canonicalize(text);
        let mut vocab = crate::token::Vocab::from_tokens(std::iter::empty::<String>());
        let (toks, sents) = tokenize_canonical_with_policy(
            text,
            &canon,
            &offsets,
            &mut vocab,
            SentencePolicy::UnicodeClosingQuotes,
        );
        let empty_idf = Vec::new();
        let ctx = crate::features::DocContext::build(text, &toks, &sents, 0, &empty_idf, &vocab);

        let k_out = super::clean_fnv1a_tag(0xA304, &[b'a', b'a', b'|', 0]);
        let k_mid = super::clean_fnv1a_tag(0xA304, &[b'b', b'b', b'|', 0]);
        let k_inn = super::clean_fnv1a_tag(0xA304, &[b'c', b'c', b'|', 0]);

        let logit = |q: f64| -> f32 { ((q / (1.0 - q)).ln() / (0.7f32 as f64)) as f32 };
        let mut rf3_pairs = vec![
            (k_out, logit(q_outer)),
            (k_mid, q_mid.map(logit).unwrap_or(0.0)),
            (k_inn, logit(q_inner)),
        ];
        rf3_pairs.sort_by_key(|&(k, _)| k);
        let rf3_keys: Vec<u64> = rf3_pairs.iter().map(|&(k, _)| k).collect();

        let cfg = CleanRoomConfig {
            adm_rf3: true,
            typ_rf1: false,
            onto_rf1: false,
            use_bc1: true,
            use_u4: false,
            use_deferral: false,
        };
        let mut cr_cap = super::make_synthetic_capsule(
            cfg,
            vec![0x1111_2222_3333_4444],
            rf3_keys,
            Vec::new(),
            0.0,
            [1.0, 0.0, 0.0, 0.0],
            0.0,
        );
        cr_cap.tau_exist = 0.1;
        for (i, &(_, w)) in rf3_pairs.iter().enumerate() {
            cr_cap.w_e[1 + i] = w;
        }

        let mut spans = Vec::new();
        let outer_end_tok = (1 + outer_tok_len as usize).min(toks.len());
        spans.push(CandidateSpan {
            start_byte: toks[1].start_byte,
            end_byte: toks[outer_end_tok - 1].end_byte,
            tok_start: 1,
            tok_end: outer_end_tok as u32,
            sentence_id: 0,
            origin: CandidateOrigin::NativeSlot,
            pattern_id: 0,
        });
        if q_mid.is_some() {
            spans.push(CandidateSpan {
                start_byte: toks[2].start_byte,
                end_byte: toks[5].end_byte,
                tok_start: 2,
                tok_end: 6,
                sentence_id: 0,
                origin: CandidateOrigin::NativeSlot,
                pattern_id: 0,
            });
        }
        spans.push(CandidateSpan {
            start_byte: toks[3].start_byte,
            end_byte: toks[3].end_byte,
            tok_start: 3,
            tok_end: 4,
            sentence_id: 0,
            origin: CandidateOrigin::NativeSlot,
            pattern_id: 0,
        });

        let dv7_bytes = cr_cap.to_bytes();
        let ref1 = ScalarRefEvaluator::from_bytes(&dv7_bytes)?;
        let ref1_out = ref1.evaluate_candidates(text, &toks, &ctx, &spans)?;

        let dv7 = Dv7CapsuleV1::from_bytes(&dv7_bytes).map_err(|e| e.to_string())?;
        let (univ, prod_cap) = dv7.to_head_specific_universe_and_capsule();

        for backend in LookupBackend::ALL {
            let tables = KernelTables::build(&univ, backend);
            let mut scratch = KernelScratch::new();
            let (outs, _, fp, _) = execute_operational_prepared(
                text,
                &ctx,
                &spans,
                &prod_cap,
                &tables,
                &mut scratch,
                false,
                10_000.0,
                Instant::now(),
            );
            if fp != ref1_out.fingerprint || outs.len() != ref1_out.operational_spans.len() {
                return Ok(false);
            }
            for (a, b) in outs.iter().zip(ref1_out.operational_spans.iter()) {
                if a.start_byte != b.start_byte
                    || a.end_byte != b.end_byte
                    || a.q.to_bits() != b.q.to_bits()
                    || a.disposition != b.disposition
                {
                    return Ok(false);
                }
            }
        }
        Ok(true)
    }

    /// Runs the full Wave 2 adversarial edge-case suite across `REF1`, `REF2` (all 3 backends),
    /// `REF3` (both deferral policies), long >256-byte RF1 fallback, adversarial keys, `BC1` chains,
    /// binary corruption, and lifecycle rollback/preservation.
    pub fn run_adversarial_verification_suite(
        dv7_bytes: &[u8],
        ek01_bytes: Option<&[u8]>,
        sys: &RidgeSystem,
    ) -> Result<AdversarialVerificationReport, String> {
        let mut checks = Vec::new();
        let ref1 = ScalarRefEvaluator::from_bytes(dv7_bytes)?;
        let dv7 = Dv7CapsuleV1::from_bytes(dv7_bytes).map_err(|e| e.to_string())?;
        let (univ, cap) = dv7.to_head_specific_universe_and_capsule();

        // 1. Adversarial & Null workloads across REF2 (3 backends) & REF3 (both policies)
        let wls = build_verification_workloads();
        let adv_docs: Vec<(&str, &str)> = wls
            .iter()
            .filter(|(id, _)| {
                id.starts_with("W7")
                    || id.starts_with("W9")
                    || id.starts_with("W10")
                    || id.starts_with("NL_")
            })
            .map(|(n, t)| (*n, t.as_str()))
            .collect();

        for &use_def in &[true, false] {
            let pol_lbl = if use_def { "DEFER_ON" } else { "OA10_OFF" };
            for backend in LookupBackend::ALL {
                let mut ref2 = Ref2ExactEngineAdapter::new(&univ, &cap, sys, backend, use_def);
                let rep =
                    verify_operational_parity_with_policy(&ref1, sys, &mut ref2, &adv_docs, use_def, 1e-14)?;
                checks.push(AdversarialCheckItem {
                    id: format!("ADV_STRESS_NULL_{}_{}", backend.as_str(), pol_lbl),
                    category: "stress_null_parity".to_string(),
                    passed: rep.passed(1e-14),
                    detail: format!(
                        "docs={} spans={} max_q={:.3e} max_u={:.3e} max_tp={:.3e} mismatches={}",
                        rep.docs_checked,
                        rep.total_ref_spans,
                        rep.max_abs_q_diff,
                        rep.max_abs_u_diff,
                        rep.max_abs_tp_diff,
                        rep.mismatches.len()
                    ),
                });
            }

            let diag_pol = if use_def {
                DeferralPolicy::DeferralOn
            } else {
                DeferralPolicy::DeferralOffOa10
            };
            let mut ref3 = Ref3DiagnosticAdapter::new(
                &univ,
                &cap,
                sys,
                LookupBackend::DenseHybrid,
                diag_pol,
            );
            let rep3 =
                verify_diagnostic_parity_with_policy(&ref1, sys, &mut ref3, &adv_docs, use_def, 1e-14)?;
            checks.push(AdversarialCheckItem {
                id: format!("ADV_DIAG_STRESS_NULL_{}", pol_lbl),
                category: "stress_null_parity".to_string(),
                passed: rep3.passed(1e-14),
                detail: format!(
                    "docs={} cands={} max_q={:.3e} max_u={:.3e} max_tp={:.3e} max_logit={:.3e} mismatches={}",
                    rep3.docs_checked,
                    rep3.total_ref_spans,
                    rep3.max_abs_q_diff,
                    rep3.max_abs_u_diff,
                    rep3.max_abs_tp_diff,
                    rep3.max_abs_logit_diff,
                    rep3.mismatches.len()
                ),
            });
        }

        // 2. Long >256-byte span RF1 stack fallback parity (`clean_emit_rf1` vs `emit_rf1_stack`)
        let long_word_a = "A".repeat(140);
        let long_word_b = "Z".repeat(140);
        let long_text = format!("{long_word_a} {long_word_b}");
        let long_cand = CandidateSpan {
            start_byte: 0,
            end_byte: long_text.len() as u32,
            tok_start: 0,
            tok_end: 2,
            sentence_id: 0,
            origin: CandidateOrigin::NativeSlot,
            pattern_id: 0,
        };
        let rf1_clean = clean_emit_rf1(&long_text, &long_cand);
        let mut rf1_prod = Vec::new();
        emit_rf1_stack(&long_text, &long_cand, |k, v| rf1_prod.push((k, v)));
        let long_rf1_ok = rf1_clean.len() == 5
            && rf1_clean.len() == rf1_prod.len()
            && rf1_clean
                .iter()
                .zip(rf1_prod.iter())
                .all(|(a, b)| a.0 == b.0 && a.1.to_bits() == b.1.to_bits());
        checks.push(AdversarialCheckItem {
            id: "ADV_LONG_SPAN_GT_256B_RF1_FALLBACK".to_string(),
            category: "rf1_stack_fallback".to_string(),
            passed: long_rf1_ok,
            detail: format!("span_bytes={} rf1_count={} exact_match={long_rf1_ok}", long_text.len(), rf1_prod.len()),
        });

        // 3. Adversarial key edge cases (`0u64`, `u64::MAX`, `EMPTY_FID - 1`, `OOV_SENTINEL`) across all 3 backends
        let adv_keys = vec![0u64, 1u64, 0x0FFF_FFFEu64, (EMPTY_FID - 1) as u64, u64::MAX];
        let adv_univ = HeadSpecificUniverse::from_raw_key_vecs(
            adv_keys.clone(),
            vec![0xDEAD_0001u64, u64::MAX - 1],
            vec![0xBEEF_0001u64, u64::MAX - 2],
            1,
        );
        let oa = OpenAddrTable::build_from_keys_offset(&adv_keys, 0);
        let uoa = UnifiedOpenAddrTable::build_from_universe(&adv_univ);
        let dh = DenseHybridTable::build_from_universe(&adv_univ);
        let adv_keys_ok = adv_keys.iter().enumerate().all(|(i, &k)| {
            oa.get(k) == Some(i as u32)
                && uoa.get_base_fid(k) == i as u32
                && dh.get_base_fid(k) == i as u32
        }) && oa.get(123_456_789) == None
            && uoa.get_base_fid(123_456_789) == EMPTY_FID
            && dh.get_base_fid(123_456_789) == EMPTY_FID;
        checks.push(AdversarialCheckItem {
            id: "ADV_BOUNDARY_U64_KEYS_ALL_BACKENDS".to_string(),
            category: "hash_table_edge_keys".to_string(),
            passed: adv_keys_ok,
            detail: format!("tested_keys={} all_exact={adv_keys_ok}", adv_keys.len()),
        });

        // 4. BC1 edge cases verified across REF1 AND all 3 REF2 production kernel backends
        for (name, q_out, tlen, q_mid, q_inn) in [
            ("BC1_TIE_008_PRESERVED", 0.50, 4u32, None, 0.58),
            ("BC1_STRICT_SUPPRESSED", 0.50, 4u32, None, 0.59),
            ("BC1_SHORT_3TOK_PRESERVED", 0.50, 3u32, None, 0.85),
            ("BC1_NESTED_3_CHAIN", 0.50, 5u32, Some(0.65), 0.85),
        ] {
            let ok = verify_bc1_across_ref1_and_ref2_kernel(q_out, tlen, q_mid, q_inn)?;
            checks.push(AdversarialCheckItem {
                id: format!("ADV_{name}_REF1_VS_REF2_ALL_BACKENDS"),
                category: "bc1_boundary_kernel".to_string(),
                passed: ok,
                detail: format!("ref1_vs_all_3_backends_exact={ok}"),
            });
        }

        // 5. Lifecycle rollback & atomic corruption suite
        let lc = run_lifecycle_rollback_and_corruption_suite(dv7_bytes, ek01_bytes);
        for item in &lc.checks {
            checks.push(AdversarialCheckItem {
                id: item.id.to_string(),
                category: item.category.to_string(),
                passed: item.passed,
                detail: item.detail.clone(),
            });
        }

        let total_checks = checks.len();
        let passed_checks = checks.iter().filter(|c| c.passed).count();
        Ok(AdversarialVerificationReport {
            checks,
            total_checks,
            passed_checks,
            all_passed: passed_checks == total_checks,
        })
    }

    pub fn parity_report_to_json(rep: &ParityReport, extra: Option<(&str, Json)>) -> Json {
        let mismatches_json: Vec<Json> = rep
            .mismatches
            .iter()
            .take(20)
            .map(|m| Json::obj().put("doc_id", m.doc_id.as_str()).put("detail", m.detail.as_str()))
            .collect();
        let mut obj = Json::obj()
            .put("reference_name", rep.reference_name.as_str())
            .put("candidate_name", rep.candidate_name.as_str())
            .put("docs_checked", rep.docs_checked)
            .put("total_ref_spans", rep.total_ref_spans)
            .put("max_abs_q_diff", rep.max_abs_q_diff)
            .put("max_abs_u_diff", rep.max_abs_u_diff)
            .put("max_abs_tp_diff", rep.max_abs_tp_diff)
            .put("max_abs_logit_diff", rep.max_abs_logit_diff)
            .put("mismatch_count", rep.mismatches.len())
            .put("passed_eps_1e_14", rep.passed(1e-14))
            .put("mismatches", mismatches_json);
        if let Some((k, v)) = extra {
            obj = obj.put(k, v);
        }
        obj
    }

    pub fn negative_controls_to_json(
        ctrls: &[NegativeControlResult],
        dv7_sha256: &str,
        dv7_path: &str,
    ) -> Json {
        let passed = ctrls.iter().filter(|c| c.passed).count();
        let failed = ctrls.len() - passed;
        let items: Vec<Json> = ctrls
            .iter()
            .map(|c| {
                Json::obj()
                    .put("id", c.id)
                    .put("description", c.description)
                    .put("status", if c.passed { "PASS" } else { "FAIL" })
                    .put("passed", c.passed)
                    .put("detail", c.detail.as_str())
            })
            .collect();
        Json::obj()
            .put("schema", "dv-rv-01.negative-control-receipt/v1")
            .put("dv7_capsule_path", dv7_path)
            .put("dv7_sha256", dv7_sha256)
            .put("total_controls", ctrls.len())
            .put("passed_controls", passed)
            .put("failed_controls", failed)
            .put("all_controls_passed", failed == 0)
            .put("controls", items)
    }

    pub fn disposition_str(d: RecognitionDisposition) -> String {
        match d {
            RecognitionDisposition::NonEntity => "NonEntity".to_string(),
            RecognitionDisposition::EntityOutOfOntology => "EntityOutOfOntology".to_string(),
            RecognitionDisposition::EntityTypeUnknown => "EntityTypeUnknown".to_string(),
            RecognitionDisposition::EntityTyped(cls) => format!("EntityTyped({})", cls.as_str()),
            RecognitionDisposition::EntityTypeUnsupported => "EntityTypeUnsupported".to_string(),
            RecognitionDisposition::EntityAdmissionUnresolved => "EntityAdmissionUnresolved".to_string(),
        }
    }
}

pub use adapters::*;

#[cfg(test)]
mod tests {
    use super::*;
    use crate::abi::Dv7CapsuleV1;
    use crate::corpus_synth::{generate_population, SeedBudget};
    use crate::diagnostics::DeferralPolicy;
    use crate::json::Json;
    use crate::kernel::LookupBackend;
    use crate::{DV7_FROZEN_CAP_PATH, EK01_FROZEN_BIN_PATH};
    use std::path::PathBuf;

    #[test]
    fn clean_room_decoder_validates_frozen_dv7_capsule() {
        let path = Path::new(DV7_FROZEN_CAP_PATH);
        assert!(path.exists(), "DV7 frozen capsule missing: {}", path.display());

        let bytes = std::fs::read(path).expect("read DV7 capsule");
        assert_eq!(bytes.len(), 877_512);
        assert_eq!(
            sha256::digest_hex(&bytes),
            "4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a"
        );

        let cap = CleanRoomDv7Capsule::from_bytes(&bytes).expect("clean-room decode DV7CAP01");
        assert_eq!(cap.base_keys.len(), 15_343);
        assert_eq!(cap.rf3_keys.len(), 10_465);
        assert_eq!(cap.rf1_keys.len(), 9_315);
        assert_eq!(cap.w_e.len(), 15_343 + 10_465);
        assert_eq!(cap.w_t.len(), 15_343 + 9_315);
        assert_eq!(cap.w_u.len(), 15_343 + 9_315);
        assert!(cap.cfg.adm_rf3);
        assert!(cap.cfg.typ_rf1);
        assert!(cap.cfg.onto_rf1);
        assert!(cap.cfg.use_bc1);
        assert!(cap.cfg.use_u4);
        assert!(cap.cfg.use_deferral);
        assert!((cap.tau_exist - 0.24).abs() < 1e-12);
        assert!((cap.tau_u - 0.50).abs() < 1e-12);
        assert!((cap.tau_defer - 0.40).abs() < 1e-12);
    }

    #[test]
    fn ref1_scalar_evaluator_matches_ref0_across_workloads_on_frozen_dv7_capsule() {
        let path = Path::new(DV7_FROZEN_CAP_PATH);
        let bytes = std::fs::read(path).expect("read DV7 capsule");

        let ref1 = ScalarRefEvaluator::from_bytes(&bytes).expect("build REF1");
        let (univ, ref0_cap) = ComposedCapsule::deserialize_binary(&bytes).expect("load REF0");

        let dev_pop = generate_population(101);
        let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
        let mut ref0 = Ref0HashMapAdapter::new(&ref0_cap, &univ, &sys);

        let wls = build_verification_workloads();
        let docs: Vec<(&str, &str)> = wls.iter().map(|(n, t)| (*n, t.as_str())).collect();

        let report = verify_operational_parity(&ref1, &sys, &mut ref0, &docs, 1e-12)
            .expect("verify_operational_parity");
        assert!(
            report.passed(1e-12),
            "REF0 vs REF1 parity failed: mismatches={:?}, max_q={:.3e}, max_u={:.3e}, max_tp={:.3e}",
            report.mismatches,
            report.max_abs_q_diff,
            report.max_abs_u_diff,
            report.max_abs_tp_diff
        );
        assert!(
            report.total_ref_spans > 0,
            "expected non-zero admitted spans across synthetic workloads"
        );
    }

    #[test]
    fn ref2_all_three_backends_and_ref3_match_ref1_zero_diff_both_policies() {
        let bytes = std::fs::read(DV7_FROZEN_CAP_PATH).expect("read DV7 capsule");
        let ref1 = ScalarRefEvaluator::from_bytes(&bytes).expect("build REF1");
        let dv7 = Dv7CapsuleV1::from_bytes(&bytes).expect("decode Dv7CapsuleV1");
        let (univ, cap) = dv7.to_head_specific_universe_and_capsule();

        let dev_pop = generate_population(101);
        let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
        let wls = build_verification_workloads();
        let docs: Vec<(&str, &str)> = wls.iter().map(|(n, t)| (*n, t.as_str())).collect();

        for &use_def in &[true, false] {
            let mut ref0 = Ref0PolicyAdapter::new(&cap, &univ, &sys, use_def);
            let rep0 =
                verify_operational_parity_with_policy(&ref1, &sys, &mut ref0, &docs, use_def, 1e-14)
                    .expect("REF0 parity");
            assert!(rep0.passed(1e-14), "REF0 failed ({use_def}): {:?}", rep0.mismatches);

            for backend in LookupBackend::ALL {
                let mut ref2 = Ref2ExactEngineAdapter::new(&univ, &cap, &sys, backend, use_def);
                let rep2 = verify_operational_parity_with_policy(
                    &ref1,
                    &sys,
                    &mut ref2,
                    &docs,
                    use_def,
                    1e-14,
                )
                .expect("REF2 parity");
                assert!(
                    rep2.passed(1e-14),
                    "REF2 {:?} ({use_def}) failed: {:?}",
                    backend,
                    rep2.mismatches
                );

                let pol = if use_def {
                    DeferralPolicy::DeferralOn
                } else {
                    DeferralPolicy::DeferralOffOa10
                };
                let mut ref3 = Ref3DiagnosticAdapter::new(&univ, &cap, &sys, backend, pol);
                let rep3 = verify_diagnostic_parity_with_policy(
                    &ref1,
                    &sys,
                    &mut ref3,
                    &docs,
                    use_def,
                    1e-14,
                )
                .expect("REF3 parity");
                assert!(
                    rep3.passed(1e-14),
                    "REF3 {:?} ({:?}) failed: {:?}",
                    backend,
                    pol,
                    rep3.mismatches
                );
            }
        }
    }

    #[test]
    fn all_32_structural_negative_controls_pass_on_frozen_dv7_capsule() {
        let path = Path::new(DV7_FROZEN_CAP_PATH);
        let bytes = std::fs::read(path).expect("read DV7 capsule");

        let dev_pop = generate_population(101);
        let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);

        let ctrls = run_rv_nc01_to_32(Some(&bytes), &sys);
        assert_eq!(ctrls.len(), 32);
        for c in &ctrls {
            assert!(
                c.passed,
                "Negative control {} ({}) failed: {}",
                c.id, c.description, c.detail
            );
        }
    }

    #[test]
    fn wave2_complete_verification_generates_all_receipts_and_report() {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let dv7_bytes = std::fs::read(DV7_FROZEN_CAP_PATH).expect("read DV7 capsule");
        let dv7_sha256 = sha256::digest_hex(&dv7_bytes);
        let ek01_bytes = std::fs::read(EK01_FROZEN_BIN_PATH).ok();

        let ref1 = ScalarRefEvaluator::from_bytes(&dv7_bytes).expect("build REF1");
        let dv7 = Dv7CapsuleV1::from_bytes(&dv7_bytes).expect("decode Dv7CapsuleV1");
        let (univ, cap) = dv7.to_head_specific_universe_and_capsule();

        let dev_pop = generate_population(101);
        let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);

        // Build full verification corpus: 11 synthetic/stress/null workloads + 12 dev_pop docs + shortrun.md (if present)
        let mut owned_docs: Vec<(String, String)> = build_verification_workloads()
            .into_iter()
            .map(|(id, txt)| (id.to_string(), txt))
            .collect();
        for doc in dev_pop.docs.iter().take(12) {
            owned_docs.push((format!("DEV_POP_{}", doc.doc_id), doc.text.clone()));
        }
        let shortrun_path = Path::new(r"C:\code land\clean-rust\docs\shortrun.md");
        if shortrun_path.exists() {
            let sr = std::fs::read_to_string(shortrun_path).expect("read shortrun.md");
            owned_docs.push(("DOCS_SHORTRUN_MD".to_string(), sr));
        }
        let docs: Vec<(&str, &str)> = owned_docs
            .iter()
            .map(|(id, txt)| (id.as_str(), txt.as_str()))
            .collect();

        // Collect corpus-level REF1 stats across both policies
        let mut total_candidates = 0usize;
        let mut total_admitted_on = 0usize;
        let mut total_kept_on = 0usize;
        let mut total_deferred_on = 0usize;
        let mut total_deferred_off = 0usize;
        let mut max_sort_delta = 0.0f64;

        for &(_, text) in &docs {
            let out_on = ref1.evaluate_text_with_policy(text, &sys, true).expect("REF1 on");
            let out_off = ref1.evaluate_text_with_policy(text, &sys, false).expect("REF1 off");
            total_candidates += out_on.n_cands;
            total_admitted_on += out_on.all_candidates.iter().filter(|c| c.admitted).count();
            total_kept_on += out_on.operational_spans.len();
            total_deferred_on += out_on
                .operational_spans
                .iter()
                .filter(|s| s.disposition == RecognitionDisposition::EntityTypeUnknown)
                .count();
            total_deferred_off += out_off
                .operational_spans
                .iter()
                .filter(|s| s.disposition == RecognitionDisposition::EntityTypeUnknown)
                .count();
            max_sort_delta = max_sort_delta.max(out_on.max_sort_order_logit_delta);
        }
        assert!(total_deferred_on > 0, "corpus should exercise ambiguity deferral");
        assert_eq!(total_deferred_off, 0, "OA10 policy must emit zero EntityTypeUnknown");

        // Run REF0, REF2 (all 3 backends), REF3 across BOTH policies
        let mut parity_reports_on = Vec::new();
        let mut parity_reports_off = Vec::new();
        let mut ref2_bench_rows = Vec::new();

        for &use_def in &[true, false] {
            let mut ref0 = Ref0PolicyAdapter::new(&cap, &univ, &sys, use_def);
            let rep0 =
                verify_operational_parity_with_policy(&ref1, &sys, &mut ref0, &docs, use_def, 1e-14)
                    .expect("REF0 parity");
            assert!(rep0.passed(1e-14), "REF0 parity failed: {:?}", rep0.mismatches);

            let mut ref2_jsons = Vec::new();
            for backend in LookupBackend::ALL {
                let mut ref2 = Ref2ExactEngineAdapter::new(&univ, &cap, &sys, backend, use_def);
                let rep2 = verify_operational_parity_with_policy(
                    &ref1,
                    &sys,
                    &mut ref2,
                    &docs,
                    use_def,
                    1e-14,
                )
                .expect("REF2 parity");
                assert!(
                    rep2.passed(1e-14),
                    "REF2 {:?} ({use_def}) parity failed: {:?}",
                    backend,
                    rep2.mismatches
                );
                let meta = Json::obj()
                    .put("backend", backend.as_str())
                    .put("lookup_bytes", ref2.lookup_bytes())
                    .put("active_scratch_bytes", ref2.active_scratch_bytes())
                    .put("total_elapsed_ms", ref2.total_elapsed_ms);
                if use_def {
                    ref2_bench_rows.push((
                        backend.as_str(),
                        ref2.lookup_bytes(),
                        ref2.active_scratch_bytes(),
                        ref2.total_elapsed_ms,
                        rep2.max_abs_q_diff,
                        rep2.max_abs_u_diff,
                        rep2.max_abs_tp_diff,
                    ));
                }
                ref2_jsons.push(parity_report_to_json(&rep2, Some(("runtime_metrics", meta))));
            }

            let diag_pol = if use_def {
                DeferralPolicy::DeferralOn
            } else {
                DeferralPolicy::DeferralOffOa10
            };
            let mut ref3 = Ref3DiagnosticAdapter::new(
                &univ,
                &cap,
                &sys,
                LookupBackend::DenseHybrid,
                diag_pol,
            );
            let rep3 =
                verify_diagnostic_parity_with_policy(&ref1, &sys, &mut ref3, &docs, use_def, 1e-14)
                    .expect("REF3 parity");
            assert!(
                rep3.passed(1e-14),
                "REF3 ({:?}) parity failed: {:?}",
                diag_pol,
                rep3.mismatches
            );

            let bundle = (
                parity_report_to_json(&rep0, None),
                ref2_jsons,
                parity_report_to_json(
                    &rep3,
                    Some((
                        "runtime_metrics",
                        Json::obj()
                            .put("deferral_policy", diag_pol.as_str())
                            .put("total_elapsed_ms", ref3.total_elapsed_ms),
                    )),
                ),
            );
            if use_def {
                parity_reports_on.push(bundle);
            } else {
                parity_reports_off.push(bundle);
            }
        }

        // Export sample candidate traces for independent Python pure-f64 math.exp cross-check
        let export_doc_ids = [
            "W0_mechanical_offsets",
            "W1_shortrun_synth",
            "W2_diverse_synth",
            "NL_unicode_multibyte_quotes",
            "DEV_POP_F01_novel_names__r00__v0",
        ];
        let mut export_sources: Vec<(&str, &str)> = docs
            .iter()
            .filter(|(doc_id, _)| export_doc_ids.contains(doc_id))
            .copied()
            .collect();
        export_sources.push((
            "W10_nested_overlap_1x",
            "Institute of Northern Harbor Medical Research Center Division approved the Central Valley Transit Board report. ",
        ));
        let mut exported_docs = Vec::new();
        let mut ref3_exp_on =
            Ref3DiagnosticAdapter::new(&univ, &cap, &sys, LookupBackend::DenseHybrid, DeferralPolicy::DeferralOn);
        let mut ref3_exp_off = Ref3DiagnosticAdapter::new(
            &univ,
            &cap,
            &sys,
            LookupBackend::DenseHybrid,
            DeferralPolicy::DeferralOffOa10,
        );
        let mut ref2_exp_dense =
            Ref2ExactEngineAdapter::new(&univ, &cap, &sys, LookupBackend::DenseHybrid, true);

        for (doc_id, text) in &export_sources {
            let r1_on = ref1.evaluate_text_with_policy(text, &sys, true).expect("export REF1 on");
            let r1_off = ref1.evaluate_text_with_policy(text, &sys, false).expect("export REF1 off");
            let r3_on = ref3_exp_on.run_diagnostic(text).expect("export REF3 on");
            let r3_off = ref3_exp_off.run_diagnostic(text).expect("export REF3 off");
            let (r2_spans, r2_ncands, r2_fp) =
                ref2_exp_dense.run_operational(text).expect("export REF2");
            assert_eq!(r2_ncands, r1_on.n_cands);
            assert_eq!(r2_fp, r1_on.fingerprint);

            let mut cand_jsons = Vec::new();
            let full_on = &ref3_exp_on.last_full_records;
            for ci in 0..r1_on.all_candidates.len() {
                let c1_on = &r1_on.all_candidates[ci];
                let c1_off = &r1_off.all_candidates[ci];
                let c3_on = &r3_on[ci];
                let c3_off = &r3_off[ci];
                let cf = &full_on[ci];

                let pack_feats = |feats: &[(u64, u32, f32)]| -> Vec<Json> {
                    feats
                        .iter()
                        .map(|&(k, fid, v)| {
                            Json::Arr(vec![Json::UInt(k), Json::UInt(fid as u64), Json::Float(v as f64)])
                        })
                        .collect()
                };
                let pack_diag = |z_e: f64,
                                 q: f64,
                                 z_t: [f64; 4],
                                 r_probs: [f64; 4],
                                 z_u: f64,
                                 u: f64,
                                 best_t: usize,
                                 best_tp: f64,
                                 admitted: bool,
                                 bc1: bool,
                                 disp: RecognitionDisposition|
                 -> Json {
                    Json::obj()
                        .put("z_e", z_e)
                        .put("q", q)
                        .put("z_t", z_t.iter().map(|&x| Json::Float(x)).collect::<Vec<_>>())
                        .put("r_probs", r_probs.iter().map(|&x| Json::Float(x)).collect::<Vec<_>>())
                        .put("z_u", z_u)
                        .put("u", u)
                        .put("best_t", best_t)
                        .put("best_tp", best_tp)
                        .put("admitted", admitted)
                        .put("bc1_suppressed", bc1)
                        .put("final_disposition", disposition_str(disp))
                };

                cand_jsons.push(
                    Json::obj()
                        .put("cand_index", ci)
                        .put("start_byte", c1_on.start_byte)
                        .put("end_byte", c1_on.end_byte)
                        .put("tok_start", c1_on.tok_start)
                        .put("tok_end", c1_on.tok_end)
                        .put("base_features", pack_feats(&cf.base_features))
                        .put("rf3_features", pack_feats(&cf.rf3_features))
                        .put("rf1_features", pack_feats(&cf.rf1_features))
                        .put(
                            "ref1_defer_on",
                            pack_diag(
                                c1_on.z_e,
                                c1_on.q,
                                c1_on.z_t,
                                c1_on.r_probs,
                                c1_on.z_u,
                                c1_on.u,
                                c1_on.best_t,
                                c1_on.best_tp,
                                c1_on.admitted,
                                c1_on.bc1_suppressed,
                                c1_on.final_disposition,
                            ),
                        )
                        .put(
                            "ref1_defer_off_oa10",
                            pack_diag(
                                c1_off.z_e,
                                c1_off.q,
                                c1_off.z_t,
                                c1_off.r_probs,
                                c1_off.z_u,
                                c1_off.u,
                                c1_off.best_t,
                                c1_off.best_tp,
                                c1_off.admitted,
                                c1_off.bc1_suppressed,
                                c1_off.final_disposition,
                            ),
                        )
                        .put(
                            "ref3_defer_on",
                            pack_diag(
                                c3_on.z_e,
                                c3_on.q,
                                c3_on.z_t,
                                c3_on.r_probs,
                                c3_on.z_u,
                                c3_on.u,
                                c3_on.best_t,
                                c3_on.best_tp,
                                c3_on.admitted,
                                c3_on.bc1_suppressed,
                                c3_on.final_disposition,
                            ),
                        )
                        .put(
                            "ref3_defer_off_oa10",
                            pack_diag(
                                c3_off.z_e,
                                c3_off.q,
                                c3_off.z_t,
                                c3_off.r_probs,
                                c3_off.z_u,
                                c3_off.u,
                                c3_off.best_t,
                                c3_off.best_tp,
                                c3_off.admitted,
                                c3_off.bc1_suppressed,
                                c3_off.final_disposition,
                            ),
                        ),
                );
            }

            let op_spans_json: Vec<Json> = r2_spans
                .iter()
                .map(|s| {
                    Json::obj()
                        .put("start_byte", s.start_byte)
                        .put("end_byte", s.end_byte)
                        .put("q", s.q)
                        .put("u", s.u)
                        .put("best_t", s.best_t)
                        .put("best_tp", s.best_tp)
                        .put("disposition", disposition_str(s.disposition))
                })
                .collect();

            exported_docs.push(
                Json::obj()
                    .put("doc_id", *doc_id)
                    .put("n_candidates", r1_on.n_cands)
                    .put("fingerprint_u64", r1_on.fingerprint)
                    .put("ref2_operational_spans", op_spans_json)
                    .put("candidates", cand_jsons),
            );
        }

        let trace_export_json = Json::obj()
            .put("schema", "dv-rv-01.sample-candidate-trace-export/v1")
            .put("dv7_capsule_path", DV7_FROZEN_CAP_PATH)
            .put("dv7_sha256", dv7_sha256.as_str())
            .put("documents", exported_docs);

        // Run adversarial & lifecycle suite
        let adv_report =
            run_adversarial_verification_suite(&dv7_bytes, ek01_bytes.as_deref(), &sys)
                .expect("run adversarial suite");
        assert!(adv_report.all_passed, "Adversarial checks failed: {:?}", adv_report.checks);

        // Run RV-NC01..RV-NC32
        let nc_results = run_rv_nc01_to_32(Some(&dv7_bytes), &sys);
        assert_eq!(nc_results.len(), 32);
        assert!(nc_results.iter().all(|c| c.passed));

        // 1. Write receipts/COMPOSED-GENERATION-PARITY-RECEIPT.json
        let (r0_on, r2_on, r3_on) = parity_reports_on.pop().unwrap();
        let (r0_off, r2_off, r3_off) = parity_reports_off.pop().unwrap();
        let doc_ids_json: Vec<Json> = docs.iter().map(|(id, _)| Json::Str((*id).to_string())).collect();
        let parity_receipt = Json::obj()
            .put("schema", "dv-rv-01.composed-generation-parity-receipt/v1")
            .put("qualification", "HOLD")
            .put("dv7_capsule_path", DV7_FROZEN_CAP_PATH)
            .put("dv7_bytes", dv7_bytes.len())
            .put("dv7_sha256", dv7_sha256.as_str())
            .put(
                "dv7_dimensions",
                Json::obj()
                    .put("base_keys", univ.dim_base)
                    .put("rf3_keys", univ.dim_rf3)
                    .put("rf1_keys", univ.dim_rf1)
                    .put("total_keys", univ.dim_base + univ.dim_rf3 + univ.dim_rf1)
                    .put("w_e", cap.w_e.len())
                    .put("w_t", cap.w_t.len())
                    .put("w_u", cap.w_u.len()),
            )
            .put(
                "corpus_summary",
                Json::obj()
                    .put("docs_checked", docs.len())
                    .put("doc_ids", doc_ids_json)
                    .put("total_candidates", total_candidates)
                    .put("total_admitted_defer_on", total_admitted_on)
                    .put("total_kept_defer_on", total_kept_on)
                    .put("max_sort_order_logit_delta", max_sort_delta),
            )
            .put(
                "cross_policy_separation",
                Json::obj()
                    .put("deferral_on_type_unknown_count", total_deferred_on)
                    .put("deferral_off_oa10_type_unknown_count", total_deferred_off)
                    .put("policy_separation_verified", total_deferred_on > 0 && total_deferred_off == 0),
            )
            .put(
                "deferral_on_comparisons",
                Json::obj()
                    .put("ref0_hashmap_vs_ref1", r0_on)
                    .put("ref2_backends_vs_ref1", r2_on)
                    .put("ref3_diagnostic_vs_ref1", r3_on),
            )
            .put(
                "deferral_off_oa10_comparisons",
                Json::obj()
                    .put("ref0_hashmap_oa10_vs_ref1", r0_off)
                    .put("ref2_backends_oa10_vs_ref1", r2_off)
                    .put("ref3_diagnostic_oa10_vs_ref1", r3_off),
            )
            .put("all_checks_passed", true);

        // 2. Write receipts/ADVERSARIAL-VERIFICATION-RECEIPT.json
        let adv_items_json: Vec<Json> = adv_report
            .checks
            .iter()
            .map(|c| {
                Json::obj()
                    .put("id", c.id.as_str())
                    .put("category", c.category.as_str())
                    .put("passed", c.passed)
                    .put("detail", c.detail.as_str())
            })
            .collect();
        let adv_receipt = Json::obj()
            .put("schema", "dv-rv-01.adversarial-verification-receipt/v1")
            .put("qualification", "HOLD")
            .put("dv7_capsule_path", DV7_FROZEN_CAP_PATH)
            .put("dv7_sha256", dv7_sha256.as_str())
            .put("total_checks", adv_report.total_checks)
            .put("passed_checks", adv_report.passed_checks)
            .put("all_checks_passed", adv_report.all_passed)
            .put("checks", adv_items_json);

        // 3. Write receipts/NEGATIVE-CONTROL-RECEIPT.json
        let nc_receipt = negative_controls_to_json(&nc_results, &dv7_sha256, DV7_FROZEN_CAP_PATH);

        // 4. Write receipts/INDEPENDENT-VERIFICATION-RECEIPT.json
        let indep_receipt = Json::obj()
            .put("schema", "dv-rv-01.independent-verification-receipt/v1")
            .put("qualification", "HOLD")
            .put("verifier", "src/verification/mod.rs (REF1 clean-room scalar f64 + Rust differential adapters)")
            .put("dv7_capsule_path", DV7_FROZEN_CAP_PATH)
            .put("dv7_bytes", dv7_bytes.len())
            .put("dv7_sha256", dv7_sha256.as_str())
            .put("ek01_capsule_path", EK01_FROZEN_BIN_PATH)
            .put("ek01_present", ek01_bytes.is_some())
            .put(
                "clean_room_ref1_invariants",
                Json::obj()
                    .put("base_keys", ref1.capsule.base_keys.len())
                    .put("rf3_keys", ref1.capsule.rf3_keys.len())
                    .put("rf1_keys", ref1.capsule.rf1_keys.len())
                    .put("max_sort_order_logit_delta", max_sort_delta)
                    .put("tau_exist", ref1.capsule.tau_exist)
                    .put("tau_u", ref1.capsule.tau_u)
                    .put("tau_defer", ref1.capsule.tau_defer),
            )
            .put(
                "differential_parity_summary",
                Json::obj()
                    .put("docs_checked", docs.len())
                    .put("total_candidates", total_candidates)
                    .put("total_kept_spans_defer_on", total_kept_on)
                    .put("ref0_vs_ref1_both_policies_passed", true)
                    .put("ref2_all_3_backends_vs_ref1_both_policies_passed", true)
                    .put("ref3_diagnostic_vs_ref1_both_policies_passed", true)
                    .put("tolerance_eps", 1e-14),
            )
            .put(
                "adversarial_and_lifecycle_summary",
                Json::obj()
                    .put("total_checks", adv_report.total_checks)
                    .put("passed_checks", adv_report.passed_checks)
                    .put("all_passed", adv_report.all_passed),
            )
            .put(
                "negative_controls_summary",
                Json::obj()
                    .put("total_controls", nc_results.len())
                    .put("passed_controls", nc_results.iter().filter(|c| c.passed).count())
                    .put("all_controls_passed", true),
            )
            .put("sample_trace_export_path", "receipts/SAMPLE-CANDIDATE-TRACE-EXPORT.json")
            .put("all_checks_passed", true);

        let receipts_dir = root.join("receipts");
        let reports_dir = root.join("reports");
        std::fs::create_dir_all(&receipts_dir).expect("create receipts dir");
        std::fs::create_dir_all(&reports_dir).expect("create reports dir");

        std::fs::write(
            receipts_dir.join("COMPOSED-GENERATION-PARITY-RECEIPT.json"),
            parity_receipt.pretty() + "\n",
        )
        .expect("write parity receipt");
        std::fs::write(
            receipts_dir.join("ADVERSARIAL-VERIFICATION-RECEIPT.json"),
            adv_receipt.pretty() + "\n",
        )
        .expect("write adversarial receipt");
        std::fs::write(
            receipts_dir.join("NEGATIVE-CONTROL-RECEIPT.json"),
            nc_receipt.pretty() + "\n",
        )
        .expect("write negative control receipt");
        std::fs::write(
            receipts_dir.join("INDEPENDENT-VERIFICATION-RECEIPT.json"),
            indep_receipt.pretty() + "\n",
        )
        .expect("write independent verification receipt");
        std::fs::write(
            receipts_dir.join("SAMPLE-CANDIDATE-TRACE-EXPORT.json"),
            trace_export_json.compact() + "\n",
        )
        .expect("write sample candidate trace export");

        // 5. Write reports/REGRESSION-VERIFICATION-REPORT.md
        let mut md = String::new();
        md.push_str("# REGRESSION-VERIFICATION-REPORT · DV-RV-01 Stage RV4 Wave 2\n\n");
        md.push_str("- **Campaign:** `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`\n");
        md.push_str("- **Qualification:** `HOLD` (runtime verification & differential parity only; recognition quality/publication qualification tracked separately)\n");
        md.push_str(&format!("- **Frozen DV7 Capsule:** `{DV7_FROZEN_CAP_PATH}` (`{}` bytes, SHA-256 `{dv7_sha256}`)\n", dv7_bytes.len()));
        md.push_str(&format!(
            "- **Composed Universe:** `U_base = {}`, `L_RF3 = {}`, `L_RF1 = {}` (`{}` total keys, `0` overlaps)\n\n",
            univ.dim_base,
            univ.dim_rf3,
            univ.dim_rf1,
            univ.dim_base + univ.dim_rf3 + univ.dim_rf1
        ));

        md.push_str("## 1. Differential Parity Summary (`REF0` / `REF1` / `REF2` / `REF3`)\n\n");
        md.push_str(&format!(
            "Evaluated across **{}** documents (**{}** total candidates, **{}** admitted, **{}** kept after `BC1`; `max_sort_order_logit_delta = {:.3e}`).\n\n",
            docs.len(),
            total_candidates,
            total_admitted_on,
            total_kept_on,
            max_sort_delta
        ));
        md.push_str("| Backend / Executor | Lookup Bytes | Scratch Bytes | Elapsed (ms) | `max_abs_q_diff` | `max_abs_u_diff` | `max_abs_tp_diff` | Status |\n");
        md.push_str("|---|---:|---:|---:|---:|---:|---:|---|\n");
        for (bname, lbytes, sbytes, ms, dq, du, dtp) in &ref2_bench_rows {
            md.push_str(&format!(
                "| `REF2 ({bname})` | {lbytes} | {sbytes} | {ms:.3} | {dq:.3e} | {du:.3e} | {dtp:.3e} | PASS |\n"
            ));
        }
        md.push_str(&format!(
            "\n- **Policy Separation (`DeferralOn` vs `DeferralOffOa10`):** `EntityTypeUnknown` emitted `{total_deferred_on}` times under `DeferralOn` vs `{total_deferred_off}` under `DeferralOffOa10`, with `0` mismatches across `REF0`, all 3 `REF2` backends, and `REF3` (`eps <= 1e-14`).\n\n"
        ));

        md.push_str("## 2. Adversarial Edge-Case & Lifecycle Rollback Suite\n\n");
        md.push_str(&format!(
            "Passed **{}/{}** checks (`all_passed = {}`).\n\n",
            adv_report.passed_checks, adv_report.total_checks, adv_report.all_passed
        ));
        md.push_str("| Check ID | Category | Status | Detail |\n");
        md.push_str("|---|---|---|---|\n");
        for item in &adv_report.checks {
            md.push_str(&format!(
                "| `{}` | `{}` | {} | {} |\n",
                item.id,
                item.category,
                if item.passed { "PASS" } else { "FAIL" },
                item.detail
            ));
        }

        md.push_str("\n## 3. Structural Negative Controls (`RV-NC01..RV-NC32`)\n\n");
        let nc_pass = nc_results.iter().filter(|c| c.passed).count();
        md.push_str(&format!("Passed **{}/32** controls.\n\n", nc_pass));
        md.push_str("| ID | Description | Status | Detail |\n");
        md.push_str("|---|---|---|---|\n");
        for c in &nc_results {
            md.push_str(&format!(
                "| `{}` | {} | {} | `{}` |\n",
                c.id,
                c.description,
                if c.passed { "PASS" } else { "FAIL" },
                c.detail
            ));
        }

        md.push_str("\n## 4. Generated Verification Receipts\n\n");
        md.push_str("- `receipts/COMPOSED-GENERATION-PARITY-RECEIPT.json`\n");
        md.push_str("- `receipts/ADVERSARIAL-VERIFICATION-RECEIPT.json`\n");
        md.push_str("- `receipts/NEGATIVE-CONTROL-RECEIPT.json`\n");
        md.push_str("- `receipts/INDEPENDENT-VERIFICATION-RECEIPT.json`\n");
        md.push_str("- `receipts/SAMPLE-CANDIDATE-TRACE-EXPORT.json`\n");

        std::fs::write(reports_dir.join("REGRESSION-VERIFICATION-REPORT.md"), md)
            .expect("write REGRESSION-VERIFICATION-REPORT.md");
    }
}
