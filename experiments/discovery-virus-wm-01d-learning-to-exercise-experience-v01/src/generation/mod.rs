//! Generation Lifecycle Management (`Locate -> Validate -> Materialize -> Verify -> Activate -> Retire/Restore`)
//! for `DV-RV-01`.
//!
//! Guarantees strict atomicity: any failure in `Locate`, `Validate`, `Materialize`, or `Verify`
//! returns an actionable `LifecycleError`, appends an immutable audit record, and leaves the
//! previously activated generation completely intact and runnable.

use std::collections::HashMap;
use std::fmt;
use std::path::PathBuf;
use std::sync::Arc;

use crate::abi::{
    AbiError, CapsuleByteBreakdown, Dv7CapsuleV1, DvEkGen1,
    FeatureNamespaceSummary, ParityVerificationReceipt, PortableRendezvousGenV2, SourceAbiFormat,
    DVEK_MAGIC, DVRV_MAGIC, DV7_MAGIC,
};
use crate::corpus_synth::EntityClass;
use crate::head_abi::OpenHashU64ToU32;
use crate::kernel_m2::{stable_log_softmax_4, stable_sigmoid, RecognitionDisposition};
use crate::sha256;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LifecycleStage {
    Locate,
    Validate,
    Materialize,
    Verify,
    Activate,
    Retire,
    Restore,
}

impl LifecycleStage {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Locate => "LOCATE",
            Self::Validate => "VALIDATE",
            Self::Materialize => "MATERIALIZE",
            Self::Verify => "VERIFY",
            Self::Activate => "ACTIVATE",
            Self::Retire => "RETIRE",
            Self::Restore => "RESTORE",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum LifecycleError {
    StageFailed {
        stage: LifecycleStage,
        source_label: String,
        reason: String,
        abi: Option<AbiError>,
    },
    NoActiveGenerationToRetire,
    NoRetiredGenerationToRestore,
}

impl fmt::Display for LifecycleError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::StageFailed {
                stage,
                source_label,
                reason,
                abi,
            } => match abi {
                Some(err) => write!(
                    f,
                    "[{}] failed for '{}': {} (ABI: {})",
                    stage.as_str(),
                    source_label,
                    reason,
                    err
                ),
                None => write!(
                    f,
                    "[{}] failed for '{}': {}",
                    stage.as_str(),
                    source_label,
                    reason
                ),
            },
            Self::NoActiveGenerationToRetire => {
                write!(f, "[RETIRE] no active generation to retire")
            }
            Self::NoRetiredGenerationToRestore => {
                write!(f, "[RESTORE] no retired generation available to restore")
            }
        }
    }
}

impl std::error::Error for LifecycleError {}

#[derive(Clone, Debug)]
pub enum GenerationSource {
    File {
        path: PathBuf,
        expected_sha256: Option<String>,
        format_hint: Option<SourceAbiFormat>,
    },
    Bytes {
        label: String,
        bytes: Vec<u8>,
        expected_sha256: Option<String>,
        format_hint: Option<SourceAbiFormat>,
    },
}

impl GenerationSource {
    pub fn label(&self) -> String {
        match self {
            Self::File { path, .. } => path.display().to_string(),
            Self::Bytes { label, .. } => label.clone(),
        }
    }
}

#[derive(Clone, Debug)]
pub struct LocatedArtifact {
    pub label: String,
    pub detected_format: SourceAbiFormat,
    pub file_sha256_hex: String,
    pub bytes: Vec<u8>,
}

#[derive(Clone, Debug)]
pub struct ValidatedGeneration {
    pub label: String,
    pub gen: PortableRendezvousGenV2,
    pub dv7_breakdown: Option<CapsuleByteBreakdown>,
    pub namespace_summary: FeatureNamespaceSummary,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MaterializedFootprint {
    pub open_hash_base_bytes: usize,
    pub open_hash_rf3_bytes: usize,
    pub open_hash_rf1_bytes: usize,
    pub weight_and_key_bytes: usize,
    pub total_materialized_bytes: usize,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ProbeScore {
    pub z_e: f64,
    pub q: f64,
    pub z_t: [f64; 4],
    pub r_probs: [f64; 4],
    pub z_u: f64,
    pub u: f64,
    pub best_type: usize,
    pub best_type_prob: f64,
    pub disposition: RecognitionDisposition,
}

#[derive(Clone, Debug)]
pub struct MaterializedGeneration {
    pub generation_id: String,
    pub source_label: String,
    pub gen: PortableRendezvousGenV2,
    pub map_base: OpenHashU64ToU32,
    pub map_rf3: OpenHashU64ToU32,
    pub map_rf1: OpenHashU64ToU32,
    pub dv7_breakdown: Option<CapsuleByteBreakdown>,
    pub namespace_summary: FeatureNamespaceSummary,
    pub activated_seq: Option<u64>,
}

impl MaterializedGeneration {
    #[inline(always)]
    pub fn lookup_base(&self, key: u64) -> Option<u32> {
        self.map_base.get(key)
    }

    #[inline(always)]
    pub fn lookup_rf3(&self, key: u64) -> Option<u32> {
        self.map_rf3.get(key)
    }

    #[inline(always)]
    pub fn lookup_rf1(&self, key: u64) -> Option<u32> {
        self.map_rf1.get(key)
    }

    pub fn state_footprint_bytes(&self) -> MaterializedFootprint {
        let open_hash_base_bytes = self.map_base.byte_size();
        let open_hash_rf3_bytes = self.map_rf3.byte_size();
        let open_hash_rf1_bytes = self.map_rf1.byte_size();
        let weight_and_key_bytes = (self.gen.base_keys.len()
            + self.gen.rf3_keys.len()
            + self.gen.rf1_keys.len())
            * 8
            + self.gen.w_e.len() * 4
            + self.gen.w_t.len() * 16
            + self.gen.w_u.len()
                * match self.gen.w_u_precision {
                    crate::abi::OntologyWeightPrecision::F32 => 4,
                    crate::abi::OntologyWeightPrecision::F64 => 8,
                };
        MaterializedFootprint {
            open_hash_base_bytes,
            open_hash_rf3_bytes,
            open_hash_rf1_bytes,
            weight_and_key_bytes,
            total_materialized_bytes: open_hash_base_bytes
                + open_hash_rf3_bytes
                + open_hash_rf1_bytes
                + weight_and_key_bytes,
        }
    }

    /// Evaluate a deterministic feature probe using the exact `f32`/`f64` accumulation,
    /// calibration, `U4`, and deferral contracts.
    pub fn score_probe(
        &self,
        base_feats: &[(u64, f32)],
        rf3_feats: &[(u64, f32)],
        rf1_feats: &[(u64, f32)],
    ) -> ProbeScore {
        let mut z_e = self.gen.b_e;
        let mut z_t = self.gen.b_t;
        let mut z_u = self.gen.b_u;

        for &(k, v) in base_feats {
            if let Some(fid) = self.map_base.get(k) {
                let idx = fid as usize;
                let fv = v as f64;
                z_e += (self.gen.w_e[idx] as f64) * fv;
                let row = self.gen.w_t[idx];
                z_t[0] += (row[0] as f64) * fv;
                z_t[1] += (row[1] as f64) * fv;
                z_t[2] += (row[2] as f64) * fv;
                z_t[3] += (row[3] as f64) * fv;
                z_u += self.gen.w_u[idx] * fv;
            }
        }
        if self.gen.cfg.adm_rf3 {
            for &(k, v) in rf3_feats {
                if let Some(fid) = self.map_rf3.get(k) {
                    z_e += (self.gen.w_e[fid as usize] as f64) * (v as f64);
                }
            }
        }
        if self.gen.cfg.typ_rf1 || (self.gen.cfg.onto_rf1 && self.gen.cfg.use_u4) {
            for &(k, v) in rf1_feats {
                if let Some(fid) = self.map_rf1.get(k) {
                    let idx = fid as usize;
                    let fv = v as f64;
                    if self.gen.cfg.typ_rf1 {
                        let row = self.gen.w_t[idx];
                        z_t[0] += (row[0] as f64) * fv;
                        z_t[1] += (row[1] as f64) * fv;
                        z_t[2] += (row[2] as f64) * fv;
                        z_t[3] += (row[3] as f64) * fv;
                    }
                    if self.gen.cfg.onto_rf1 && self.gen.cfg.use_u4 {
                        z_u += self.gen.w_u[idx] * fv;
                    }
                }
            }
        }

        let q = stable_sigmoid(self.gen.cal.scale * z_e + self.gen.cal.shift).unwrap_or(0.5);
        let u = if self.gen.cfg.use_u4 {
            stable_sigmoid(z_u).unwrap_or(0.5)
        } else {
            1.0
        };
        let (r_probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let (best_type, best_type_prob) = (0..4)
            .map(|k| (k, r_probs[k]))
            .max_by(|a, b| a.1.total_cmp(&b.1))
            .unwrap_or((0, 0.25));

        let disposition = if q < self.gen.cal.tau_exist {
            RecognitionDisposition::NonEntity
        } else if self.gen.cfg.use_u4 && u < self.gen.tau_u {
            RecognitionDisposition::EntityOutOfOntology
        } else if self.gen.deferral.enabled && best_type_prob < self.gen.deferral.tau_defer {
            RecognitionDisposition::EntityTypeUnknown
        } else {
            RecognitionDisposition::EntityTyped(EntityClass::from_index(best_type))
        };

        ProbeScore {
            z_e,
            q,
            z_t,
            r_probs,
            z_u,
            u,
            best_type,
            best_type_prob,
            disposition,
        }
    }
}

#[derive(Clone, Debug)]
pub struct VerifiedGeneration {
    pub materialized: MaterializedGeneration,
    pub receipt: Option<ParityVerificationReceipt>,
}

/// Pluggable reference parity verifier trait.
/// Only an actual verifier returning a `ParityVerificationReceipt` may populate `parity_verified_against_ref`.
pub trait ReferenceParityVerifier {
    fn ref_name(&self) -> &str;
    fn verify(&self, mat: &MaterializedGeneration) -> Result<ParityVerificationReceipt, String>;
}

/// Built-in independent `HashMap<u64, usize>` + scalar `f64` reference verifier
/// checking bit-exact lookup and scoring parity on deterministic multi-namespace probes.
#[derive(Clone, Debug)]
pub struct HashMapScalarRefVerifier {
    pub ref_id: String,
    pub probe_count: usize,
    pub tolerance: f64,
}

impl Default for HashMapScalarRefVerifier {
    fn default() -> Self {
        Self {
            ref_id: "REF_HASHMAP_SCALAR_F64_PROBE_V1".to_string(),
            probe_count: 64,
            tolerance: 0.0,
        }
    }
}

impl ReferenceParityVerifier for HashMapScalarRefVerifier {
    fn ref_name(&self) -> &str {
        &self.ref_id
    }

    fn verify(&self, mat: &MaterializedGeneration) -> Result<ParityVerificationReceipt, String> {
        let g = &mat.gen;
        let dim_base = g.base_keys.len();

        let mut hm_base = HashMap::with_capacity(g.base_keys.len() * 2);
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

            // Deterministically sample keys from each namespace + one OOV key.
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

            // Independent scalar f64 HashMap evaluation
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

            let ref_q = stable_sigmoid(g.cal.scale * ref_ze + g.cal.shift)
                .map_err(|e| e.to_string())?;
            let ref_u = if g.cfg.use_u4 {
                stable_sigmoid(ref_zu).map_err(|e| e.to_string())?
            } else {
                1.0
            };
            let (ref_r, _) = stable_log_softmax_4(ref_zt).map_err(|e| e.to_string())?;
            let (ref_bt, ref_bp) = (0..4)
                .map(|c| (c, ref_r[c]))
                .max_by(|a, b| a.1.total_cmp(&b.1))
                .unwrap_or((0, 0.25));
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
        .map_err(|e| format!("probe parity check failed: {e}"))
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LifecycleAuditEntry {
    pub seq: u64,
    pub stage: LifecycleStage,
    pub source_label: String,
    pub generation_sha256: Option<String>,
    pub succeeded: bool,
    pub detail: String,
}

/// Atomic lifecycle controller for `DV-RV-01` frozen & portable generations.
#[derive(Debug)]
pub struct GenerationLifecycleManager {
    active: Option<Arc<MaterializedGeneration>>,
    retired_history: Vec<Arc<MaterializedGeneration>>,
    audit_log: Vec<LifecycleAuditEntry>,
    next_seq: u64,
}

impl Default for GenerationLifecycleManager {
    fn default() -> Self {
        Self::new()
    }
}

impl GenerationLifecycleManager {
    pub fn new() -> Self {
        Self {
            active: None,
            retired_history: Vec::new(),
            audit_log: Vec::new(),
            next_seq: 1,
        }
    }

    pub fn active(&self) -> Option<&Arc<MaterializedGeneration>> {
        self.active.as_ref()
    }

    pub fn retired_history(&self) -> &[Arc<MaterializedGeneration>] {
        &self.retired_history
    }

    pub fn audit_log(&self) -> &[LifecycleAuditEntry] {
        &self.audit_log
    }

    fn record_audit(
        &mut self,
        stage: LifecycleStage,
        source_label: impl Into<String>,
        generation_sha256: Option<String>,
        succeeded: bool,
        detail: impl Into<String>,
    ) -> u64 {
        let seq = self.next_seq;
        self.next_seq += 1;
        self.audit_log.push(LifecycleAuditEntry {
            seq,
            stage,
            source_label: source_label.into(),
            generation_sha256,
            succeeded,
            detail: detail.into(),
        });
        seq
    }

    /// Stage 1 (`Locate`): read artifact bytes, verify optional expected SHA-256, and detect ABI magic.
    pub fn locate(&mut self, source: &GenerationSource) -> Result<LocatedArtifact, LifecycleError> {
        let label = source.label();
        let (bytes, expected_sha, format_hint) = match source {
            GenerationSource::File {
                path,
                expected_sha256,
                format_hint,
            } => {
                let bytes = match std::fs::read(path) {
                    Ok(b) => b,
                    Err(e) => {
                        let msg = format!("unable to read '{}': {e}", path.display());
                        self.record_audit(LifecycleStage::Locate, &label, None, false, &msg);
                        return Err(LifecycleError::StageFailed {
                            stage: LifecycleStage::Locate,
                            source_label: label,
                            reason: msg.clone(),
                            abi: Some(AbiError::IoError(msg)),
                        });
                    }
                };
                (bytes, expected_sha256.as_deref(), *format_hint)
            }
            GenerationSource::Bytes {
                bytes,
                expected_sha256,
                format_hint,
                ..
            } => (bytes.clone(), expected_sha256.as_deref(), *format_hint),
        };

        let file_sha256_hex = sha256::digest_hex(&bytes);
        if let Some(exp) = expected_sha {
            if !exp.eq_ignore_ascii_case(&file_sha256_hex) {
                let msg = format!(
                    "expected file SHA-256 {exp}, got {file_sha256_hex} ({} bytes)",
                    bytes.len()
                );
                self.record_audit(
                    LifecycleStage::Locate,
                    &label,
                    Some(file_sha256_hex.clone()),
                    false,
                    &msg,
                );
                return Err(LifecycleError::StageFailed {
                    stage: LifecycleStage::Locate,
                    source_label: label,
                    reason: msg,
                    abi: Some(AbiError::ChecksumMismatch {
                        format: "LOCATE_FILE",
                        expected: exp.to_string(),
                        actual: file_sha256_hex,
                    }),
                });
            }
        }

        if bytes.len() < 8 {
            let err = AbiError::BufferTooShort {
                format: "UNKNOWN_HEADER",
                expected_min: 8,
                actual: bytes.len(),
            };
            let msg = err.to_string();
            self.record_audit(
                LifecycleStage::Locate,
                &label,
                Some(file_sha256_hex),
                false,
                &msg,
            );
            return Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Locate,
                source_label: label,
                reason: msg,
                abi: Some(err),
            });
        }

        let mut magic = [0u8; 8];
        magic.copy_from_slice(&bytes[..8]);
        let detected_format = if &magic == DV7_MAGIC {
            SourceAbiFormat::Dv7Cap01
        } else if &magic == DVEK_MAGIC {
            SourceAbiFormat::DvEkGen1
        } else if &magic == DVRV_MAGIC {
            SourceAbiFormat::DvRvGen2
        } else {
            let err = AbiError::InvalidMagic {
                expected: "DV7CAP01 | DVEKGEN1 | DVRVGEN2".to_string(),
                actual: magic,
            };
            let msg = err.to_string();
            self.record_audit(
                LifecycleStage::Locate,
                &label,
                Some(file_sha256_hex),
                false,
                &msg,
            );
            return Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Locate,
                source_label: label,
                reason: msg,
                abi: Some(err),
            });
        };

        if let Some(hint) = format_hint {
            if hint != detected_format {
                let msg = format!(
                    "format hint {} does not match detected magic {}",
                    hint.as_str(),
                    detected_format.as_str()
                );
                self.record_audit(
                    LifecycleStage::Locate,
                    &label,
                    Some(file_sha256_hex),
                    false,
                    &msg,
                );
                return Err(LifecycleError::StageFailed {
                    stage: LifecycleStage::Locate,
                    source_label: label,
                    reason: msg,
                    abi: Some(AbiError::InvalidMagic {
                        expected: hint.as_str().to_string(),
                        actual: magic,
                    }),
                });
            }
        }

        self.record_audit(
            LifecycleStage::Locate,
            &label,
            Some(file_sha256_hex.clone()),
            true,
            format!("located {} ({} bytes)", detected_format.as_str(), bytes.len()),
        );
        Ok(LocatedArtifact {
            label,
            detected_format,
            file_sha256_hex,
            bytes,
        })
    }

    /// Stage 2 (`Validate`): decode, verify trailer SHA-256, check finiteness, dimensions, and namespace disjointness.
    pub fn validate(
        &mut self,
        located: LocatedArtifact,
    ) -> Result<ValidatedGeneration, LifecycleError> {
        let label = located.label.clone();
        let sha = located.file_sha256_hex.clone();

        let (gen, dv7_breakdown) = match located.detected_format {
            SourceAbiFormat::Dv7Cap01 => {
                let cap = match Dv7CapsuleV1::from_bytes(&located.bytes) {
                    Ok(c) => c,
                    Err(e) => {
                        let msg = e.to_string();
                        self.record_audit(
                            LifecycleStage::Validate,
                            &label,
                            Some(sha),
                            false,
                            &msg,
                        );
                        return Err(LifecycleError::StageFailed {
                            stage: LifecycleStage::Validate,
                            source_label: label,
                            reason: msg,
                            abi: Some(e),
                        });
                    }
                };
                let bd = cap.capsule_byte_breakdown();
                let gen = match PortableRendezvousGenV2::from_dv7_capsule(&cap) {
                    Ok(g) => g,
                    Err(e) => {
                        let msg = e.to_string();
                        self.record_audit(
                            LifecycleStage::Validate,
                            &label,
                            Some(sha),
                            false,
                            &msg,
                        );
                        return Err(LifecycleError::StageFailed {
                            stage: LifecycleStage::Validate,
                            source_label: label,
                            reason: msg,
                            abi: Some(e),
                        });
                    }
                };
                (gen, Some(bd))
            }
            SourceAbiFormat::DvEkGen1 => {
                let ek = match DvEkGen1::from_bytes(&located.bytes) {
                    Ok(g) => g,
                    Err(e) => {
                        let msg = e.to_string();
                        self.record_audit(
                            LifecycleStage::Validate,
                            &label,
                            Some(sha),
                            false,
                            &msg,
                        );
                        return Err(LifecycleError::StageFailed {
                            stage: LifecycleStage::Validate,
                            source_label: label,
                            reason: msg,
                            abi: Some(e),
                        });
                    }
                };
                let gen = match PortableRendezvousGenV2::from_ek01_gen(&ek) {
                    Ok(g) => g,
                    Err(e) => {
                        let msg = e.to_string();
                        self.record_audit(
                            LifecycleStage::Validate,
                            &label,
                            Some(sha),
                            false,
                            &msg,
                        );
                        return Err(LifecycleError::StageFailed {
                            stage: LifecycleStage::Validate,
                            source_label: label,
                            reason: msg,
                            abi: Some(e),
                        });
                    }
                };
                (gen, None)
            }
            SourceAbiFormat::DvRvGen2 => {
                let gen = match PortableRendezvousGenV2::from_dvrvgen2_bytes(&located.bytes) {
                    Ok(g) => g,
                    Err(e) => {
                        let msg = e.to_string();
                        self.record_audit(
                            LifecycleStage::Validate,
                            &label,
                            Some(sha),
                            false,
                            &msg,
                        );
                        return Err(LifecycleError::StageFailed {
                            stage: LifecycleStage::Validate,
                            source_label: label,
                            reason: msg,
                            abi: Some(e),
                        });
                    }
                };
                (gen, None)
            }
        };

        let summary = gen.namespace_summary();
        self.record_audit(
            LifecycleStage::Validate,
            &label,
            Some(gen.generation_sha256.clone()),
            true,
            format!(
                "validated {} (base={}, rf3={}, rf1={}, adm={}, typ={}, onto={})",
                gen.source_format.as_str(),
                summary.dim_base,
                summary.dim_rf3,
                summary.dim_rf1,
                summary.dim_adm,
                summary.dim_typ,
                summary.dim_onto
            ),
        );
        Ok(ValidatedGeneration {
            label,
            gen,
            dv7_breakdown,
            namespace_summary: summary,
        })
    }

    /// Stage 3 (`Materialize`): build `OpenHashU64ToU32` tables and verify bijective key round-trip.
    pub fn materialize(
        &mut self,
        validated: ValidatedGeneration,
    ) -> Result<MaterializedGeneration, LifecycleError> {
        let label = validated.label;
        let g = validated.gen;
        let dim_base = g.base_keys.len();

        let base_entries: Vec<(u64, u32)> = g
            .base_keys
            .iter()
            .enumerate()
            .map(|(i, &k)| (k, i as u32))
            .collect();
        let rf3_entries: Vec<(u64, u32)> = g
            .rf3_keys
            .iter()
            .enumerate()
            .map(|(i, &k)| (k, (dim_base + i) as u32))
            .collect();
        let rf1_entries: Vec<(u64, u32)> = g
            .rf1_keys
            .iter()
            .enumerate()
            .map(|(i, &k)| (k, (dim_base + i) as u32))
            .collect();

        let map_base = OpenHashU64ToU32::build(&base_entries);
        let map_rf3 = OpenHashU64ToU32::build(&rf3_entries);
        let map_rf1 = OpenHashU64ToU32::build(&rf1_entries);

        // Fail-closed bijective round-trip verification of all OpenHash tables.
        for (i, &k) in g.base_keys.iter().enumerate() {
            if map_base.get(k) != Some(i as u32) {
                let msg = format!("map_base roundtrip failed at index {i} key {k:#x}");
                self.record_audit(
                    LifecycleStage::Materialize,
                    &label,
                    Some(g.generation_sha256.clone()),
                    false,
                    &msg,
                );
                return Err(LifecycleError::StageFailed {
                    stage: LifecycleStage::Materialize,
                    source_label: label,
                    reason: msg,
                    abi: None,
                });
            }
        }
        for (i, &k) in g.rf3_keys.iter().enumerate() {
            if map_rf3.get(k) != Some((dim_base + i) as u32) {
                let msg = format!("map_rf3 roundtrip failed at index {i} key {k:#x}");
                self.record_audit(
                    LifecycleStage::Materialize,
                    &label,
                    Some(g.generation_sha256.clone()),
                    false,
                    &msg,
                );
                return Err(LifecycleError::StageFailed {
                    stage: LifecycleStage::Materialize,
                    source_label: label,
                    reason: msg,
                    abi: None,
                });
            }
        }
        for (i, &k) in g.rf1_keys.iter().enumerate() {
            if map_rf1.get(k) != Some((dim_base + i) as u32) {
                let msg = format!("map_rf1 roundtrip failed at index {i} key {k:#x}");
                self.record_audit(
                    LifecycleStage::Materialize,
                    &label,
                    Some(g.generation_sha256.clone()),
                    false,
                    &msg,
                );
                return Err(LifecycleError::StageFailed {
                    stage: LifecycleStage::Materialize,
                    source_label: label,
                    reason: msg,
                    abi: None,
                });
            }
        }

        let short_sha = &g.generation_sha256[..16.min(g.generation_sha256.len())];
        let generation_id = format!("{}:{}", g.source_format.as_str(), short_sha);
        let mat = MaterializedGeneration {
            generation_id: generation_id.clone(),
            source_label: label.clone(),
            gen: g,
            map_base,
            map_rf3,
            map_rf1,
            dv7_breakdown: validated.dv7_breakdown,
            namespace_summary: validated.namespace_summary,
            activated_seq: None,
        };
        let fp = mat.state_footprint_bytes();
        self.record_audit(
            LifecycleStage::Materialize,
            &label,
            Some(mat.gen.generation_sha256.clone()),
            true,
            format!(
                "materialized {generation_id} (total_bytes={})",
                fp.total_materialized_bytes
            ),
        );
        Ok(mat)
    }

    /// Stage 4 (`Verify`): run runtime numerical/crypto sanity and optional `ReferenceParityVerifier`.
    pub fn verify(
        &mut self,
        mut materialized: MaterializedGeneration,
        ref_verifier: Option<&dyn ReferenceParityVerifier>,
    ) -> Result<VerifiedGeneration, LifecycleError> {
        let label = materialized.source_label.clone();
        let sha = materialized.gen.generation_sha256.clone();

        // Always verify FIPS 180-4 SHA-256 runtime primitive and calibration numerical sanity.
        if sha256::digest_hex(b"abc")
            != "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        {
            let msg = "FIPS 180-4 SHA-256 runtime self-check failed".to_string();
            self.record_audit(LifecycleStage::Verify, &label, Some(sha), false, &msg);
            return Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Verify,
                source_label: label,
                reason: msg,
                abi: None,
            });
        }
        let zero_probe = materialized.score_probe(&[], &[], &[]);
        if !zero_probe.q.is_finite()
            || !zero_probe.u.is_finite()
            || zero_probe.r_probs.iter().any(|p| !p.is_finite())
        {
            let msg = "zero-feature probe produced non-finite probability".to_string();
            self.record_audit(LifecycleStage::Verify, &label, Some(sha), false, &msg);
            return Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Verify,
                source_label: label,
                reason: msg,
                abi: None,
            });
        }

        let receipt = if let Some(verifier) = ref_verifier {
            match verifier.verify(&materialized) {
                Ok(rcpt) => {
                    if let Err(e) = materialized.gen.mark_parity_verified(&rcpt) {
                        let msg = format!("receipt binding rejected: {e}");
                        self.record_audit(LifecycleStage::Verify, &label, Some(sha), false, &msg);
                        return Err(LifecycleError::StageFailed {
                            stage: LifecycleStage::Verify,
                            source_label: label,
                            reason: msg,
                            abi: Some(e),
                        });
                    }
                    Some(rcpt)
                }
                Err(reason) => {
                    let msg = format!("reference verifier '{}' failed: {reason}", verifier.ref_name());
                    self.record_audit(LifecycleStage::Verify, &label, Some(sha), false, &msg);
                    return Err(LifecycleError::StageFailed {
                        stage: LifecycleStage::Verify,
                        source_label: label,
                        reason: msg,
                        abi: None,
                    });
                }
            }
        } else {
            // Explicitly guarantee parity_verified_against_ref stays None when no verifier ran.
            materialized.gen.parity_verified_against_ref = None;
            None
        };

        self.record_audit(
            LifecycleStage::Verify,
            &label,
            Some(sha),
            true,
            match &receipt {
                Some(r) => format!(
                    "verified against {} (probes={}, max_q_diff={:.3e}, diffs={})",
                    r.ref_id, r.probe_count, r.max_q_diff, r.decision_diffs
                ),
                None => "structural and numerical sanity verified (unverified against external REF)"
                    .to_string(),
            },
        );
        Ok(VerifiedGeneration {
            materialized,
            receipt,
        })
    }

    /// Stage 5 (`Activate`): atomically promote verified generation and push prior active onto retired history.
    pub fn activate(
        &mut self,
        verified: VerifiedGeneration,
    ) -> Result<Arc<MaterializedGeneration>, LifecycleError> {
        let mut mat = verified.materialized;
        let seq = self.next_seq;
        mat.activated_seq = Some(seq);
        let arc = Arc::new(mat);
        if let Some(prev) = self.active.take() {
            self.retired_history.push(prev);
        }
        self.active = Some(Arc::clone(&arc));
        self.record_audit(
            LifecycleStage::Activate,
            &arc.source_label,
            Some(arc.gen.generation_sha256.clone()),
            true,
            format!(
                "activated {} (parity_ref={:?})",
                arc.generation_id, arc.gen.parity_verified_against_ref
            ),
        );
        Ok(arc)
    }

    /// Execute the full `Locate -> Validate -> Materialize -> Verify -> Activate` pipeline atomically.
    /// On ANY error, `self.active` and `self.retired_history` remain untouched.
    pub fn load_and_activate(
        &mut self,
        source: &GenerationSource,
        ref_verifier: Option<&dyn ReferenceParityVerifier>,
    ) -> Result<Arc<MaterializedGeneration>, LifecycleError> {
        let located = self.locate(source)?;
        let validated = self.validate(located)?;
        let materialized = self.materialize(validated)?;
        let verified = self.verify(materialized, ref_verifier)?;
        self.activate(verified)
    }

    /// Stage 6a (`Retire`): move the active generation into retired history without replacement.
    pub fn retire_active(&mut self) -> Result<Arc<MaterializedGeneration>, LifecycleError> {
        let prev = self
            .active
            .take()
            .ok_or(LifecycleError::NoActiveGenerationToRetire)?;
        self.retired_history.push(Arc::clone(&prev));
        self.record_audit(
            LifecycleStage::Retire,
            &prev.source_label,
            Some(prev.gen.generation_sha256.clone()),
            true,
            format!("retired {}", prev.generation_id),
        );
        Ok(prev)
    }

    /// Stage 6b (`Restore`): atomically restore the most recently retired generation.
    pub fn restore_previous(&mut self) -> Result<Arc<MaterializedGeneration>, LifecycleError> {
        let restored = self
            .retired_history
            .pop()
            .ok_or(LifecycleError::NoRetiredGenerationToRestore)?;
        if let Some(curr) = self.active.take() {
            self.retired_history.push(curr);
        }
        self.active = Some(Arc::clone(&restored));
        self.record_audit(
            LifecycleStage::Restore,
            &restored.source_label,
            Some(restored.gen.generation_sha256.clone()),
            true,
            format!("restored {}", restored.generation_id),
        );
        Ok(restored)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::abi::BoundaryPolicySpec;
    use crate::{DV7_FROZEN_CAP_PATH, EK01_FROZEN_BIN_PATH};
    use std::path::Path;

    fn resign_dv7_body(body: &mut Vec<u8>) -> Vec<u8> {
        let digest = sha256::digest(body);
        let mut out = body.clone();
        out.extend_from_slice(&digest);
        out
    }

    #[test]
    fn lifecycle_real_dv7_load_verify_and_run() {
        let mut mgr = GenerationLifecycleManager::new();
        let src = GenerationSource::File {
            path: PathBuf::from(DV7_FROZEN_CAP_PATH),
            expected_sha256: Some(
                "4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a".to_string(),
            ),
            format_hint: Some(SourceAbiFormat::Dv7Cap01),
        };

        // Load without verifier first: must succeed with parity_verified_against_ref == None.
        let unverified = mgr.load_and_activate(&src, None).expect("activate DV7");
        assert_eq!(unverified.gen.parity_verified_against_ref, None);
        assert_eq!(unverified.namespace_summary.dim_base, 15_343);
        assert_eq!(unverified.namespace_summary.dim_rf3, 10_465);
        assert_eq!(unverified.namespace_summary.dim_rf1, 9_315);
        assert_eq!(unverified.namespace_summary.total_keys, 35_123);
        let bd = unverified.dv7_breakdown.as_ref().expect("DV7 breakdown");
        assert_eq!(bd.actual_total_bytes, 877_512);
        assert_eq!(bd.ledger_reported_bytes, 878_112);
        assert_eq!(bd.total_ledger_delta, -600);
        assert!(bd.is_exact_reconciled());

        // Now load with real HashMapScalarRefVerifier: parity_verified_against_ref becomes Some(...)
        let verifier = HashMapScalarRefVerifier::default();
        let active = mgr
            .load_and_activate(&src, Some(&verifier))
            .expect("verify + activate DV7");
        assert_eq!(
            active.gen.parity_verified_against_ref.as_deref(),
            Some("REF_HASHMAP_SCALAR_F64_PROBE_V1")
        );

        let probe = active.score_probe(
            &[(active.gen.base_keys[0], 1.0), (active.gen.base_keys[42], 0.8)],
            &[(active.gen.rf3_keys[0], 0.8)],
            &[(active.gen.rf1_keys[0], 0.7)],
        );
        assert!(probe.q.is_finite() && (0.0..=1.0).contains(&probe.q));
        assert!(probe.u.is_finite() && (0.0..=1.0).contains(&probe.u));
    }

    #[test]
    fn lifecycle_atomic_failure_recovery_preserves_active_dv7() {
        let mut mgr = GenerationLifecycleManager::new();
        let verifier = HashMapScalarRefVerifier::default();
        let dv7_bytes = std::fs::read(DV7_FROZEN_CAP_PATH).expect("read DV7");
        let dv7_src = GenerationSource::File {
            path: PathBuf::from(DV7_FROZEN_CAP_PATH),
            expected_sha256: None,
            format_hint: Some(SourceAbiFormat::Dv7Cap01),
        };
        let baseline_arc = mgr
            .load_and_activate(&dv7_src, Some(&verifier))
            .expect("activate baseline DV7");
        let baseline_seq = baseline_arc.activated_seq;
        let baseline_sha = baseline_arc.gen.generation_sha256.clone();
        let probe_keys = (
            baseline_arc.gen.base_keys[10],
            baseline_arc.gen.base_keys[500],
            baseline_arc.gen.rf3_keys[25],
            baseline_arc.gen.rf1_keys[19],
        );
        let baseline_score = baseline_arc.score_probe(
            &[(probe_keys.0, 1.0), (probe_keys.1, 0.6)],
            &[(probe_keys.2, 0.8)],
            &[(probe_keys.3, 0.7)],
        );

        let assert_active_intact = |m: &GenerationLifecycleManager| {
            let cur = m.active().expect("active generation MUST remain Some");
            assert_eq!(cur.activated_seq, baseline_seq);
            assert_eq!(cur.gen.generation_sha256, baseline_sha);
            assert_eq!(
                cur.gen.parity_verified_against_ref.as_deref(),
                Some("REF_HASHMAP_SCALAR_F64_PROBE_V1")
            );
            let s = cur.score_probe(
                &[(probe_keys.0, 1.0), (probe_keys.1, 0.6)],
                &[(probe_keys.2, 0.8)],
                &[(probe_keys.3, 0.7)],
            );
            assert_eq!(s, baseline_score);
        };

        // 1. Missing file path
        let missing = GenerationSource::File {
            path: PathBuf::from("nonexistent_capsule_should_fail.dv7cap"),
            expected_sha256: None,
            format_hint: None,
        };
        assert!(matches!(
            mgr.load_and_activate(&missing, Some(&verifier)),
            Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Locate,
                ..
            })
        ));
        assert_active_intact(&mgr);

        // 2. Expected SHA-256 mismatch at Locate
        let bad_expected_sha = GenerationSource::Bytes {
            label: "bad_expected_sha".into(),
            bytes: dv7_bytes.clone(),
            expected_sha256: Some("0".repeat(64)),
            format_hint: None,
        };
        assert!(matches!(
            mgr.load_and_activate(&bad_expected_sha, None),
            Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Locate,
                abi: Some(AbiError::ChecksumMismatch { .. }),
                ..
            })
        ));
        assert_active_intact(&mgr);

        // 3. Corrupted payload byte (SHA mismatch at Validate)
        let mut corrupt_payload = dv7_bytes.clone();
        corrupt_payload[128] ^= 0x5A;
        let err = mgr
            .load_and_activate(
                &GenerationSource::Bytes {
                    label: "corrupt_payload".into(),
                    bytes: corrupt_payload,
                    expected_sha256: None,
                    format_hint: None,
                },
                None,
            )
            .unwrap_err();
        assert!(matches!(
            err,
            LifecycleError::StageFailed {
                stage: LifecycleStage::Validate,
                abi: Some(AbiError::ChecksumMismatch { .. }),
                ..
            }
        ));
        assert_active_intact(&mgr);

        // 4. Corrupted trailer SHA byte
        let mut corrupt_trailer = dv7_bytes.clone();
        let last = corrupt_trailer.len() - 1;
        corrupt_trailer[last] ^= 0x01;
        assert!(mgr
            .load_and_activate(
                &GenerationSource::Bytes {
                    label: "corrupt_trailer".into(),
                    bytes: corrupt_trailer,
                    expected_sha256: None,
                    format_hint: None,
                },
                None
            )
            .is_err());
        assert_active_intact(&mgr);

        // 5. Truncated buffers across multiple lengths
        for trunc_len in [0usize, 4, 40, 135, 1024, dv7_bytes.len() - 1] {
            let trunc = dv7_bytes[..trunc_len].to_vec();
            assert!(
                mgr.load_and_activate(
                    &GenerationSource::Bytes {
                        label: format!("trunc_{trunc_len}"),
                        bytes: trunc,
                        expected_sha256: None,
                        format_hint: None,
                    },
                    None
                )
                .is_err(),
                "truncated length {trunc_len} must fail"
            );
            assert_active_intact(&mgr);
        }

        // 6. Bad magic & unsupported DVRVGEN2 version
        let mut bad_magic = dv7_bytes.clone();
        bad_magic[0..8].copy_from_slice(b"BADMAGIC");
        assert!(mgr
            .load_and_activate(
                &GenerationSource::Bytes {
                    label: "bad_magic".into(),
                    bytes: bad_magic,
                    expected_sha256: None,
                    format_hint: None,
                },
                None
            )
            .is_err());
        assert_active_intact(&mgr);

        let dv7 = Dv7CapsuleV1::from_bytes(&dv7_bytes).unwrap();
        let v2 = PortableRendezvousGenV2::from_dv7_capsule(&dv7).unwrap();
        let v2_bytes = v2.to_dvrvgen2_bytes();
        let mut bad_ver_body = v2_bytes[..v2_bytes.len() - 32].to_vec();
        bad_ver_body[8..12].copy_from_slice(&99u32.to_le_bytes());
        let bad_ver = resign_dv7_body(&mut bad_ver_body);
        assert!(matches!(
            mgr.load_and_activate(
                &GenerationSource::Bytes {
                    label: "bad_v2_ver".into(),
                    bytes: bad_ver,
                    expected_sha256: None,
                    format_hint: None,
                },
                None
            ),
            Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Validate,
                abi: Some(AbiError::UnsupportedVersion { version: 99, .. }),
                ..
            })
        ));
        assert_active_intact(&mgr);

        // 7. NaN / Inf coefficients & invalid threshold WITH valid re-signed SHA-256
        let mut nan_we_body = dv7_bytes[..dv7_bytes.len() - 32].to_vec();
        let we_offset = 40 + (15_343 + 10_465 + 9_315) * 8;
        nan_we_body[we_offset..we_offset + 4].copy_from_slice(&f32::NAN.to_le_bytes());
        let nan_we_bytes = resign_dv7_body(&mut nan_we_body);
        assert!(matches!(
            mgr.load_and_activate(
                &GenerationSource::Bytes {
                    label: "nan_w_e".into(),
                    bytes: nan_we_bytes,
                    expected_sha256: None,
                    format_hint: None,
                },
                None
            ),
            Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Validate,
                abi: Some(AbiError::NonFiniteFloat { field: "w_e", .. }),
                ..
            })
        ));
        assert_active_intact(&mgr);

        let mut inf_cal_body = dv7_bytes[..dv7_bytes.len() - 32].to_vec();
        let cal_offset = dv7_bytes.len() - 32 - 40;
        inf_cal_body[cal_offset..cal_offset + 8].copy_from_slice(&f64::INFINITY.to_le_bytes());
        let inf_cal_bytes = resign_dv7_body(&mut inf_cal_body);
        assert!(matches!(
            mgr.load_and_activate(
                &GenerationSource::Bytes {
                    label: "inf_cal_scale".into(),
                    bytes: inf_cal_bytes,
                    expected_sha256: None,
                    format_hint: None,
                },
                None
            ),
            Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Validate,
                abi: Some(AbiError::NonFiniteFloat {
                    field: "cal_scale",
                    ..
                }),
                ..
            })
        ));
        assert_active_intact(&mgr);

        let mut bad_tau_body = dv7_bytes[..dv7_bytes.len() - 32].to_vec();
        let tau_offset = dv7_bytes.len() - 32 - 24; // tau_exist
        bad_tau_body[tau_offset..tau_offset + 8].copy_from_slice(&1.25f64.to_le_bytes());
        let bad_tau_bytes = resign_dv7_body(&mut bad_tau_body);
        assert!(matches!(
            mgr.load_and_activate(
                &GenerationSource::Bytes {
                    label: "invalid_tau_exist".into(),
                    bytes: bad_tau_bytes,
                    expected_sha256: None,
                    format_hint: None,
                },
                None
            ),
            Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Validate,
                abi: Some(AbiError::InvalidThreshold {
                    field: "tau_exist",
                    ..
                }),
                ..
            })
        ));
        assert_active_intact(&mgr);

        // 8. Dimension mismatch WITH valid re-signed SHA-256 (flip adm_rf3 flag off while keeping w_e len=25,808)
        let mut dim_bad_body = dv7_bytes[..dv7_bytes.len() - 32].to_vec();
        dim_bad_body[8..12].copy_from_slice(&62u32.to_le_bytes()); // clear bit 0 (adm_rf3 = false)
        let dim_bad_bytes = resign_dv7_body(&mut dim_bad_body);
        assert!(matches!(
            mgr.load_and_activate(
                &GenerationSource::Bytes {
                    label: "dim_mismatch_w_e".into(),
                    bytes: dim_bad_bytes,
                    expected_sha256: None,
                    format_hint: None,
                },
                None
            ),
            Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Validate,
                abi: Some(AbiError::DimensionMismatch {
                    field: "w_e",
                    expected: 15_343,
                    actual: 25_808,
                }),
                ..
            })
        ));
        assert_active_intact(&mgr);

        // 9. Overlapping namespaces WITH valid re-signed SHA-256 (construct tiny valid-sized DV7CAP01 with overlap)
        let mut overlap_cap = Dv7CapsuleV1 {
            cfg: crate::head_abi::HeadSpecificConfig::DV7_COMPOSED_DEFAULT,
            min_df_ext: 6,
            base_keys: vec![10, 20],
            rf3_keys: vec![20], // overlaps base_keys[1]!
            rf1_keys: vec![30],
            w_e: vec![0.1, 0.2, 0.3],
            b_e: 0.0,
            w_t: vec![[0.1; 4]; 3],
            b_t: [0.0; 4],
            w_u: vec![0.1, 0.2],
            b_u: 0.0,
            cal_scale: 1.0,
            cal_shift: 0.0,
            tau_exist: 0.24,
            tau_u: 0.50,
            tau_defer: 0.40,
            body_sha256: [0; 32],
            file_sha256_hex: String::new(),
            raw_byte_len: 0,
        };
        overlap_cap.cfg.onto_rf1 = false;
        let overlap_bytes = overlap_cap.to_bytes();
        assert!(matches!(
            mgr.load_and_activate(
                &GenerationSource::Bytes {
                    label: "overlap_ns".into(),
                    bytes: overlap_bytes,
                    expected_sha256: None,
                    format_hint: None,
                },
                None
            ),
            Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Validate,
                abi: Some(AbiError::OverlappingNamespaces {
                    left: "U_base",
                    right: "L_RF3",
                    overlap_count: 1,
                }),
                ..
            })
        ));
        assert_active_intact(&mgr);

        // 10. Verify stage failure preserves prior active state
        struct AlwaysFailVerifier;
        impl ReferenceParityVerifier for AlwaysFailVerifier {
            fn ref_name(&self) -> &str {
                "FAILING_REF"
            }
            fn verify(
                &self,
                _mat: &MaterializedGeneration,
            ) -> Result<ParityVerificationReceipt, String> {
                Err("injected parity mismatch".to_string())
            }
        }
        assert!(matches!(
            mgr.load_and_activate(&dv7_src, Some(&AlwaysFailVerifier)),
            Err(LifecycleError::StageFailed {
                stage: LifecycleStage::Verify,
                ..
            })
        ));
        assert_active_intact(&mgr);

        // Failed attempts were preserved in audit log.
        assert!(mgr.audit_log().iter().filter(|a| !a.succeeded).count() >= 10);
    }

    #[test]
    fn lifecycle_ek01_lossless_intake_and_retire_restore() {
        let mut mgr = GenerationLifecycleManager::new();
        let verifier = HashMapScalarRefVerifier::default();

        // Activate DV7 first
        let dv7_src = GenerationSource::File {
            path: PathBuf::from(DV7_FROZEN_CAP_PATH),
            expected_sha256: None,
            format_hint: Some(SourceAbiFormat::Dv7Cap01),
        };
        let dv7_active = mgr.load_and_activate(&dv7_src, Some(&verifier)).unwrap();
        let dv7_sha = dv7_active.gen.generation_sha256.clone();

        // Load EK01 without verifier -> anti-spoofing guarantees parity_verified_against_ref == None
        let ek_src = GenerationSource::File {
            path: PathBuf::from(EK01_FROZEN_BIN_PATH),
            expected_sha256: Some(
                "875f8916534eafac027e06913b4e0ab815d993f0b8fbd97190c40234f99d6277".to_string(),
            ),
            format_hint: Some(SourceAbiFormat::DvEkGen1),
        };
        let ek_unverified = mgr.load_and_activate(&ek_src, None).expect("load EK01");
        assert_eq!(ek_unverified.gen.self_reported_parity_flag, Some(true));
        assert_eq!(ek_unverified.gen.parity_verified_against_ref, None);
        assert_eq!(ek_unverified.namespace_summary.dim_base, 15_343);
        assert_eq!(ek_unverified.namespace_summary.dim_rf3, 0);
        assert_eq!(ek_unverified.namespace_summary.dim_rf1, 0);
        assert_eq!(
            ek_unverified.gen.w_u_precision,
            crate::abi::OntologyWeightPrecision::F64
        );
        assert!(matches!(
            ek_unverified.gen.boundary,
            BoundaryPolicySpec::Bc3Pairwise(_)
        ));
        assert!(!ek_unverified.gen.deferral.enabled);

        // Verify EK01 with runtime verifier -> sets parity_verified_against_ref
        let ek_verified = mgr
            .load_and_activate(&ek_src, Some(&verifier))
            .expect("verify EK01");
        assert_eq!(
            ek_verified.gen.parity_verified_against_ref.as_deref(),
            Some("REF_HASHMAP_SCALAR_F64_PROBE_V1")
        );
        let ek_probe = ek_verified.score_probe(
            &[(ek_verified.gen.base_keys[0], 1.0)],
            &[],
            &[],
        );
        assert!(ek_probe.q.is_finite());

        // Restore previous (unverified EK01 -> DV7)
        let prev1 = mgr.restore_previous().expect("restore prior EK01");
        assert_eq!(
            prev1.gen.source_format,
            SourceAbiFormat::DvEkGen1
        );
        // Retired history now holds [dv7, ek_verified]; wait: restore_previous popped ek_unverified & pushed ek_verified
        // Retire active, verify active() is None, then restore DV7 cleanly
        let _ = mgr.retire_active().expect("retire active");
        assert!(mgr.active().is_none());
        assert_eq!(
            mgr.retire_active().unwrap_err(),
            LifecycleError::NoActiveGenerationToRetire
        );

        let mut fresh_mgr = GenerationLifecycleManager::new();
        assert_eq!(
            fresh_mgr.restore_previous().unwrap_err(),
            LifecycleError::NoRetiredGenerationToRestore
        );
        let _ = fresh_mgr.load_and_activate(&dv7_src, Some(&verifier)).unwrap();
        let _ = fresh_mgr.load_and_activate(&ek_src, Some(&verifier)).unwrap();
        let restored_dv7 = fresh_mgr.restore_previous().expect("restore DV7");
        assert_eq!(restored_dv7.gen.generation_sha256, dv7_sha);
        assert_eq!(
            fresh_mgr.active().unwrap().gen.generation_sha256,
            dv7_sha
        );
        assert!(Path::new(DV7_FROZEN_CAP_PATH).exists());
    }
}
